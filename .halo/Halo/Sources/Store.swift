import AppKit
import SwiftUI

final class WidgetRuntime: ObservableObject {
    let id: UUID
    let kind: WidgetKind
    var panel: DesktopPanel?
    lazy var focus = FocusModel()
    lazy var system = SystemModel()
    lazy var capture = CaptureModel()
    let music: MusicModel
    let web: WebModel?
    init(record: WidgetRecord) {
        id = record.id; kind = record.kind
        music = MusicHub.model(record.musicSource)
        web = record.kind == .web ? WebModel(address: record.url) : nil
    }
    func suspend() { if kind == .live { capture.invalidate() }; web?.view.stopLoading() }
}

final class DesktopPanel: NSPanel {
    var showsFreeVinyl = false
    var desktopLevel: NSWindow.Level {
        NSWindow.Level(rawValue: HaloStore.desktopLevel.rawValue + (showsFreeVinyl ? 1 : 0))
    }
    override var canBecomeKey: Bool { !showsFreeVinyl }
    override var canBecomeMain: Bool { false }
    override func becomeKey() { super.becomeKey(); level = desktopLevel }
}

final class HaloStore: NSObject, ObservableObject {
    static var desktopLevel: NSWindow.Level { NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1) }
    @Published var records: [WidgetRecord] = []
    @Published var editing = false
    @Published var selected: UUID?
    @Published var accentIndex = UserDefaults.standard.integer(forKey: "halo.accent")
    @Published var glassStyle = UserDefaults.standard.string(forKey: "halo.glass") ?? "smoke"
    @Published var glassOpacity = UserDefaults.standard.object(forKey: "halo.glass.opacity") as? Double ?? 0.15
    @Published var hidden = false
    @Published var persistenceError = ""
    @Published var message = ""
    var runtimes: [UUID: WidgetRuntime] = [:]
    @Published var island: IslandController?
    var openManager: (() -> Void)?
    var openConnections: (() -> Void)?
    var openAppearance: (() -> Void)?
    private var screenObserver: NSObjectProtocol?
    private let storage: URL
    let accentColors: [Color] = [Color(red: 0.6, green: 0.77, blue: 1), Color(red: 0.78, green: 1, blue: 0.22), .orange, .pink]
    var accent: Color { accentColors[max(0, min(accentIndex, accentColors.count - 1))] }
    var ink: Color { glassStyle == "frost" ? Color(red: 0.08, green: 0.1, blue: 0.13) : .white }
    var screens: [NSScreen] { NSScreen.screens }
    static func screenID(_ screen: NSScreen) -> UInt32 { (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0 }
    init(directory: URL? = nil) {
        let directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Halo")
        storage = directory.appendingPathComponent("widgets.json")
        super.init()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: storage.path) {
                let data = try Data(contentsOf: storage)
                records = try JSONDecoder().decode([WidgetRecord].self, from: data)
                if records.contains(where: { $0.format == nil }) {
                    let backup = directory.appendingPathComponent("widgets-v1-backup.json")
                    if !FileManager.default.fileExists(atPath: backup.path) { try data.write(to: backup, options: .atomic) }
                }
            }
        } catch {
            var recovered = false
            if FileManager.default.fileExists(atPath: storage.path) {
                let backup = directory.appendingPathComponent("widgets-\(UUID().uuidString)-backup.json")
                do { try FileManager.default.copyItem(at: storage, to: backup); recovered = true } catch { }
            }
            persistenceError = "La disposition précédente n’a pas pu être chargée. " + (recovered ? "Une copie de sauvegarde a été conservée. " : "") + error.localizedDescription
        }
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.recoverScreens() }
    }
    func restore() {
        let originals = records
        for index in records.indices { records[index].visible = false }
        for record in originals where record.visible {
            guard let i = records.firstIndex(where: { $0.id == record.id }) else { continue }
            var copy = record
            if place(&copy, preferred: record.column.flatMap { c in record.row.map { GridSlot(column: c, row: $0, format: record.effectiveFormat) } }) {
                copy.visible = true; records[i] = copy
                if let runtime = runtimes[copy.id] {
                    applyFrame(copy.id)
                    updateRoot(runtime, record: copy)
                } else { makePanel(copy) }
            } else { records[i].visible = false; dispose(record.id); message = "Certains widgets sont masqués : la grille de cet écran est pleine." }
        }
        save()
    }
    func save() {
        do { try JSONEncoder().encode(records).write(to: storage, options: .atomic); persistenceError = "" }
        catch { persistenceError = "Impossible de sauvegarder les widgets : \(error.localizedDescription)" }
    }
    func occupied(on screen: UInt32, excluding id: UUID? = nil) -> [GridSlot] {
        records.filter { $0.visible && !$0.isFreeVinyl && $0.screenID == screen && $0.id != id }.compactMap { r in guard let c = r.column, let row = r.row else { return nil }; return GridSlot(column: c, row: row, format: r.effectiveFormat) }
    }
    private func place(_ record: inout WidgetRecord, preferred: GridSlot? = nil) -> Bool {
        let ordered = screens.sorted { a, b in (Self.screenID(a) == record.screenID ? 0 : 1) < (Self.screenID(b) == record.screenID ? 0 : 1) }
        if record.isFreeVinyl {
            guard let screen = ordered.first else { return false }
            let bounds = screen.visibleFrame
            let frame = desktopFrame(of: record)
            let center = record.screenID == Self.screenID(screen) && !frame.isEmpty
                ? CGPoint(x: frame.midX, y: frame.midY)
                : CGPoint(x: bounds.midX, y: bounds.midY)
            record.vinylDiameter = record.effectiveVinylDiameter
            assignVinyl(&record, frame: DesktopVinylLayout.placed(diameter: record.effectiveVinylDiameter, center: center, in: bounds), screen: screen)
            return true
        }
        for screen in ordered {
            let screenID = Self.screenID(screen)
            let used = occupied(on: screenID, excluding: record.id)
            if let slot = GridLayout.first(record.effectiveFormat, in: screen.visibleFrame, occupied: used, preferred: preferred) {
                assign(&record, slot: slot, screen: screen); return true
            }
        }
        return false
    }
    private func assign(_ record: inout WidgetRecord, slot: GridSlot, screen: NSScreen) {
        record.format = slot.format; record.column = slot.column; record.row = slot.row; record.screenID = Self.screenID(screen)
        let frame = GridLayout.frame(slot, on: screen.visibleFrame)
        record.x = frame.minX; record.y = frame.minY; record.width = frame.width; record.height = frame.height
    }
    private func desktopFrame(of record: WidgetRecord) -> CGRect {
        CGRect(x: record.x, y: record.y, width: record.width, height: record.height)
    }
    private func assignVinyl(_ record: inout WidgetRecord, frame: CGRect, screen: NSScreen) {
        record.column = nil
        record.row = nil
        record.screenID = Self.screenID(screen)
        record.x = frame.minX; record.y = frame.minY; record.width = frame.width; record.height = frame.height
    }
    private func dragVinyl(_ id: UUID, pointer: CGPoint, offset: CGPoint, finished: Bool) {
        guard let index = records.firstIndex(where: { $0.id == id && $0.isFreeVinyl }),
              let panel = runtimes[id]?.panel,
              let screen = screens.first(where: { $0.frame.contains(pointer) }) ?? panel.screen ?? screens.first else { return }
        let center = CGPoint(x: pointer.x + offset.x, y: pointer.y + offset.y)
        let frame = DesktopVinylLayout.placed(diameter: records[index].effectiveVinylDiameter, center: center, in: screen.visibleFrame, snapping: true)
        panel.setFrame(frame, display: true)
        if finished {
            var record = records[index]
            assignVinyl(&record, frame: frame, screen: screen)
            records[index] = record
            save()
        }
    }
    func add(_ kind: WidgetKind, name: String? = nil, address: String = "https://www.wikipedia.org", source: String = "Spotify", format: WidgetFormat? = nil, musicStyle: MusicWidgetStyle? = nil) {
        var record = WidgetRecord(kind: kind, name: name?.isEmpty == false ? name! : kind.title)
        record.url = address; record.musicSource = source; record.format = format ?? kind.defaultFormat
        if kind == .music { record.musicStyle = musicStyle }
        if record.isFreeVinyl { record.vinylDiameter = WidgetRecord.defaultVinylDiameter }
        else if !record.availableFormats.contains(record.effectiveFormat) { record.format = kind.defaultFormat }
        record.visible = place(&record)
        records.append(record); selected = record.id
        if record.visible { if hidden { toggleAll() }; makePanel(record); message = "\(record.name) ajouté au bureau." }
        else { message = "Grille pleine. Le widget est conservé dans Mes widgets ; masque un autre widget pour lui faire de la place." }
        AmbientModel.shared.feedback(); save()
    }
    func record(_ id: UUID) -> WidgetRecord? { records.first { $0.id == id } }
    func setMusicStyle(_ id: UUID, to style: MusicWidgetStyle) {
        guard let index = records.firstIndex(where: { $0.id == id && $0.kind == .music }) else { return }
        let previous = records[index]
        guard style != previous.effectiveMusicStyle else { return }
        var record = previous
        record.musicStyle = style
        if record.isFreeVinyl && record.vinylDiameter == nil {
            record.vinylDiameter = WidgetRecord.defaultVinylDiameter
        }
        if record.visible && !place(&record) {
            message = "Pas assez de place pour repasser en mode Pochette."
            return
        }
        records[index] = record
        if let runtime = runtimes[id] {
            updateRoot(runtime, record: record)
            applyFrame(id)
        }
        message = ""
        save()
    }
    func setVinylDiameter(_ value: Double, for id: UUID) {
        guard value.isFinite, let index = records.firstIndex(where: { $0.id == id && $0.isFreeVinyl }) else { return }
        var record = records[index]
        let range = WidgetRecord.vinylDiameterRange
        record.vinylDiameter = min(range.upperBound, max(range.lowerBound, value.rounded()))
        if let screen = screens.first(where: { Self.screenID($0) == record.screenID }), record.width > 0 {
            let frame = DesktopVinylLayout.resized(desktopFrame(of: record), to: record.effectiveVinylDiameter, in: screen.visibleFrame)
            assignVinyl(&record, frame: frame, screen: screen)
        }
        records[index] = record
        applyFrame(id)
        save()
    }
    func setVinylSpeed(_ value: Double, for id: UUID) {
        guard value.isFinite, let index = records.firstIndex(where: { $0.id == id && $0.isFreeVinyl }) else { return }
        var record = records[index]
        let range = WidgetRecord.vinylSpeedRange
        record.vinylRPM = min(range.upperBound, max(range.lowerBound, (value * 2).rounded() / 2))
        records[index] = record
        if let runtime = runtimes[id] { updateRoot(runtime, record: record) }
        save()
    }
    func show(_ id: UUID) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        if hidden { toggleAll() }
        if let panel = runtimes[id]?.panel { panel.level = panel.desktopLevel; panel.orderFront(nil); return }
        var record = records[index]
        let preferred = record.column.flatMap { c in record.row.map { GridSlot(column: c, row: $0, format: record.effectiveFormat) } }
        guard place(&record, preferred: preferred) else { message = "Grille pleine : masque un widget ou choisis un format plus petit."; return }
        record.visible = true; records[index] = record; makePanel(record); save()
    }
    private func makePanel(_ record: WidgetRecord) {
        let runtime = WidgetRuntime(record: record); runtimes[record.id] = runtime
        let panel = DesktopPanel(contentRect: NSRect(x: record.x, y: record.y, width: record.width, height: record.height), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Halo — \(record.name)"; panel.identifier = NSUserInterfaceItemIdentifier(record.id.uuidString)
        panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = true
        panel.isFloatingPanel = false; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isMovableByWindowBackground = false
        runtime.panel = panel; updateRoot(runtime, record: record)
        if record.kind == .music { runtime.music.restoreConnection() }
        if !hidden { panel.orderFront(nil) }
    }
    private func updateRoot(_ runtime: WidgetRuntime, record: WidgetRecord) {
        guard let panel = runtime.panel else { return }
        panel.showsFreeVinyl = record.isFreeVinyl
        panel.level = panel.desktopLevel
        panel.hasShadow = !record.isFreeVinyl
        if record.isFreeVinyl {
            if let vinyl = panel.contentView as? DesktopVinylView {
                vinyl.update(model: runtime.music, rpm: record.effectiveVinylRPM)
            } else {
                let vinyl = DesktopVinylView(model: runtime.music, rpm: record.effectiveVinylRPM)
                vinyl.reposition = { [weak self] pointer, offset, finished in
                    self?.dragVinyl(record.id, pointer: pointer, offset: offset, finished: finished)
                }
                panel.contentView = vinyl
            }
        } else {
            panel.contentView = NSHostingView(rootView: WidgetShell(store: self, runtime: runtime, record: record))
        }
        panel.appearance = NSAppearance(named: glassStyle == "frost" ? .aqua : .darkAqua)
    }
    func resize(_ id: UUID, to format: WidgetFormat) {
        guard let index = records.firstIndex(where: { $0.id == id }), records[index].availableFormats.contains(format) else { return }
        var r = records[index]; r.format = format
        if r.visible {
            let preferred = GridSlot(column: r.column ?? 0, row: r.row ?? 0, format: format)
            guard place(&r, preferred: preferred) else { message = "Pas assez de place pour ce format."; return }
        }
        records[index] = r
        if let runtime = runtimes[id] { runtime.panel?.setFrame(NSRect(x: r.x, y: r.y, width: r.width, height: r.height), display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion); updateRoot(runtime, record: r) }
        AmbientModel.shared.feedback(); save()
    }
    func move(_ id: UUID, column: Int, row: Int, screenID: UInt32? = nil) {
        guard let i = records.firstIndex(where: { $0.id == id && !$0.isFreeVinyl }), records[i].visible, let screen = screens.first(where: { Self.screenID($0) == (screenID ?? records[i].screenID) }) ?? screens.first else { return }
        let slot = GridSlot(column: column, row: row, format: records[i].effectiveFormat)
        if GridLayout.fits(slot, in: screen.visibleFrame, occupied: occupied(on: Self.screenID(screen), excluding: id)) { assign(&records[i], slot: slot, screen: screen); message = ""; AmbientModel.shared.feedback() }
        else { message = "Cette place est occupée ou hors de la grille." }
        applyFrame(id); save()
    }
    func finishDrag(_ id: UUID) {
        guard let panel = runtimes[id]?.panel, let r = record(id), !r.isFreeVinyl, let screen = screens.first(where: { $0.visibleFrame.contains(NSPoint(x: panel.frame.midX, y: panel.frame.midY)) }) ?? screens.first else { return }
        let slot = GridLayout.nearest(panel.frame, on: screen.visibleFrame, format: r.effectiveFormat)
        move(id, column: slot.column, row: slot.row, screenID: Self.screenID(screen))
    }
    private func applyFrame(_ id: UUID) { guard let r = record(id), let panel = runtimes[id]?.panel else { return }; panel.level = panel.desktopLevel; panel.setFrame(NSRect(x: r.x, y: r.y, width: r.width, height: r.height), display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) }
    func hide(_ id: UUID) { guard let i = records.firstIndex(where: { $0.id == id }) else { return }; records[i].visible = false; dispose(id); save() }
    func remove(_ id: UUID) { dispose(id); records.removeAll { $0.id == id }; if selected == id { selected = nil }; save() }
    private func dispose(_ id: UUID) { guard let runtime = runtimes.removeValue(forKey: id) else { return }; runtime.suspend(); runtime.panel?.close(); runtime.panel?.contentView = nil; runtime.panel = nil }
    func toggleAll() {
        hidden.toggle()
        for runtime in runtimes.values {
            if hidden { runtime.panel?.orderOut(nil); if runtime.kind == .live { runtime.capture.stop() } }
            else { if let panel = runtime.panel { panel.level = panel.desktopLevel; panel.orderFront(nil) } }
        }
    }
    func updateOptions() {
        UserDefaults.standard.set(glassOpacity, forKey: "halo.glass.opacity")
        UserDefaults.standard.set(accentIndex, forKey: "halo.accent"); UserDefaults.standard.set(glassStyle, forKey: "halo.glass")
        for runtime in runtimes.values { if let r = record(runtime.id) { updateRoot(runtime, record: r) } }
    }
    func arrange() {
        for i in records.indices where !records[i].isFreeVinyl { records[i].column = nil; records[i].row = nil }
        restore(); message = "La grille est réorganisée."
    }
    func recoverScreens() { restore() }
    func shutdown() { island?.shutdown(); island = nil; MusicHub.spotify.disconnect(forget: false); MusicHub.apple.disconnect(forget: false); save(); for id in Array(runtimes.keys) { dispose(id) }; if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }; AmbientModel.shared.stop() }
}

final class DragHandle: NSView {
    var enabled = false
    var completion: (() -> Void)?
    override func mouseDown(with event: NSEvent) { if enabled { window?.performDrag(with: event); completion?() } }
}
struct PanelDragArea: NSViewRepresentable {
    let enabled: Bool
    var completion: () -> Void
    func makeNSView(context: Context) -> DragHandle { DragHandle() }
    func updateNSView(_ view: DragHandle, context: Context) { view.enabled = enabled; view.completion = completion }
}
