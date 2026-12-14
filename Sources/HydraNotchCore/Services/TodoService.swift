import Combine
import Foundation
import UserNotifications

@MainActor
public final class TodoService: ObservableObject {
    @Published public var items: [TodoItem] = []

    private let persistence: PersistenceService
    private let filename = "todos.json"
    private var timer: Timer?
    public var onTaskDue: ((TodoItem) -> Void)?

    public init(persistence: PersistenceService) {
        self.persistence = persistence
        self.items = persistence.load([TodoItem].self, filename: filename) ?? []
    }

    public func startMonitoring() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 20.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkDueTasks()
            }
        }
    }

    public func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }

    public func add(title: String, dueHourMinute: String?) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let cleanDue = normalizedTime(dueHourMinute)
        items.insert(TodoItem(title: trimmed, dueHourMinute: cleanDue), at: 0)
        persist()
    }

    public func toggle(_ id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isDone.toggle()
        persist()
    }

    public func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        persist()
    }

    public func clearCompleted() {
        items.removeAll { $0.isDone }
        persist()
    }

    public func checkDueTasks(now: Date = Date()) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let currentHHMM = formatter.string(from: now)

        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let todayKey = dayFormatter.string(from: now)

        var changed = false
        for idx in items.indices {
            guard !items[idx].isDone,
                  let due = items[idx].dueHourMinute,
                  due == currentHHMM,
                  items[idx].notifiedTodayKey != todayKey else {
                continue
            }
            items[idx].notifiedTodayKey = todayKey
            changed = true
            fireReminder(for: items[idx])
        }
        if changed {
            persist()
        }
    }

    private func fireReminder(for item: TodoItem) {
        onTaskDue?(item)
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = "Pengingat To-Do"
        content.body = item.title
        content.sound = .default
        let req = UNNotificationRequest(identifier: "todo-\(item.id.uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    private func normalizedTime(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let parts = raw.split(separator: ":")
        guard parts.count == 2,
              let h = Int(parts[0]), let m = Int(parts[1]),
              (0...23).contains(h), (0...59).contains(m) else {
            return nil
        }
        return String(format: "%02d:%02d", h, m)
    }

    private func persist() {
        persistence.save(items, filename: filename)
    }
}
