import SwiftUI

public struct HealthPrayerTabView: View {
    @ObservedObject public var health: RemindersHealthService
    public let settings: AppSettings
    public let tokens: HydraThemeTokens

    public init(health: RemindersHealthService, settings: AppSettings, tokens: HydraThemeTokens) {
        self.health = health
        self.settings = settings
        self.tokens = tokens
    }

    public var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Text(health.locationService.isDetecting ? "Sholat (Mendeteksi...)" : "Sholat (\(health.activeCityLabel))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(tokens.textPrimary)
                        .lineLimit(1)
                    if settings.prayerLocationMode == .auto {
                        Button {
                            health.refreshLocationNow()
                        } label: {
                            Image(systemName: health.locationService.isDetecting ? "arrow.triangle.2.circlepath" : "location.fill")
                                .font(.system(size: 9))
                                .foregroundColor(tokens.accentText)
                        }
                        .buttonStyle(.plain)
                        .disabled(health.locationService.isDetecting)
                        .help("Perbarui lokasi Mac (\(health.activeLocationSource))")
                        .accessibilityLabel("Perbarui lokasi Mac")
                    }
                    Spacer()
                    if let next = health.nextPrayer {
                        Text("\(next.name) \(health.nextPrayerCountdown)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundColor(tokens.accentText)
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                    ForEach(health.prayerSchedule) { entry in
                        let isNext = health.nextPrayer?.name == entry.name
                        VStack(spacing: 1) {
                            Text(entry.name)
                                .font(.system(size: 9))
                                .foregroundColor(isNext ? tokens.accentText : tokens.textSecondary)
                            Text(entry.formattedTime)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundColor(tokens.textPrimary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3)
                        .background(isNext ? tokens.accentFill.opacity(0.20) : tokens.surface)
                        .cornerRadius(6)
                    }
                }

                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: "drop").font(.system(size: 10)).foregroundColor(tokens.accentText)
                        Text("\(health.drinkSecondsRemaining / 60)m").font(.system(size: 10, design: .monospaced)).foregroundColor(tokens.textPrimary)
                        Button("Tes") {
                            health.triggerTestReminder(title: "Waktunya Minum", body: "Ambil segelas air putih.")
                        }.buttonStyle(.bordered).controlSize(.mini)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(tokens.surface)
                    .cornerRadius(6)

                    HStack(spacing: 4) {
                        Image(systemName: "figure.walk").font(.system(size: 10)).foregroundColor(tokens.accentText)
                        Text("\(health.moveSecondsRemaining / 60)m").font(.system(size: 10, design: .monospaced)).foregroundColor(tokens.textPrimary)
                        Button("Tes") {
                            health.triggerTestReminder(title: "Waktunya Gerak", body: "Regangkan badan sebentar.")
                        }.buttonStyle(.bordered).controlSize(.mini)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(tokens.surface)
                    .cornerRadius(6)
                }
            }
            .frame(maxWidth: .infinity)

            Divider().background(tokens.border)

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Screen Time")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(tokens.textPrimary)
                    Spacer()
                    Text(formatDuration(health.totalScreenTimeSeconds))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundColor(tokens.accentText)
                }

                if health.screenTimeToday.isEmpty {
                    Text("Pelacakan waktu layar dimulai. Data tersimpan lokal.")
                        .font(.system(size: 10))
                        .foregroundColor(tokens.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    let maxSeconds = max(1, health.screenTimeToday.first?.seconds ?? 1)
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(health.screenTimeToday.prefix(5)) { app in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(app.appName)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundColor(tokens.textPrimary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(formatDuration(app.seconds))
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundColor(tokens.textSecondary)
                                    }
                                    GeometryReader { geo in
                                        let ratio = CGFloat(app.seconds) / CGFloat(maxSeconds)
                                        ZStack(alignment: .leading) {
                                            RoundedRectangle(cornerRadius: 2).fill(tokens.subtle)
                                            RoundedRectangle(cornerRadius: 2).fill(tokens.accentFill).frame(width: max(3, geo.size.width * ratio))
                                        }
                                    }
                                    .frame(height: 4)
                                }
                                .padding(5)
                                .background(tokens.surface)
                                .cornerRadius(6)
                            }
                        }
                    }
                }
            }
            .frame(width: 195)
        }
    }

    private func formatDuration(_ totalSeconds: Int) -> String {
        let h = totalSeconds / 3600
        let m = (totalSeconds % 3600) / 60
        let s = totalSeconds % 60
        if h > 0 { return "\(h)j \(m)m" }
        if m > 0 { return "\(m)m \(s)d" }
        return "\(s)d"
    }
}
