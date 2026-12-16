import SwiftUI
import AppKit

struct VinylDiameterSetting: View {
    @ObservedObject var store: HaloStore
    let record: WidgetRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(record.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            HStack(spacing: 12) {
                Text("Diamètre").font(.system(size: 12)).frame(width: 76, alignment: .leading)
                CommittedSlider(
                    value: record.effectiveVinylDiameter,
                    range: WidgetRecord.vinylDiameterRange,
                    label: "Diamètre de \(record.name)",
                    identity: record.id.uuidString
                ) { store.setVinylDiameter($0, for: record.id) }
                Text("\(Int(record.effectiveVinylDiameter.rounded())) pt")
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 100, alignment: .trailing)
            }
            HStack(spacing: 12) {
                Text("Vitesse").font(.system(size: 12)).frame(width: 76, alignment: .leading)
                CommittedSlider(
                    value: record.effectiveVinylRPM,
                    range: WidgetRecord.vinylSpeedRange,
                    label: "Vitesse de \(record.name)",
                    identity: record.id.uuidString
                ) { store.setVinylSpeed($0, for: record.id) }
                Text("\(record.effectiveVinylRPM.formatted()) tr/min")
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 100, alignment: .trailing)
            }
        }
    }
}

struct IslandSettings: View {
    @ObservedObject var model: IslandController
    @ViewState private var advanced = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            group {
                Toggle("Activer la Dynamic Island", isOn: $model.enabled)
                    .font(.headline).toggleStyle(.switch)
                    .onChange(of: model.enabled) { _, _ in model.preferencesChanged() }
                Picker("Position", selection: Binding(get: { model.placement }, set: model.setPlacement)) {
                    ForEach(IslandPlacement.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                Picker("Écran", selection: $model.screenID) {
                    Text("Automatique · écran avec encoche").tag(UInt32(0))
                    ForEach(NSScreen.screens, id: \.self) { screen in
                        Text(screen.localizedName).tag(HaloStore.screenID(screen))
                    }
                }.onChange(of: model.screenID) { _, _ in model.preferencesChanged() }
                Text("Survole le haut de l’écran pour ouvrir l’île. Épingle-la pour la garder ouverte.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            group {
                Text("Activités").font(.headline)
                HStack(spacing: 20) {
                    Toggle("Agenda", isOn: $model.showCalendar)
                    Toggle("Son", isOn: $model.showAudio)
                    Toggle("Minuteurs", isOn: $model.showFocus)
                    Toggle("Rappels", isOn: $model.showReminders)
                }
                .onChange(of: model.showCalendar) { _, _ in model.preferencesChanged() }
                .onChange(of: model.showAudio) { _, _ in model.preferencesChanged() }
                .onChange(of: model.showFocus) { _, _ in model.preferencesChanged() }
                .onChange(of: model.showReminders) { _, _ in model.preferencesChanged() }
                Text("Dépose tes documents dans l’île pour les regrouper ou les partager avec AirDrop.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            group {
                Text("Musique").font(.headline)
                Picker("Lecteur préféré", selection: $model.musicSource) {
                    Text("Spotify").tag("Spotify")
                    Text("Apple Music").tag("Music")
                }
                .pickerStyle(.segmented)
                .onChange(of: model.musicSource) { _, _ in model.preferencesChanged() }
                MusicConnectionRow(model: MusicHub.model(model.musicSource), name: "Dynamic Island")
            }
            group {
                DisclosureGroup(isExpanded: $advanced) {
                    VStack(alignment: .leading, spacing: 12) {
                        if model.placement == .docked {
                            islandRow("Largeur", value: $model.islandWidth, range: IslandPolicy.minimumWidth...980, suffix: "pt")
                            islandRow("Hauteur", value: $model.islandHeight, range: IslandPolicy.minimumHeight...240, suffix: "pt")
                        }
                        islandRow("Largeur de détection", value: $model.triggerWidth, range: 80...440, suffix: "pt")
                        islandRow("Profondeur de détection", value: $model.triggerDepth, range: 2...60, suffix: "pt")
                        islandRow("Délai de fermeture", value: $model.closeDelay, range: 0.08...0.6, suffix: "s")
                        islandRow("Durée de l’animation", value: $model.motionDuration, range: 0.18...0.6, suffix: "s")
                        Button("Rétablir les réglages de l’île") {
                            model.setPlacement(.docked)
                            model.islandWidth = 760; model.islandHeight = 185
                            model.triggerWidth = Double(IslandPolicy.triggerWidth)
                            model.triggerDepth = Double(IslandPolicy.triggerDepth)
                            model.closeDelay = 0.25; model.motionDuration = 0.32
                            model.showCalendar = true; model.showAudio = true
                            model.showFocus = true; model.showReminders = true
                            model.preferencesChanged()
                        }.controlSize(.small)
                    }.padding(.top, 14)
                } label: { Text("Dimensions, détection et animations").font(.headline) }
            }
        }
    }

    private func group<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) { content() }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 18))
    }

    func islandRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, suffix: String) -> some View {
        HStack {
            Text(title).font(.system(size: 11)).frame(width: 175, alignment: .leading)
            Slider(value: value, in: range, onEditingChanged: { editing in if !editing { model.preferencesChanged() } })
            Text(suffix == "s" ? String(format: "%.2f s", value.wrappedValue) : "\(Int(value.wrappedValue)) pt").font(.system(size: 10, design: .monospaced)).frame(width: 60)
        }
    }

}
struct GridSettings: View {
    @ObservedObject var store: HaloStore
    @ViewState private var cell = Double(GridLayout.cell)
    @ViewState private var gap = Double(GridLayout.gap)
    @ViewState private var margin = Double(GridLayout.margin)
    @ViewState private var top = Double(GridLayout.topMargin)
    @ViewState private var radius = Double(GridLayout.radius)
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Ajuste la grille sur tous tes écrans. Les mesures sont en points macOS.").font(.system(size: 12)).foregroundStyle(.secondary)
            row("Côté du petit widget", value: $cell, range: 160...220)
            row("Espace entre widgets", value: $gap, range: 8...28)
            row("Marge à gauche", value: $margin, range: 0...100)
            row("Marge sous les menus", value: $top, range: 0...100)
            row("Coins arrondis", value: $radius, range: 12...32)
            HStack { Text("S : \(Int(cell)) × \(Int(cell))  ·  M : \(Int(cell * 2 + gap)) × \(Int(cell))  ·  L : \(Int(cell * 2 + gap)) × \(Int(cell * 2 + gap))").font(.system(size: 10, design: .monospaced)); Spacer(); Button("Appliquer") { apply() }.buttonStyle(.borderedProminent) }
        }
    }
    func row(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View { HStack { Text(title).font(.system(size: 12)).frame(width: 170, alignment: .leading); Slider(value: value, in: range, step: 1); Text("\(Int(value.wrappedValue)) pt").font(.system(size: 11, design: .monospaced)).frame(width: 52) } }
    func apply() {
        for (key, value) in [("cell", cell), ("gap", gap), ("margin", margin), ("top", top), ("radius", radius)] { UserDefaults.standard.set(value, forKey: "halo.grid." + key) }
        store.recoverScreens(); store.updateOptions(); store.objectWillChange.send()
    }
}
