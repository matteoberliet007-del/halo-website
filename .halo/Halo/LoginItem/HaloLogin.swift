import AppKit
import OSLog

@main
enum HaloLogin {
    static func main() {
        // Halo.app/Contents/Library/LoginItems/HaloLogin.app
        let haloURL = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        guard let identifier = Bundle(url: haloURL)?.bundleIdentifier,
              NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty
        else { return }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.arguments = [LoginLaunch.backgroundArgument]
        NSWorkspace.shared.openApplication(at: haloURL, configuration: configuration) { _, error in
            if let error {
                Logger(subsystem: LoginLaunch.helperIdentifier, category: "Launch")
                    .error("Halo could not start: \(error.localizedDescription, privacy: .public)")
            }
            exit(EXIT_SUCCESS)
        }
        dispatchMain()
    }
}
