import Foundation
import AppKit
import Carbon

@main
struct ModelTests {
    static var checks = 0
    static func check(_ condition: @autoclosure () -> Bool, _ name: String) {
        checks += 1
        guard condition() else { fatalError("FAIL: \(name)") }
    }

    static func main() throws {
        let navigation = ManagerNavigation()
        check(navigation.tab == .desktop, "manager opens on the desktop")
        check(ManagerTab.allCases.contains(.island), "island preferences have a direct destination")
        check(GallerySearch.results(for: "  ") == WidgetKind.allCases, "empty query keeps the entire gallery")
        check(GallerySearch.results(for: "  METEO ") == [.weather], "search ignores case, accents and surrounding spaces")
        check(GallerySearch.results(for: "Spotify") == [.music], "music service aliases find the music widget")
        check(GallerySearch.results(for: "photos") == [.photos], "photos are discoverable by app name")
        check(GallerySearch.results(for: "not-a-widget").isEmpty, "no bogus result for unmatched searches")

        let openEvent = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication),
            targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        check(!LoginLaunch.isBackground(arguments: ["Halo"], event: openEvent), "opening from Finder presents the manager")
        check(!LoginLaunch.isBackground(arguments: ["Halo"], event: nil), "unmarked launch opens the manager")
        check(LoginLaunch.isBackground(arguments: ["Halo", LoginLaunch.backgroundArgument], event: nil), "login helper starts Halo in the background")
        openEvent.setAttribute(NSAppleEventDescriptor(boolean: true), forKeyword: AEKeyword(keyAELaunchedAsLogInItem))
        check(LoginLaunch.isBackground(arguments: ["Halo"], event: openEvent), "manually configured login item starts in the background")

        for value in ["example.com", "https://example.com/path?q=one#two", "http://localhost:8080", " https://example.org "] {
            check(WebAddress.parse(value) != nil, "valid URL: \(value)")
        }
        for value in ["", "   ", "javascript://alert(1)", "file:///etc/passwd", "ftp://example.com", "https://user:password@example.com", "https://"] {
            check(WebAddress.parse(value) == nil, "rejected URL: \(value)")
        }
        check(WebAddress.parse("example.com")?.scheme == "https", "implicit HTTPS")
        check(WebAddress.parse("http://localhost:8080")?.port == 8080, "local development port")

        let focus = FocusModel()
        check(focus.display == "25:00", "default duration")
        focus.minutes = 15
        focus.reset()
        check(focus.remaining == 900 && focus.progress == 0, "selected duration reset")
        focus.toggle()
        check(focus.running && !focus.completed, "start")
        focus.tick(now: Date().addingTimeInterval(60))
        check((839...840).contains(focus.remaining), "deadline follows elapsed time")
        focus.toggle()
        let paused = focus.remaining
        focus.tick(now: Date().addingTimeInterval(3600))
        check(focus.remaining == paused && !focus.running, "paused timer does not advance")
        focus.reset()
        focus.toggle()
        focus.tick(now: Date().addingTimeInterval(3600))
        check(focus.remaining == 0 && focus.completed && !focus.running, "sleep past deadline completes")
        check(focus.display == "00:00" && focus.progress == 1, "completion presentation")
        focus.toggle()
        check(focus.running && !focus.completed && focus.remaining == 900, "completed session restarts")
        focus.reset()

        check(MusicModel(source: "Spotify").source == "Spotify", "Spotify source")
        check(MusicModel(source: "Music").source == "Music", "Music source")
        check(MusicModel(source: "Unexpected input").source == "Music", "music source validation")

        check(MusicModel.boundedSeek(-10, duration: 240) == 0, "negative seek clamps")
        check(MusicModel.boundedSeek(999, duration: 240) == 240, "seek clamps to duration")
        check(MusicModel.boundedSeek(150, duration: 240) == 150, "seek preserves seconds")
        check(MusicModel.boundedSeek(.nan, duration: 240) == 0, "invalid seek rejected")
        check(MusicModel.boundedSeek(50, duration: .infinity) == 0, "invalid duration rejected")
        check(MusicHub.model("Spotify") === MusicHub.spotify, "shared Spotify state")
        check(MusicHub.model("Music") === MusicHub.apple, "shared Apple Music state")
        let now = Date(timeIntervalSince1970: 10000)
        check(!IslandPolicy.upcoming(now.addingTimeInterval(-1), now: now), "past alert excluded")
        check(IslandPolicy.upcoming(now, now: now), "current alert included")
        check(IslandPolicy.upcoming(now.addingTimeInterval(600), now: now), "ten minute alert included")
        check(!IslandPolicy.upcoming(now.addingTimeInterval(601), now: now), "distant alert excluded")
        for expanded in [false, true] {
            for origin in [CGFloat(0), CGFloat(-1600)] {
                let screen = NSRect(x: origin, y: 0, width: 1600, height: 1000)
                let visible = NSRect(x: origin, y: 50, width: 1600, height: 920)
                let frame = IslandPolicy.frame(screen: screen, visible: visible, safeTop: 38, expanded: expanded)
                check(screen.contains(frame), "island fits selected screen")
                check(frame.maxY == screen.maxY, "island attaches to top edge")
                check(frame.midX == screen.midX, "island centers on selected screen")
                let floating = IslandPolicy.frame(screen: screen, visible: visible, safeTop: 38, expanded: expanded, placement: .floating)
                check(visible.contains(floating) && floating.maxY == 958, "floating island clears both the notch and menu bar")
                if expanded {
                    check(floating.size == CGSize(width: 330, height: 112), "floating mode uses its compact size")
                    let large = IslandPolicy.frame(screen: screen, visible: visible, safeTop: 38, expanded: true, width: 980, height: 240, placement: .floating)
                    check(large == floating, "docked size preferences do not enlarge the floating capsule")
                }
                let zone = IslandPolicy.activationZone(screen: screen, safeTop: 38)
                let bridge = IslandPolicy.hoverBridge(from: zone, to: floating)
                check(bridge.contains(NSPoint(x: floating.midX, y: 960)), "crossing the central gap keeps the floating island open")
                check(!bridge.contains(NSPoint(x: screen.minX + 10, y: 960)), "the gap stays inactive away from the trigger")

                let plain = IslandPolicy.frame(screen: screen, visible: visible, safeTop: 0, expanded: expanded)
                check(plain.maxY == screen.maxY, "island attaches on screen without notch")
                check(IslandPolicy.shouldReveal(mouse: NSPoint(x: screen.midX, y: screen.maxY - 1), screen: screen, safeTop: 38, openFrame: nil), "top hover reveals island")
                check(!IslandPolicy.shouldReveal(mouse: NSPoint(x: screen.midX, y: 500), screen: screen, safeTop: 38, openFrame: nil), "desktop pointer keeps island hidden")
                check(!IslandPolicy.shouldReveal(mouse: NSPoint(x: screen.minX + 10, y: screen.maxY - 1), screen: screen, safeTop: 38, openFrame: nil), "menu sides do not reveal island")
                check(IslandPolicy.shouldReveal(mouse: NSPoint(x: frame.midX, y: frame.midY), screen: screen, safeTop: 38, openFrame: frame), "open controls stay usable under pointer")
                check(!IslandPolicy.shouldReveal(mouse: NSPoint(x: frame.midX, y: frame.minY - 1), screen: screen, safeTop: 38, openFrame: frame), "leaving island hides it")
            }
        }

        var gate = IslandHoverGate()
        check(gate.update(inside: true, open: false, held: false, now: now, closing: 0.25) == .reveal, "pointer entry opens immediately")
        check(gate.update(inside: false, open: false, held: false, now: now, closing: 0.25) == .none, "outside stays closed")
        check(gate.update(inside: false, open: true, held: false, now: now.addingTimeInterval(2), closing: 0.25) == .none, "leaving waits")
        check(gate.update(inside: true, open: true, held: false, now: now.addingTimeInterval(2.1), closing: 0.25) == .none, "reentry cancels closure")
        check(gate.update(inside: false, open: true, held: true, now: now.addingTimeInterval(3), closing: 0.25) == .none, "menu or drag retains island")
        check(gate.update(inside: false, open: true, held: false, now: now.addingTimeInterval(4), closing: 0.25) == .none, "closing delay resumes after interaction")
        check(gate.update(inside: false, open: true, held: false, now: now.addingTimeInterval(4.3), closing: 0.25) == .hide, "island hides after delay")
        let trigger = IslandPolicy.activationZone(screen: NSRect(x: 0, y: 0, width: 1600, height: 1000), safeTop: 38)
        check(trigger.width == 260 && trigger.height == 30, "larger activation target")
        let bounds = CGRect(x: 0, y: 0, width: 448, height: 145)
        let outline = IslandOutline().path(in: bounds)
        let folded = IslandOutline(deployment: 0).path(in: bounds)
        let floatingOutline = IslandOutline(placement: .floating).path(in: bounds)
        let floatingFolded = IslandOutline(placement: .floating, deployment: 0).path(in: bounds)
        let partiallyOpen = IslandOutline(deployment: 0.5).path(in: bounds)
        check(!floatingOutline.contains(CGPoint(x: 1, y: 1)) && floatingOutline.contains(CGPoint(x: 38, y: 1)), "floating capsule has round top corners")
        check(outline.contains(CGPoint(x: 16, y: 1)) && outline.contains(CGPoint(x: 432, y: 1)), "top shoulders extend outward on both sides")
        check(!outline.contains(CGPoint(x: 8, y: 20)) && outline.contains(CGPoint(x: 38, y: 20)), "shoulders taper to the body")
        check(!folded.contains(CGPoint(x: 16, y: 1)) && !folded.contains(CGPoint(x: 432, y: 1)), "both wings retract during closing")
        check(folded.boundingRect.width < partiallyOpen.boundingRect.width && partiallyOpen.boundingRect.width < outline.boundingRect.width, "the anchored outline expands continuously")
        check(floatingFolded.boundingRect.height < floatingOutline.boundingRect.height, "the floating outline also retracts")
        check(!outline.contains(CGPoint(x: 38, y: 138)) && outline.contains(CGPoint(x: bounds.midX, y: 138)), "the anchored outline rounds deeply at the bottom")
        check((0.80...0.95).contains(IslandGlass.floatingBlur), "floating glass suppresses sharp background text while remaining translucent")
        let topTint = IslandGlass.floatingTintTop
        let bottomTint = IslandGlass.floatingTintBottom
        check(bottomTint >= 0.85 && bottomTint < topTint && topTint < 1, "floating glass has a near-black translucent center on white")
        let edgeTint = bottomTint * (1 - IslandGlass.floatingRimLift)
        check((0.35...0.55).contains(edgeTint), "the edge reveals more glass without losing its dark tint")
        check(IslandGlass.floatingRimWidth > 0 && IslandGlass.floatingRimWidth < 7, "the glass rim fits inside the top margin")
        check(IslandGlass.cardOpacity == 0.73 && IslandGlass.dockedBlur == 0.14, "floating glass preserves card and docked opacity")
        check(abs(outline.boundingRect.maxY - bounds.maxY) < 0.01, "anchored outline reaches the entire panel height")
        check(abs(floatingOutline.boundingRect.maxY - bounds.maxY) < 0.01, "floating outline reaches the entire panel height")
        check((0.3...0.45).contains(IslandPolicy.closingDuration(for: 0.32)), "default retraction stays in step with the opening")
        check(IslandPolicy.crosses(trigger, from: NSPoint(x: 640, y: 985), to: NSPoint(x: 960, y: 985)), "fast pass crosses between samples")
        check(!IslandPolicy.crosses(trigger, from: NSPoint(x: 640, y: 960), to: NSPoint(x: 960, y: 960)), "pass below does not open")
        check(!IslandPolicy.crosses(trigger, from: NSPoint(x: 640, y: 990), to: NSPoint(x: 665, y: 990)), "short path before target does not open")

        let files = IslandFiles()
        let document = URL(fileURLWithPath: "/tmp/Notes.pdf")
        let photo = URL(fileURLWithPath: "/tmp/Photo.png")
        check(!files.add([URL(string: "https://example.com")!]), "shelf rejects web links")
        check(files.add([document, photo, document]) && files.items == [document, photo], "batch keeps order and excludes duplicates")
        files.remove(document)
        check(files.items == [photo], "shelf removal retains other items")

        let islandTimers = IslandTimers()
        islandTimers.start(minutes: 5)
        islandTimers.start(minutes: 20)
        islandTimers.start(minutes: 0)
        check(islandTimers.sessions.map { $0.model.minutes } == [20, 5], "quick timers have independent durations")
        check(islandTimers.sessions.allSatisfy { $0.model.running }, "quick timers start immediately")
        islandTimers.remove(islandTimers.sessions[0].id)
        check(islandTimers.sessions.count == 1, "stopping a timer leaves the other running")
        var musicRecord = WidgetRecord(kind: .music, name: "Musique")
        check(musicRecord.effectiveMusicStyle == .cover, "old music widgets use cover style")
        musicRecord.musicStyle = .vinyl
        let savedMusic = try JSONEncoder().encode(musicRecord)
        let restoredMusic = try JSONDecoder().decode(WidgetRecord.self, from: savedMusic)
        check(restoredMusic.effectiveMusicStyle == .vinyl, "vinyl choice survives encoding")
        check(restoredMusic.isFreeVinyl && restoredMusic.availableFormats.isEmpty, "older vinyl leaves the grid")
        musicRecord.width = 360
        musicRecord.height = 360
        check(musicRecord.effectiveVinylDiameter == 360, "a legacy vinyl keeps its visual size")
        let vinylScreen = CGRect(x: -1600, y: 60, width: 1600, height: 900)
        let freeCenter = CGPoint(x: -1113, y: 277)
        let freeFrame = DesktopVinylLayout.placed(diameter: 80, center: freeCenter, in: vinylScreen, snapping: true)
        check(freeFrame.midX == freeCenter.x && freeFrame.midY == freeCenter.y, "vinyl uses exact desktop coordinates")
        let snapped = DesktopVinylLayout.placed(diameter: 80, center: CGPoint(x: -48, y: 108), in: vinylScreen, snapping: true)
        check(snapped.maxX == vinylScreen.maxX && snapped.minY == vinylScreen.minY, "vinyl snaps to both edges of a corner")
        let enlarged = DesktopVinylLayout.resized(snapped, to: 480, in: vinylScreen)
        check(enlarged.width == 480 && enlarged.maxX == snapped.maxX && enlarged.minY == snapped.minY, "resizing preserves edge alignment")
        let cropped = DesktopVinylLayout.placed(diameter: 1000, center: freeCenter, in: vinylScreen)
        check(vinylScreen.contains(cropped) && cropped.width == 900 && cropped.height == 900, "disc stays inside a smaller desktop")

        musicRecord.vinylDiameter = 70
        let adjustedVinyl = try JSONDecoder().decode(WidgetRecord.self, from: JSONEncoder().encode(musicRecord))
        check(adjustedVinyl.effectiveVinylDiameter == 70 && adjustedVinyl.availableFormats.isEmpty, "custom diameter survives without claiming a cell")
        musicRecord.vinylDiameter = Double(GridLayout.cell) + 35
        check(musicRecord.availableFormats.isEmpty && musicRecord.effectiveVinylDiameter == Double(GridLayout.cell) + 35, "larger diameter stays independent of grid calibration")
        check(restoredMusic.effectiveVinylRPM == 2.5, "older vinyl starts at one turn every 24 seconds")
        musicRecord.vinylRPM = 8.5
        let customSpeed = try JSONDecoder().decode(WidgetRecord.self, from: JSONEncoder().encode(musicRecord))
        check(customSpeed.effectiveVinylRPM == 8.5, "rotation speed is persisted separately")

        for kind in WidgetKind.allCases {
            var record = WidgetRecord(kind: kind, name: "Matteo · \(kind.title) 🎵")
            record.x = -1200
            record.y = 50
            record.width = kind.size.width
            record.height = kind.size.height
            record.visible = false
            let decoded = try JSONDecoder().decode(WidgetRecord.self, from: JSONEncoder().encode(record))
            check(decoded.id == record.id && decoded.kind == kind && decoded.name == record.name, "identity roundtrip \(kind)")
            check(decoded.x == -1200 && decoded.y == 50 && decoded.width == record.width && decoded.height == record.height && !decoded.visible, "layout roundtrip \(kind)")
        }
        // Compatibility: a v1 payload contains none of the desktop-grid keys.
        let legacy = Data("""
        [{"id":"00000000-0000-0000-0000-000000000001","kind":"music","name":"Old Spotify","url":"https://example.com","musicSource":"Spotify","visible":true,"x":420,"y":300,"width":340,"height":270}]
        """.utf8)
        let migrated = try JSONDecoder().decode([WidgetRecord].self, from: legacy)[0]
        check(migrated.name == "Old Spotify" && migrated.musicSource == "Spotify", "v1 migration preserves identity and connection")
        check(migrated.format == nil && migrated.effectiveFormat == .medium, "v1 migration supplies kind format")
        let screen = NSRect(x: -1440, y: 50, width: 1440, height: 900)
        let capacity = GridLayout.capacity(screen)
        check(capacity.columns > 0 && capacity.rows > 0, "usable desktop capacity")
        let firstSmall = GridSlot(column: 0, row: 0, format: .small)
        let adjacent = GridSlot(column: 1, row: 0, format: .small)
        check(!firstSmall.overlaps(adjacent), "adjacent grid cells do not collide")
        check(GridSlot(column: 0, row: 0, format: .medium).overlaps(adjacent), "medium spans two cells")
        check(GridSlot(column: 0, row: 0, format: .large).overlaps(GridSlot(column: 1, row: 1, format: .small)), "large spans two rows and columns")
        check(!GridLayout.fits(GridSlot(column: -1, row: 0, format: .small), in: screen, occupied: []), "negative grid location rejected")
        check(!GridLayout.fits(GridSlot(column: capacity.columns - 1, row: 0, format: .medium), in: screen, occupied: []), "right overflow rejected")
        check(!GridLayout.fits(GridSlot(column: 0, row: capacity.rows - 1, format: .large), in: screen, occupied: []), "bottom overflow rejected")
        for format in WidgetFormat.allCases {
            let slot = GridSlot(column: 2, row: 1, format: format)
            let frame = GridLayout.frame(slot, on: screen)
            check(GridLayout.nearest(frame, on: screen, format: format) == slot, "negative-screen coordinate roundtrip \(format)")
            check(frame.size == GridLayout.size(format), "format frame size \(format)")
            check(screen.contains(frame), "format fits visible desktop \(format)")
        }
        var occupied: [GridSlot] = []
        while let slot = GridLayout.first(.small, in: screen, occupied: occupied) {
            check(!occupied.contains(where: { $0.overlaps(slot) }), "packing remains collision-free")
            occupied.append(slot)
            check(occupied.count <= capacity.columns * capacity.rows, "packing terminates")
        }
        check(occupied.count == capacity.columns * capacity.rows, "packing fills available capacity")
        check(GridLayout.first(.medium, in: screen, occupied: occupied) == nil, "full desktop reports no slot")
        check(GridLayout.first(.small, in: .zero, occupied: []) == nil, "zero desktop reports no slot")
        check(GridLayout.first(.small, in: screen, occupied: [firstSmall], preferred: firstSmall) == adjacent, "occupied preferred position falls back without overlap")
        let preferred = GridSlot(column: 3, row: 2, format: .medium)
        check(GridLayout.first(.medium, in: screen, occupied: [], preferred: preferred) == preferred, "available preferred location retained")

        let simpleGPX = Data("""
        <gpx version="1.1"><trk><trkseg>
        <trkpt lat="48.85" lon="2.35"><time>2026-10-03T09:00:00Z</time></trkpt>
        <trkpt lat="48.851" lon="2.35"><time>2026-10-03T09:01:00Z</time></trkpt>
        </trkseg></trk></gpx>
        """.utf8)
        let run = try GPXReader.parse(simpleGPX, name: "Real import fixture")
        check((110...112).contains(run.distance), "GPX geodesic distance is metres")
        check(run.duration == 60 && run.points.count == 2, "GPX elapsed duration from timestamps")
        let duplicateRun = try GPXReader.parse(simpleGPX, name: "Renamed")
        check(duplicateRun.id == run.id, "GPX duplicate identity uses contents")
        let segments = Data("""
        <gpx><trk><trkseg>
        <trkpt lat="48.85" lon="2.35"><time>2026-10-03T09:00:00.000Z</time></trkpt>
        <trkpt lat="48.851" lon="2.35"><time>2026-10-03T09:01:00.000Z</time></trkpt>
        </trkseg><trkseg>
        <trkpt lat="0" lon="0"><time>2026-10-03T09:02:00Z</time></trkpt>
        <trkpt lat="0.001" lon="0"><time>2026-10-03T09:03:00Z</time></trkpt>
        </trkseg></trk></gpx>
        """.utf8)
        let segmented = try GPXReader.parse(segments, name: "Two segments")
        check((220...224).contains(segmented.distance), "GPX distance does not bridge segments")
        check(segmented.duration == 180, "GPX elapsed duration includes gaps")
        for bad in ["not XML", "<gpx><trk><trkseg><trkpt lat=\"0\" lon=\"0\"/></trkseg></trk></gpx>", "<gpx><trk><trkseg><trkpt lat=\"999\" lon=\"0\"><time>2026-10-03T09:00:00Z</time></trkpt><trkpt lat=\"0\" lon=\"nan\"/></trkseg></trk></gpx>"] {
            check((try? GPXReader.parse(Data(bad.utf8), name: "Invalid")) == nil, "GPX invalid coordinates and missing date rejected")
        }
        check(WeatherModel.symbol(0) == "sun.max.fill" && WeatherModel.symbol(0, day: false) == "moon.stars.fill", "weather distinguishes day and night")
        check(WeatherModel.description(95) == "Orage" && WeatherModel.description(71) == "Neige", "weather WMO severe conditions mapped")
        let weatherData = Data("""
        {"current":{"temperature_2m":12.3,"apparent_temperature":10.2,"weather_code":3,"wind_speed_10m":15.1,"is_day":1},"daily":{"time":[1790985600],"temperature_2m_max":[15],"temperature_2m_min":[8],"weather_code":[3]},"timezone":"Europe/Paris"}
        """.utf8)
        let weather = try JSONDecoder().decode(WeatherResponse.self, from: weatherData)
        check(weather.current.temperature_2m == 12.3 && weather.daily.time.count == 1, "weather decodes provider shape and units")

        let invalid = Data("[{\"kind\":\"unknown\"}]".utf8)
        check((try? JSONDecoder().decode([WidgetRecord].self, from: invalid)) == nil, "invalid saved data rejected")

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("halo-storage-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = HaloStore(directory: directory)
        check(store.records.isEmpty && store.persistenceError.isEmpty, "new storage initializes")
        let clock = WidgetRecord(kind: .clock, name: "Persisted clock")
        var web = WidgetRecord(kind: .web, name: "Persisted web")
        web.visible = false
        store.records = [clock, web]
        store.save()
        check(store.persistenceError.isEmpty, "storage save succeeds")
        let reloaded = HaloStore(directory: directory)
        check(reloaded.records.map(\.id) == [clock.id, web.id], "storage preserves ordering and identity")
        check(reloaded.records[1].visible == false, "storage preserves hidden record")
        reloaded.hide(UUID())
        check(reloaded.records.count == 2, "unknown hide preserves records")
        reloaded.remove(UUID())
        check(reloaded.records.count == 2, "unknown removal preserves records")
        reloaded.hidden = true
        reloaded.show(UUID())
        check(reloaded.hidden, "unknown show does not unhide desktop")
        reloaded.remove(clock.id)
        check(reloaded.records.map(\.id) == [web.id], "removal persists intended record")
        reloaded.accentIndex = -999
        _ = reloaded.accent
        reloaded.accentIndex = 999
        _ = reloaded.accent
        check(true, "accent indices clamp without crashing")
        store.shutdown()
        reloaded.shutdown()

        let damagedDirectory = directory.appendingPathComponent("damaged")
        try FileManager.default.createDirectory(at: damagedDirectory, withIntermediateDirectories: true)
        let damagedBytes = Data("corrupt saved layout".utf8)
        try damagedBytes.write(to: damagedDirectory.appendingPathComponent("widgets.json"))
        let recovered = HaloStore(directory: damagedDirectory)
        check(recovered.records.isEmpty && !recovered.persistenceError.isEmpty, "corrupt storage reports recovery")
        let backups = try FileManager.default.contentsOfDirectory(at: damagedDirectory, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.contains("backup") }
        check(backups.count == 1, "corrupt storage creates backup")
        let firstBackupBytes = try Data(contentsOf: backups[0])
        check(firstBackupBytes == damagedBytes, "backup retains original bytes")
        recovered.save()
        check(recovered.persistenceError.isEmpty, "recovered storage can save new layout")
        let retainedBackupBytes = try Data(contentsOf: backups[0])
        check(retainedBackupBytes == damagedBytes, "recovery save retains backup")
        recovered.shutdown()

        let blockedDirectory = directory.appendingPathComponent("ordinary-file")
        try Data("not a directory".utf8).write(to: blockedDirectory)
        let blocked = HaloStore(directory: blockedDirectory)
        check(!blocked.persistenceError.isEmpty, "invalid storage directory reports failure")
        check(!blocked.persistenceError.contains("Une copie de sauvegarde a été conservée"), "failed backup does not claim success")
        blocked.save()
        check(!blocked.persistenceError.isEmpty, "failed save retains error")
        blocked.shutdown()
        print("PASS: \(checks) independent model checks")
    }
}
