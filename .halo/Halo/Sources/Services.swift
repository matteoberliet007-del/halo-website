import AppKit
import SwiftUI
import CoreLocation
import EventKit
import Photos
import UniformTypeIdentifiers
import CryptoKit

final class AmbientModel: ObservableObject {
    static let shared = AmbientModel()
    @Published var enabled = false
    @Published var effects = UserDefaults.standard.bool(forKey: "halo.effects")
    @Published var volume = 0.12
    private var sound: NSSound?
    func update() {
        UserDefaults.standard.set(effects, forKey: "halo.effects")
        if enabled {
            if sound == nil, let url = Bundle.main.url(forResource: "Ambient", withExtension: "wav") { sound = NSSound(contentsOf: url, byReference: true); sound?.loops = true }
            sound?.volume = Float(volume)
            if sound?.isPlaying != true { sound?.play() }
        } else { sound?.stop() }
    }
    func feedback() { if effects { let s = NSSound(named: "Tink"); s?.volume = 0.15; s?.play() } }
    func stop() { sound?.stop(); enabled = false }
}

struct WeatherResponse: Decodable {
    struct Current: Decodable { let temperature_2m: Double; let apparent_temperature: Double; let weather_code: Int; let wind_speed_10m: Double; let is_day: Int }
    struct Daily: Decodable { let time: [Double]; let temperature_2m_max: [Double]; let temperature_2m_min: [Double]; let weather_code: [Int] }
    let current: Current
    let daily: Daily
    let timezone: String
}
struct WeatherCity: Decodable, Identifiable {
    let id: Int; let name: String; let latitude: Double; let longitude: Double; let country: String?; let admin1: String?
    var label: String { [name, admin1, country].compactMap { $0 }.joined(separator: ", ") }
}
final class WeatherModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = WeatherModel()
    @Published var report: WeatherResponse?
    @Published var place = "Ta météo"
    @Published var error = ""
    @Published var loading = false
    @Published var results: [WeatherCity] = []
    @Published var updated: Date?
    private let locationManager = CLLocationManager()
    private var wantsLocation = false
    private var coordinates: CLLocationCoordinate2D?
    private var timer: Timer?
    private var task: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    override init() {
        super.init(); locationManager.delegate = self; locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
        if let saved = UserDefaults.standard.array(forKey: "halo.weather.coordinates") as? [Double], saved.count == 2 {
            coordinates = CLLocationCoordinate2D(latitude: saved[0], longitude: saved[1]); place = UserDefaults.standard.string(forKey: "halo.weather.place") ?? "Ville choisie"; refresh()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 900, repeats: true) { [weak self] _ in self?.refresh() }
    }
    func locate() {
        wantsLocation = true; error = ""; loading = true
        switch locationManager.authorizationStatus {
        case .notDetermined: locationManager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorized: locationManager.requestLocation()
        default: wantsLocation = false; loading = false; error = "Localisation désactivée. Choisis une ville ou autorise Halo dans Réglages Système."
        }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { if wantsLocation && manager.authorizationStatus != .notDetermined { locate() } }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard wantsLocation, let last = locations.last else { return }; wantsLocation = false
        select(latitude: (last.coordinate.latitude * 100).rounded() / 100, longitude: (last.coordinate.longitude * 100).rounded() / 100, name: "Ma position")
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { wantsLocation = false; loading = false; self.error = "Position indisponible. Tu peux choisir une ville." }
    func select(latitude: Double, longitude: Double, name: String) {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return }
        coordinates = CLLocationCoordinate2D(latitude: latitude, longitude: longitude); place = name; report = nil
        UserDefaults.standard.set([latitude, longitude], forKey: "halo.weather.coordinates"); UserDefaults.standard.set(name, forKey: "halo.weather.place")
        results = []; refresh()
    }
    func search(_ query: String) {
        searchTask?.cancel(); error = ""
        guard query.trimmingCharacters(in: .whitespaces).count >= 2 else { results = []; return }
        var url = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        url.queryItems = [URLQueryItem(name: "name", value: query), URLQueryItem(name: "count", value: "5"), URLQueryItem(name: "language", value: "fr")]
        searchTask = Task { @MainActor in
            do { let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url.url!, timeoutInterval: 15)); try Self.validate(response); if Task.isCancelled { return }
                struct Cities: Decodable { var results: [WeatherCity]? }
                results = try JSONDecoder().decode(Cities.self, from: data).results ?? []; if results.isEmpty { error = "Aucune ville trouvée." }
            } catch { if !Task.isCancelled { self.error = "Recherche indisponible. Vérifie ta connexion." } }
        }
    }
    func refresh() {
        guard let coordinates else { return }
        task?.cancel(); loading = true; error = ""
        var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        url.queryItems = ["latitude": String(coordinates.latitude), "longitude": String(coordinates.longitude), "current": "temperature_2m,apparent_temperature,weather_code,wind_speed_10m,is_day", "daily": "weather_code,temperature_2m_max,temperature_2m_min", "timezone": "auto", "timeformat": "unixtime", "forecast_days": "5"].map { URLQueryItem(name: $0.key, value: $0.value) }
        task = Task { @MainActor in
            do { let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url.url!, timeoutInterval: 20)); try Self.validate(response); if Task.isCancelled { return }; report = try JSONDecoder().decode(WeatherResponse.self, from: data); updated = Date(); loading = false }
            catch { if !Task.isCancelled { loading = false; self.error = "Météo indisponible. Dernières données conservées." } }
        }
    }
    static func validate(_ response: URLResponse) throws { guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) } }
    static func symbol(_ code: Int, day: Bool = true) -> String { switch code { case 0: day ? "sun.max.fill" : "moon.stars.fill"; case 1...3: day ? "cloud.sun.fill" : "cloud.moon.fill"; case 45,48: "cloud.fog.fill"; case 51...67,80...82: "cloud.rain.fill"; case 71...77,85,86: "cloud.snow.fill"; case 95...99: "cloud.bolt.rain.fill"; default: "cloud.fill" } }
    static func description(_ code: Int) -> String { switch code { case 0: "Ciel dégagé"; case 1,2: "Éclaircies"; case 3: "Nuageux"; case 45,48: "Brouillard"; case 51...67,80...82: "Pluie"; case 71...77,85,86: "Neige"; case 95...99: "Orage"; default: "Conditions variables" } }
}

struct CalendarEntry: Identifiable { let id: String; let title: String; let date: Date; let allDay: Bool; let calendar: String; let color: Color; var uid: String? = nil }
final class CalendarModel: ObservableObject {
    static let shared = CalendarModel()
    @Published var entries: [CalendarEntry] = []
    @Published var connected = false
    @Published var error = ""
    private let eventStore = EKEventStore()
    private var observer: NSObjectProtocol?
    private var timer: Timer?
    init() {
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess { connected = true; refresh() }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: eventStore, queue: .main) { [weak self] _ in self?.refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
    }
    func connect() {
        eventStore.requestFullAccessToEvents { [weak self] granted, error in DispatchQueue.main.async { guard let self else { return }; self.connected = granted; self.error = granted ? "" : "Autorise Calendrier dans Confidentialité et sécurité pour afficher ton agenda."; if granted { self.refresh() } } }
    }
    func refresh() {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { connected = false; entries = []; return }
        let now = Date(), end = Calendar.current.date(byAdding: .day, value: 7, to: Date())!
        let predicate = eventStore.predicateForEvents(withStart: now, end: end, calendars: nil)
        entries = eventStore.events(matching: predicate).filter { $0.endDate > now }.sorted { $0.startDate < $1.startDate }.prefix(12).map { CalendarEntry(id: ($0.eventIdentifier ?? UUID().uuidString) + String($0.startDate.timeIntervalSince1970), title: $0.title ?? "Sans titre", date: $0.startDate, allDay: $0.isAllDay, calendar: $0.calendar.title, color: Color(cgColor: $0.calendar.cgColor), uid: $0.calendarItemExternalIdentifier) }
    }
    func open(_ entry: CalendarEntry) {
        guard let uid = entry.uid else { open(); return }
        let escaped = uid.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        DispatchQueue.global(qos: .userInitiated).async {
            let script = "with timeout of 5 seconds\ntell application \"Calendar\"\nactivate\nrepeat with c in calendars\nset matches to (every event of c whose uid is \"\(escaped)\")\nif (count of matches) > 0 then\nshow item 1 of matches\nreturn true\nend if\nend repeat\nreturn false\nend tell\nend timeout"
            var error: NSDictionary?
            let result = NSAppleScript(source: script)?.executeAndReturnError(&error)
            if error != nil || result?.booleanValue != true { DispatchQueue.main.async { self.error = "Calendrier ouvert ; sélection automatique indisponible."; self.open() } }
        }
    }
    func open() { if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") { NSWorkspace.shared.openApplication(at: url, configuration: .init()) } }
}

struct PhotoAlbum: Identifiable { let id: String; let name: String }
final class PhotosModel: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    static let shared = PhotosModel()
    @Published var image: NSImage?
    @Published var caption = "Tes souvenirs, ici."
    @Published var error = ""
    @Published var albums: [PhotoAlbum] = []
    @Published var selectedAlbum = UserDefaults.standard.string(forKey: "halo.photos.album") ?? "all"
    @Published var source = UserDefaults.standard.string(forKey: "halo.photos.source") ?? "none"
    private var assets: PHFetchResult<PHAsset>?
    private var index = 0
    private var localURLs: [URL] = []
    private var timer: Timer?
    private var requestID: PHImageRequestID = PHInvalidImageRequestID
    private var generation = 0
    private var observing = false
    override init() {
        super.init()
        if source == "library", [.authorized, .limited].contains(PHPhotoLibrary.authorizationStatus(for: .readWrite)) { loadLibrary() }
        if source == "files" { loadLocal() }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.next() }
    }
    func connect() {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] status in DispatchQueue.main.async {
            guard let self else { return }
            if status == .authorized || status == .limited { self.source = "library"; UserDefaults.standard.set("library", forKey: "halo.photos.source"); self.loadLibrary() }
            else { self.error = "Accès à Photos refusé. Tu peux choisir des images dans le Finder." }
        } }
    }
    func loadLibrary() {
        if !observing { PHPhotoLibrary.shared().register(self); observing = true }
        albums = [PhotoAlbum(id: "all", name: "Photos récentes")]
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        collections.enumerateObjects { collection, _, _ in self.albums.append(PhotoAlbum(id: collection.localIdentifier, name: collection.localizedTitle ?? "Album")) }
        selectAlbum(selectedAlbum)
    }
    func selectAlbum(_ id: String) {
        selectedAlbum = id; UserDefaults.standard.set(id, forKey: "halo.photos.album"); source = "library"; UserDefaults.standard.set("library", forKey: "halo.photos.source")
        let options = PHFetchOptions(); options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]; options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue); options.fetchLimit = 100
        if id != "all", let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject { assets = PHAsset.fetchAssets(in: album, options: options) }
        else { assets = PHAsset.fetchAssets(with: options) }
        index = 0; image = nil; display()
    }
    func photoLibraryDidChange(_ changeInstance: PHChange) { DispatchQueue.main.async { if self.source == "library" { self.selectAlbum(self.selectedAlbum) } } }
    func chooseFiles() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.image]; panel.allowsMultipleSelection = true; panel.canChooseDirectories = false; panel.message = "Choisis les photos du widget. Halo conserve une copie locale."
        guard panel.runModal() == .OK else { return }
        do {
            let directory = try Self.directory()
            var paths: [String] = []
            for url in panel.urls.prefix(100) {
                guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 50_000_000, NSImage(contentsOf: url) != nil else { continue }
                let destination = directory.appendingPathComponent(UUID().uuidString + "." + url.pathExtension)
                try FileManager.default.copyItem(at: url, to: destination); paths.append(destination.path)
            }
            guard !paths.isEmpty else { error = "Aucune image compatible sélectionnée."; return }
            UserDefaults.standard.set(paths, forKey: "halo.photos.paths"); UserDefaults.standard.set("files", forKey: "halo.photos.source"); source = "files"; loadLocal()
        } catch { self.error = error.localizedDescription }
    }
    private static func directory() throws -> URL { let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Halo/Photos"); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d }
    func loadLocal() { localURLs = (UserDefaults.standard.stringArray(forKey: "halo.photos.paths") ?? []).map { URL(fileURLWithPath: $0) }; index = 0; display() }
    func next() { guard source != "none" else { return }; index += 1; display() }
    private func display() {
        generation += 1; let token = generation; error = ""
        if requestID != PHInvalidImageRequestID { PHImageManager.default().cancelImageRequest(requestID) }
        if source == "files", !localURLs.isEmpty { image = NSImage(contentsOf: localURLs[index % localURLs.count]); caption = "\(index % localURLs.count + 1) / \(localURLs.count)"; if image == nil { error = "Image indisponible. Choisis à nouveau tes photos." }; return }
        guard source == "library", let assets, assets.count > 0 else { image = nil; caption = "Choisis tes photos"; return }
        let asset = assets.object(at: index % assets.count)
        let options = PHImageRequestOptions(); options.deliveryMode = .highQualityFormat; options.isNetworkAccessAllowed = true
        requestID = PHImageManager.default().requestImage(for: asset, targetSize: NSSize(width: 800, height: 800), contentMode: .aspectFill, options: options) { [weak self] image, info in DispatchQueue.main.async { guard let self, self.generation == token else { return }; self.image = image; self.caption = asset.creationDate?.formatted(.dateTime.month(.wide).year()) ?? "Souvenir"; if image == nil { self.error = "Photo indisponible. Vérifie la synchronisation iCloud." } } }
    }
}

struct RunPoint: Codable { let latitude: Double; let longitude: Double; var breakBefore: Bool? = nil }
struct RunActivity: Codable, Identifiable {
    let id: String; let name: String; let date: Date; let distance: Double; let duration: Double?; let points: [RunPoint]
}
enum GPXError: LocalizedError { case invalid; var errorDescription: String? { "Ce fichier GPX ne contient pas de trace GPS datée valide." } }
final class GPXReader: NSObject, XMLParserDelegate {
    private var points: [RunPoint] = []
    private var last: CLLocation?
    private var distance = 0.0
    private var currentPoint: RunPoint?
    private var dates: [Date] = []
    private var text = ""
    private let formatter = ISO8601DateFormatter()
    static func parse(_ data: Data, name: String) throws -> RunActivity {
        guard data.count <= 20_000_000 else { throw GPXError.invalid }
        let reader = GPXReader(), parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false; parser.delegate = reader
        guard parser.parse(), reader.points.count >= 2, let first = reader.dates.min() else { throw GPXError.invalid }
        let duration = reader.dates.max().map { $0.timeIntervalSince(first) }
        let stride = max(1, reader.points.count / 1000)
        let simplified = reader.points.enumerated().filter { i, point in i % stride == 0 || point.breakBefore == true || i == reader.points.count - 1 || (i + 1 < reader.points.count && reader.points[i + 1].breakBefore == true) }.map(\.element)
        return RunActivity(id: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(), name: name, date: first, distance: reader.distance, duration: duration.flatMap { $0 > 0 ? $0 : nil }, points: simplified)
    }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        text = ""; let element = elementName.split(separator: ":").last.map(String.init) ?? elementName
        if element == "trkseg" || element == "rte" { last = nil }
        if element == "trkpt" || element == "rtept" {
            currentPoint = nil
            if let a = attributes["lat"].flatMap(Double.init), let b = attributes["lon"].flatMap(Double.init), a.isFinite, b.isFinite, (-90...90).contains(a), (-180...180).contains(b) { currentPoint = RunPoint(latitude: a, longitude: b) }
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        let element = elementName.split(separator: ":").last.map(String.init) ?? elementName
        if element == "time", currentPoint != nil {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: value) { dates.append(date) } else { formatter.formatOptions = [.withInternetDateTime]; if let date = formatter.date(from: value) { dates.append(date) } }
        }
        if element == "trkpt" || element == "rtept" {
            if let p = currentPoint { let location = CLLocation(latitude: p.latitude, longitude: p.longitude); if let last { distance += location.distance(from: last) }; var point = p; point.breakBefore = last == nil; last = location; points.append(point) }
            else { last = nil }
            currentPoint = nil
        }
        text = ""
    }
}
final class RunningModel: ObservableObject {
    static let shared = RunningModel()
    @Published var activities: [RunActivity] = []
    @Published var goal: Double = max(1, UserDefaults.standard.double(forKey: "halo.running.goal") == 0 ? 20 : UserDefaults.standard.double(forKey: "halo.running.goal"))
    @Published var error = ""
    @Published var importing = false
    private let storage: URL
    init() {
        storage = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Halo/runs.json")
        if let data = try? Data(contentsOf: storage) { activities = (try? JSONDecoder().decode([RunActivity].self, from: data)) ?? [] }
    }
    var latest: RunActivity? { activities.sorted { $0.date > $1.date }.first }
    var weeklyKM: Double { guard let interval = Calendar.current.dateInterval(of: .weekOfYear, for: Date()) else { return 0 }; return activities.filter { interval.contains($0.date) }.reduce(0) { $0 + $1.distance } / 1000 }
    func saveGoal() { goal = min(500, max(1, goal)); UserDefaults.standard.set(goal, forKey: "halo.running.goal") }
    func chooseGPX() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [UTType(filenameExtension: "gpx") ?? .xml]; panel.allowsMultipleSelection = true; panel.message = "Importe des sorties GPX exportées de Strava, Nike Run Club ou de ta montre."
        guard panel.runModal() == .OK else { return }; importing = true; error = ""
        let urls = panel.urls
        DispatchQueue.global(qos: .userInitiated).async {
            var imported: [RunActivity] = [], failures = 0
            for url in urls { do { let values = try url.resourceValues(forKeys: [.fileSizeKey]); guard (values.fileSize ?? Int.max) <= 20_000_000 else { throw GPXError.invalid }; imported.append(try GPXReader.parse(Data(contentsOf: url), name: url.deletingPathExtension().lastPathComponent)) } catch { failures += 1 } }
            DispatchQueue.main.async {
                var ids = Set(self.activities.map(\.id)); for run in imported where ids.insert(run.id).inserted { self.activities.append(run) }
                do { try FileManager.default.createDirectory(at: self.storage.deletingLastPathComponent(), withIntermediateDirectories: true); try JSONEncoder().encode(self.activities).write(to: self.storage, options: .atomic) } catch { self.error = "Impossible de sauvegarder les sorties." }
                if failures > 0 { self.error = "\(failures) fichier(s) non importé(s) : trace datée requise, 20 Mo maximum." }; self.importing = false
            }
        }
    }
}
