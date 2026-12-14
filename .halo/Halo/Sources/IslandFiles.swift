import AppKit
import SwiftUI

final class IslandFiles: NSObject, ObservableObject, NSSharingServiceDelegate {
    @Published private(set) var items: [URL] = []
    @Published private(set) var message = ""
    private var sharingService: NSSharingService?
    var isSharing: Bool { sharingService != nil }

    @discardableResult
    func add(_ urls: [URL]) -> Bool {
        let files = urls.filter(\.isFileURL).map(\.standardizedFileURL)
        guard !files.isEmpty else { return false }
        var known = Set(items)
        items.append(contentsOf: files.filter { known.insert($0).inserted })
        message = ""
        return true
    }

    func remove(_ url: URL) {
        items.removeAll { $0 == url }
        message = ""
    }

    func sendViaAirDrop() {
        guard !items.isEmpty, !isSharing else { return }
        guard items.allSatisfy({ FileManager.default.isReadableFile(atPath: $0.path) }) else {
            message = "Un fichier est inaccessible. Retire-le ou ajoute-le à nouveau."
            return
        }
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: items) else {
            message = "AirDrop est indisponible sur ce Mac."
            return
        }
        message = ""
        sharingService = service
        service.delegate = self
        NSApp.activate()
        service.perform(withItems: items)
    }

    func sharingService(_ service: NSSharingService, didShareItems items: [Any]) {
        sharingService = nil
        message = "Envoi AirDrop terminé."
    }

    func sharingService(_ service: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        sharingService = nil
        let failure = error as NSError
        if failure.domain != NSCocoaErrorDomain || failure.code != NSUserCancelledError {
            message = error.localizedDescription
        }
    }
}

struct IslandFileTray: View {
    @ObservedObject var files: IslandFiles
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let compact: Bool
    let targeted: Bool
    let chooseFiles: () -> Void

    var body: some View {
        HStack(spacing: compact ? 6 : 10) {
            dropArea
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 5) {
                    Button(action: chooseFiles) {
                        Image(systemName: "plus")
                            .frame(width: compact ? 26 : 32, height: compact ? 26 : 32)
                            .modifier(IslandCard(radius: 17))
                            .contentShape(Circle())
                    }
                    .help("Ajouter des fichiers")
                    .accessibilityLabel("Ajouter des fichiers")
                    Button(action: files.sendViaAirDrop) {
                        Label {
                            Text(files.items.isEmpty || compact ? "AirDrop" : "AirDrop · \(files.items.count)")
                                .lineLimit(1)
                        } icon: {
                            Image(systemName: "dot.radiowaves.left.and.right")
                        }
                        .padding(.horizontal, compact ? 8 : 13)
                        .frame(height: compact ? 26 : 32)
                        .modifier(IslandCard(radius: 17, highlighted: !files.items.isEmpty && !files.isSharing))
                        .contentShape(Capsule())
                    }
                    .disabled(files.items.isEmpty || files.isSharing)
                    .opacity(files.items.isEmpty ? 0.53 : 1)
                    .help("Envoyer tous les fichiers via AirDrop")
                }
                .buttonStyle(IslandButtonStyle())
                .font(.system(size: compact ? 10 : 11, weight: .semibold))
                if !files.message.isEmpty || files.isSharing {
                    let status = files.isSharing ? "Envoi AirDrop…" : files.message
                    Text(status)
                        .font(.caption2)
                        .foregroundStyle(IslandGlass.secondaryText)
                        .lineLimit(compact ? 1 : 2)
                        .frame(maxWidth: compact ? 108 : 176, alignment: .trailing)
                        .help(status)
                }
            }
            .padding(.horizontal, compact ? 2 : 5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var dropArea: some View {
        ZStack {
            if files.items.isEmpty {
                HStack(spacing: compact ? 7 : 12) {
                    Image(systemName: targeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                        .font(.system(size: compact ? 13 : 17, weight: .medium))
                        .frame(width: compact ? 27 : 36, height: compact ? 27 : 36)
                        .background(.white.opacity(targeted ? 0.23 : 0.10), in: Circle())
                        .accessibilityHidden(true)
                    Text(targeted ? "Dépose ici" : "Glisse tes fichiers ici")
                        .font(.system(size: compact ? 10 : 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(targeted ? 1 : 0.87))
                        .lineLimit(compact ? 2 : 1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: compact ? .leading : .center)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(files.items, id: \.self) { url in
                            HStack(spacing: 6) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                    .resizable().frame(width: compact ? 17 : 23, height: compact ? 17 : 23)
                                    .accessibilityHidden(true)
                                Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle).help(url.lastPathComponent)
                                Spacer(minLength: 4)
                                Button { files.remove(url) } label: { Image(systemName: "xmark.circle") }
                                    .buttonStyle(IslandButtonStyle())
                                    .foregroundStyle(IslandGlass.secondaryText)
                                    .accessibilityLabel("Retirer \(url.lastPathComponent)")
                            }
                            .font(.system(size: compact ? 10 : 12, weight: .medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(.white.opacity(0.08), in: Capsule())
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.horizontal, compact ? 8 : 12)
        .padding(.vertical, compact ? 4 : 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(IslandCard(radius: compact ? 16 : 25, highlighted: targeted))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.17), value: targeted)
    }
}
