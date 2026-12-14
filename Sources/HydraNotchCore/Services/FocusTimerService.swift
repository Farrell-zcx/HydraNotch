import AppKit
import Combine
import Foundation
import UserNotifications

@MainActor
public final class FocusTimerService: ObservableObject {
    @Published public var phase: FocusPhase = .focus
    @Published public var remainingSeconds: Int = 25 * 60
    @Published public var totalSeconds: Int = 25 * 60
    @Published public var isRunning: Bool = false
    @Published public var completedSessions: Int = 0

    public var focusMinutes: Int = 25
    public var shortBreakMinutes: Int = 5
    public var longBreakMinutes: Int = 15
    public var onPhaseFinished: ((FocusPhase) -> Void)?

    private var timer: Timer?

    public init(focusMinutes: Int = 25, shortBreakMinutes: Int = 5, longBreakMinutes: Int = 15) {
        self.focusMinutes = focusMinutes
        self.shortBreakMinutes = shortBreakMinutes
        self.longBreakMinutes = longBreakMinutes
        self.totalSeconds = focusMinutes * 60
        self.remainingSeconds = focusMinutes * 60
    }

    public func updateDurations(focus: Int, shortBreak: Int, longBreak: Int) {
        focusMinutes = max(1, focus)
        shortBreakMinutes = max(1, shortBreak)
        longBreakMinutes = max(1, longBreak)
        if !isRunning {
            applyPhaseDuration(phase)
        }
    }

    public func toggle() {
        isRunning ? pause() : start()
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.stepOneSecond()
            }
        }
    }

    public func pause() {
        isRunning = false
        timer?.invalidate()
        timer = nil
    }

    public func reset() {
        pause()
        applyPhaseDuration(phase)
    }

    public func selectPhase(_ newPhase: FocusPhase) {
        pause()
        phase = newPhase
        applyPhaseDuration(newPhase)
    }

    public func skipToNextPhase() {
        pause()
        advancePhase(countCompleted: false)
    }

    public func stepOneSecond() {
        guard isRunning else { return }
        if remainingSeconds > 1 {
            remainingSeconds -= 1
            return
        }
        remainingSeconds = 0
        pause()
        let finishedPhase = phase
        advancePhase(countCompleted: true)
        NSSound(named: "Glass")?.play()
        sendNotification(finished: finishedPhase)
        onPhaseFinished?(finishedPhase)
    }

    public var formattedRemaining: String {
        let mins = remainingSeconds / 60
        let secs = remainingSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    public var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        return 1.0 - (Double(remainingSeconds) / Double(totalSeconds))
    }

    private func advancePhase(countCompleted: Bool) {
        if phase == .focus {
            if countCompleted {
                completedSessions += 1
            }
            if completedSessions > 0 && completedSessions % 4 == 0 {
                phase = .longBreak
            } else {
                phase = .shortBreak
            }
        } else {
            phase = .focus
        }
        applyPhaseDuration(phase)
    }

    private func applyPhaseDuration(_ target: FocusPhase) {
        let mins: Int
        switch target {
        case .focus: mins = focusMinutes
        case .shortBreak: mins = shortBreakMinutes
        case .longBreak: mins = longBreakMinutes
        }
        totalSeconds = mins * 60
        remainingSeconds = mins * 60
    }

    private func sendNotification(finished: FocusPhase) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = finished == .focus ? "Sesi Fokus Selesai" : "Istirahat Selesai"
        content.body = finished == .focus
            ? "Waktunya rehat sejenak (\(phase.label))."
            : "Siap mulai sesi fokus berikutnya."
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
