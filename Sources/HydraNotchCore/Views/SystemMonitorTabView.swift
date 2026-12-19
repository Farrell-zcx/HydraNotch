import AppKit
import SwiftUI

public struct SystemMonitorTabView: View {
    @ObservedObject public var monitor: SystemAgentMonitorService
    public let settings: AppSettings
    public let tokens: HydraThemeTokens

    @State private var copiedFeedback: String?

    public init(monitor: SystemAgentMonitorService, settings: AppSettings, tokens: HydraThemeTokens) {
        self.monitor = monitor
        self.settings = settings
        self.tokens = tokens
    }

    public var body: some View {
        HStack(spacing: 10) {
            // Left column: Compact Apple Silicon metrics + Task Log Watchdog
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    metricPill(
                        title: "CPU",
                        value: String(format: "%.0f%%", monitor.metrics.cpuPercent),
                        accent: monitor.metrics.cpuPercent >= 80 ? HydraColors.amberAlert : tokens.accentText
                    )
                    metricPill(
                        title: "RAM",
                        value: String(format: "%.1f/%.0fG", monitor.metrics.memoryUsedGB, monitor.metrics.memoryTotalGB),
                        accent: memoryAccentColor
                    )
                    metricPill(
                        title: "Termal",
                        value: thermalDisplayText,
                        accent: thermalAccentColor
                    )
                }

                // Task Log Guard section
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Image(systemName: monitor.activeUnacknowledgedAlerts.isEmpty ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundColor(monitor.activeUnacknowledgedAlerts.isEmpty ? HydraColors.jadeBright : HydraColors.amberAlert)
                        Text("Guard task-*.log (>\(settings.taskLogWarningMB) MB)")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(tokens.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        if let fb = copiedFeedback {
                            Text(fb)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(tokens.accentText)
                                .lineLimit(1)
                        }
                    }

                    if !settings.taskLogGuardEnabled {
                        Text("Pemantauan task-*.log dimatikan di Settings.")
                            .font(.system(size: 10))
                            .foregroundColor(tokens.textSecondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    } else if monitor.activeUnacknowledgedAlerts.isEmpty {
                        Text("Semua log agent (.gemini & orca) aman dan terkendali.")
                            .font(.system(size: 10))
                            .foregroundColor(tokens.textSecondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(monitor.activeUnacknowledgedAlerts.prefix(4)) { alert in
                                    taskLogAlertRow(alert)
                                }
                            }
                        }
                    }
                }
                .padding(7)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(tokens.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(monitor.activeUnacknowledgedAlerts.isEmpty ? Color.clear : HydraColors.amberAlert.opacity(0.55), lineWidth: 1)
                )
                .cornerRadius(8)
            }
            .frame(width: 292)

            Divider().background(tokens.border)

            // Right column: Active CLI & Local Dev Server Processes
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text("Agent & Dev Server (\(monitor.activeProcesses.count))")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(tokens.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        monitor.refreshDetailsNow()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 9.5))
                            .foregroundColor(tokens.textSecondary)
                            .frame(width: 20, height: 20)
                            .background(tokens.surface)
                            .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .help("Segarkan metrik sistem & proses aktif")
                }

                if monitor.activeProcesses.isEmpty {
                    VStack(spacing: 4) {
                        Text("Tidak ada proses dev/agent terdeteksi")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(tokens.textPrimary)
                        Text("Memantau agy, node/vite/next, uvicorn, swift, cargo secara on-demand.")
                            .font(.system(size: 9.5))
                            .foregroundColor(tokens.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 8)
                    .background(tokens.surface)
                    .cornerRadius(8)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(monitor.activeProcesses.prefix(8)) { proc in
                                HStack(spacing: 6) {
                                    Text(proc.category.label)
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(categoryColor(proc.category).opacity(0.20))
                                        .foregroundColor(categoryColor(proc.category))
                                        .cornerRadius(4)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(proc.displayName)
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundColor(tokens.textPrimary)
                                            .lineLimit(1)
                                        Text("PID \(proc.pid) - \(proc.commandSummary)")
                                            .font(.system(size: 8.5, design: .monospaced))
                                            .foregroundColor(tokens.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    Text(String(format: "%.0fM", proc.memoryMB))
                                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundColor(tokens.textSecondary)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 5)
                                .background(tokens.surface)
                                .cornerRadius(7)
                                .help(proc.commandSummary)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func metricPill(title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 8.5, weight: .medium))
                .foregroundColor(tokens.textSecondary)
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tokens.surface)
        .cornerRadius(7)
    }

    private func taskLogAlertRow(_ alert: TaskLogAlertItem) -> some View {
        HStack(spacing: 5) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(alert.filename) (\(String(format: "%.1f MB", alert.sizeMB)))")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(alert.severity == .critical ? HydraColors.crimsonAlert : HydraColors.amberAlert)
                    .lineLimit(1)
                Text(alert.sessionLabel)
                    .font(.system(size: 8.5))
                    .foregroundColor(tokens.textSecondary)
                    .lineLimit(1)
            }
            .help(alert.path)

            Spacer(minLength: 2)

            Button {
                monitor.revealInFinder(path: alert.path)
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 9.5))
                    .foregroundColor(tokens.textPrimary)
                    .frame(width: 20, height: 18)
                    .background(tokens.subtle)
                    .cornerRadius(4)
            }
            .buttonStyle(.plain)
            .help("Buka lokasi file di Finder")

            Button {
                _ = monitor.copyTruncateCommand(for: alert)
                copiedFeedback = "Perintah disalin"
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    copiedFeedback = nil
                }
            } label: {
                Image(systemName: "terminal")
                    .font(.system(size: 9.5))
                    .foregroundColor(tokens.accentText)
                    .frame(width: 20, height: 18)
                    .background(tokens.subtle)
                    .cornerRadius(4)
            }
            .buttonStyle(.plain)
            .help("Salin perintah aman: \(alert.safeTruncateCommand)")

            Button {
                monitor.dismissAlert(path: alert.path)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5))
                    .foregroundColor(tokens.textSecondary)
                    .frame(width: 16, height: 18)
            }
            .buttonStyle(.plain)
            .help("Abaikan peringatan ini")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(tokens.subtle.opacity(0.6))
        .cornerRadius(6)
    }

    private var thermalDisplayText: String {
        let base = monitor.metrics.thermalLevel.label
        if settings.showBatteryTempInMonitor, let temp = monitor.metrics.batteryTempCelsius {
            return String(format: "%@ %.0f°C", base, temp)
        }
        return base
    }

    private var thermalAccentColor: Color {
        switch monitor.metrics.thermalLevel {
        case .nominal: return HydraColors.jadeBright
        case .fair: return tokens.accentText
        case .serious: return HydraColors.amberAlert
        case .critical: return HydraColors.crimsonAlert
        }
    }

    private var memoryAccentColor: Color {
        switch monitor.metrics.memoryPressure {
        case .normal: return tokens.accentText
        case .warn: return HydraColors.amberAlert
        case .critical: return HydraColors.crimsonAlert
        }
    }

    private func categoryColor(_ category: MonitoredProcessCategory) -> Color {
        switch category {
        case .agent: return HydraColors.skyBright
        case .devServer: return HydraColors.jadeBright
        case .toolchain: return HydraColors.amberBright
        }
    }
}
