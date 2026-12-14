import ServiceManagement
import SwiftUI

struct LoginSettingsView: View {
    @ViewState private var status: SMAppService.Status = .notRegistered
    @ViewState private var errorMessage: String? = nil

    private var service: SMAppService { .loginItem(identifier: LoginLaunch.helperIdentifier) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle("Lancer Halo à l’ouverture de session", isOn: Binding(
                get: { status == .enabled || status == .requiresApproval },
                set: setEnabled
            ))
            .toggleStyle(.switch)
            Text("Tes widgets et la Dynamic Island démarrent en arrière-plan. Pour modifier tes réglages, ouvre Halo depuis la barre des menus ou le Finder.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            if status == .requiresApproval {
                Label("Autorise Halo dans les éléments d’ouverture de macOS.", systemImage: "info.circle")
                    .font(.caption)
                Button("Ouvrir les réglages de macOS") { SMAppService.openSystemSettingsLoginItems() }
                    .buttonStyle(.bordered)
            }
            if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { status = service.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = service.status
        }
    }

    private func setEnabled(_ enabled: Bool) {
        errorMessage = nil
        let item = service
        do {
            if enabled { try item.register() }
            else { try item.unregister() }
        } catch {
            errorMessage = "Impossible de modifier le lancement automatique. \(error.localizedDescription)"
        }
        status = item.status
    }
}
