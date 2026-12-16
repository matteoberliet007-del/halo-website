import AppKit
import SwiftUI
import Combine
import QuartzCore

struct IslandActivity: Identifiable, Equatable {
    let id: String
    let title: String
    let symbol: String
}
enum IslandPlacement: String, CaseIterable, Identifiable {
    case docked, floating
    var id: String { rawValue }
    var title: String { self == .docked ? "Ancrée" : "Flottante" }
    var shoulder: CGFloat { self == .docked ? IslandOutline.shoulder : 0 }
}

enum IslandPolicy {
    static let minimumWidth: Double = 380
    static let minimumHeight: Double = 145
    static let floatingWidth: CGFloat = 330
    static let floatingHeight: CGFloat = 112
    static let floatingGap: CGFloat = 4
    static let triggerWidth: CGFloat = 260
    static let triggerDepth: CGFloat = 30

    static func closingDuration(for motion: Double) -> Double { max(0.25, motion * 1.12) }

    static func upcoming(_ date: Date, now: Date) -> Bool { let delta = date.timeIntervalSince(now); return delta >= 0 && delta <= 600 }
    static func activationZone(screen: NSRect, safeTop: CGFloat, width: CGFloat = triggerWidth, depth: CGFloat = triggerDepth) -> NSRect {
        let width = min(max(40, width), screen.width)
        return NSRect(x: screen.midX - width / 2, y: screen.maxY - max(2, depth), width: width, height: max(2, depth))
    }
    static func shouldReveal(mouse: NSPoint, screen: NSRect, safeTop: CGFloat, openFrame: NSRect?, width: CGFloat = triggerWidth, depth: CGFloat = triggerDepth) -> Bool {
        activationZone(screen: screen, safeTop: safeTop, width: width, depth: depth).contains(mouse) || (openFrame?.contains(mouse) ?? false)
    }
    static func crosses(_ zone: NSRect, from start: NSPoint, to end: NSPoint) -> Bool {
        var entry: CGFloat = 0
        var exit: CGFloat = 1
        for (origin, destination, lower, upper) in [
            (start.x, end.x, zone.minX, zone.maxX), (start.y, end.y, zone.minY, zone.maxY)
        ] {
            let delta = destination - origin
            if delta == 0 {
                guard (lower...upper).contains(origin) else { return false }
                continue
            }
            let a = (lower - origin) / delta
            let b = (upper - origin) / delta
            entry = max(entry, min(a, b))
            exit = min(exit, max(a, b))
            if entry > exit { return false }
        }
        return true
    }

    static func triggerPreference(_ key: String, legacy: Double, standard: CGFloat) -> Double {
        let defaults = UserDefaults.standard
        let value = defaults.object(forKey: "halo.island." + key) as? Double
        if !defaults.bool(forKey: "halo.island.fastTrigger") && value == legacy { return Double(standard) }
        return value ?? Double(standard)
    }
    static func frame(screen: NSRect, visible: NSRect, safeTop: CGFloat, expanded: Bool, width: CGFloat = 760, height: CGFloat = 185, placement: IslandPlacement = .docked) -> NSRect {
        let floating = placement == .floating
        let bounds = floating ? visible : screen
        let expandedWidth = floating ? floatingWidth : width
        let expandedHeight = floating ? floatingHeight : height
        let width = min(expanded ? expandedWidth : 310, max(1, bounds.width - 24))
        let top = floating ? min(visible.maxY, screen.maxY - safeTop) - floatingGap : screen.maxY
        let height = min(expanded ? expandedHeight : 88, max(1, top - bounds.minY - 12))
        return NSRect(x: bounds.midX - width / 2, y: top - height, width: width, height: height)
    }

    static func hoverBridge(from zone: NSRect, to floatingFrame: NSRect) -> NSRect {
        let left = max(zone.minX, floatingFrame.minX)
        let right = min(zone.maxX, floatingFrame.maxX)
        return NSRect(x: left, y: floatingFrame.maxY - 2, width: max(0, right - left),
                      height: max(0, zone.minY - floatingFrame.maxY) + 4)
    }
}
struct IslandHoverGate {
    enum Action { case none, reveal, hide }
    private var exited: Date?
    mutating func reset() { exited = nil }
    mutating func update(inside: Bool, open: Bool, held: Bool, now: Date, closing: Double) -> Action {
        if inside {
            exited = nil
            return open ? .none : .reveal
        } else {
            guard open, !held else { exited = nil; return .none }
            if exited == nil { exited = now }
            if now.timeIntervalSince(exited!) >= closing { exited = nil; return .hide }
        }
        return .none
    }
}
final class IslandPanel: NSPanel { override var canBecomeKey: Bool { true }; override var canBecomeMain: Bool { false } }
final class IslandController: ObservableObject {
    @Published var enabled = UserDefaults.standard.object(forKey: "halo.island.enabled") as? Bool ?? true
    @Published var presented = false
    @Published var placement = IslandPlacement(rawValue: UserDefaults.standard.string(forKey: "halo.island.placement") ?? "") ?? .docked
    @Published var islandWidth = UserDefaults.standard.object(forKey: "halo.island.width") as? Double ?? 760
    @Published var islandHeight = UserDefaults.standard.object(forKey: "halo.island.height") as? Double ?? 185
    @Published var triggerWidth = IslandPolicy.triggerPreference("triggerWidth", legacy: 160, standard: IslandPolicy.triggerWidth)
    @Published var triggerDepth = IslandPolicy.triggerPreference("triggerDepth", legacy: 10, standard: IslandPolicy.triggerDepth)
    @Published var closeDelay = UserDefaults.standard.object(forKey: "halo.island.closeDelay") as? Double ?? 0.25
    @Published var motionDuration = UserDefaults.standard.object(forKey: "halo.island.motion") as? Double ?? 0.32
    @Published var showCalendar = UserDefaults.standard.object(forKey: "halo.island.calendar") as? Bool ?? true
    @Published var showFocus = UserDefaults.standard.object(forKey: "halo.island.focus") as? Bool ?? true
    @Published var showAudio = UserDefaults.standard.object(forKey: "halo.island.audio") as? Bool ?? true
    @Published var showReminders = UserDefaults.standard.object(forKey: "halo.island.reminders") as? Bool ?? true
    @Published private(set) var pinned = UserDefaults.standard.bool(forKey: "halo.island.pinned")
    let files = IslandFiles()
    let quickTimers = IslandTimers()
    private var hoverGate = IslandHoverGate()
    private var interactionDepth = 0
    private var menuObservers: [NSObjectProtocol] = []
    @Published var activities: [IslandActivity] = []
    @Published var selection = "music"
    @Published var musicSource = UserDefaults.standard.string(forKey: "halo.island.source") ?? "Spotify"
    @Published var screenID = UInt32(UserDefaults.standard.integer(forKey: "halo.island.screen"))
    @Published var event: CalendarEntry?
    @Published var reminder: ReminderEntry?
    @Published var notice = ""
    @Published var music: MusicModel = MusicHub.spotify
    weak var store: HaloStore?
    var panel: NSPanel?
    private var subscriptions = Set<AnyCancellable>()
    @Published var compactTimer = "Focus"
    @Published var topInset: CGFloat = 32
    private var pointerTimer: Timer?
    private var pointerMonitors: [Any] = []
    private var lastPointer: NSPoint?
    private var holdOpenUntil = Date.distantPast
    private var hoverRequested = false
    private var ticker: Timer?
    private var screenObserver: NSObjectProtocol?
    private let system = SystemModel()
    private var lastCharging: Bool?
    private var transientUntil = Date.distantPast
    private var dismissed = Set<String>()
    private var completed = Set<UUID>()
    private var hideToken: UUID?
    private var requestedFrame: NSRect?
    init(store: HaloStore, preview: Bool = false) {
        self.store = store; music = MusicHub.model(musicSource)
        guard !preview else { return }
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "halo.island.fastTrigger") {
            defaults.set(triggerWidth, forKey: "halo.island.triggerWidth")
            defaults.set(triggerDepth, forKey: "halo.island.triggerDepth")
            defaults.set(true, forKey: "halo.island.fastTrigger")
        }
        for player in [MusicHub.spotify, MusicHub.apple] { player.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in self?.objectWillChange.send() }.store(in: &subscriptions) }
        AudioModel.shared.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in self?.objectWillChange.send() }.store(in: &subscriptions)
        MusicHub.spotify.restoreConnection(); MusicHub.apple.restoreConnection()
        let panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.backgroundColor = .clear; panel.isOpaque = false
        panel.hasShadow = placement == .floating
        panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1); panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let hosting = NSHostingView(rootView: IslandView(model: self))
        // The panel frame is owned by IslandPolicy, including during its opening animation.
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        panel.appearance = NSAppearance(named: .darkAqua)
        self.panel = panel
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.lastPointer = nil; self?.updatePointer(); self?.tick() }
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }; ticker?.tolerance = 0.2
        pointerTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.updatePointer() }; pointerTimer?.tolerance = 0.03
        let pointerEvents: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        if let token = NSEvent.addGlobalMonitorForEvents(matching: pointerEvents, handler: { [weak self] event in self?.updatePointer(event) }) {
            pointerMonitors.append(token)
        }
        if let token = NSEvent.addLocalMonitorForEvents(matching: pointerEvents, handler: { [weak self] event in
            self?.updatePointer(event)
            return event
        }) {
            pointerMonitors.append(token)
        }
        for (name, delta) in [(NSMenu.didBeginTrackingNotification, 1), (NSMenu.didEndTrackingNotification, -1)] {
            menuObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }; self.interactionDepth = max(0, self.interactionDepth + delta); self.hoverGate.reset()
            })
        }
        updatePointer()
    }
    private var targetScreen: NSScreen? { NSScreen.screens.first(where: { HaloStore.screenID($0) == screenID }) ?? NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first }
    private func targetFrame(_ screen: NSScreen) -> NSRect {
        IslandPolicy.frame(screen: screen.frame, visible: screen.visibleFrame, safeTop: screen.safeAreaInsets.top,
                           expanded: true, width: islandWidth + 2 * placement.shoulder, height: islandHeight, placement: placement)
    }
    private func updatePointer(_ event: NSEvent? = nil) {
        guard enabled, let screen = targetScreen else {
            lastPointer = nil
            hoverGate.reset()
            if hoverRequested {
                hoverRequested = false
                hide()
            }
            return
        }
        let now = Date()
        let mouse = event.map { $0.window?.convertPoint(toScreen: $0.locationInWindow) ?? $0.locationInWindow } ?? NSEvent.mouseLocation
        let previous = lastPointer
        lastPointer = mouse
        let openFrame = hoverRequested ? targetFrame(screen) : nil
        let zone = IslandPolicy.activationZone(screen: screen.frame, safeTop: screen.safeAreaInsets.top, width: triggerWidth, depth: triggerDepth)
        let crossed = !hoverRequested && previous.map { IslandPolicy.crosses(zone, from: $0, to: mouse) } == true
        let isOverPanel = openFrame?.insetBy(dx: placement.shoulder - 3, dy: -3).contains(mouse) ?? false
        let isCrossingGap = placement == .floating && (openFrame.map { IslandPolicy.hoverBridge(from: zone, to: $0).contains(mouse) } ?? false)
        let reveal = pinned || zone.contains(mouse) || crossed || isOverPanel || isCrossingGap
        let holdOpen = interactionDepth > 0 || files.isSharing || NSEvent.pressedMouseButtons != 0 || now < holdOpenUntil
        switch hoverGate.update(inside: reveal, open: hoverRequested, held: holdOpen, now: now, closing: closeDelay) {
        case .reveal: hoverRequested = true; holdOpenUntil = now.addingTimeInterval(motionDuration); tick()
        case .hide: hoverRequested = false; hide()
        case .none: break
        }
    }
    func openSettings() { store?.openAppearance?() }
    func setPlacement(_ newPlacement: IslandPlacement) {
        guard placement != newPlacement else { return }
        panel?.hasShadow = newPlacement == .floating
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            placement = newPlacement
            tick()
            refreshFloatingShadow()
        } else {
            withAnimation(.easeInOut(duration: motionDuration), completionCriteria: .removed) {
                placement = newPlacement
                tick(animateFrame: true)
            } completion: { [weak self] in
                self?.refreshFloatingShadow()
            }
        }
        UserDefaults.standard.set(newPlacement.rawValue, forKey: "halo.island.placement")
        hoverGate.reset()
        holdOpenUntil = Date().addingTimeInterval(0.65)
        updatePointer()
    }
    func togglePin() {
        pinned.toggle()
        UserDefaults.standard.set(pinned, forKey: "halo.island.pinned")
        updatePointer()
    }

    func receiveFiles(_ urls: [URL]) -> Bool {
        guard files.add(urls) else { return false }
        selection = "files"
        return true
    }

    func chooseFiles() {
        let picker = NSOpenPanel()
        picker.allowsMultipleSelection = true
        picker.canChooseDirectories = false
        picker.prompt = "Ajouter"
        interactionDepth += 1
        NSApp.activate()
        picker.begin { [weak self] response in
            guard let self else { return }
            if response == .OK { _ = self.receiveFiles(picker.urls) }
            self.interactionDepth -= 1
            self.hoverGate.reset()
        }
    }

    var timers: [WidgetRuntime] { (store?.runtimes.values.filter { $0.kind == .focus && ($0.focus.running || ($0.focus.remaining < $0.focus.minutes * 60 && !$0.focus.completed)) } ?? []).sorted { $0.id.uuidString < $1.id.uuidString } }
    func preferencesChanged() {
        UserDefaults.standard.set(enabled, forKey: "halo.island.enabled")
        UserDefaults.standard.set(musicSource, forKey: "halo.island.source")
        UserDefaults.standard.set(Int(screenID), forKey: "halo.island.screen")
        islandWidth = min(980, max(IslandPolicy.minimumWidth, islandWidth))
        islandHeight = min(240, max(IslandPolicy.minimumHeight, islandHeight))
        triggerWidth = min(440, max(80, triggerWidth)); triggerDepth = min(60, max(2, triggerDepth))
        closeDelay = min(0.6, max(0.08, closeDelay)); motionDuration = min(0.6, max(0.18, motionDuration))
        for (key, value) in [("width", islandWidth), ("height", islandHeight), ("triggerWidth", triggerWidth), ("triggerDepth", triggerDepth), ("closeDelay", closeDelay), ("motion", motionDuration)] { UserDefaults.standard.set(value, forKey: "halo.island." + key) }
        for (key, value) in [("calendar", showCalendar), ("focus", showFocus), ("audio", showAudio), ("reminders", showReminders)] { UserDefaults.standard.set(value, forKey: "halo.island." + key) }
        music = MusicHub.model(musicSource); updatePointer(); tick()
    }
    func dismiss() { transientUntil = .distantPast; event = nil; reminder = nil; notice = ""; tick() }
    func tick(now: Date = Date(), animateFrame: Bool = false) {
        guard enabled && hoverRequested else { hide(); return }
        // Prefer the requested player, automatically follow the other one if it alone is playing.
        let preferred = MusicHub.model(musicSource)
        let other = MusicHub.model(musicSource == "Spotify" ? "Music" : "Spotify")
        let active = preferred.playing || !other.playing ? preferred : other
        if music !== active { music = active }
        if let charging = lastCharging, charging != system.charging {
            notice = system.charging ? "Mac branché · \(system.battery.map { "\($0) %" } ?? "Secteur")" : "Mac sur batterie"
            transientUntil = now.addingTimeInterval(5)
        }; lastCharging = system.charging
        if let store { for runtime in store.runtimes.values where runtime.kind == .focus {
            if runtime.focus.completed && !completed.contains(runtime.id) { completed.insert(runtime.id); notice = "Focus terminé"; transientUntil = now.addingTimeInterval(8) }
            if !runtime.focus.completed { completed.remove(runtime.id) }
        } }
        if now >= transientUntil {
            event = nil; reminder = nil; notice = ""
            if let next = CalendarModel.shared.entries.first(where: { !$0.allDay && IslandPolicy.upcoming($0.date, now: now) && !dismissed.contains("event:" + $0.id) }) {
                event = next; dismissed.insert("event:" + next.id); transientUntil = now.addingTimeInterval(20)
            } else if let next = RemindersModel.shared.entries.first(where: { item in
                guard let due = item.due else { return false }
                return IslandPolicy.upcoming(due, now: now) && !dismissed.contains("reminder:" + item.id)
            }) { reminder = next; dismissed.insert("reminder:" + next.id); transientUntil = now.addingTimeInterval(20) }
        }
        let summary = timers.first.map { "Focus · " + $0.focus.display } ?? "Focus"
        if compactTimer != summary { compactTimer = summary }
        var next: [IslandActivity] = []
        if hoverRequested { next.append(.init(id: "music", title: "Musique", symbol: "waveform")) }
        if showFocus { next.append(.init(id: "focus", title: "Minuteurs", symbol: "timer")) }
        if showAudio { next.append(.init(id: "audio", title: "Son", symbol: "speaker.wave.2.fill")) }
        if showCalendar { next.append(.init(id: "calendar", title: "Agenda", symbol: "calendar")) }
        if showReminders { next.append(.init(id: "reminders", title: "Rappels", symbol: "checklist")) }
        next.append(.init(id: "files", title: "Fichiers", symbol: "tray"))
        if !notice.isEmpty { next.append(.init(id: "notice", title: notice, symbol: "info.circle")) }
        if activities != next { activities = next }
        guard !next.isEmpty else { hide(); return }
        if !next.contains(where: { $0.id == selection }) { selection = next.first!.id }
        let screen = targetScreen
        guard let screen, let panel else { hide(); return }
        let inset = placement == .floating ? 7 : max(26, screen.safeAreaInsets.top)
        if topInset != inset { topInset = inset }
        hideToken = nil; panel.ignoresMouseEvents = false
        let target = targetFrame(screen)
        if !panel.isVisible {
            requestedFrame = target
            panel.setFrame(target, display: true)
            presented = false
            panel.orderFront(nil)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.hoverRequested else { return }
                self.setPresented(true)
            }
        } else {
            if requestedFrame != target {
                requestedFrame = target
                if animateFrame {
                    NSAnimationContext.runAnimationGroup { context in
                        context.duration = motionDuration
                        context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                        panel.animator().setFrame(target, display: true)
                    }
                } else {
                    panel.setFrame(target, display: true)
                }
            }
            if !presented { setPresented(true) }
        }
    }
    // The borderless panel fits the glass exactly. Let AppKit draw outside it
    // and refresh the cached silhouette once the rounded outline has settled.
    private func refreshFloatingShadow() {
        guard placement == .floating, presented, let panel, panel.isVisible else { return }
        panel.invalidateShadow()
    }
    private func setPresented(_ value: Bool) {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            presented = value
            refreshFloatingShadow()
        } else {
            withAnimation(.timingCurve(0.16, 0.85, 0.28, 1, duration: motionDuration), completionCriteria: .removed) {
                presented = value
            } completion: { [weak self] in
                self?.refreshFloatingShadow()
            }
        }
    }
    private func hide() {
        guard let panel, panel.isVisible else { presented = false; if !activities.isEmpty { activities = [] }; return }
        guard hideToken == nil else { return }
        let token = UUID()
        hideToken = token
        panel.ignoresMouseEvents = true
        let finish: () -> Void = { [weak self, weak panel] in
            guard let self, self.hideToken == token else { return }
            panel?.orderOut(nil)
            self.hideToken = nil
            self.activities = []
        }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            presented = false
            finish()
        } else {
            let duration = IslandPolicy.closingDuration(for: motionDuration)
            withAnimation(.timingCurve(0.36, 0, 0.25, 1, duration: duration), completionCriteria: .removed) {
                presented = false
            } completion: {
                finish()
            }
        }
    }
    func shutdown() { subscriptions.removeAll(); menuObservers.forEach { NotificationCenter.default.removeObserver($0) }; menuObservers = []; ticker?.invalidate(); pointerTimer?.invalidate(); pointerMonitors.forEach(NSEvent.removeMonitor); pointerMonitors.removeAll(); if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }; panel?.orderOut(nil); panel?.contentView = nil; panel?.close(); panel = nil }
}
struct IslandOutline: Shape {
    static let shoulder: CGFloat = 34
    var depth: CGFloat
    var deployment: CGFloat
    private var floating: CGFloat

    init(depth: CGFloat = 44, placement: IslandPlacement = .docked, deployment: CGFloat = 1) {
        self.depth = depth
        self.deployment = deployment
        floating = placement == .floating ? 1 : 0
    }

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(deployment, AnimatablePair(floating, depth)) }
        set {
            deployment = newValue.first
            floating = newValue.second.first
            depth = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let progress = min(1, max(0, deployment))
        let floating = min(1, max(0, self.floating))
        let width = min(128, rect.width) * (1 - progress) + rect.width * progress
        let height = min(24, rect.height) * (1 - progress) + rect.height * progress
        let top = rect.minY + 2 * floating * (1 - progress)
        let bottom = top + height
        let shoulder = min(Self.shoulder, width / 4) * progress * (1 - floating)
        let shoulderDepth = min(depth, height / 2) * progress * (1 - floating)
        let left = rect.midX - width / 2 + shoulder
        let right = rect.midX + width / 2 - shoulder
        let radius = min(43 - 15 * floating, (right - left) / 2, (height - shoulderDepth) / 2)
        let topRadius = radius * floating
        let topTangent = topRadius - shoulder
        let topDepth = shoulderDepth + topRadius

        var path = Path()
        path.move(to: CGPoint(x: left + topTangent, y: top))
        path.addLine(to: CGPoint(x: right - topTangent, y: top))
        path.addCurve(to: CGPoint(x: right, y: top + topDepth),
                      control1: CGPoint(x: right - topTangent * 0.43, y: top),
                      control2: CGPoint(x: right, y: top + topDepth * 0.32))
        path.addLine(to: CGPoint(x: right, y: bottom - radius))
        path.addCurve(to: CGPoint(x: right - radius, y: bottom),
                      control1: CGPoint(x: right, y: bottom - radius * 0.28),
                      control2: CGPoint(x: right - radius * 0.28, y: bottom))
        path.addLine(to: CGPoint(x: left + radius, y: bottom))
        path.addCurve(to: CGPoint(x: left, y: bottom - radius),
                      control1: CGPoint(x: left + radius * 0.28, y: bottom),
                      control2: CGPoint(x: left, y: bottom - radius * 0.28))
        path.addLine(to: CGPoint(x: left, y: top + topDepth))
        path.addCurve(to: CGPoint(x: left + topTangent, y: top),
                      control1: CGPoint(x: left, y: top + topDepth * 0.32),
                      control2: CGPoint(x: left + topTangent * 0.43, y: top))
        path.closeSubpath()
        return path
    }
}

// Let the native material diffuse background text independently of card styling.
enum IslandGlass {
    static let secondaryText = Color(white: 0.86)
    static let cardOpacity: Double = 0.73
    static let floatingBlur: Double = 0.82
    static let floatingTintTop: Double = 0.94
    static let floatingTintBottom: Double = 0.88
    static let floatingRimWidth: CGFloat = 5
    static let floatingRimLift: Double = 0.52
    static let dockedBlur: Double = 0.14
}

private struct IslandBackdrop: NSViewRepresentable {
    let opacity: Double
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .hudWindow
        view.state = .active
        view.alphaValue = opacity
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) { view.alphaValue = opacity }
}

struct IslandCard: ViewModifier {
    var radius: CGFloat = 22
    var highlighted = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(reduceTransparency ? Color(white: 0.12) : .black.opacity(IslandGlass.cardOpacity))
                    shape.fill(LinearGradient(colors: [.white.opacity(highlighted ? 0.16 : 0.045), .clear],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(highlighted ? 0.7 : 0.23), .white.opacity(highlighted ? 0.34 : 0.12)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: highlighted ? 1.2 : 0.7)
                    .allowsHitTesting(false)
            }
    }
}

struct IslandButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.74 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

struct IslandView: View {
    @ObservedObject var model: IslandController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewState private var dropTargeted = false
    @ViewState private var hoveredControl: String?
    private var outline: IslandOutline {
        IslandOutline(depth: max(44, model.topInset + 12), placement: model.placement, deployment: model.presented ? 1 : 0)
    }

    var body: some View {
        GeometryReader { geo in
            panel(width: geo.size.width, height: geo.size.height)
        }
    }

    private func panel(width: CGFloat, height: CGFloat) -> some View {
        let floating = model.placement == .floating
        let compact = width - 2 * model.placement.shoulder < 640
        let short = height < 172
        let horizontal = model.placement.shoulder + (floating ? 8 : compact ? 12 : 16)
        let bottom: CGFloat = floating ? 8 : short ? 11 : 13
        let top = model.topInset + (floating ? 0 : 3)
        return VStack(alignment: .leading, spacing: short ? 6 : 10) {
            HStack(spacing: floating ? 3 : 6) {
                HStack(spacing: floating ? 1 : 3) {
                    ForEach(model.activities) { activity in
                        tab(activity, floating: floating, compact: compact)
                    }
                }
                .padding(2)
                .modifier(IslandCard(radius: 17))
                Spacer(minLength: 0)
                control(model.pinned ? "pin.fill" : "pin", title: model.pinned ? "Désépingler l’île" : "Épingler l’île", active: model.pinned, action: model.togglePin)
                control(floating ? "arrow.up.to.line.compact" : "rectangle.roundedtop", title: floating ? "Ancrer l’île" : "Faire flotter l’île", active: floating) {
                    model.setPlacement(floating ? .docked : .floating)
                }
                control("gearshape", title: "Options de la Dynamic Island", action: model.openSettings)
            }
            .padding(.horizontal, floating ? 2 : 4)
            .frame(height: floating ? 25 : 32)
            ZStack(alignment: .topLeading) {
                content(compact: compact, short: short, floating: floating)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .id(model.selection)
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 4)))
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: model.selection)
        }
        .compositingGroup()
        .opacity(model.presented ? 1 : 0)
        .offset(y: model.presented || reduceMotion ? 0 : -6)
        .animation(reduceMotion ? nil : .easeInOut(duration: model.motionDuration * 0.66), value: model.presented)
        .allowsHitTesting(model.presented)
        .accessibilityHidden(!model.presented)
        .frame(width: max(1, width - 2 * horizontal), height: max(1, height - top - bottom), alignment: .topLeading)
        .padding(.horizontal, horizontal)
        .padding(.bottom, bottom)
        .padding(.top, top)
        .frame(width: width, height: height, alignment: .topLeading)
        .background { glass }
        .clipShape(outline)
        .contentShape(outline)
        .dropDestination(for: URL.self) { urls, _ in model.receiveFiles(urls) } isTargeted: { hovering in
            dropTargeted = hovering
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }

    // Feather only the dark tint. The optical layer and all foreground
    // controls stay outside this compositing group.
    private var floatingTint: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(IslandGlass.floatingTintTop),
                                    .black.opacity(IslandGlass.floatingTintBottom)],
                           startPoint: .top, endPoint: .bottom)
            outline.stroke(Color.black.opacity(IslandGlass.floatingRimLift),
                           lineWidth: 2 * IslandGlass.floatingRimWidth)
                .blur(radius: IslandGlass.floatingRimWidth / 2)
                .blendMode(.destinationOut)
        }
        .compositingGroup()
    }

    @ViewBuilder private var floatingGlass: some View {
        if #available(macOS 26.0, *) {
            // Use one live material, following the same shape as the opening animation.
            floatingTint.glassEffect(.regular, in: outline)
        } else {
            IslandBackdrop(opacity: IslandGlass.floatingBlur)
            floatingTint
        }
    }

    private var glass: some View {
        ZStack {
            if reduceTransparency {
                Color(white: 0.10)
            } else {
                if model.placement == .floating {
                    floatingGlass
                } else {
                    // Match the dark menu bar at the top and reveal the background below.
                    IslandBackdrop(opacity: IslandGlass.dockedBlur)
                        .mask(LinearGradient(colors: [.white, .white.opacity(0.35), .clear],
                                             startPoint: .top, endPoint: .bottom))
                    LinearGradient(stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black.opacity(0.96), location: 0.14),
                        .init(color: .black.opacity(0.45), location: 0.48),
                        .init(color: .black.opacity(0.10), location: 0.82),
                        .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
            }
            outline.stroke(LinearGradient(colors: [.white.opacity(dropTargeted ? 0.82 : 0.36),
                                                   .white.opacity(dropTargeted ? 0.52 : 0.13),
                                                   .white.opacity(dropTargeted ? 0.76 : 0.24)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                           lineWidth: dropTargeted ? 2.2 : 1.4)
                .opacity(model.placement == .floating && !dropTargeted ? 0 : 1)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: dropTargeted)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func tab(_ activity: IslandActivity, floating: Bool, compact: Bool) -> some View {
        let selected = model.selection == activity.id
        return Button { model.selection = activity.id } label: {
            HStack(spacing: 5) {
                Image(systemName: activity.symbol)
                if !floating && (!compact || selected) { Text(activity.title).lineLimit(1) }
            }
            .font(.system(size: 11, weight: selected ? .semibold : .medium))
            .foregroundStyle(selected ? Color.white : IslandGlass.secondaryText)
            .padding(.horizontal, floating ? 6 : compact ? 7 : 9)
            .frame(height: floating ? 21 : 27)
            .background(.white.opacity(selected ? 0.19 : hoveredControl == activity.id ? 0.1 : 0), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(IslandButtonStyle())
        .onHover { updateHover(activity.id, inside: $0) }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selected)
        .accessibilityLabel(activity.title)
        .help(activity.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func control(_ icon: String, title: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(active ? Color.white : IslandGlass.secondaryText)
                .frame(width: model.placement == .floating ? 23 : 29, height: model.placement == .floating ? 23 : 29)
                .modifier(IslandCard(radius: 16, highlighted: active || hoveredControl == icon))
                .contentShape(Circle())
        }
        .buttonStyle(IslandButtonStyle())
        .onHover { updateHover(icon, inside: $0) }
        .help(title)
        .accessibilityLabel(title)
    }

    private func updateHover(_ id: String, inside: Bool) {
        if inside { hoveredControl = id }
        else if hoveredControl == id { hoveredControl = nil }
    }

    @ViewBuilder private func content(compact: Bool, short: Bool, floating: Bool) -> some View {
        if model.selection == "music" {
            let dashboard = !compact && !short
            HStack(spacing: floating ? 6 : 10) {
                IslandMusicStrip(model: model.music, compact: compact, short: short, dedicatedTransport: dashboard)
                    .padding(short ? 4 : 7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .modifier(IslandCard(radius: floating ? 15 : 24))
                if model.showCalendar {
                    IslandAgenda(model: .shared, compact: true, short: short, showWeek: !compact, dashboard: dashboard)
                        .padding(.horizontal, floating ? 6 : 10)
                        .padding(.vertical, short ? 4 : 7)
                        .frame(width: floating ? 106 : compact ? 116 : 222)
                        .modifier(IslandCard(radius: floating ? 15 : 24))
                }
            }
        } else if model.selection == "files" {
            IslandFileTray(files: model.files, compact: floating, targeted: dropTargeted, chooseFiles: model.chooseFiles)
        } else {
            utilityContent(compact: compact, short: short, floating: floating)
                .padding(.horizontal, floating ? 8 : 12)
                .padding(.vertical, short ? 3 : 7)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .modifier(IslandCard(radius: floating ? 15 : 22))
        }
    }

    @ViewBuilder private func utilityContent(compact: Bool, short: Bool, floating: Bool) -> some View {
        switch model.selection {
        case "audio": IslandAudioMixer(music: model.music, compact: floating)
        case "focus": IslandTimerPanel(timers: model.quickTimers, widgets: model.timers, compact: compact || short)
        case "calendar": IslandAgenda(model: .shared, compact: compact, short: short, showWeek: true)
        case "reminders": IslandReminders(model: .shared)
        default: HStack { Text(model.notice).font(.headline).lineLimit(2); Spacer(); Button("Fermer") { model.dismiss() } }
        }
    }
}
struct IslandReminders: View {
    @ObservedObject var model: RemindersModel
    var body: some View {
        if !model.connected { Button("Connecter Rappels") { model.connect() }.controlSize(.small) }
        else { ScrollView { VStack(alignment: .leading, spacing: 7) {
            ForEach(model.entries.prefix(8)) { item in HStack { Button { model.complete(item.id) } label: { Image(systemName: "circle") }.buttonStyle(.plain).help("Marquer terminé"); Text(item.title).font(.system(size: 12)).lineLimit(1); Spacer(); if let due = item.due { Text(due, format: .dateTime.day().month().hour().minute()).font(.system(size: 10)).foregroundStyle(IslandGlass.secondaryText) } } }
            if model.entries.isEmpty { Text("Tout est fait.").font(.caption) }
            if !model.error.isEmpty { Text(model.error).font(.caption2).foregroundStyle(.orange).lineLimit(2) }
        } } }
    }
}
struct PlaybackGlyph: View {
    @ObservedObject var model: MusicModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View { TimelineView(.animation(minimumInterval: 0.2, paused: !model.playing || reduceMotion)) { context in
        HStack(spacing: 3) { ForEach(0..<4) { i in Capsule().fill(.green).frame(width: 3, height: model.playing && !reduceMotion ? 5 + 13 * abs(sin(context.date.timeIntervalSinceReferenceDate * 2 + Double(i))) : 5) } }.frame(width: 23, height: 20)
    }.help("Animation de lecture · pas une analyse du signal audio") }
}
extension WidgetRuntime: Identifiable {}
