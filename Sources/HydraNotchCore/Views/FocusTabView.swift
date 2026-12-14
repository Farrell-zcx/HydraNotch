import SwiftUI

public struct FocusTabView: View {
    @ObservedObject public var focus: FocusTimerService
    public let tokens: HydraThemeTokens

    public init(focus: FocusTimerService, tokens: HydraThemeTokens) {
        self.focus = focus
        self.tokens = tokens
    }

    public var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(tokens.subtle, lineWidth: 7)
                    .frame(width: 96, height: 96)
                Circle()
                    .trim(from: 0, to: CGFloat(min(1.0, max(0.0, focus.progress))))
                    .stroke(tokens.accentFill, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 96, height: 96)
                VStack(spacing: 2) {
                    Text(focus.phase.label)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(tokens.accentText)
                    Text(focus.formattedRemaining)
                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundColor(tokens.textPrimary)
                    Text("Sesi: \(focus.completedSessions)")
                        .font(.system(size: 9))
                        .foregroundColor(tokens.textSecondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    phaseButton(.focus)
                    phaseButton(.shortBreak)
                    phaseButton(.longBreak)
                }

                HStack(spacing: 7) {
                    Button {
                        focus.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: focus.isRunning ? "pause.fill" : "play.fill")
                            Text(focus.isRunning ? "Jeda" : "Mulai")
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(tokens.accentFill)
                        .foregroundColor(tokens.accentForeground)
                        .cornerRadius(7)
                    }
                    .buttonStyle(.plain)

                    Button("Reset") { focus.reset() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                    Button("Lewati") { focus.skipToNextPhase() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }

                Text("Sisa waktu tampil otomatis di sayap kanan notch.")
                    .font(.system(size: 10))
                    .foregroundColor(tokens.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func phaseButton(_ target: FocusPhase) -> some View {
        let active = focus.phase == target
        return Button {
            focus.selectPhase(target)
        } label: {
            Text(target.label)
                .font(.system(size: 10, weight: active ? .semibold : .regular))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(active ? tokens.accentFill.opacity(0.22) : tokens.surface)
                .foregroundColor(active ? tokens.accentText : tokens.textSecondary)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(active ? tokens.accentText : tokens.border, lineWidth: 1)
                )
                .cornerRadius(6)
        }
        .buttonStyle(.plain)
    }
}
