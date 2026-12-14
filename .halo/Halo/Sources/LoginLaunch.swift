import AppKit
import Carbon

enum LoginLaunch {
    static let helperIdentifier = "fr.matteo.halo.login"
    static let backgroundArgument = "--background"

    static var isBackground: Bool {
        isBackground(arguments: ProcessInfo.processInfo.arguments, event: NSAppleEventManager.shared().currentAppleEvent)
    }

    static var isLoginEvent: Bool {
        isLoginEvent(NSAppleEventManager.shared().currentAppleEvent)
    }

    static func isBackground(arguments: [String], event: NSAppleEventDescriptor?) -> Bool {
        arguments.contains(backgroundArgument) || isLoginEvent(event)
    }

    private static func isLoginEvent(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event else { return false }
        let markers = [keyAELaunchedAsLogInItem, keyAELaunchedAsServiceItem]
        return markers.contains {
            event.attributeDescriptor(forKeyword: AEKeyword($0)) != nil
                || event.paramDescriptor(forKeyword: AEKeyword($0)) != nil
        }
    }
}
