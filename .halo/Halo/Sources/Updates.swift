import AppKit
import SwiftUI
import Sparkle
import Combine

final class UpdatesModel: NSObject, ObservableObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    static let shared = UpdatesModel()
    @Published var canCheck = false
    @Published var availableVersion: String?
    @Published var status = "Les nouvelles versions seront proposées ici."
    @Published var automaticChecks = true
    @Published var lastCheck: Date?
    private var controller: SPUStandardUpdaterController!
    private var started = false
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "3.7.6" }

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        controller.updater.publisher(for: \.canCheckForUpdates).receive(on: RunLoop.main).assign(to: &$canCheck)
        controller.updater.publisher(for: \.automaticallyChecksForUpdates).receive(on: RunLoop.main).assign(to: &$automaticChecks)
        controller.updater.publisher(for: \.lastUpdateCheckDate).receive(on: RunLoop.main).assign(to: &$lastCheck)
    }
    func start() {
        guard !started else { return }; started = true
        controller.startUpdater()
        if controller.updater.automaticallyChecksForUpdates {
            controller.updater.checkForUpdatesInBackground()
        }
    }
    func check() {
        guard controller.updater.canCheckForUpdates else { return }
        if availableVersion == nil { status = "Recherche d’une mise à jour…" }
        controller.checkForUpdates(nil)
    }
    func setAutomaticChecks(_ enabled: Bool) { controller.updater.automaticallyChecksForUpdates = enabled }
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        showAvailableVersion(item.displayVersionString)
    }
    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        availableVersion = nil; status = "Aucune nouvelle version compatible n’est disponible."
    }
    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        let failure = error as NSError
        if failure.domain == SUSparkleErrorDomain && (failure.code == Int(SUError.noUpdateError.rawValue) || failure.code == Int(SUError.installationCanceledError.rawValue)) { return }
        status = "La vérification n’a pas abouti : \(error.localizedDescription)"
    }

    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate item: SUAppcastItem, state: SPUUserUpdateState) {
        if choice == .skip, item.displayVersionString == availableVersion {
            availableVersion = nil
            status = "Halo \(item.displayVersionString) a été ignoré."
        }
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !handleShowingUpdate { showAvailableVersion(update.displayVersionString) }
    }

    private func showAvailableVersion(_ version: String) {
        availableVersion = version
        status = "Halo \(version) est disponible."
    }
}

struct SidebarUpdateButton: View {
    @ObservedObject private var model = UpdatesModel.shared
    @ViewState private var showOptions = false

    private var available: Bool { model.availableVersion != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Mises à jour").font(.system(size: 13, weight: .semibold))
                    Text("Halo \(UpdatesModel.version)").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                IconButton(icon: "ellipsis.circle", label: "Options des mises à jour") { showOptions.toggle() }
                    .foregroundStyle(.secondary)
                    .popover(isPresented: $showOptions, arrowEdge: .trailing) {
                        UpdatesSettingsView().padding(20).frame(width: 350).preferredColorScheme(.dark)
                    }
            }
            Button(action: model.check) {
                Label(available ? "Mettre à jour" : "Vérifier maintenant",
                      systemImage: available ? "arrow.down.circle.fill" : "arrow.triangle.2.circlepath")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(available ? Color(red: 0.76, green: 0.13, blue: 0.19) : Color.white.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!model.canCheck)
            .help(model.availableVersion.map { "Installer Halo \($0)" } ?? "Rechercher une mise à jour")
            if let version = model.availableVersion {
                Text("Version \(version) disponible").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 6)
    }
}

struct UpdatesSettingsView: View {
    @ObservedObject private var model = UpdatesModel.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Halo \(UpdatesModel.version)").font(.headline)
            Text(model.status).font(.callout).fixedSize(horizontal: false, vertical: true)
            if let date = model.lastCheck {
                Text("Dernière vérification le \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            Toggle("Vérifications automatiques", isOn: Binding(
                get: { model.automaticChecks }, set: { model.setAutomaticChecks($0) }
            )).toggleStyle(.switch)
            Text("Halo te demande ton accord avant d’installer une nouvelle version.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
