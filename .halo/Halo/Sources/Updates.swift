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
    @ObservedObject var model = UpdatesModel.shared

    var body: some View {
        if let version = model.availableVersion {
            Button(action: model.check) {
                Label("Mettre à jour", systemImage: "arrow.down.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color(red: 0.69, green: 0.14, blue: 0.19), in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .disabled(!model.canCheck)
            .help("Halo \(version) est disponible")
            .accessibilityHint("Propose d’installer Halo \(version) et de relancer l’application")
            .padding(.top, 12)
        }
    }
}

struct UpdatesSettingsView: View {
    @ObservedObject var model = UpdatesModel.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Halo \(UpdatesModel.version)").font(.headline)
                    Text(model.status).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(model.availableVersion == nil ? "Rechercher une mise à jour" : "Mettre à jour") { model.check() }
                    .buttonStyle(.borderedProminent).disabled(!model.canCheck)
            }
            Toggle("Rechercher automatiquement les mises à jour", isOn: Binding(get: { model.automaticChecks }, set: { model.setAutomaticChecks($0) })).toggleStyle(.switch)
            Text("Lorsqu’une version est disponible, Halo propose de la télécharger et de redémarrer. L’installation se fait avec ton accord ; tes widgets et réglages sont conservés.").font(.system(size: 11)).foregroundStyle(.secondary)
            if let date = model.lastCheck { Text("Dernière vérification : \(date.formatted(date: .abbreviated, time: .shortened))").font(.caption2).foregroundStyle(.secondary) }
        }
    }
}
