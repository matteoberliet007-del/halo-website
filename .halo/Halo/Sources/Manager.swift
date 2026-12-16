import SwiftUI
import AppKit

enum ManagerTab: String, CaseIterable {
    case desktop = "Mon bureau"
    case gallery = "Galerie"
    case island = "Dynamic Island"
    case connections = "Connexions"
    case settings = "Réglages"

    var icon: String {
        switch self {
        case .desktop: "macwindow"
        case .gallery: "square.grid.2x2"
        case .island: "capsule.fill"
        case .connections: "link"
        case .settings: "gearshape"
        }
    }
}

final class ManagerNavigation: ObservableObject {
    @Published var tab = ManagerTab.desktop
}

enum GallerySearch {
    static func results(for query: String) -> [WidgetKind] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return WidgetKind.allCases }
        return WidgetKind.allCases.filter { kind in
            let keywords: String
            switch kind {
            case .music: keywords = "Spotify Apple Music Vinyle"
            case .calendar: keywords = "Calendrier"
            case .photos: keywords = "Photos Images"
            case .running: keywords = "Course GPX"
            case .system: keywords = "Stockage"
            case .focus: keywords = "Minuteur Pomodoro"
            case .web: keywords = "Site Internet YouTube"
            default: keywords = ""
            }
            return (kind.title + " " + keywords).localizedStandardContains(term)
        }
    }
}

private struct ManagerNavRow: View {
    let item: ManagerTab
    let selected: Bool
    let accent: Color
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: item.icon)
                    .font(.system(size: item == .island ? 12 : 15, weight: .medium))
                    .frame(width: 21)
                    .foregroundStyle(selected ? accent : Color.white.opacity(0.65))
                Text(item.rawValue)
                    .font(.system(size: 14, weight: selected ? .semibold : .medium))
                    .foregroundStyle(Color.white.opacity(selected || hovering ? 1 : 0.79))
                Spacer()
            }
            .padding(.horizontal, 12).frame(height: 40)
            .background(selected ? accent.opacity(0.15) : Color.white.opacity(hovering ? 0.06 : 0),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ManagerView: View {
    @ObservedObject var store: HaloStore
    @ObservedObject var navigation: ManagerNavigation
    @ViewState private var adding: WidgetKind? = nil
    @ViewState private var screenIndex = 0
    @ViewState private var deleteID: UUID? = nil
    @ViewState private var search = ""
    @ViewState private var gridExpanded = false
    init(store: HaloStore, initialTab: ManagerTab = .desktop, navigation: ManagerNavigation? = nil) {
        self.store = store
        let n = navigation ?? ManagerNavigation()
        if navigation == nil { n.tab = initialTab }
        self.navigation = n
    }

    private var tab: ManagerTab { navigation.tab }
    private var screenSelection: Binding<Int> {
        Binding(get: { min(screenIndex, max(0, store.screens.count - 1)) }, set: { screenIndex = $0 })
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                header
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if !store.persistenceError.isEmpty { notice(store.persistenceError, warning: true) }
                        if !store.message.isEmpty && tab == .desktop { notice(store.message) }
                        switch tab {
                        case .desktop: desktop
                        case .gallery: gallery
                        case .island:
                            if let island = store.island { IslandSettings(model: island) }
                        case .connections: ConnectionsView(store: store)
                        case .settings: settings
                        }
                    }
                    .frame(maxWidth: 990, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 28).padding(.bottom, 28)
                }.id(tab)
            }
            .background(LinearGradient(colors: [Color(red: 0.112, green: 0.114, blue: 0.14),
                                              Color(red: 0.075, green: 0.076, blue: 0.092)],
                                       startPoint: .top, endPoint: .bottom))
        }
        .foregroundStyle(.white)
        .frame(minWidth: 930, minHeight: 590)
        .preferredColorScheme(.dark)
        .sheet(item: $adding) { kind in
            AddWidgetView(store: store, kind: kind, onAdded: { navigation.tab = .desktop })
        }
        .alert("Supprimer le widget ?", isPresented: Binding(
            get: { deleteID != nil },
            set: { if !$0 { deleteID = nil } }
        )) {
            Button("Annuler", role: .cancel) { deleteID = nil }
            Button("Supprimer", role: .destructive) {
                if let id = deleteID { store.remove(id) }
                deleteID = nil
            }
        } message: { Text("Les données de tes services restent intactes.") }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().frame(width: 42, height: 42).accessibilityHidden(true)
                Text("Halo").font(.system(size: 25, weight: .semibold, design: .rounded)).tracking(-0.7)
            }
            .padding(.leading, 3).padding(.top, 17).padding(.bottom, 23)
            ForEach(ManagerTab.allCases, id: \.self) { item in
                if item == .connections { Divider().padding(.vertical, 10).padding(.horizontal, 9) }
                ManagerNavRow(item: item, selected: tab == item, accent: store.accent) {
                    navigation.tab = item
                }
            }
            Spacer(minLength: 12)
            Divider().padding(.bottom, 12)
            SidebarUpdateButton()
        }
        .padding(.horizontal, 15).padding(.bottom, 20)
        .frame(width: 214)
        .background(Color(red: 0.066, green: 0.067, blue: 0.082))
    }

    private var header: some View {
        HStack(spacing: 14) {
            Text(tab.rawValue).font(.system(size: 27, weight: .semibold, design: .rounded)).tracking(-0.6)
            Spacer()
            if tab == .desktop && !store.records.isEmpty { addButton }
            if tab == .gallery {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Rechercher un widget", text: $search)
                        .textFieldStyle(.plain).accessibilityLabel("Rechercher un widget")
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Effacer la recherche")
                    }
                }
                .padding(.horizontal, 12).frame(width: 238, height: 34)
                .background(.white.opacity(0.07), in: Capsule())
            }
        }
        .frame(maxWidth: 990).frame(maxWidth: .infinity)
        .padding(.horizontal, 28).padding(.vertical, 21)
    }

    private var addButton: some View {
        Button { search = ""; navigation.tab = .gallery } label: {
            Label("Ajouter un widget", systemImage: "plus")
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 16).frame(height: 35)
                .background(store.accent, in: Capsule()).foregroundStyle(.black)
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var desktop: some View {
        if store.records.isEmpty {
            VStack(spacing: 20) {
                HStack(spacing: -10) {
                    sampleIcon(.music).rotationEffect(.degrees(-12)).offset(y: 8)
                    sampleIcon(.weather).zIndex(1)
                    sampleIcon(.calendar).rotationEffect(.degrees(12)).offset(y: 8)
                }.padding(.bottom, 14).accessibilityHidden(true)
                Text("Ajoute ton premier widget").font(.system(size: 22, weight: .semibold, design: .rounded))
                Text("Choisis un widget dans la galerie, puis place-le sur ton bureau.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                addButton
            }
            .frame(maxWidth: .infinity, minHeight: 395)
            .background(RadialGradient(colors: [store.accent.opacity(0.12), .clear],
                                       center: .center, startRadius: 0, endRadius: 300))
        } else {
            desktopToolbar
            DesktopGridView(store: store, screenIndex: screenSelection.wrappedValue)
            if let id = store.selected, let record = store.record(id) {
                selectionBar(record)
            } else {
                Label("Fais glisser un widget pour le déplacer. Clique dessus pour le modifier.",
                      systemImage: "hand.draw")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Text("Mes widgets").font(.system(size: 17, weight: .semibold, design: .rounded))
                Text("\(store.records.count)").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button { store.toggleAll() } label: {
                    Label(store.hidden ? "Tout afficher" : "Tout masquer", systemImage: store.hidden ? "eye" : "eye.slash")
                }.buttonStyle(.plain).foregroundStyle(store.accent)
            }.padding(.top, 5)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 10)], spacing: 10) {
                ForEach(store.records) { record in widgetTile(record) }
            }
        }
    }

    private func sampleIcon(_ kind: WidgetKind) -> some View {
        Image(systemName: kind.icon).font(.system(size: 28, weight: .medium))
            .foregroundStyle(kind.color)
            .frame(width: 74, height: 74)
            .background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 19))
            .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.15)))
            .shadow(color: .black.opacity(0.3), radius: 8, y: 5)
    }

    private var desktopToolbar: some View {
        HStack(spacing: 12) {
            Image(systemName: "display").foregroundStyle(.secondary)
            if store.screens.count > 1 {
                Picker("Écran", selection: screenSelection) {
                    ForEach(Array(store.screens.enumerated()), id: \.offset) { i, screen in
                        Text(screen.localizedName).tag(i)
                    }
                }.labelsHidden().frame(maxWidth: 215)
            } else {
                Text(store.screens.first?.localizedName ?? "Aperçu du bureau")
                    .font(.system(size: 13, weight: .medium)).lineLimit(1)
            }
            Spacer()
            Button("Réorganiser") { store.arrange() }.buttonStyle(.plain).foregroundStyle(.secondary)
                .help("Ranger automatiquement les widgets sur la grille")
            Button(store.editing ? "Terminer" : "Modifier le bureau") { store.editing.toggle() }
                .buttonStyle(.bordered).tint(store.editing ? store.accent : nil)
        }
    }

    private func selectionBar(_ record: WidgetRecord) -> some View {
        HStack(spacing: 10) {
            Image(systemName: record.kind.icon).foregroundStyle(record.kind.color)
            Text(record.name).fontWeight(.medium).lineLimit(1).help(record.name)
            Spacer(minLength: 0)
            if !record.availableFormats.isEmpty {
                Picker("Format", selection: Binding(
                    get: { record.effectiveFormat },
                    set: { if $0 != record.effectiveFormat { store.resize(record.id, to: $0) } }
                )) {
                    ForEach(record.availableFormats) { format in Text(format.title).tag(format) }
                }.labelsHidden().pickerStyle(.segmented).frame(width: record.availableFormats.count == 3 ? 174 : 125)
            }
            if record.kind == .music { MusicStyleMenu(store: store, record: record).labelsHidden().fixedSize() }
            Button(record.visible ? "Masquer" : "Afficher") {
                if record.visible { store.hide(record.id) } else { store.show(record.id) }
            }.buttonStyle(.bordered)
            IconButton(icon: "trash", label: "Supprimer le widget") { deleteID = record.id }
            IconButton(icon: "xmark", label: "Désélectionner") { store.selected = nil }
        }
        .controlSize(.small).padding(.horizontal, 12).padding(.vertical, 8).background(card)
    }

    private func widgetTile(_ record: WidgetRecord) -> some View {
        let selected = store.selected == record.id
        return Button { store.selected = selected ? nil : record.id } label: {
            HStack(spacing: 10) {
                Image(systemName: record.kind.icon).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(record.kind.color).frame(width: 32, height: 32)
                    .background(record.kind.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text(record.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text(!record.visible || store.hidden ? "Masqué" : record.isFreeVinyl ? "Vinyle" : record.effectiveFormat.title)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(store.accent) }
            }
            .padding(12)
            .background(selected ? store.accent.opacity(0.12) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? store.accent.opacity(0.7) : .clear))
        }.buttonStyle(.plain).help(record.name).accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var gallery: some View {
        let kinds = GallerySearch.results(for: search)
        if kinds.isEmpty {
            ContentUnavailableView {
                Label("Aucun widget trouvé", systemImage: "magnifyingglass")
            } description: {
                Text("Essaie un autre nom ou efface la recherche.")
            } actions: {
                Button("Voir toute la galerie") { search = "" }
            }.frame(minHeight: 260)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 305), spacing: 16)], spacing: 16) {
                ForEach(kinds) { kind in
                    Button { adding = kind } label: {
                        VStack(alignment: .leading, spacing: 12) {
                            GalleryArt(kind: kind).frame(height: 130)
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(kind.title).font(.system(size: 16, weight: .semibold, design: .rounded))
                                    Text(kind.formats.map(\.title).joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "plus").font(.system(size: 13, weight: .semibold))
                                    .frame(width: 29, height: 29)
                                    .foregroundStyle(store.accent).background(store.accent.opacity(0.13), in: Circle())
                            }.padding(.horizontal, 4)
                        }.padding(12).background(card).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(kind.detail)
                    .accessibilityLabel("Ajouter \(kind.title)")
                }
            }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 16) {
            section("Démarrage") { LoginSettingsView() }
            section("Apparence des widgets") {
                HStack(spacing: 12) {
                    glassOption(style: "smoke", title: "Verre fumé")
                    glassOption(style: "frost", title: "Verre givré")
                }
                HStack {
                    Text("Teinte du verre").frame(width: 130, alignment: .leading)
                    Slider(value: $store.glassOpacity, in: 0.05...0.65, onEditingChanged: { editing in
                        if !editing { store.updateOptions() }
                    }).accessibilityLabel("Teinte du verre")
                }
                HStack(spacing: 16) {
                    Text("Couleur d’accent").frame(width: 122, alignment: .leading)
                    ForEach(store.accentColors.indices, id: \.self) { i in
                        Button { store.accentIndex = i; store.updateOptions() } label: {
                            Circle().fill(store.accentColors[i]).frame(width: 23, height: 23)
                                .overlay(Circle().stroke(.white, lineWidth: store.accentIndex == i ? 1.5 : 0).padding(-3))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(["Glacier", "Citron", "Soleil", "Rose"][i])
                        .accessibilityAddTraits(store.accentIndex == i ? .isSelected : [])
                    }
                }
            }
            DisclosureGroup(isExpanded: $gridExpanded) {
                GridSettings(store: store).padding(.top, 14)
            } label: {
                Text("Dimensions et alignement").font(.headline)
            }.padding(20).background(card)
            let discs = store.records.filter(\.isFreeVinyl)
            if !discs.isEmpty {
                section("Vinyle") {
                    ForEach(discs) { VinylDiameterSetting(store: store, record: $0) }
                }
            }
            section("Sons") { AmbientSettingsView(model: .shared) }
        }
    }

    private func glassOption(style: String, title: String) -> some View {
        let selected = store.glassStyle == style
        let dark = style == "smoke"
        return Button { store.glassStyle = style; store.updateOptions() } label: {
            HStack(spacing: 12) {
                Text("Aa").font(.system(size: 21, design: .rounded))
                    .foregroundStyle(dark ? Color.white : Color.black)
                    .frame(width: 50, height: 50)
                    .background(LinearGradient(colors: dark ? [Color(white: 0.28), .black] : [.white, Color(white: 0.62)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 13))
                Text(title).fontWeight(.medium)
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? store.accent : Color.secondary)
            }
            .padding(11).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(selected ? store.accent.opacity(0.75) : .clear))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.045))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.07), lineWidth: 0.7))
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.headline)
            content()
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(card)
    }

    private func notice(_ text: String, warning: Bool = false) -> some View {
        HStack {
            Image(systemName: warning ? "exclamationmark.circle" : "info.circle")
            Text(text).font(.callout)
            Spacer()
            if !warning { IconButton(icon: "xmark", label: "Fermer") { store.message = "" } }
        }
        .foregroundStyle(warning ? Color.orange : Color.white.opacity(0.8))
        .padding(.horizontal, 14).padding(.vertical, 7).background(card)
    }
}
struct DesktopGridView: View {
    @ObservedObject var store: HaloStore
    let screenIndex: Int
    @ViewState private var wallpaper: NSImage?

    private var screen: NSScreen? {
        let screens = store.screens
        return screens.indices.contains(screenIndex) ? screens[screenIndex] : nil
    }

    var body: some View {
        let screen = self.screen
        let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let wallpaperURL = screen.flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }
        let capacity = GridLayout.capacity(screenFrame)
        let selectedRecord = store.selected.flatMap { store.record($0) }
        let showSlots = store.editing || (selectedRecord?.visible == true && selectedRecord?.isFreeVinyl == false)
        let gridWidth = CGFloat(capacity.columns) * GridLayout.pitch - GridLayout.gap + 2 * GridLayout.margin

        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let verticalScale = width / screenFrame.width
            let horizontalScale = capacity.columns > 0 ? width / gridWidth : verticalScale
            let cellPitch = CGSize(width: GridLayout.pitch * horizontalScale, height: GridLayout.pitch * verticalScale)
            ZStack(alignment: .topLeading) {
                if let image = wallpaper { Image(nsImage: image).resizable().scaledToFill().frame(width: width, height: height).clipped().overlay(.black.opacity(0.15)) }
                else { LinearGradient(colors: [Color(red: 0.12, green: 0.22, blue: 0.3), Color(red: 0.07, green: 0.12, blue: 0.14)], startPoint: .topLeading, endPoint: .bottomTrailing) }
                if showSlots {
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
                }
                ForEach(store.records.filter { $0.visible && !$0.isFreeVinyl && $0.screenID == screen.map(HaloStore.screenID) }) { record in
                    let size = GridLayout.size(record.effectiveFormat)
                    GridTile(store: store, record: record, scale: verticalScale, cellPitch: cellPitch)
                        .frame(width: size.width * horizontalScale, height: size.height * verticalScale)
                        .offset(x: GridLayout.margin * horizontalScale + CGFloat(record.column ?? 0) * cellPitch.width,
                                y: GridLayout.topMargin * verticalScale + CGFloat(record.row ?? 0) * cellPitch.height)
                }
            }.frame(width: width, height: height).clipShape(RoundedRectangle(cornerRadius: 22)).overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.18)))
        }
        .aspectRatio(screenFrame.width / screenFrame.height, contentMode: .fit)
        .onChange(of: wallpaperURL, initial: true) { _, url in
            wallpaper = url.flatMap { NSImage(contentsOf: $0) }
        }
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
                HStack(spacing: 21) { ZStack { Circle().fill(.black.opacity(0.65)); ForEach(0..<4) { n in Circle().stroke(.white.opacity(0.11), lineWidth: 0.7).padding(CGFloat(n * 6 + 5)) }; Image(systemName: "music.note").foregroundStyle(.green).font(.system(size: 20)) }.frame(width: 89, height: 89); VStack(alignment: .leading, spacing: 11) { Text("En écoute").font(.system(size: 18, weight: .bold, design: .rounded)); Text("Spotify + Apple Music").font(.system(size: 10)).foregroundStyle(.secondary); HStack(spacing: 18) { Image(systemName: "backward.end.fill"); Image(systemName: "play.fill"); Image(systemName: "forward.end.fill") }.font(.system(size: 12)).opacity(0.6) } }
            case .running: HStack { Text("Mes\nsorties").font(.system(size: 29, weight: .black, design: .rounded)).italic().tracking(-1); Spacer(); Image(systemName: "figure.run").font(.system(size: 56, weight: .light)).foregroundStyle(kind.color) }.padding(23)
            case .weather: HStack(spacing: 20) { Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).font(.system(size: 55)); VStack(alignment: .leading, spacing: 6) { Text("Le temps,\nchez toi.").font(.system(size: 24, weight: .light, design: .rounded)); Text("Prévisions connectées").font(.system(size: 10)).foregroundStyle(.secondary) } }
            case .clock: TimelineView(.periodic(from: .now, by: 60)) { context in VStack(spacing: 4) { Text(context.date, format: .dateTime.hour().minute()).font(.system(size: 49, weight: .ultraLight, design: .rounded)).tracking(-2); Text(context.date, format: .dateTime.weekday(.wide).day().month()).font(.system(size: 10)).foregroundStyle(.secondary) } }
            default: VStack(spacing: 13) { Image(systemName: kind.icon).font(.system(size: 40, weight: .ultraLight)).foregroundStyle(kind.color); Text(kind == .photos ? "Souvenirs" : kind == .calendar ? "Une journée à toi." : kind.title).font(.system(size: 17, weight: .light, design: .rounded)) }
            }
        }.accessibilityHidden(true)
    }
}
// Compatibility for the existing offline visual test harness.
struct PreviewArt: View { let kind: WidgetKind; var body: some View { GalleryArt(kind: kind) } }
struct AddWidgetView: View {
    @ObservedObject var store: HaloStore
    let kind: WidgetKind
    var onAdded: () -> Void = {}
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
            HStack { Spacer(); Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction); Button("Ajouter au bureau") { if kind == .web && WebAddress.parse(address) == nil { error = "Entre une adresse http ou https valide."; return }; store.add(kind, name: name.trimmingCharacters(in: .whitespacesAndNewlines), address: address, source: source, format: format, musicStyle: kind == .music ? musicStyle : nil); dismiss(); onAdded() }.buttonStyle(.borderedProminent).tint(store.accent).keyboardShortcut(.defaultAction) }
        }.padding(27).frame(width: 460).preferredColorScheme(.dark).onAppear { name = kind.title; format = kind.defaultFormat }
    }
}
struct ConnectionsView: View {
    @ObservedObject var store: HaloStore
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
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
    let title: String
    let icon: String
    let color: Color
    @ViewBuilder var content: () -> Content
    @ViewState private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 12) {
                    Image(systemName: icon).foregroundStyle(color).frame(width: 32, height: 32)
                        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    Text(title).font(.system(size: 14, weight: .medium))
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "Développé" : "Réduit")
            if expanded { Divider(); content() }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 15))
    }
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
        Text("Les images changent toutes les 30 secondes. Clique sur la flèche pour passer à la suivante.").font(.system(size: 11)).foregroundStyle(.secondary)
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
