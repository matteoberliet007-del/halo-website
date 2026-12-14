import AppKit
import SwiftUI
import CoreAudio

struct AudioOutput: Identifiable, Equatable { let id: AudioDeviceID; let name: String }
final class AudioModel: ObservableObject {
    static let shared = AudioModel()
    static let microphone = AudioModel(input: true)
    private let input: Bool
    private let fixedDevice: AudioDeviceID?
    @Published var outputs: [AudioOutput] = []
    @Published var selected: AudioDeviceID = 0
    @Published var volume = 0.0
    @Published var canSetVolume = false
    @Published var muted = false
    @Published var error = ""
    @Published var changeDate = Date.distantPast
    private var timer: Timer?
    private var polls = 0
    private var lastAudible = 0.5
    private var initialized = false
    init(input: Bool = false, device: AudioDeviceID? = nil) {
        self.input = input; self.fixedDevice = device
        refreshDevices(); refreshVolume()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.polls += 1
            if self.polls % 10 == 0 { self.refreshDevices() }
            self.refreshVolume()
        }
        timer?.tolerance = 0.15
    }
    deinit { timer?.invalidate() }
    private func address(_ selector: AudioObjectPropertySelector, output: Bool = false, channel: UInt32 = 0) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: output ? (input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput) : kAudioObjectPropertyScopeGlobal, mElement: channel)
    }
    private func device() -> AudioDeviceID {
        if let fixedDevice { return fixedDevice }
        var a = address(input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice), value: AudioDeviceID = 0, size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &value) == noErr else { return 0 }; return value
    }
    private func scalar(_ channel: UInt32) -> Float32? {
        var a = address(kAudioDevicePropertyVolumeScalar, output: true, channel: channel), v: Float32 = 0, size: UInt32 = 4
        guard AudioObjectHasProperty(selected, &a), AudioObjectGetPropertyData(selected, &a, 0, nil, &size, &v) == noErr else { return nil }; return v
    }
    private func writable(_ channel: UInt32) -> Bool {
        var a = address(kAudioDevicePropertyVolumeScalar, output: true, channel: channel), writable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(selected, &a, &writable) == noErr && writable.boolValue
    }
    private var channels: [UInt32] { if scalar(0) != nil && writable(0) { return [0] }; return [UInt32(1), 2].filter { scalar($0) != nil && writable($0) } }
    func refreshDevices() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var a = address(kAudioHardwarePropertyDevices), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr else { return }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard !ids.isEmpty else { return }
        let status = ids.withUnsafeMutableBytes { AudioObjectGetPropertyData(system, &a, 0, nil, &size, $0.baseAddress!) }
        guard status == noErr else { return }
        let devices: [AudioOutput] = ids.compactMap { id in
            var streams = address(kAudioDevicePropertyStreams, output: true), bytes: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr, bytes > 0 else { return nil }
            var nameAddress = address(kAudioObjectPropertyName), name: Unmanaged<CFString>?, nameSize = UInt32(MemoryLayout<CFString>.size)
            guard AudioObjectGetPropertyData(id, &nameAddress, 0, nil, &nameSize, &name) == noErr else { return nil }
            return AudioOutput(id: id, name: name?.takeRetainedValue() as String? ?? "Sortie audio")
        }
        if outputs != devices { outputs = devices }
        let current = device()
        if selected != current { if initialized { changeDate = Date() }; selected = current }
    }
    private func hardwareMute() -> Bool? {
        var a = address(kAudioDevicePropertyMute, output: true), value: UInt32 = 0, size: UInt32 = 4
        guard AudioObjectHasProperty(selected, &a), AudioObjectGetPropertyData(selected, &a, 0, nil, &size, &value) == noErr else { return nil }
        return value != 0
    }
    @discardableResult private func setHardwareMute(_ mute: Bool) -> Bool {
        var a = address(kAudioDevicePropertyMute, output: true), value: UInt32 = mute ? 1 : 0, settable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(selected, &a, &settable) == noErr, settable.boolValue else { return false }
        return AudioObjectSetPropertyData(selected, &a, 0, nil, 4, &value) == noErr
    }
    func refreshVolume() {
        let current = device()
        if current != selected { refreshDevices() }
        let values = ([UInt32(0)].compactMap(scalar).isEmpty ? [UInt32(1), 2] : [UInt32(0)]).compactMap(scalar)
        let writableVolume = !channels.isEmpty
        if canSetVolume != writableVolume { canSetVolume = writableVolume }
        if !values.isEmpty {
            let value = min(1, max(0, Double(values.reduce(0, +) / Float(values.count))))
            if abs(value - volume) > 0.005 { volume = value; if initialized { changeDate = Date() } }
            if value > 0.01 { lastAudible = value }
        }
        let mute = hardwareMute() ?? (volume < 0.01)
        if mute != muted { muted = mute; if initialized { changeDate = Date() } }
        initialized = true
    }
    func setVolume(_ value: Double) {
        guard value.isFinite, canSetVolume else { return }
        let value = Float32(min(1, max(0, value)))
        for channel in channels {
            var a = address(kAudioDevicePropertyVolumeScalar, output: true, channel: channel), v = value
            guard AudioObjectSetPropertyData(selected, &a, 0, nil, 4, &v) == noErr else { error = "Cette sortie refuse le réglage du volume."; refreshVolume(); return }
        }
        if value > 0 { _ = setHardwareMute(false) }
        error = ""; refreshVolume()
    }
    func toggleMute() {
        if hardwareMute() != nil, setHardwareMute(!muted) {
            if muted && volume < 0.01 { setVolume(lastAudible) }; refreshVolume()
        } else { setVolume(volume > 0.01 ? 0 : lastAudible) }
    }
    func select(_ id: AudioDeviceID) {
        guard outputs.contains(where: { $0.id == id }) else { return }
        var a = address(input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice), id = id
        guard AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &id) == noErr else { error = "Impossible de sélectionner cette sortie audio."; return }
        error = ""; refreshDevices(); refreshVolume(); changeDate = Date()
    }
}

// Local slider state prevents incoming player polls from fighting a user's drag.
struct CommittedSlider: View {
    let value: Double
    let range: ClosedRange<Double>
    let label: String
    var identity: String = ""
    var commit: (Double) -> Void
    @ViewState private var draft = 0.0
    @ViewState private var editing = false
    @ViewState private var editingIdentity = ""
    var body: some View {
        Slider(value: Binding(get: { editing ? draft : min(range.upperBound, max(range.lowerBound, value)) }, set: { if !editing { editingIdentity = identity }; draft = $0; editing = true }), in: range, onEditingChanged: { dragging in
            if !dragging { if editing && editingIdentity == identity { commit(draft) }; editing = false }
        }).accessibilityLabel(label)
    }
}
struct AudioControls: View {
    @ObservedObject var model = AudioModel.shared
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 7) {
                Button { model.toggleMute() } label: { Image(systemName: model.muted || model.volume < 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill") }.buttonStyle(.plain).disabled(!model.canSetVolume).help("Couper / rétablir le son du Mac")
                CommittedSlider(value: model.volume, range: 0...1, label: "Volume du Mac", identity: String(model.selected)) { model.setVolume($0) }.disabled(!model.canSetVolume)
                Menu { ForEach(model.outputs) { output in Button { model.select(output.id) } label: { Label(output.name, systemImage: model.selected == output.id ? "checkmark" : "speaker.wave.2") } } } label: { Image(systemName: "airplay.audio") }.menuStyle(.borderlessButton).fixedSize().help("Sortie audio du Mac · appareils connectés")
            }
            if !model.canSetVolume { Text("Volume à régler sur cette sortie").font(.system(size: 9)).foregroundStyle(.secondary) }
            if !model.error.isEmpty { Text(model.error).font(.system(size: 9)).foregroundStyle(.orange).lineLimit(2) }
        }
    }
}

// Each row controls its own device; selecting a route never changes another row's volume.
struct AudioDeviceRow: View {
    let device: AudioOutput
    let active: Bool
    let input: Bool
    let compact: Bool
    let select: () -> Void
    @StateObject private var control: AudioModel
    init(device: AudioOutput, active: Bool, input: Bool, compact: Bool, select: @escaping () -> Void) {
        self.device = device; self.active = active; self.input = input; self.compact = compact; self.select = select
        _control = StateObject(wrappedValue: AudioModel(input: input, device: device.id))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: compact ? 4 : 7) {
                Button(action: select) {
                    HStack(spacing: 6) {
                        Image(systemName: input ? "mic.fill" : "hifispeaker.fill").frame(width: compact ? 16 : 22, height: 24)
                            .background(active ? Color.indigo : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
                        Text(device.name).lineLimit(1)
                        if active { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) }
                    }.frame(width: compact ? 72 : 165, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Utiliser \(device.name)")
                Button { control.toggleMute() } label: {
                    Image(systemName: input ? (control.muted ? "mic.slash.fill" : "mic.fill") : (control.muted ? "speaker.slash.fill" : "speaker.wave.2.fill"))
                        .foregroundStyle(control.muted ? Color.pink : Color.secondary)
                }.buttonStyle(.plain).disabled(!control.canSetVolume)
                CommittedSlider(value: control.volume, range: 0...1, label: "Volume de \(device.name)", identity: "\(device.id)-\(input)") { control.setVolume($0) }
                    .disabled(!control.canSetVolume).tint(.indigo)
                Text(control.canSetVolume ? "\(Int(control.volume * 100))%" : "Fixe").monospacedDigit().frame(width: compact ? 28 : 34, alignment: .trailing)
            }
            if !control.error.isEmpty { Text(control.error).foregroundStyle(.orange).font(.system(size: 9)) }
        }.font(.system(size: 11)).help(control.canSetVolume ? device.name : "Volume à régler directement sur cet appareil")
    }
}

struct IslandAudioMixer: View {
    @ObservedObject var music: MusicModel
    var compact = false
    @ObservedObject private var output = AudioModel.shared
    @ObservedObject private var microphone = AudioModel.microphone
    @ViewState private var input = false
    private var route: AudioModel { input ? microphone : output }
    var body: some View {
        HStack(alignment: .top, spacing: compact ? 8 : 16) {
            VStack(alignment: .leading, spacing: compact ? 4 : 6) {
                HStack(spacing: 8) {
                    Button { input = false } label: { Label("Sorties", systemImage: "speaker.wave.2.fill") }.foregroundStyle(input ? IslandGlass.secondaryText : Color.white)
                    Button { input = true } label: { Label("Micros", systemImage: "mic.fill") }.foregroundStyle(input ? Color.white : IslandGlass.secondaryText)
                    Spacer()
                    Button { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension")!) } label: { Image(systemName: "slider.horizontal.3") }.help("Réglages Son de macOS")
                }.buttonStyle(.plain).font(.system(size: 10, weight: .semibold))
                ScrollView {
                    VStack(spacing: 7) {
                        ForEach(route.outputs) { device in
                            AudioDeviceRow(device: device, active: device.id == route.selected, input: input, compact: compact) { route.select(device.id) }
                                .id("\(device.id)-\(input)")
                        }
                        if route.outputs.isEmpty { Text(input ? "Aucun micro connecté" : "Aucune sortie connectée").foregroundStyle(IslandGlass.secondaryText) }
                        if !route.error.isEmpty { Text(route.error).foregroundStyle(.orange) }
                    }
                }
            }.frame(maxWidth: .infinity)
            Divider()
            VStack(alignment: .leading, spacing: 7) {
                Text("APPLICATION").font(.system(size: 9, weight: .semibold)).foregroundStyle(IslandGlass.secondaryText)
                Label(music.source == "Music" ? "Apple Music" : music.source, systemImage: "music.note").font(.system(size: 12, weight: .medium))
                HStack(spacing: 6) {
                    Button { music.setVolume(music.volume > 0 ? 0 : 50) } label: { Image(systemName: music.volume > 0 ? "speaker.wave.2.fill" : "speaker.slash.fill") }.buttonStyle(.plain)
                    CommittedSlider(value: music.volume, range: 0...100, label: "Volume de \(music.source)", identity: music.source) { music.setVolume($0) }.tint(.indigo)
                    Text("\(Int(music.volume))%").font(.system(size: 10)).monospacedDigit().fixedSize()
                }.disabled(!music.connected)
                if !compact || !music.connected {
                    Text(music.connected ? "Volume du lecteur sélectionné" : "Ouvre le lecteur pour régler son volume")
                        .font(.system(size: 9)).foregroundStyle(IslandGlass.secondaryText)
                }
            }.frame(width: compact ? 114 : 190)
        }
    }
}
