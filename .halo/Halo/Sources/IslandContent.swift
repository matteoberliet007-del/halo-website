import SwiftUI

struct IslandMusicStrip: View {
    @ObservedObject var model: MusicModel
    let compact: Bool
    let short: Bool
    var dedicatedTransport = false

    var body: some View {
        GeometryReader { geo in
            let coverSize = max(0, min(geo.size.height, compact ? 56 : 112))
            let coverRadius: CGFloat = short ? 13 : 18
            HStack(spacing: compact ? 8 : 13) {
                AlbumCover(model: model, radius: coverRadius)
                    .frame(width: coverSize, height: coverSize)
                    .overlay { RoundedRectangle(cornerRadius: coverRadius, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.7) }
                    .shadow(color: .black.opacity(0.20), radius: 5, y: 3)
                    .overlay(alignment: .bottomTrailing) {
                        if dedicatedTransport {
                            Image(systemName: model.source == "Spotify" ? "waveform" : "music.note")
                                .font(.system(size: 9, weight: .semibold))
                                .frame(width: 19, height: 19)
                                .background(.black.opacity(0.73), in: Circle())
                                .padding(3)
                                .help(model.source == "Spotify" ? "Spotify" : "Apple Music")
                        }
                    }
                VStack(alignment: .leading, spacing: short || dedicatedTransport ? 2 : 5) {
                    if !compact && !short && !dedicatedTransport {
                        Label(model.source == "Spotify" ? "Spotify" : "Apple Music", systemImage: "waveform")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(IslandGlass.secondaryText)
                    }
                    Text(model.title)
                        .font(.system(size: short ? 13 : (compact || dedicatedTransport) ? 16 : 21, weight: .semibold))
                        .lineLimit(1)
                    Text(model.artist)
                        .font(.system(size: short || dedicatedTransport ? 10 : 12))
                        .foregroundStyle(IslandGlass.secondaryText)
                        .lineLimit(1)
                    if model.connected {
                        if dedicatedTransport { dockedTransport }
                        else { transport }
                    } else { Button("Connecter") { model.connect() }.controlSize(.small) }
                    if !short && !dedicatedTransport && !model.error.isEmpty {
                        Text(model.error).font(.caption2).foregroundStyle(.orange).lineLimit(1).help(model.error)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
        }
    }

    private var progressSlider: some View {
        CommittedSlider(value: model.position, range: 0...max(1, model.duration), label: "Position dans le morceau", identity: model.title + model.artist + String(model.duration)) {
            model.seek(to: $0)
        }
        .controlSize(.mini)
        .tint(.white)
        .disabled(!model.hasTrack)
    }

    private var playbackButtons: some View {
        HStack(spacing: compact ? 4 : 8) {
            playbackButton("backward.end.fill", help: "Piste précédente") { model.command("previous track") }
            playbackButton(model.playing ? "pause.fill" : "play.fill", help: model.playing ? "Pause" : "Lecture", primary: true) {
                model.command("playpause")
            }
            playbackButton("forward.end.fill", help: "Piste suivante") { model.command("next track") }
        }
    }

    private var transport: some View {
        HStack(spacing: compact ? 4 : 7) {
            playbackButtons
            progressSlider
            if !compact { Text(MusicTransport.time(model.position)).font(.system(size: 9, design: .monospaced)).foregroundStyle(IslandGlass.secondaryText) }
        }
    }

    private var dockedTransport: some View {
        VStack(spacing: 1) {
            progressSlider
            HStack {
                Text(MusicTransport.time(model.position))
                Spacer()
                Text(MusicTransport.time(model.duration))
            }
            .font(.system(size: 9, weight: .medium, design: .monospaced))
            .foregroundStyle(IslandGlass.secondaryText)
            playbackButtons.padding(.top, 1)
        }
    }

    private func playbackButton(_ symbol: String, help: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: primary ? 12 : 10, weight: .semibold))
                .frame(width: compact ? 20 : 26, height: short || dedicatedTransport ? 20 : 25)
                .background(primary ? .white.opacity(0.19) : .clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(IslandButtonStyle())
        .help(help)
        .accessibilityLabel(help)
    }
}

struct IslandAgenda: View {
    @ObservedObject var model: CalendarModel
    let compact: Bool
    let short: Bool
    let showWeek: Bool
    var dashboard = false

    var body: some View {
        let calendar = Calendar.autoupdatingCurrent
        let today = Date()
        let start = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }

        VStack(alignment: .leading, spacing: short ? 2 : 7) {
            if dashboard {
                dashboardWeek(today: today, days: days, calendar: calendar)
            } else if showWeek {
                HStack(spacing: compact ? 4 : 16) {
                    Text(today, format: .dateTime.month(.abbreviated))
                        .font(.system(size: short ? 12 : 17, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    ForEach(days, id: \.self) { date in
                        let current = calendar.isDate(date, inSameDayAs: today)
                        VStack(spacing: 0) {
                            if !short { Text(date, format: .dateTime.weekday(.narrow)).font(.system(size: 8)).foregroundStyle(IslandGlass.secondaryText) }
                            Text(date, format: .dateTime.day())
                                .font(.system(size: 10, weight: current ? .bold : .medium))
                                .monospacedDigit()
                                .foregroundStyle(current ? Color.black : IslandGlass.secondaryText)
                                .frame(width: 19, height: 19)
                                .background(current ? .white.opacity(0.87) : .white.opacity(0.07), in: Circle())
                        }
                    }
                }
                .accessibilityHidden(true)
            } else {
                Text(today, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
            }
            events(now: today)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func dashboardWeek(today: Date, days: [Date], calendar: Calendar) -> some View {
        HStack(spacing: 7) {
            VStack(alignment: .leading, spacing: 1) {
                Text(today, format: .dateTime.month(.abbreviated))
                    .font(.system(size: 16, weight: .semibold))
                Text(today, format: .dateTime.year())
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(IslandGlass.secondaryText)
            }
            .lineLimit(1)
            .frame(width: 42, alignment: .leading)
            HStack(spacing: 2) {
                ForEach(days, id: \.self) { date in
                    let current = calendar.isDate(date, inSameDayAs: today)
                    VStack(spacing: 3) {
                        Text(date, format: .dateTime.weekday(.narrow))
                            .font(.system(size: 8, weight: .medium))
                            .foregroundStyle(current ? Color.white : IslandGlass.secondaryText)
                        Text(date, format: .dateTime.day())
                            .font(.system(size: 11, weight: current ? .bold : .medium))
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(current ? .white.opacity(0.22) : .white.opacity(0.045),
                                in: Capsule())
                }
            }
        }
        .accessibilityLabel(today.formatted(date: .complete, time: .omitted))
    }

    @ViewBuilder private func events(now: Date) -> some View {
        if !model.connected {
            Button("Connecter Calendrier") { model.connect() }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(IslandGlass.secondaryText)
                .lineLimit(2)
        } else if model.entries.isEmpty {
            Text("Rien de prévu").font(.caption).foregroundStyle(IslandGlass.secondaryText)
        } else if let next = model.entries.first(where: { $0.date >= now }) ?? model.entries.first {
            let following = Array(model.entries.filter { $0.id != next.id && $0.date >= now }.prefix(4))
            if compact || following.isEmpty {
                eventCard(next, label: next.date >= now ? "Prochain événement" : "En cours")
                    .frame(maxWidth: .infinity)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 7) {
                        eventCard(next, label: next.date >= now ? "Prochain événement" : "En cours")
                            .frame(width: 205)
                        ForEach(following) { event in
                            eventCard(event).frame(width: 160)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func eventCard(_ event: CalendarEntry, label: String? = nil) -> some View {
        Button { model.open(event) } label: {
            HStack(spacing: 6) {
                if showWeek {
                    Text(event.date, format: .dateTime.day())
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .frame(width: 26, height: 26)
                        .background {
                            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                            ZStack {
                                shape.fill(Color(white: 0.13))
                                shape.fill(event.color.opacity(0.35))
                            }
                        }
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 1) {
                    if let label {
                        Text(label).font(.system(size: 8, weight: .semibold)).foregroundStyle(IslandGlass.secondaryText).lineLimit(1)
                    }
                    Text(event.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.white).lineLimit(1)
                    if event.allDay { Text("Toute la journée").font(.system(size: 9)).foregroundStyle(IslandGlass.secondaryText) }
                    else { Text(event.date, format: .dateTime.weekday(.abbreviated).hour().minute()).font(.system(size: 9)).foregroundStyle(IslandGlass.secondaryText).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, short ? 2 : 5)
            .background {
                let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
                ZStack {
                    shape.fill(Color(white: 0.095))
                    shape.fill(event.color.opacity(0.30))
                    shape.strokeBorder(event.color.opacity(0.55), lineWidth: 0.6)
                }
            }
        }
        .buttonStyle(.plain)
        .help(event.title)
    }
}

struct IslandTimer: Identifiable {
    let id = UUID()
    let model: FocusModel
}

final class IslandTimers: ObservableObject {
    @Published private(set) var sessions: [IslandTimer] = []

    func start(minutes: Int) {
        guard (1...180).contains(minutes) else { return }
        let model = FocusModel()
        model.minutes = minutes
        model.reset()
        model.toggle()
        sessions.insert(IslandTimer(model: model), at: 0)
    }

    func remove(_ id: UUID) {
        sessions.removeAll { $0.id == id }
    }
}

struct IslandTimerPanel: View {
    @ObservedObject var timers: IslandTimers
    let widgets: [WidgetRuntime]
    let compact: Bool
    @ViewState private var minutes = 25

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 6) {
            HStack(spacing: 9) {
                if !compact {
                    ForEach([5, 15, 25], id: \.self) { preset in
                        Button("\(preset) min") { minutes = preset }.buttonStyle(.bordered)
                    }
                    Spacer(minLength: 0)
                }
                Stepper(value: $minutes, in: 1...180) {
                    Text("\(minutes) min").monospacedDigit().fixedSize()
                }
                .fixedSize()
                Button { timers.start(minutes: minutes) } label: { Label("Démarrer", systemImage: "plus") }
                    .buttonStyle(.borderedProminent).tint(.indigo)
                if compact { Spacer(minLength: 0) }
            }
            .controlSize(.small)
            .font(.system(size: 11, weight: .medium))
            if timers.sessions.isEmpty && widgets.isEmpty {
                Text("Aucun minuteur en cours").font(.caption).foregroundStyle(IslandGlass.secondaryText)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(timers.sessions) { timer in
                            IslandTimerRow(model: timer.model, name: "Minuteur", compact: compact) { timers.remove(timer.id) }
                        }
                        ForEach(widgets) { widget in
                            IslandTimerRow(model: widget.focus, name: "Focus", compact: compact, stop: widget.focus.reset)
                        }
                    }
                }
            }
        }
    }
}

struct IslandTimerRow: View {
    @ObservedObject var model: FocusModel
    let name: String
    let compact: Bool
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().stroke(.white.opacity(0.14), lineWidth: 3)
                Circle().trim(from: 0, to: max(0, min(1, model.progress)))
                    .stroke(.purple, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: model.completed ? "checkmark" : "timer").font(.system(size: 9, weight: .medium))
            }
            .frame(width: compact ? 20 : 25, height: compact ? 20 : 25)
            Text(model.display).font(.system(size: compact ? 15 : 21, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(model.completed ? "Terminé" : "\(name) · \(model.minutes) min")
                .font(.system(size: 10))
                .foregroundStyle(IslandGlass.secondaryText)
                .lineLimit(1)
            ProgressView(value: 1 - max(0, min(1, model.progress)))
                .progressViewStyle(.linear)
                .tint(model.completed ? .green : .purple)
                .frame(minWidth: 42, maxWidth: compact ? 100 : 220)
                .accessibilityLabel("Temps restant")
            Spacer(minLength: 0)
            Button { model.toggle() } label: { Image(systemName: model.running ? "pause.fill" : "play.fill") }
                .help(model.running ? "Mettre en pause" : "Relancer le minuteur")
            Button(action: stop) { Image(systemName: "stop.fill") }.help("Arrêter le minuteur")
        }
        .buttonStyle(.borderless)
        .font(.system(size: 10, weight: .medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}
