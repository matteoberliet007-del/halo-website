import AppKit
import SwiftUI
import WebKit
import IOKit.ps

enum WidgetFormat: String, Codable, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var title: String { switch self { case .small: "Petit"; case .medium: "Moyen"; case .large: "Grand" } }
    var columns: Int { self == .small ? 1 : 2 }
    var rows: Int { self == .large ? 2 : 1 }
}

enum MusicWidgetStyle: String, Codable, CaseIterable, Identifiable {
    case cover, vinyl
    var id: String { rawValue }
    var title: String { self == .cover ? "Pochette" : "Vinyle" }
}

enum WidgetKind: String, Codable, CaseIterable, Identifiable {
    case music, weather, photos, running, calendar, clock, system, live, web, focus, reminders, notes
    var id: String { rawValue }
    var title: String { switch self { case .reminders: "Rappels"; case .notes: "Notes"; case .music: "Musique"; case .weather: "Météo"; case .photos: "Souvenirs"; case .running: "Running Club"; case .calendar: "Agenda"; case .live: "Fenêtre en direct"; case .web: "Page web"; case .clock: "Horloge"; case .focus: "Focus"; case .system: "Batterie" } }
    var icon: String { switch self { case .reminders: "checklist"; case .notes: "note.text"; case .music: "waveform"; case .weather: "cloud.sun"; case .photos: "photo.on.rectangle.angled"; case .running: "figure.run"; case .calendar: "calendar"; case .live: "rectangle.on.rectangle"; case .web: "globe"; case .clock: "clock"; case .focus: "timer"; case .system: "battery.100percent" } }
    var detail: String { switch self {
    case .reminders: "Tes vrais rappels Apple, à cocher depuis le bureau."
    case .notes: "Tes notes Apple en lecture, actualisées à la demande."
    case .music: "La vraie pochette. Le vrai morceau. Ton Spotify ou Apple Music."
    case .weather: "Température et prévisions réelles, là où tu es."
    case .photos: "Ta photothèque, tes albums ou tes images choisies."
    case .running: "Tes sorties GPS, leur tracé et ton objectif hebdomadaire."
    case .calendar: "Tes prochains événements, directement depuis Calendrier."
    case .live: "Garde un œil sur une fenêtre ouverte de ton Mac."
    case .web: "Un accès interactif à ton site ou service préféré."
    case .clock: "L’heure du Mac, à la seconde près."
    case .focus: "Ton minuteur existant, dans le nouveau bureau."
    case .system: "La batterie et le stockage réels de ton Mac."
    } }
    var color: Color { switch self { case .reminders: .orange; case .notes: .yellow; case .music: .green; case .weather: .cyan; case .photos: .pink; case .running: Color(red: 0.78, green: 1, blue: 0.22); case .calendar: .orange; case .live: .cyan; case .web: .blue; case .clock: .white; case .focus: .purple; case .system: .mint } }
    var formats: [WidgetFormat] { [.live, .web, .calendar, .running, .notes, .reminders].contains(self) ? [.medium, .large] : WidgetFormat.allCases }
    var defaultFormat: WidgetFormat { switch self { case .music, .weather, .running, .calendar, .web, .notes, .reminders: .medium; case .live, .photos: .large; default: .small } }
    var size: NSSize { GridLayout.size(defaultFormat) }
}

struct WidgetRecord: Codable, Identifiable {
    var id = UUID()
    var kind: WidgetKind
    var name: String
    var url = "https://www.wikipedia.org"
    var musicSource = "Spotify"
    var musicStyle: MusicWidgetStyle?
    var vinylDiameter: Double?
    var vinylRPM: Double?
    var visible = true
    var x: Double = 0
    var y: Double = 0
    var width: Double = 0
    var height: Double = 0
    // Optional keys preserve decoding of every v1 layout.
    var format: WidgetFormat?
    var column: Int?
    var row: Int?
    var screenID: UInt32?
    var isFreeVinyl: Bool { kind == .music && effectiveMusicStyle == .vinyl }
    var availableFormats: [WidgetFormat] { isFreeVinyl ? [] : kind.formats }
    var effectiveFormat: WidgetFormat { format ?? kind.defaultFormat }
    var effectiveMusicStyle: MusicWidgetStyle { musicStyle ?? .cover }
    static let defaultVinylDiameter = 150.0
    static let vinylDiameterRange: ClosedRange<Double> = 48...640
    static let vinylSpeedRange: ClosedRange<Double> = 1...33
    static let defaultVinylRPM = 2.5
    var effectiveVinylRPM: Double {
        min(Self.vinylSpeedRange.upperBound, max(Self.vinylSpeedRange.lowerBound, vinylRPM ?? Self.defaultVinylRPM))
    }
    var effectiveVinylDiameter: Double {
        let fallbackSize = width > 0 && height > 0 ? min(width, height) : Self.defaultVinylDiameter
        return min(Self.vinylDiameterRange.upperBound, max(Self.vinylDiameterRange.lowerBound, vinylDiameter ?? fallbackSize))
    }
}

struct GridSlot: Equatable {
    var column: Int
    var row: Int
    var format: WidgetFormat
    func overlaps(_ other: GridSlot) -> Bool {
        column < other.column + other.format.columns && column + format.columns > other.column && row < other.row + other.format.rows && row + format.rows > other.row
    }
}
enum GridLayout {
    static var cell: CGFloat { CGFloat(UserDefaults.standard.object(forKey: "halo.grid.cell") as? Double ?? 170) }
    static var gap: CGFloat { CGFloat(UserDefaults.standard.object(forKey: "halo.grid.gap") as? Double ?? 20) }
    static var margin: CGFloat { CGFloat(UserDefaults.standard.object(forKey: "halo.grid.margin") as? Double ?? 16) }
    static var topMargin: CGFloat { CGFloat(UserDefaults.standard.object(forKey: "halo.grid.top") as? Double ?? 16) }
    static var radius: CGFloat { CGFloat(UserDefaults.standard.object(forKey: "halo.grid.radius") as? Double ?? 22) }
    static var pitch: CGFloat { cell + gap }
    static func size(_ format: WidgetFormat) -> NSSize { NSSize(width: CGFloat(format.columns) * pitch - gap, height: CGFloat(format.rows) * pitch - gap) }
    static func capacity(_ frame: NSRect) -> (columns: Int, rows: Int) { (max(0, Int((frame.width - margin * 2 + gap) / pitch)), max(0, Int((frame.height - topMargin - margin + gap) / pitch))) }
    static func fits(_ slot: GridSlot, in frame: NSRect, occupied: [GridSlot]) -> Bool {
        let c = capacity(frame)
        return slot.column >= 0 && slot.row >= 0 && slot.column + slot.format.columns <= c.columns && slot.row + slot.format.rows <= c.rows && !occupied.contains(where: { slot.overlaps($0) })
    }
    static func first(_ format: WidgetFormat, in frame: NSRect, occupied: [GridSlot], preferred: GridSlot? = nil) -> GridSlot? {
        if let preferred, fits(preferred, in: frame, occupied: occupied) { return preferred }
        let c = capacity(frame)
        for row in 0..<c.rows { for column in 0..<c.columns { let s = GridSlot(column: column, row: row, format: format); if fits(s, in: frame, occupied: occupied) { return s } } }
        return nil
    }
    static func frame(_ slot: GridSlot, on screen: NSRect) -> NSRect {
        let size = size(slot.format)
        return NSRect(x: screen.minX + margin + CGFloat(slot.column) * pitch, y: screen.maxY - topMargin - CGFloat(slot.row) * pitch - size.height, width: size.width, height: size.height)
    }
    static func nearest(_ rect: NSRect, on screen: NSRect, format: WidgetFormat) -> GridSlot {
        GridSlot(column: Int(round((rect.minX - screen.minX - margin) / pitch)), row: Int(round((screen.maxY - topMargin - rect.maxY) / pitch)), format: format)
    }
}

enum WebAddress {
    static func parse(_ input: String) -> URL? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let value = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme), let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        return url
    }
}

final class FocusModel: ObservableObject {
    @Published var minutes = 25
    @Published var remaining = 25 * 60
    @Published var running = false
    @Published var completed = false
    private var end: Date?
    private var timer: Timer?
    init() { timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() } }
    deinit { timer?.invalidate() }
    func tick(now: Date = Date()) {
        guard running, let end else { return }
        remaining = max(0, Int(ceil(end.timeIntervalSince(now))))
        if remaining == 0 { running = false; completed = true; self.end = nil; AmbientModel.shared.feedback() }
    }
    func toggle() {
        if running { tick(); running = false; end = nil }
        else { if remaining == 0 { reset() }; completed = false; end = Date().addingTimeInterval(Double(remaining)); running = true }
    }
    func reset() { running = false; end = nil; remaining = minutes * 60; completed = false }
    var display: String { String(format: "%02d:%02d", remaining / 60, remaining % 60) }
    var progress: Double { 1 - Double(remaining) / Double(max(1, minutes * 60)) }
}

final class MusicModel: ObservableObject {
    @Published var title = "Prêt à écouter"
    @Published var artist = "Connecte ton lecteur pour afficher le morceau."
    @Published var playing = false
    @Published var connected = false
    @Published var error = ""
    @Published var position = 0.0
    @Published var duration = 1.0
    @Published var volume = 50.0
    @Published var hasTrack = false
    @Published var artwork: NSImage?
    private var artworkKey = ""
    private var artworkTask: URLSessionDataTask?
    private var generation = 0
    var source: String
    private var timer: Timer?
    private var busy = false
    private var commandPending = false
    private let queue = DispatchQueue(label: "halo.music", qos: .utility)
    init(source: String) {
        self.source = source == "Spotify" ? "Spotify" : "Music"
    }
    deinit { timer?.invalidate() }
    var bundleID: String { source == "Spotify" ? "com.spotify.client" : "com.apple.Music" }
    func restoreConnection() {
        guard UserDefaults.standard.bool(forKey: "halo.music.connected." + source) else { return }
        connected = true; startPolling()
    }
    func connect() {
        guard NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == bundleID }) else { error = "Ouvre \(source == "Music" ? "Apple Music" : source), puis clique sur Connecter."; return }
        connected = true
        startPolling()
    }
    private func startPolling() { refresh(); timer?.invalidate(); timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() } }
    func disconnect(forget: Bool = true) { if forget { UserDefaults.standard.set(false, forKey: "halo.music.connected." + source) }; generation += 1; timer?.invalidate(); timer = nil; connected = false; playing = false; hasTrack = false; artworkTask?.cancel(); artwork = nil; artworkKey = "" }
    func execute(_ script: String, completion: @escaping (NSAppleEventDescriptor?, String?) -> Void) {
        queue.async {
            var details: NSDictionary?
            let result = NSAppleScript(source: script)?.executeAndReturnError(&details)
            let message = details?[NSAppleScript.errorMessage] as? String
            DispatchQueue.main.async { completion(result, message) }
        }
    }
    func refresh() {
        guard connected, !busy, !commandPending else { return }
        guard NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == bundleID }) else { title = "Lecteur fermé"; artist = "Ouvre ton lecteur pour reprendre."; playing = false; hasTrack = false; artwork = nil; artworkKey = ""; return }
        busy = true
        let token = generation
        let cover = source == "Spotify" ? "artwork url of current track" : "\"\""
        let script = """
        with timeout of 5 seconds
        tell application "\(source)"
            if player state is stopped then
                return {"Aucun morceau", "Choisis un morceau dans ton lecteur.", false, 0, 1, "", sound volume}
            end if
            return {name of current track, artist of current track, player state is playing, player position, duration of current track, \(cover), sound volume}
        end tell
        end timeout
        """
        execute(script) { [weak self] result, failure in
            guard let self else { return }; self.busy = false; guard token == self.generation else { return }
            if let failure { self.error = "Autorise Halo dans Confidentialité et sécurité → Automatisation, puis reconnecte. " + failure; self.disconnect(); return }
            guard let result, result.numberOfItems == 7 else { self.error = "Le lecteur ne renvoie pas de morceau."; return }
            UserDefaults.standard.set(true, forKey: "halo.music.connected." + self.source)
            self.error = ""
            self.hasTrack = result.atIndex(1)?.stringValue != "Aucun morceau"
            self.volume = min(100, max(0, result.atIndex(7)?.doubleValue ?? 50))
            self.title = result.atIndex(1)?.stringValue ?? "Aucun morceau"
            self.artist = result.atIndex(2)?.stringValue ?? ""
            self.playing = result.atIndex(3)?.booleanValue ?? false
            self.position = result.atIndex(4)?.doubleValue ?? 0
            self.duration = max(1, (result.atIndex(5)?.doubleValue ?? 1) / (self.source == "Spotify" ? 1000 : 1))
            self.updateArtwork(result.atIndex(6)?.stringValue ?? "", track: self.title + self.artist, token: token)
        }
    }
    private func updateArtwork(_ address: String, track: String, token: Int) {
        let key = source == "Spotify" ? address : track
        guard key != artworkKey else { return }
        artworkKey = key; artwork = nil; artworkTask?.cancel()
        if source == "Music" && title != "Aucun morceau" {
            execute("with timeout of 5 seconds\ntell application \"Music\" to get raw data of artwork 1 of current track\nend timeout") { [weak self] result, _ in
                guard let self, self.generation == token, self.artworkKey == key, let data = result?.data else { return }
                self.artwork = NSImage(data: data)
            }
        } else if let url = URL(string: address), url.scheme == "https" {
            artworkTask = URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 15)) { [weak self] data, response, _ in
                guard let data, data.count < 10_000_000, (response as? HTTPURLResponse)?.statusCode == 200 else { return }
                DispatchQueue.main.async { guard let self, self.generation == token, self.artworkKey == key else { return }; self.artwork = NSImage(data: data) }
            }
            artworkTask?.resume()
        }
    }
    static func boundedSeek(_ value: Double, duration: Double) -> Double {
        guard value.isFinite, duration.isFinite else { return 0 }
        return min(max(0, duration), max(0, value))
    }
    func seek(to value: Double) {
        guard hasTrack else { return }
        let target = Self.boundedSeek(value, duration: duration)
        setPlayerProperty("player position", value: String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), target))
    }
    func setVolume(_ value: Double) {
        guard value.isFinite else { return }
        setPlayerProperty("sound volume", value: String(Int(min(100, max(0, value)).rounded())))
    }
    private func setPlayerProperty(_ property: String, value: String) {
        guard connected, NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == bundleID }) else { error = "Ouvre ton lecteur pour utiliser cette commande."; return }
        generation += 1; commandPending = true
        if artwork == nil { artworkKey = "" }
        execute("with timeout of 5 seconds\ntell application \"\(source)\" to set \(property) to \(value)\nend timeout") { [weak self] _, failure in
            guard let self else { return }; self.commandPending = false
            if let failure { self.error = failure } else { self.refresh() }
        }
    }
    func command(_ command: String) {
        guard connected, ["playpause", "next track", "previous track"].contains(command) else { return }
        guard NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == bundleID }) else { error = "Le lecteur est fermé."; return }
        execute("with timeout of 5 seconds\ntell application \"\(source)\" to \(command)\nend timeout") { [weak self] _, failure in
            if let failure { self?.error = failure } else { self?.refresh() }
        }
    }
}

final class SystemModel: ObservableObject {
    @Published var battery: Int? = nil
    @Published var charging = false
    @Published var memory = ""
    @Published var disk = "—"
    private var timer: Timer?
    init() { refresh(); timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in self?.refresh() } }
    deinit { timer?.invalidate() }
    func refresh() {
        memory = ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory)
        if let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityKey]), let bytes = values.volumeAvailableCapacity { disk = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            battery = nil
            for item in list {
                if let d = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any], let current = d[kIOPSCurrentCapacityKey] as? Int, let maxCapacity = d[kIOPSMaxCapacityKey] as? Int, maxCapacity > 0 {
                    battery = Int(Double(current) / Double(maxCapacity) * 100)
                    charging = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
                }
            }
        }
    }
}

enum MusicHub {
    static let spotify = MusicModel(source: "Spotify")
    static let apple = MusicModel(source: "Music")
    static func model(_ source: String) -> MusicModel { source == "Spotify" ? spotify : apple }
}
