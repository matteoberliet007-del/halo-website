import SwiftUI
import AppKit

enum ManagerTab: String, CaseIterable {
    case desktop = "Mon bureau", gallery = "Galerie", connections = "Connexions", settings = "Apparence"
    var icon: String { switch self { case .desktop: "square.grid.2x2"; case .gallery: "square.stack.3d.up"; case .connections: "point.3.connected.trianglepath.dotted"; case .settings: "slider.horizontal.3" } }
}
final class ManagerNavigation: ObservableObject { @Published var tab = ManagerTab.desktop }
struct ManagerView: View {
    @ObservedObject var store: HaloStore
    @ObservedObject var navigation: ManagerNavigation
    @ViewState private var adding: WidgetKind? = nil
    @ViewState private var screenIndex = 0
    @ViewState private var deleteID: UUID? = nil
    init(store: HaloStore, initialTab: ManagerTab = .desktop, navigation: ManagerNavigation? = nil) {
        self.store = store; let n = navigation ?? ManagerNavigation(); if navigation == nil { n.tab = initialTab }; self.navigation = n
    }
    var tab: ManagerTab { navigation.tab }
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(tab == .desktop ? "Ton bureau. À ta façon." : tab.rawValue).font(.system(size: 29, weight: .medium, design: .rounded)).tracking(-0.8)
                        Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if tab == .desktop { Button { navigation.tab = .gallery } label: { Label("Ajouter", systemImage: "plus").font(.system(size: 13, weight: .semibold)).padding(.horizontal, 16).padding(.vertical, 11).background(store.accent, in: Capsule()).foregroundStyle(.black) }.buttonStyle(.plain) }
                }.padding(.horizontal, 30).padding(.top, 32).padding(.bottom, 24)
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if !store.persistenceError.isEmpty { notice(store.persistenceError, warning: true) }
                        if !store.message.isEmpty && tab == .desktop { notice(store.message) }
                        switch tab {
                        case .desktop: desktop
                        case .gallery: gallery
                        case .connections: ConnectionsView(store: store)
                        case .settings: settings
                        }
                    }.padding(.horizontal, 30).padding(.bottom, 28)
                }
            }.background(LinearGradient(colors: [Color(red: 0.10, green: 0.12, blue: 0.15), Color(red: 0.065, green: 0.075, blue: 0.09)], startPoint: .topLeading, endPoint: .bottomTrailing))
        }.foregroundStyle(.white).frame(minWidth: 1000, minHeight: 710).preferredColorScheme(.dark)
        .sheet(item: $adding) { AddWidgetView(store: store, kind: $0) }
        .alert("Supprimer le widget ?", isPresented: Binding(get: { deleteID != nil }, set: { if !$0 { deleteID = nil } })) { Button("Annuler", role: .cancel) { deleteID = nil }; Button("Supprimer", role: .destructive) { if let id = deleteID { store.remove(id) }; deleteID = nil } } message: { Text("Les données de tes services restent intactes.") }
    }
    var subtitle: String { switch tab { case .desktop: "Aligné sur le bureau. Libre dans ta tête."; case .gallery: "De petits espaces pour les choses qui comptent."; case .connections: "Tes applications, tes données, tes autorisations."; case .settings: "Le verre, la couleur et une touche d’ambiance." } }
    var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) { ZStack { Circle().stroke(store.accent, lineWidth: 4).frame(width: 27, height: 27); RoundedRectangle(cornerRadius: 3).fill(.white).frame(width: 9, height: 9) }; Text("halo").font(.system(size: 31, weight: .semibold, design: .rounded)).tracking(-1) }.padding(.top, 38).padding(.bottom, 9)
            Text("DESKTOP, REIMAGINED.").font(.system(size: 8, weight: .semibold)).tracking(1.8).foregroundStyle(.white.opacity(0.35)).padding(.bottom, 42)
            ForEach(ManagerTab.allCases, id: \.self) { item in
                Button { navigation.tab = item } label: {
                    HStack(spacing: 12) { Image(systemName: item.icon).frame(width: 19); Text(item.rawValue).font(.system(size: 13, weight: .medium)); Spacer() }.padding(.horizontal, 13).padding(.vertical, 14).background(RoundedRectangle(cornerRadius: 13).fill(tab == item ? .white.opacity(0.08) : .clear)).foregroundStyle(tab == item ? .white : .white.opacity(0.45))
                }.buttonStyle(.plain).padding(.bottom, 6)
            }
            Spacer()
            VStack(alignment: .leading, spacing: 8) { Image(systemName: "rectangle.inset.filled").font(.system(size: 19, weight: .light)).foregroundStyle(store.accent); Text("Ancrés au bureau").font(.system(size: 12, weight: .medium)); Text("Les applications passent devant. Tes widgets restent à leur place.").font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(4) }.padding(16).background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 16))
            SidebarUpdateButton()
            Text("HALO \(UpdatesModel.version)  ·  POUR MATTEO").font(.system(size: 8, weight: .medium)).tracking(1.1).foregroundStyle(.white.opacity(0.25)).padding(.top, 24).padding(.bottom, 25)
        }.padding(.horizontal, 22).frame(width: 206).background(Color(red: 0.045, green: 0.055, blue: 0.065))
    }
    var desktop: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("LA DISPOSITION").font(.system(size: 9, weight: .semibold)).tracking(1.5).foregroundStyle(.secondary)
                Spacer()
                if store.screens.count > 1 { Picker("Écran", selection: $screenIndex) { ForEach(Array(store.screens.enumerated()), id: \.offset) { i, screen in Text(screen.localizedName).tag(i) } }.labelsHidden().frame(width: 150) }
                Button("Réorganiser") { store.arrange() }.buttonStyle(.bordered).controlSize(.small)
                Button(store.editing ? "Terminer" : "Modifier le bureau") { store.editing.toggle() }.buttonStyle(.bordered).controlSize(.small).tint(store.editing ? store.accent : nil)
            }
            DesktopGridView(store: store, screenIndex: min(screenIndex, max(0, store.screens.count - 1)))
            HStack(spacing: 8) { Image(systemName: "hand.draw"); Text("Fais glisser une vignette, ou sélectionne-la puis clique sur une case vide.").font(.system(size: 11)); Spacer(); Text("S · M · L").font(.system(size: 10, weight: .medium, design: .monospaced)) }.foregroundStyle(.white.opacity(0.4))
            if let id = store.selected, let record = store.record(id) {
                HStack {
                    Image(systemName: record.kind.icon).foregroundStyle(record.kind.color)
                    Text(record.name).font(.system(size: 13, weight: .medium))
                    Spacer()
                    ForEach(record.availableFormats) { format in Button(format.title) { store.resize(id, to: format) }.buttonStyle(.bordered).tint(record.effectiveFormat == format ? store.accent : nil).controlSize(.small) }
                    if record.kind == .music {
                        MusicStyleMenu(store: store, record: record).labelsHidden().controlSize(.small).fixedSize()
                    }
                    Button(record.visible ? "Masquer" : "Afficher") { if record.visible { store.hide(id) } else { store.show(id) } }.buttonStyle(.bordered).controlSize(.small)
                    IconButton(icon: "trash", label: "Supprimer ce widget") { deleteID = id }
                }.padding(14).background(card)
            }
            HStack { Text("MES WIDGETS").font(.system(size: 9, weight: .semibold)).tracking(1.5).foregroundStyle(.secondary); Spacer(); Button(store.hidden ? "Tout afficher" : "Tout masquer") { store.toggleAll() }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(store.accent) }
            if store.records.isEmpty {
                HStack { Text("Ton bureau attend son premier widget.").font(.system(size: 13)).foregroundStyle(.secondary); Spacer(); Button("Ouvrir la galerie") { navigation.tab = .gallery }.buttonStyle(.bordered) }.padding(20).background(card)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160))], spacing: 10) {
                    ForEach(store.records) { record in Button { store.selected = record.id } label: { HStack(spacing: 10) { Image(systemName: record.kind.icon).foregroundStyle(record.kind.color); VStack(alignment: .leading, spacing: 4) { Text(record.name).font(.system(size: 12, weight: .medium)).lineLimit(1); Text(record.visible ? (record.isFreeVinyl ? "Sur le bureau" : record.effectiveFormat.title) : "Masqué").font(.system(size: 10)).foregroundStyle(.secondary) }; Spacer(); if record.id == store.selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(store.accent) } }.padding(13).background(card) }.buttonStyle(.plain) }
                }
            }
        }
    }
    var gallery: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
            ForEach(WidgetKind.allCases) { kind in
                VStack(alignment: .leading, spacing: 13) {
                    GalleryArt(kind: kind).frame(height: 145)
                    HStack { Text(kind.title).font(.system(size: 18, weight: .medium, design: .rounded)); Spacer(); Text(kind.formats.map { $0 == .small ? "S" : $0 == .medium ? "M" : "L" }.joined(separator: "  ")).font(.system(size: 9, weight: .medium, design: .monospaced)).foregroundStyle(.secondary) }
                    Text(kind.detail).font(.system(size: 12)).foregroundStyle(.secondary).frame(height: 34, alignment: .top).lineSpacing(3)
                    Button { adding = kind } label: { Label("Ajouter au bureau", systemImage: "plus").font(.system(size: 12, weight: .medium)).frame(maxWidth: .infinity).padding(.vertical, 6) }.buttonStyle(.bordered)
                }.padding(17).background(card)
            }
        }
    }
    var settings: some View {
        VStack(alignment: .leading, spacing: 18) {
            section("DÉMARRAGE") { LoginSettingsView() }
            section("LE VERRE") {
                HStack(spacing: 16) {
                    ForEach(["smoke", "frost"], id: \.self) { style in Button { store.glassStyle = style; store.updateOptions() } label: {
                        VStack(spacing: 12) { ZStack { RoundedRectangle(cornerRadius: 22).fill(LinearGradient(colors: style == "smoke" ? [.black.opacity(0.7), .gray.opacity(0.2)] : [.white.opacity(0.8), .white.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing)).overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.4))); Text("Aa").font(.system(size: 35, weight: .light, design: .rounded)).foregroundStyle(style == "smoke" ? .white : .black) }.frame(height: 115); HStack { Text(style == "smoke" ? "Verre fumé" : "Verre givré"); Spacer(); Image(systemName: store.glassStyle == style ? "checkmark.circle.fill" : "circle").foregroundStyle(store.accent) }.font(.system(size: 13)) }.frame(maxWidth: .infinity)
                    }.buttonStyle(.plain) }
                }
                Text("Le verre natif laisse passer le fond de ton bureau. Les reflets s’adaptent à l’apparence choisie.").font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(4)
            }
            section("COULEUR D’ACCENT") { HStack(spacing: 19) { ForEach(0..<store.accentColors.count, id: \.self) { i in Button { store.accentIndex = i; store.updateOptions() } label: { Circle().fill(store.accentColors[i]).frame(width: 30, height: 30).overlay(Circle().stroke(.white, lineWidth: store.accentIndex == i ? 2 : 0).padding(-4)) }.buttonStyle(.plain).accessibilityLabel(["Glacier", "Running", "Soleil", "Rose"][i]) } } }
            if let island = store.island { section("DYNAMIC ISLAND") { IslandSettings(model: island) } }
            section("VINYLE") {
                let discs = store.records.filter(\.isFreeVinyl)
                if discs.isEmpty {
                    Text("Choisis le style Vinyle dans un widget Musique pour régler son diamètre ici.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                if !discs.isEmpty {
                    Text("Fais glisser le disque directement sur le bureau. Il s’accroche aux bords de l’écran.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                ForEach(discs) { VinylDiameterSetting(store: store, record: $0) }
            }
            section("DIMENSIONS ET ALIGNEMENT") { GridSettings(store: store) }
            section("MISES À JOUR") { UpdatesSettingsView() }
            section("AMBIANCE") { AmbientSettingsView(model: .shared) }
            section("SUR LE BUREAU") {
                Label("Toujours derrière les fenêtres des applications", systemImage: "rectangle.on.rectangle").font(.system(size: 13))
                Text("Utilise le menu d’un widget ou l’aperçu du bureau pour le déplacer et le redimensionner. Fais glisser un vinyle directement sur le bureau.").font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(4)
            }
        }
    }
    var card: some View { RoundedRectangle(cornerRadius: 20).fill(.white.opacity(0.045)).overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.065), lineWidth: 0.7)) }
    func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View { VStack(alignment: .leading, spacing: 20) { Text(title).font(.system(size: 9, weight: .semibold)).tracking(1.7).foregroundStyle(.secondary); content() }.padding(24).frame(maxWidth: .infinity, alignment: .leading).background(card) }
    func notice(_ text: String, warning: Bool = false) -> some View { HStack { Image(systemName: warning ? "exclamationmark.circle" : "info.circle"); Text(text).font(.system(size: 11)); Spacer(); if !warning { Button { store.message = "" } label: { Image(systemName: "xmark") }.buttonStyle(.plain) } }.foregroundStyle(warning ? .orange : .white.opacity(0.6)).padding(12).background(card) }
}
struct DesktopGridView: View {
    @ObservedObject var store: HaloStore
    let screenIndex: Int

    private var screen: NSScreen? {
        let screens = store.screens
        return screens.indices.contains(screenIndex) ? screens[screenIndex] : nil
    }

    var body: some View {
        let screen = self.screen
        let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let capacity = GridLayout.capacity(screenFrame)
        let gridWidth = CGFloat(capacity.columns) * GridLayout.pitch - GridLayout.gap + 2 * GridLayout.margin

        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let verticalScale = width / screenFrame.width
            let horizontalScale = capacity.columns > 0 ? width / gridWidth : verticalScale
            let cellPitch = CGSize(width: GridLayout.pitch * horizontalScale, height: GridLayout.pitch * verticalScale)
            ZStack(alignment: .topLeading) {
                if let screen, let url = NSWorkspace.shared.desktopImageURL(for: screen), let image = NSImage(contentsOf: url) { Image(nsImage: image).resizable().scaledToFill().frame(width: width, height: height).clipped().overlay(.black.opacity(0.15)) }
                else { LinearGradient(colors: [Color(red: 0.12, green: 0.22, blue: 0.3), Color(red: 0.07, green: 0.12, blue: 0.14)], startPoint: .topLeading, endPoint: .bottomTrailing) }
                ForEach(0..<capacity.rows, id: \.self) { row in
                    ForEach(0..<capacity.columns, id: \.self) { col in
                        Button {
                            if let selected = store.selected {
                                store.move(selected, column: col, row: row, screenID: screen.map(HaloStore.screenID))
                            }
                        } label: {
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(.white.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                                .background(.white.opacity(0.015), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .frame(width: GridLayout.cell * horizontalScale, height: GridLayout.cell * verticalScale)
                        .offset(x: GridLayout.margin * horizontalScale + CGFloat(col) * cellPitch.width,
                                y: GridLayout.topMargin * verticalScale + CGFloat(row) * cellPitch.height)
                        .accessibilityLabel("Case \(col + 1), ligne \(row + 1)")
                    }
                }
                ForEach(store.records.filter { $0.visible && !$0.isFreeVinyl && $0.screenID == screen.map(HaloStore.screenID) }) { record in
                    let size = GridLayout.size(record.effectiveFormat)
                    GridTile(store: store, record: record, scale: verticalScale, cellPitch: cellPitch)
                        .frame(width: size.width * horizontalScale, height: size.height * verticalScale)
                        .offset(x: GridLayout.margin * horizontalScale + CGFloat(record.column ?? 0) * cellPitch.width,
                                y: GridLayout.topMargin * verticalScale + CGFloat(record.row ?? 0) * cellPitch.height)
                }
                if store.records.isEmpty { Text("Commence par un widget.").font(.system(size: 18, weight: .light, design: .rounded)).foregroundStyle(.white.opacity(0.7)).frame(width: width, height: height).allowsHitTesting(false) }
            }.frame(width: width, height: height).clipShape(RoundedRectangle(cornerRadius: 22)).overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.18)))
        }
        .aspectRatio(screenFrame.width / screenFrame.height, contentMode: .fit)
    }
}
struct GridTile: View {
    @ObservedObject var store: HaloStore
    let record: WidgetRecord
    let scale: Double
    let cellPitch: CGSize
    @ViewState private var offset = CGSize.zero
    var body: some View {
        VStack(spacing: 6) { Image(systemName: record.kind.icon).font(.system(size: 20 * max(scale,0.65))).foregroundStyle(record.kind.color); Text(record.name).font(.system(size: 9, weight: .medium)).lineLimit(1) }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 13)).overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(store.selected == record.id ? store.accent : .white.opacity(0.2), lineWidth: store.selected == record.id ? 2 : 0.7)).offset(offset).onTapGesture { store.selected = record.id }
            .gesture(DragGesture(minimumDistance: 4)
                .onChanged { value in
                    store.selected = record.id
                    offset = value.translation
                }
                .onEnded { value in
                    offset = .zero
                    guard cellPitch.width > 0, cellPitch.height > 0 else { return }
                    let column = (record.column ?? 0) + Int(round(value.translation.width / cellPitch.width))
                    let row = (record.row ?? 0) + Int(round(value.translation.height / cellPitch.height))
                    store.move(record.id, column: column, row: row)
                })
    }
}
struct GalleryArt: View {
    let kind: WidgetKind
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 21).fill(LinearGradient(colors: [kind.color.opacity(0.16), .white.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing)).overlay(RoundedRectangle(cornerRadius: 21).stroke(.white.opacity(0.14), lineWidth: 0.8))
            switch kind {
            case .music:
                HStack(spacing: 21) { ZStack { Circle().fill(.black.opacity(0.65)); ForEach(0..<4) { n in Circle().stroke(.white.opacity(0.11), lineWidth: 0.7).padding(CGFloat(n * 6 + 5)) }; Image(systemName: "music.note").foregroundStyle(.green).font(.system(size: 20)) }.frame(width: 89, height: 89); VStack(alignment: .leading, spacing: 11) { Text("ON REPEAT.").font(.system(size: 18, weight: .bold, design: .rounded)); Text("Spotify + Apple Music").font(.system(size: 10)).foregroundStyle(.secondary); HStack(spacing: 18) { Image(systemName: "backward.end.fill"); Image(systemName: "play.fill"); Image(systemName: "forward.end.fill") }.font(.system(size: 12)).opacity(0.6) } }
            case .running: HStack { Text("MAKE\nYOUR MOVE.").font(.system(size: 31, weight: .black, design: .rounded)).italic().tracking(-1); Spacer(); Image(systemName: "figure.run").font(.system(size: 56, weight: .light)).foregroundStyle(kind.color) }.padding(23)
            case .weather: HStack(spacing: 20) { Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).font(.system(size: 55)); VStack(alignment: .leading, spacing: 6) { Text("Le temps,\nchez toi.").font(.system(size: 24, weight: .light, design: .rounded)); Text("Prévisions connectées").font(.system(size: 10)).foregroundStyle(.secondary) } }
            case .clock: TimelineView(.periodic(from: .now, by: 60)) { context in VStack(spacing: 4) { Text(context.date, format: .dateTime.hour().minute()).font(.system(size: 49, weight: .ultraLight, design: .rounded)).tracking(-2); Text(context.date, format: .dateTime.weekday(.wide).day().month()).font(.system(size: 10)).foregroundStyle(.secondary) } }
            default: VStack(spacing: 13) { Image(systemName: kind.icon).font(.system(size: 40, weight: .ultraLight)).foregroundStyle(kind.color); Text(kind == .photos ? "Keep the good days." : kind == .calendar ? "Une journée à toi." : kind.title).font(.system(size: 17, weight: .light, design: .rounded)) }
            }
        }.accessibilityHidden(true)
    }
}
// Compatibility for the existing offline visual test harness.
struct PreviewArt: View { let kind: WidgetKind; var body: some View { GalleryArt(kind: kind) } }
struct AddWidgetView: View {
    @ObservedObject var store: HaloStore
    let kind: WidgetKind
    @Environment(\.dismiss) var dismiss
    @ViewState private var name = ""
    @ViewState private var address = ""
    @ViewState private var source = "Spotify"
    @ViewState private var format = WidgetFormat.medium
    @ViewState private var musicStyle = MusicWidgetStyle.cover
    @ViewState private var error = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            GalleryArt(kind: kind).frame(height: 145)
            Text(kind.title).font(.system(size: 25, weight: .medium, design: .rounded))
            Text(kind.detail).font(.system(size: 13)).foregroundStyle(.secondary)
            TextField("Nom du widget", text: $name).textFieldStyle(.roundedBorder)
            if kind != .music || musicStyle == .cover {
                Picker("Format", selection: $format) {
                    ForEach(kind.formats) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            if kind == .music {
                Picker("Lecteur", selection: $source) { Text("Spotify").tag("Spotify"); Text("Apple Music").tag("Music") }.pickerStyle(.segmented)
                Picker("Style", selection: $musicStyle) { ForEach(MusicWidgetStyle.allCases) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented)
                Text("Utilise le compte déjà connecté dans ton lecteur. Tu peux le relier dans Connexions.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if kind == .web { TextField("Adresse du site", text: $address).textFieldStyle(.roundedBorder) }
            if [.weather,.calendar,.photos,.running].contains(kind) { Text("Tu choisiras la source et les autorisations depuis le widget ou l’onglet Connexions.").font(.system(size: 11)).foregroundStyle(.secondary) }
            if !error.isEmpty { Text(error).font(.system(size: 11)).foregroundStyle(.orange) }
            HStack { Spacer(); Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction); Button("Ajouter au bureau") { if kind == .web && WebAddress.parse(address) == nil { error = "Entre une adresse http ou https valide."; return }; store.add(kind, name: name.trimmingCharacters(in: .whitespacesAndNewlines), address: address, source: source, format: format, musicStyle: kind == .music ? musicStyle : nil); dismiss() }.buttonStyle(.borderedProminent).tint(store.accent).keyboardShortcut(.defaultAction) }
        }.padding(27).frame(width: 460).preferredColorScheme(.dark).onAppear { name = kind.title; format = kind.defaultFormat }
    }
}
struct ConnectionsView: View {
    @ObservedObject var store: HaloStore
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ConnectionCard(title: "Musique", icon: "waveform", color: .green) {
                Text("Halo pilote Spotify ou Apple Music installé sur ce Mac. Ton compte et la lecture restent dans l’application d’origine.").font(.system(size: 12)).foregroundStyle(.secondary)
                ForEach(store.records.filter { $0.kind == .music && $0.visible }) { r in
                    if let model = store.runtimes[r.id]?.music { MusicConnectionRow(model: model, name: r.name) }
                }
                Text("Au premier accès, macOS demande l’autorisation Automatisation. Aucun identifiant Spotify ni abonnement API n’est demandé.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            ConnectionCard(title: "Météo", icon: "cloud.sun", color: .cyan) { WeatherSettingsView(model: .shared) }
            ConnectionCard(title: "Calendrier", icon: "calendar", color: .orange) { CalendarSettingsView(model: .shared) }
            ConnectionCard(title: "Rappels", icon: "checklist", color: .orange) { Text("Tes rappels synchronisés dans l’application Apple. Le bouton Terminé modifie réellement le rappel.").font(.caption); Button("Autoriser Rappels") { RemindersModel.shared.connect() } }
            ConnectionCard(title: "Notes", icon: "note.text", color: .yellow) { Text("Lecture des 20 premières notes non verrouillées via Automatisation, sur demande. Ouvre Notes pour les modifier.").font(.caption); Button("Lire mes notes Apple") { NotesModel.shared.refresh() } }
            ConnectionCard(title: "Photos", icon: "photo.stack", color: .pink) { PhotosSettingsView(model: .shared) }
            ConnectionCard(title: "Running Club", icon: "figure.run", color: .green) { RunningSettingsView(model: .shared) }
            ConnectionCard(title: "Fenêtres et sites", icon: "rectangle.on.rectangle", color: .blue) {
                Text("L’aperçu de fenêtre utilise le sélecteur macOS et ne transfère pas les clics. Une fenêtre minimisée ou une vidéo protégée peut cesser de s’afficher. Aucun enregistrement ni partage audio.").font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(4)
                Button("Ajouter YouTube") { store.add(.web, name: "YouTube", address: "https://www.youtube.com", format: .large) }.buttonStyle(.bordered)
                Text("Les pages web restent interactives. Les sites peuvent te demander de te connecter et conservent leurs cookies dans Halo.").font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(4)
            }
        }
    }
}
struct MusicConnectionRow: View {
    @ObservedObject var model: MusicModel
    let name: String
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                VStack(alignment: .leading, spacing: 4) { Text(name + " · " + model.source).font(.system(size: 12, weight: .medium)); Text(model.connected ? model.title + " · " + model.artist : "Non connecté").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2) }
                Spacer()
                Button(model.connected ? "Déconnecter" : "Connecter") { if model.connected { model.disconnect() } else { model.connect() } }.buttonStyle(.bordered)
            }
            if !model.error.isEmpty { Text(model.error).font(.system(size: 11)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        }
    }
}
struct ConnectionCard<Content: View>: View {
    let title: String; let icon: String; let color: Color; @ViewBuilder var content: () -> Content
    var body: some View { VStack(alignment: .leading, spacing: 15) { Label(title, systemImage: icon).font(.system(size: 17, weight: .medium, design: .rounded)).foregroundStyle(color); content() }.padding(23).frame(maxWidth: .infinity, alignment: .leading).background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 20)).overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.07), lineWidth: 0.7)) }
}
struct WeatherSettingsView: View {
    @ObservedObject var model: WeatherModel
    @ViewState private var query = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Les prévisions Open-Meteo utilisent une position arrondie au centième de degré, ou la ville que tu choisis. Cette position est envoyée à Open-Meteo pour obtenir la météo. Aucune clé API pour cet usage personnel.").font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(4)
            HStack { Button("Utiliser ma position") { model.locate() }.buttonStyle(.bordered); TextField("Ou rechercher une ville", text: $query).textFieldStyle(.roundedBorder).onSubmit { model.search(query) }; Button("Chercher") { model.search(query) }.buttonStyle(.bordered) }
            ForEach(model.results) { city in Button { model.select(latitude: city.latitude, longitude: city.longitude, name: city.name) } label: { HStack { Text(city.label).font(.system(size: 12)); Spacer(); Image(systemName: "plus.circle") } }.buttonStyle(.plain).padding(.vertical, 3) }
            HStack { Text(model.place).font(.system(size: 12, weight: .medium)); Spacer(); if model.loading { ProgressView().controlSize(.small) }; if model.report != nil { Button("Actualiser") { model.refresh() }.buttonStyle(.plain).font(.system(size: 11)) } }
            Text("La position choisie est conservée. En déplacement, clique à nouveau sur Utiliser ma position.").font(.system(size: 10)).foregroundStyle(.secondary)
            if !model.error.isEmpty { Text(model.error).font(.system(size: 11)).foregroundStyle(.orange) }
        }
    }
}
struct CalendarSettingsView: View {
    @ObservedObject var model: CalendarModel
    var body: some View { Text("Les événements des comptes synchronisés dans Calendrier apparaissent ici après ton autorisation. Halo les lit sans les modifier.").font(.system(size: 12)).foregroundStyle(.secondary); HStack { Text(model.connected ? "Calendrier connecté" : "Non connecté").font(.system(size: 12)); Spacer(); Button(model.connected ? "Actualiser" : "Autoriser Calendrier") { if model.connected { model.refresh() } else { model.connect() } }.buttonStyle(.bordered) }; if !model.error.isEmpty { Text(model.error).font(.system(size: 11)).foregroundStyle(.orange) } }
}
struct PhotosSettingsView: View {
    @ObservedObject var model: PhotosModel
    var body: some View {
        Text("Connecte la vraie photothèque Photos, ou sélectionne quelques images dans le Finder. Les images choisies dans le Finder sont copiées localement pour rester disponibles.").font(.system(size: 12)).foregroundStyle(.secondary)
        HStack { Button("Connecter Photos") { model.connect() }.buttonStyle(.bordered); Button("Choisir des images") { model.chooseFiles() }.buttonStyle(.bordered) }
        if !model.albums.isEmpty { Picker("Album", selection: Binding(get: { model.selectedAlbum }, set: { model.selectAlbum($0) })) { ForEach(model.albums) { Text($0.name).tag($0.id) } } }
        Text("Une nouvelle image toutes les 30 secondes ; la flèche du widget permet de passer à la suivante.").font(.system(size: 11)).foregroundStyle(.secondary)
        if !model.error.isEmpty { Text(model.error).font(.system(size: 11)).foregroundStyle(.orange) }
    }
}
struct RunningSettingsView: View {
    @ObservedObject var model: RunningModel
    var body: some View {
        Text("Importe les fichiers GPX de tes vraies sorties. Halo calcule les kilomètres et affiche le tracé GPS. L’objectif de la semaine ne compte que les sorties importées.").font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(4)
        HStack { Button("Importer des GPX") { model.chooseGPX() }.buttonStyle(.bordered).disabled(model.importing); Spacer(); Text("\(model.activities.count) sorties importées").font(.system(size: 11)).foregroundStyle(.secondary) }
        HStack { Text("Objectif hebdomadaire").font(.system(size: 12)); Slider(value: $model.goal, in: 5...100, step: 5).onChange(of: model.goal) { _, _ in model.saveGoal() }; Text("\(Int(model.goal)) km").font(.system(size: 12, design: .monospaced)).frame(width: 50) }
        Text("Pas de synchronisation automatique Nike/Strava ni de compteur Santé simulé. Une connexion directe demanderait une API du service ou un compagnon iPhone autorisé.").font(.system(size: 11)).foregroundStyle(.secondary)
        if !model.error.isEmpty { Text(model.error).font(.system(size: 11)).foregroundStyle(.orange) }
    }
}
struct AmbientSettingsView: View {
    @ObservedObject var model: AmbientModel
    var body: some View {
        Toggle("Ambiance douce", isOn: $model.enabled).toggleStyle(.switch).onChange(of: model.enabled) { _, _ in model.update() }
        Text("Une nappe sonore originale, discrète et continue. Désactivée au lancement.").font(.system(size: 12)).foregroundStyle(.secondary)
        HStack { Image(systemName: "speaker.wave.1"); Slider(value: $model.volume, in: 0...0.4).onChange(of: model.volume) { _, _ in model.update() }; Image(systemName: "speaker.wave.2") }.foregroundStyle(.secondary)
        Toggle("Petits sons d’interaction", isOn: $model.effects).toggleStyle(.switch).onChange(of: model.effects) { _, _ in model.update() }
    }
}
