import SwiftUI
import AppKit
import EventKit

struct ReminderEntry: Identifiable { let id: String; let title: String; let due: Date?; let priority: Int }
final class RemindersModel: ObservableObject {
    static let shared = RemindersModel()
    @Published var entries: [ReminderEntry] = []
    @Published var connected = false
    @Published var error = ""
    private let store = EKEventStore()
    private var observer: NSObjectProtocol?
    private var generation = 0
    init() {
        connected = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
        if connected { refresh() }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in self?.refresh() }
    }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    func connect() {
        store.requestFullAccessToReminders { [weak self] granted, failure in DispatchQueue.main.async {
            guard let self else { return }; self.connected = granted
            self.error = granted ? "" : "Autorise Rappels dans Confidentialité et sécurité."
            if granted { self.refresh() }
        } }
    }
    func refresh() {
        generation += 1; let token = generation
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { connected = false; entries = []; return }
        connected = true
        store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)) { [weak self] reminders in
            let items = (reminders ?? []).map { ReminderEntry(id: $0.calendarItemIdentifier, title: $0.title ?? "Rappel", due: $0.dueDateComponents.flatMap { Calendar.current.date(from: $0) }, priority: $0.priority) }.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
            DispatchQueue.main.async { guard let self, token == self.generation else { return }; self.entries = items }
        }
    }
    func complete(_ id: String) {
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { error = "Ce rappel n’est plus disponible."; refresh(); return }
        do { reminder.isCompleted = true; try store.save(reminder, commit: true); error = ""; refresh() }
        catch { self.error = error.localizedDescription }
    }
    func open() { if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") { NSWorkspace.shared.openApplication(at: url, configuration: .init()) } }
}
struct RemindersWidget: View {
    @ObservedObject var model = RemindersModel.shared
    let format: WidgetFormat
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { WidgetLabel(title: "RAPPELS", icon: "checklist"); Spacer(); Button { model.open() } label: { Image(systemName: "arrow.up.right") }.buttonStyle(.plain).help("Ouvrir Rappels") }
            if !model.connected { Text("Une chose à la fois.").font(.headline); Button("Connecter Rappels") { model.connect() } }
            else if model.entries.isEmpty { Text("Tout est fait.").font(.title2); Spacer() }
            else { ForEach(model.entries.prefix(format == .large ? 6 : 2)) { item in
                HStack(alignment: .top) {
                    Button { model.complete(item.id) } label: { Image(systemName: "circle").foregroundStyle(.orange) }.buttonStyle(.plain).help("Marquer ce rappel comme terminé")
                    VStack(alignment: .leading, spacing: 3) { Text(item.title).font(.system(size: 12, weight: .medium)).lineLimit(2); if let due = item.due { Text(due, format: .dateTime.day().month().hour().minute()).font(.system(size: 10)).foregroundStyle(.secondary) } }; Spacer()
                }
            }; Spacer(minLength: 0) }
            if !model.error.isEmpty { Text(model.error).font(.caption2).foregroundStyle(.orange).lineLimit(2) }
        }.padding(18)
    }
}
struct NoteEntry: Identifiable { let id: String; let title: String; let text: String }
final class NotesModel: ObservableObject {
    static let shared = NotesModel()
    @Published var entries: [NoteEntry] = []
    @Published var error = ""
    @Published var connected = false
    @Published var loading = false
    @Published var selected = ""
    private let queue = DispatchQueue(label: "halo.notes", qos: .utility)
    var note: NoteEntry? { entries.first(where: { $0.id == selected }) ?? entries.first }
    func refresh() {
        guard !loading else { return }; loading = true
        queue.async {
            let script = """
            with timeout of 10 seconds
            tell application "Notes"
                set items to {}
                set total to count of notes
                if total > 20 then set total to 20
                repeat with i from 1 to total
                    set n to note i
                    try
                        if not (password protected of n) then set end of items to {id of n, name of n, plaintext of n}
                    end try
                end repeat
                return items
            end tell
            end timeout
            """
            var error: NSDictionary?
            let result = NSAppleScript(source: script)?.executeAndReturnError(&error)
            let failure = error?[NSAppleScript.errorMessage] as? String
            var notes: [NoteEntry] = []
            if let result, result.numberOfItems > 0 { for i in 1...result.numberOfItems { if let item = result.atIndex(i), item.numberOfItems == 3 { notes.append(NoteEntry(id: item.atIndex(1)?.stringValue ?? "", title: item.atIndex(2)?.stringValue ?? "Note", text: String((item.atIndex(3)?.stringValue ?? "").prefix(4000)))) } } }
            DispatchQueue.main.async { self.loading = false; self.connected = failure == nil; self.error = failure ?? ""; self.entries = notes; if !notes.contains(where: { $0.id == self.selected }) { self.selected = notes.first?.id ?? "" } }
        }
    }
    func open() { if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Notes") { NSWorkspace.shared.openApplication(at: url, configuration: .init()) } }
}
struct NotesWidget: View {
    @ObservedObject var model = NotesModel.shared
    let format: WidgetFormat
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { WidgetLabel(title: "NOTES", icon: "note.text"); Spacer(); Button { model.refresh() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.plain).disabled(model.loading).help("Actualiser depuis Notes") }
            if let note = model.note {
                Text(note.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(note.text).font(.system(size: 11)).lineLimit(format == .large ? 12 : 3).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                HStack { Picker("Note", selection: $model.selected) { ForEach(model.entries) { Text($0.title).tag($0.id) } }.labelsHidden(); Button("Ouvrir Notes") { model.open() }.controlSize(.small) }
            } else { Text("Tes notes Apple.").font(.headline); Button(model.loading ? "Lecture…" : "Connecter Notes") { model.refresh() }.disabled(model.loading); Spacer() }
            if !model.error.isEmpty { Text("Accès Notes indisponible. Vérifie Automatisation.").font(.caption2).foregroundStyle(.orange).help(model.error) }
        }.padding(18)
    }
}
