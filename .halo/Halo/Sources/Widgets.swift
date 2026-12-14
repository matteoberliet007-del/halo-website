import AppKit
import SwiftUI

typealias ViewState<Value> = SwiftUI.State<Value>

struct NativeGlass: NSViewRepresentable {
    var light = false
    func makeNSView(context: Context) -> NSView {
        if #available(macOS 26.0, *) { let view = NSGlassEffectView(); view.cornerRadius = GridLayout.radius; view.style = .regular; return view }
        let view = NSVisualEffectView(); view.blendingMode = .behindWindow; view.material = .hudWindow; view.state = .active; return view
    }
    func updateNSView(_ view: NSView, context: Context) {
        view.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        if #available(macOS 26.0, *), let glass = view as? NSGlassEffectView { glass.tintColor = light ? NSColor.white.withAlphaComponent(0.13) : NSColor.black.withAlphaComponent(0.14) }
    }
}
struct GlassBackground: View {
    var light = false
    var opacity: Double = 0.15
    var body: some View {
        NativeGlass(light: light)
            .overlay(light ? Color.white.opacity(opacity) : Color.black.opacity(opacity))
            .overlay(RoundedRectangle(cornerRadius: GridLayout.radius).strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08), .white.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.7))
            .clipShape(RoundedRectangle(cornerRadius: GridLayout.radius))
    }
}
struct IconButton: View {
    let icon: String
    let label: String
    var action: () -> Void
    var body: some View { Button(action: action) { Image(systemName: icon).font(.system(size: 14, weight: .semibold)).frame(width: 28, height: 28).contentShape(Rectangle()) }.buttonStyle(.plain).help(label).accessibilityLabel(label) }
}
struct WidgetShell: View {
    @ObservedObject var store: HaloStore
    @ObservedObject var runtime: WidgetRuntime
    let record: WidgetRecord
    @ViewState private var hovering = false
    var body: some View {
        ZStack {
            GlassBackground(light: store.glassStyle == "frost", opacity: store.glassOpacity)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(store.ink).clipShape(RoundedRectangle(cornerRadius: GridLayout.radius))
        .overlay(RoundedRectangle(cornerRadius: GridLayout.radius).strokeBorder(store.editing ? store.accent : .clear, style: StrokeStyle(lineWidth: 2, dash: [5,4])))
        .overlay(alignment: .top) { if store.editing { PanelDragArea(enabled: true) { store.finishDrag(record.id) }.frame(height: 26).overlay(Image(systemName: "line.3.horizontal").font(.system(size: 10)).foregroundStyle(store.ink.opacity(0.45)).allowsHitTesting(false)).help("Déplacer sur la grille") } }
        .overlay(alignment: .topTrailing) {
            if hovering || store.editing {
                Menu { widgetMenu } label: { Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).frame(width: 23, height: 23).background(.black.opacity(0.25), in: Circle()).foregroundStyle(.white) }.menuStyle(.borderlessButton).fixedSize().padding(7).help("Format et options")
            }
        }
        .contextMenu { widgetMenu }.onHover { hovering = $0 }
        .preferredColorScheme(store.glassStyle == "frost" ? .light : .dark)
    }
    @ViewBuilder var widgetMenu: some View {
        Button(store.editing ? "Terminer la disposition" : "Modifier le bureau") { store.editing.toggle() }
        Menu("Format") { ForEach(record.availableFormats) { format in Button { store.resize(record.id, to: format) } label: { Label(format.title, systemImage: record.effectiveFormat == format ? "checkmark.circle.fill" : "circle") } } }
        if record.kind == .music { MusicStyleMenu(store: store, record: record) }
        Button("Connexions et sources") { store.openConnections?() }
        Button("Masquer") { store.hide(record.id) }
        Button("Supprimer", role: .destructive) { store.remove(record.id) }
    }
    @ViewBuilder var content: some View {
        switch record.kind {
        case .reminders: RemindersWidget(format: record.effectiveFormat)
        case .notes: NotesWidget(format: record.effectiveFormat)
        case .music: MusicWidget(model: runtime.music, format: record.effectiveFormat)
        case .weather: WeatherWidget(model: .shared, format: record.effectiveFormat) { store.openConnections?() }
        case .photos: PhotosWidget(model: .shared, format: record.effectiveFormat)
        case .running: RunningWidget(model: .shared, format: record.effectiveFormat)
        case .calendar: CalendarWidget(model: .shared, format: record.effectiveFormat)
        case .clock: ClockWidget(format: record.effectiveFormat)
        case .system: SystemWidget(model: runtime.system, format: record.effectiveFormat)
        case .focus: FocusWidget(model: runtime.focus, accent: store.accent, format: record.effectiveFormat)
        case .live: LiveWidget(model: runtime.capture)
        case .web: if let web = runtime.web { WebWidget(model: web) }
        }
    }
}
struct MusicStyleMenu: View {
    @ObservedObject var store: HaloStore
    let record: WidgetRecord
    var body: some View {
        Picker("Style musical", selection: Binding(get: { record.effectiveMusicStyle }, set: { store.setMusicStyle(record.id, to: $0) })) {
            ForEach(MusicWidgetStyle.allCases) { Text($0.title).tag($0) }
        }
    }
}
struct WidgetLabel: View {
    let title: String
    let icon: String
    var body: some View { HStack(spacing: 6) { Image(systemName: icon); Text(title).tracking(1.3) }.font(.system(size: 9, weight: .bold)).opacity(0.65) }
}
struct MusicWidget: View {
    @ObservedObject var model: MusicModel
    var format: WidgetFormat = .medium
    var style: MusicWidgetStyle = .cover
    var vinylDiameter: Double?
    var vinylRPM = WidgetRecord.defaultVinylRPM
    @ViewState private var audioExpanded = false
    var body: some View {
        if style == .vinyl { VinylArtwork(model: model, diameter: vinylDiameter, rpm: vinylRPM) }
        else if format == .large { LargeMusicArtwork(model: model) }
        else { standard }
    }
    var standard: some View {
        VStack(alignment: .leading, spacing: format == .small ? 4 : 6) {
            HStack(spacing: 10) {
                let size: CGFloat = format == .small ? 34 : 48
                AlbumCover(model: model).frame(width: size, height: size)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.title).font(.system(size: format == .large ? 20 : 12, weight: .semibold)).lineLimit(format == .large ? 2 : 1)
                    Text(model.artist).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }; Spacer(minLength: 0)
            }
            if model.connected {
                MusicTransport(model: model, compact: format == .small)
                HStack { Text(model.source == "Spotify" ? "Spotify" : "Apple Music").font(.system(size: 9)).foregroundStyle(.secondary); Spacer(); Button { audioExpanded.toggle() } label: { Image(systemName: "slider.horizontal.3") }.buttonStyle(.plain).help("Volume du lecteur et sortie du Mac").popover(isPresented: $audioExpanded) { MusicAudioPanel(model: model).padding(18).frame(width: 300) } }
                if format == .large { Divider(); MusicAudioPanel(model: model); Spacer(minLength: 0) }
            } else { Spacer(minLength: 0); Button("Connecter") { model.connect() }.controlSize(.small); Text(model.source == "Spotify" ? "Spotify sur ce Mac" : "Apple Music sur ce Mac").font(.system(size: 10)).foregroundStyle(.secondary) }
            if !model.error.isEmpty { Text(model.error).font(.system(size: 9)).foregroundStyle(.orange).lineLimit(1).help(model.error) }
        }.padding(format == .small ? 13 : 16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
struct LargeMusicArtwork: View {
    @ObservedObject var model: MusicModel
    @ViewState private var audioExpanded = false
    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let artwork = model.artwork {
                    Image(nsImage: artwork).resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height).clipped()
                } else { Color.black.opacity(0.3); Image(systemName: "music.note").font(.system(size: 80, weight: .ultraLight)).foregroundStyle(.white.opacity(0.12)) }
                LinearGradient(colors: [.black.opacity(0.08), .black.opacity(0.2), .black.opacity(0.88)], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        WidgetLabel(title: model.source == "Spotify" ? "SPOTIFY" : "APPLE MUSIC", icon: "waveform")
                        Spacer()
                        Button { audioExpanded.toggle() } label: { Image(systemName: "slider.horizontal.3") }.buttonStyle(.plain).help("Volume et sortie audio").popover(isPresented: $audioExpanded) { MusicAudioPanel(model: model).padding(18).frame(width: 300) }
                    }
                    Spacer(minLength: 0)
                    Text(model.title).font(.system(size: 26, weight: .semibold, design: .rounded)).lineLimit(2)
                    Text(model.artist).font(.system(size: 14)).opacity(0.7).lineLimit(1)
                    if model.connected { MusicTransport(model: model) }
                    else { Button("Connecter") { model.connect() }.buttonStyle(.borderedProminent).tint(.green).controlSize(.small) }
                    if !model.error.isEmpty { Text(model.error).font(.system(size: 9)).foregroundStyle(.orange).lineLimit(1).help(model.error) }
                }.padding(20)
            }.foregroundStyle(.white).preferredColorScheme(.dark).clipShape(RoundedRectangle(cornerRadius: GridLayout.radius))
        }
    }
}
struct VinylArtwork: View {
    @ObservedObject var model: MusicModel
    var diameter: Double?
    var rpm = WidgetRecord.defaultVinylRPM
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var start: Date?
    @ViewState private var restingAngle = 0.0
    private var spins: Bool { model.playing && !reduceMotion }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height, diameter ?? .infinity)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !spins)) { frame in
                Canvas { context, canvasSize in
                    let bounds = CGRect(origin: .zero, size: canvasSize)
                    let spindle = size * 0.018
                    let hole = CGRect(x: bounds.midX - spindle, y: bounds.midY - spindle, width: 2 * spindle, height: 2 * spindle)
                    var stencil = Path(ellipseIn: bounds)
                    stencil.addEllipse(in: hole)
                    context.clip(to: stencil, style: FillStyle(eoFill: true))
                    let backing = Gradient(colors: [
                        Color(red: 0.30, green: 0.24, blue: 0.45),
                        Color(red: 0.22, green: 0.38, blue: 0.47)
                    ])
                    context.fill(stencil, with: .linearGradient(backing, startPoint: .zero, endPoint: CGPoint(x: size, y: size)))

                    if let image = model.artwork {
                        var rotating = context
                        rotating.translateBy(x: bounds.midX, y: bounds.midY)
                        rotating.rotate(by: .degrees(angle(at: frame.date)))
                        let scale = size / max(1, min(image.size.width, image.size.height))
                        let width = image.size.width * scale
                        let height = image.size.height * scale
                        rotating.draw(Image(nsImage: image), in: CGRect(x: -width / 2, y: -height / 2, width: width, height: height))
                    }
                    for groove in 0..<17 {
                        let inset = size * (0.02 + Double(groove) * 0.019)
                        let line = Path(ellipseIn: bounds.insetBy(dx: inset, dy: inset))
                        context.stroke(line, with: .color(.white.opacity(groove.isMultiple(of: 3) ? 0.32 : 0.15)), lineWidth: 0.65)
                    }
                    context.stroke(Path(ellipseIn: hole.insetBy(dx: -1, dy: -1)), with: .color(.white.opacity(0.38)), lineWidth: 0.8)
                }
                .frame(width: size, height: size)
                .contentShape(Circle())
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityLabel("Vinyle")
        .onChange(of: spins, initial: true) { _, running in
            let now = Date()
            if running { start = now }
            else {
                restingAngle = angle(at: now).truncatingRemainder(dividingBy: 360)
                start = nil
            }
        }
    }

    private func angle(at date: Date) -> Double {
        restingAngle + (start.map { max(0, date.timeIntervalSince($0)) * rpm * 6 } ?? 0)
    }
}
struct AlbumCover: View {
    @ObservedObject var model: MusicModel
    var radius: CGFloat = 9
    var body: some View { GeometryReader { geo in ZStack {
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.white.opacity(0.08))
        if let image = model.artwork { Image(nsImage: image).resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height).clipped() }
        else { Image(systemName: "music.note").foregroundStyle(.green) }
    }.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous)) } }
}
struct MusicTransport: View {
    @ObservedObject var model: MusicModel
    var compact = false
    static func time(_ value: Double) -> String { guard value.isFinite else { return "—" }; let s = max(0, Int(value)); return String(format: "%d:%02d", s / 60, s % 60) }
    var body: some View {
        VStack(spacing: 0) {
            CommittedSlider(value: model.position, range: 0...max(1, model.duration), label: "Position dans le morceau", identity: model.title + model.artist + String(model.duration)) { model.seek(to: $0) }.disabled(!model.hasTrack)
            HStack { Text(Self.time(model.position)); Spacer(); Text(Self.time(model.duration)) }.font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary)
            HStack(spacing: compact ? 15 : 28) {
                Spacer(minLength: 0)
                IconButton(icon: "backward.end.fill", label: "Piste précédente") { model.command("previous track") }
                IconButton(icon: model.playing ? "pause.fill" : "play.fill", label: model.playing ? "Pause" : "Lecture") { model.command("playpause") }
                IconButton(icon: "forward.end.fill", label: "Piste suivante") { model.command("next track") }
                Spacer(minLength: 0)
            }.disabled(!model.connected)
        }
    }
}
struct MusicAudioPanel: View {
    @ObservedObject var model: MusicModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("VOLUME DU LECTEUR").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            HStack { Button { model.setVolume(model.volume > 0 ? 0 : 50) } label: { Image(systemName: model.volume > 0 ? "speaker.wave.1" : "speaker.slash") }.buttonStyle(.plain); CommittedSlider(value: model.volume, range: 0...100, label: "Volume du lecteur") { model.setVolume($0) } }.disabled(!model.connected)
            Text("SORTIE ET VOLUME DU MAC").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            AudioControls()
        }
    }
}
struct WeatherWidget: View {
    @ObservedObject var model: WeatherModel
    let format: WidgetFormat
    var configure: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetLabel(title: model.place.uppercased(), icon: "location.fill")
            if let report = model.report {
                HStack(alignment: .center) {
                    Text("\(Int(report.current.temperature_2m.rounded()))°").font(.system(size: format == .small ? 52 : 60, weight: .ultraLight, design: .rounded)).tracking(-3)
                    Spacer(minLength: 2)
                    Image(systemName: WeatherModel.symbol(report.current.weather_code, day: report.current.is_day == 1)).symbolRenderingMode(.multicolor).font(.system(size: format == .small ? 27 : 43))
                }
                Text(WeatherModel.description(report.current.weather_code)).font(.system(size: 12, weight: .medium))
                if format != .small { Text("Ressenti \(Int(report.current.apparent_temperature.rounded()))°  ·  Vent \(Int(report.current.wind_speed_10m)) km/h").font(.system(size: 11)).opacity(0.6) }
                if format == .large {
                    Spacer(minLength: 12)
                    ForEach(Array(report.daily.time.prefix(5).enumerated()), id: \.offset) { i, time in
                        if i < report.daily.temperature_2m_min.count && i < report.daily.temperature_2m_max.count && i < report.daily.weather_code.count {
                            HStack { Text(day(time, zone: report.timezone)).frame(width: 50, alignment: .leading); Spacer(); Image(systemName: WeatherModel.symbol(report.daily.weather_code[i])).symbolRenderingMode(.multicolor); Spacer(); Text("\(Int(report.daily.temperature_2m_min[i]))°").opacity(0.5); Text("\(Int(report.daily.temperature_2m_max[i]))°").frame(width: 35, alignment: .trailing) }.font(.system(size: 12)).padding(.vertical, 3)
                        }
                    }
                }
                HStack { Link("Open-Meteo", destination: URL(string: "https://open-meteo.com/")!).font(.system(size: 9)).opacity(0.5); Spacer(); if !model.error.isEmpty { Image(systemName: "wifi.exclamationmark").foregroundStyle(.orange).help(model.error) }; if format != .small, let updated = model.updated { Text(updated, style: .time).font(.system(size: 9)).opacity(0.45) } }
            } else {
                Spacer(minLength: 0)
                HStack { Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).font(.system(size: 35)); if format != .small { Text("Le temps, chez toi.").font(.system(size: 19, weight: .light, design: .rounded)) } }
                Spacer(minLength: 0)
                Button(model.loading ? "Localisation…" : "Choisir ma position") { configure() }.buttonStyle(.bordered).controlSize(.small)
            }
        }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(LinearGradient(colors: [.cyan.opacity(0.13), .blue.opacity(0.05), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
    func day(_ timestamp: Double, zone: String) -> String { let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.timeZone = TimeZone(identifier: zone); f.dateFormat = "EEE"; return f.string(from: Date(timeIntervalSince1970: timestamp)).capitalized }
}
struct PhotosWidget: View {
    @ObservedObject var model: PhotosModel
    let format: WidgetFormat
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                if let image = model.image {
                    Image(nsImage: image).resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height).clipped()
                    LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                    HStack { VStack(alignment: .leading, spacing: 4) { Text("SOUVENIRS").font(.system(size: 9, weight: .bold)).tracking(2); Text(model.caption).font(.system(size: 14, weight: .medium, design: .rounded)) }; Spacer(); IconButton(icon: "arrow.right", label: "Photo suivante") { model.next() } }.padding(18).foregroundStyle(.white)
                } else {
                    VStack(spacing: 12) { Image(systemName: "photo.stack").font(.system(size: 35, weight: .ultraLight)); Text("Tes plus beaux moments.").font(.system(size: format == .small ? 12 : 19, weight: .light, design: .rounded)); Button("Choisir des photos") { model.chooseFiles() }.buttonStyle(.bordered).controlSize(.small); if !model.error.isEmpty { Text(model.error).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(2) } }.padding(18).frame(width: geo.size.width, height: geo.size.height)
                }
            }
        }
    }
}
struct RunningWidget: View {
    @ObservedObject var model: RunningModel
    let format: WidgetFormat
    let lime = Color(red: 0.78, green: 1, blue: 0.22)
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            VStack(alignment: .leading, spacing: 12) {
                HStack { WidgetLabel(title: "RUNNING CLUB", icon: "figure.run"); Spacer(); Text("GO.").font(.system(size: 15, weight: .black, design: .rounded)).italic().foregroundStyle(lime) }
                if let run = model.latest {
                    HStack(alignment: .firstTextBaseline, spacing: 6) { Text(String(format: "%.1f", model.weeklyKM)).font(.system(size: 43, weight: .bold, design: .rounded)).tracking(-2); Text("/ \(Int(model.goal)) km").font(.system(size: 14)).opacity(0.5); Spacer(); IconButton(icon: "plus", label: "Importer une sortie GPX") { model.chooseGPX() } }
                    ProgressView(value: min(model.weeklyKM / max(1, model.goal), 1)).tint(lime)
                    if format == .large {
                        RunRoute(points: run.points).stroke(lime, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)).padding(18).frame(maxHeight: .infinity).background(.black.opacity(0.14), in: RoundedRectangle(cornerRadius: 17))
                        HStack { VStack(alignment: .leading, spacing: 3) { Text("DERNIÈRE SORTIE").font(.system(size: 9, weight: .bold)).opacity(0.5); Text(String(format: "%.2f km", run.distance / 1000)).font(.system(size: 21, weight: .semibold, design: .rounded)) }; Spacer(); VStack(alignment: .trailing, spacing: 3) { Text(run.date, format: .dateTime.day().month(.abbreviated)).font(.system(size: 11)); if let duration = run.duration { Text("\(Int(duration / 60)) min écoulées").font(.system(size: 10)).opacity(0.5) } } }
                    }
                    Text("Cette semaine · sorties GPX importées").font(.system(size: 10)).opacity(0.5)
                } else {
                    Text("MAKE\nYOUR MOVE.").font(.system(size: format == .large ? 40 : 22, weight: .black, design: .rounded)).italic().tracking(-0.8)
                    if format == .large { Text("Tes kilomètres. Ton tracé. Tes progrès.").font(.system(size: 13)).opacity(0.55); Spacer() }
                    Button(model.importing ? "Import…" : "Importer mes sorties GPX") { model.chooseGPX() }.buttonStyle(.bordered).controlSize(.small).disabled(model.importing)
                }
                if !model.error.isEmpty { Text(model.error).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(2) }
            }.padding(20).background(LinearGradient(colors: [lime.opacity(0.09), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }
}
struct RunRoute: Shape {
    let points: [RunPoint]
    func path(in rect: CGRect) -> Path {
        guard points.count > 1, let minLat = points.map(\.latitude).min(), let maxLat = points.map(\.latitude).max(), let minLon = points.map(\.longitude).min(), let maxLon = points.map(\.longitude).max() else { return Path() }
        let aspect = cos((minLat + maxLat) / 2 * .pi / 180)
        let w = max(0.000001, (maxLon - minLon) * aspect), h = max(0.000001, maxLat - minLat), scale = min(rect.width / w, rect.height / h)
        var path = Path()
        for (i, point) in points.enumerated() { let p = CGPoint(x: rect.midX + ((point.longitude - minLon) * aspect - w / 2) * scale, y: rect.midY - (point.latitude - minLat - h / 2) * scale); if i == 0 || point.breakBefore == true { path.move(to: p) } else { path.addLine(to: p) } }
        return path
    }
}
struct CalendarWidget: View {
    @ObservedObject var model: CalendarModel
    let format: WidgetFormat
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { WidgetLabel(title: "AGENDA", icon: "calendar"); Spacer(); Button { model.open() } label: { Text(Date(), format: .dateTime.day()).font(.system(size: 16, weight: .bold, design: .rounded)).foregroundStyle(.orange) }.buttonStyle(.plain).help("Ouvrir Calendrier") }
            if !model.connected {
                Text("Ta journée,\nun peu plus claire.").font(.system(size: 21, weight: .light, design: .rounded))
                Button("Connecter Calendrier") { model.connect() }.buttonStyle(.bordered).controlSize(.small)
            } else if model.entries.isEmpty {
                Spacer(); Text("Rien de prévu.").font(.system(size: 22, weight: .light, design: .rounded)); Text("Aucun événement sur les 7 prochains jours.").font(.system(size: 11)).opacity(0.5); Spacer()
            } else {
                ForEach(model.entries.prefix(format == .large ? 5 : 2)) { entry in
                    HStack(alignment: .top, spacing: 9) { RoundedRectangle(cornerRadius: 2).fill(entry.color).frame(width: 3); VStack(alignment: .leading, spacing: 3) { Text(entry.title).font(.system(size: 13, weight: .medium)).lineLimit(1); Text(entry.allDay ? entry.date.formatted(.dateTime.day().month(.abbreviated)) + " · Toute la journée" : entry.date.formatted(.dateTime.day().month(.abbreviated).hour().minute())).font(.system(size: 10)).opacity(0.55) }; Spacer() }.frame(height: format == .large ? 43 : 37).contentShape(Rectangle()).onTapGesture { model.open(entry) }.help("Ouvrir cet événement dans Calendrier")
                }
                Spacer(minLength: 0)
            }
            if !model.error.isEmpty { Text(model.error).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(2) }
        }.padding(20)
    }
}
struct ClockWidget: View {
    var format: WidgetFormat = .small
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 6) {
                WidgetLabel(title: context.date.formatted(.dateTime.weekday(.wide)).uppercased(), icon: "sun.horizon")
                Spacer(minLength: 0)
                Text(context.date, format: .dateTime.hour().minute()).font(.system(size: format == .small ? 43 : format == .large ? 80 : 58, weight: .ultraLight, design: .rounded)).tracking(-2).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
                Text(context.date, format: .dateTime.day().month(.wide)).font(.system(size: 12)).opacity(0.55)
                Spacer(minLength: 0)
                HStack(spacing: 5) { Circle().fill(.primary.opacity(0.4)).frame(width: 4, height: 4); Text(TimeZone.current.identifier.replacingOccurrences(of: "_", with: " ")).font(.system(size: 9)).opacity(0.45) }
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
struct SystemWidget: View {
    @ObservedObject var model: SystemModel
    var format: WidgetFormat = .small
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetLabel(title: "MON MAC", icon: "laptopcomputer")
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 4) { Text(model.battery.map { "\($0)%" } ?? "Secteur").font(.system(size: model.battery == nil ? 25 : 38, weight: .light, design: .rounded)); Text(model.charging ? "En charge" : "Sur batterie").font(.system(size: 10)).opacity(0.5) }
                Spacer(minLength: 0)
                if format != .small { Image(systemName: model.charging ? "battery.100percent.bolt" : "battery.75percent").font(.system(size: 36, weight: .light)).foregroundStyle(.mint) }
            }
            if let battery = model.battery { ProgressView(value: Double(battery), total: 100).tint(.mint) }
            if format != .small { HStack { Text("\(model.memory) RAM"); Spacer(); Text("\(model.disk) libres") }.font(.system(size: 10)).opacity(0.55) }
            if format == .large { Spacer(); Image(systemName: "laptopcomputer").font(.system(size: 100, weight: .ultraLight)).frame(maxWidth: .infinity).opacity(0.3); Spacer() }
        }.padding(20)
    }
}
struct FocusWidget: View {
    @ObservedObject var model: FocusModel
    let accent: Color
    var format: WidgetFormat = .small
    var body: some View {
        VStack(spacing: 8) {
            WidgetLabel(title: "FOCUS", icon: "sparkle")
            Text(model.display).font(.system(size: format == .small ? 35 : 52, weight: .ultraLight, design: .rounded)).monospacedDigit()
            HStack(spacing: 13) { IconButton(icon: model.running ? "pause.fill" : "play.fill", label: model.running ? "Pause du minuteur" : "Démarrer le minuteur") { model.toggle() }; Menu { ForEach([15,25,45,60], id: \.self) { value in Button("\(value) min") { model.minutes = value; model.reset() } } } label: { Text("\(model.minutes) min").font(.system(size: 10)) }.menuStyle(.borderlessButton).fixedSize(); IconButton(icon: "arrow.counterclockwise", label: "Recommencer") { model.reset() } }
            ProgressView(value: model.progress).tint(accent)
        }.padding(18)
    }
}
struct LiveWidget: View {
    @ObservedObject var model: CaptureModel
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if let image = model.image { Image(nsImage: image).resizable().scaledToFit() }
                else { VStack(spacing: 10) { Image(systemName: "rectangle.on.rectangle").font(.system(size: 26, weight: .light)); Text(model.status).font(.system(size: 11)).multilineTextAlignment(.center).lineLimit(2); Button(model.choosing ? "Sélection…" : "Choisir une fenêtre") { model.choose() }.buttonStyle(.bordered).controlSize(.small).disabled(model.choosing) }.padding(15) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack { Text(model.active ? "APERÇU ACTIF" : "FENÊTRE EN DIRECT").font(.system(size: 8, weight: .bold)).tracking(1).opacity(0.5); Spacer(); if model.active { IconButton(icon: "stop.fill", label: "Arrêter le partage") { model.stop() } }; IconButton(icon: "rectangle.on.rectangle", label: "Changer de fenêtre") { model.choose() } }.padding(.horizontal, 14).frame(height: 32)
        }
    }
}
struct WebWidget: View {
    @ObservedObject var model: WebModel
    var body: some View {
        VStack(spacing: 0) {
            if !model.error.isEmpty { VStack(spacing: 8) { Text(model.error).font(.system(size: 11)).lineLimit(3); Button("Réessayer") { model.view.reload() } }.padding().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { WebSurface(model: model).frame(maxWidth: .infinity, maxHeight: .infinity) }
            HStack { IconButton(icon: "chevron.left", label: "Précédent") { model.view.goBack() }; IconButton(icon: "arrow.clockwise", label: "Actualiser") { model.view.reload() }; if model.loading { ProgressView().controlSize(.small) }; Spacer(); Text(model.view.url?.host ?? "Web").font(.system(size: 9)).opacity(0.5).lineLimit(1); IconButton(icon: "arrow.up.right.square", label: "Ouvrir dans le navigateur") { if let url = model.view.url { NSWorkspace.shared.open(url) } } }.padding(.horizontal, 10).frame(height: 32)
        }
    }
}
