import AppKit
import SwiftUI

@main
struct HaloApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene { Settings { EmptyView() } }
}
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var store: HaloStore!
    var manager: NSWindow!
    var statusItem: NSStatusItem!
    let navigation = ManagerNavigation()
    private var openManagerOnLaunch = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        openManagerOnLaunch = !LoginLaunch.isBackground
        finishLaunchingWhenAlone(attempt: 0)
    }
    private func finishLaunchingWhenAlone(attempt: Int) {
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "fr.matteo.halo").filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated }
        if !others.isEmpty {
            if !openManagerOnLaunch { NSApp.terminate(nil); return }
            if attempt == 0 { others.forEach { _ = $0.terminate() } }
            guard attempt < 30 else {
                let alert = NSAlert(); alert.messageText = "Une autre version de Halo est ouverte"; alert.informativeText = "Quitte l’autre Halo avant d’ouvrir cette version, pour conserver une seule disposition."; alert.addButton(withTitle: "Fermer"); alert.runModal(); NSApp.terminate(nil); return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.finishLaunchingWhenAlone(attempt: attempt + 1) }; return
        }
        buildMenu()
        store = HaloStore()
        store.openManager = { [weak self] in self?.showManager() }
        store.openAppearance = { [weak self] in self?.navigation.tab = .island; self?.showManager() }
        store.openConnections = { [weak self] in self?.navigation.tab = .connections; self?.showManager() }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "circle.hexagongrid", accessibilityDescription: "Halo")
        let menu = NSMenu()
        menu.addItem(withTitle: "Ouvrir Halo", action: #selector(showManager), keyEquivalent: "")
        menu.addItem(withTitle: "Afficher / masquer les widgets", action: #selector(toggleWidgets), keyEquivalent: "")
        menu.addItem(withTitle: "Modifier la grille du bureau", action: #selector(editDesktop), keyEquivalent: "")
        menu.addItem(withTitle: "Rechercher une mise à jour…", action: #selector(checkUpdates), keyEquivalent: "")
        menu.addItem(withTitle: "Couper l’ambiance", action: #selector(muteAmbient), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quitter Halo", action: #selector(quit), keyEquivalent: "q")
        for item in menu.items { item.target = self }; statusItem.menu = menu
        store.restore()
        store.island = IslandController(store: store)
        UpdatesModel.shared.start()
        if openManagerOnLaunch { showManager() }
    }
    private func makeManager() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1160, height: 820), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Halo"
        window.contentMinSize = NSSize(width: 930, height: 590)
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(calibratedRed: 0.085, green: 0.086, blue: 0.105, alpha: 1)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: ManagerView(store: store, navigation: navigation))
        window.center()
        return window
    }
    func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); let app = NSMenu()
        app.addItem(withTitle: "À propos de Halo", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        let updateItem = app.addItem(withTitle: "Rechercher une mise à jour…", action: #selector(checkUpdates), keyEquivalent: "")
        updateItem.target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Masquer Halo", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quitter Halo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app; main.addItem(appItem)
        let editItem = NSMenuItem(title: "Édition", action: nil, keyEquivalent: ""); let edit = NSMenu(title: "Édition")
        edit.addItem(withTitle: "Annuler", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Couper", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copier", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Coller", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Tout sélectionner", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit; main.addItem(editItem); NSApp.mainMenu = main
    }
    @objc func checkUpdates() { UpdatesModel.shared.check() }
    @objc func showManager() {
        guard store != nil else { openManagerOnLaunch = true; return }
        if manager == nil { manager = makeManager() }
        NSApp.setActivationPolicy(.regular)
        if manager.isMiniaturized { manager.deminiaturize(nil) }
        manager.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
    @objc func toggleWidgets() { store.toggleAll() }
    @objc func editDesktop() { store.editing.toggle() }
    @objc func muteAmbient() { AmbientModel.shared.stop() }
    @objc func arrangeWidgets() { store.arrange() }
    @objc func quit() { NSApp.terminate(nil) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !LoginLaunch.isLoginEvent { showManager() }
        return false
    }
    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === manager {
            NSApp.setActivationPolicy(.accessory)
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { store?.shutdown() }
}
