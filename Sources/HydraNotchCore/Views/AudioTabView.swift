import AppKit
import SwiftUI

public struct AudioTabView: View {
    @ObservedObject public var mixer: AudioMixerService
    public let tokens: HydraThemeTokens

    public init(mixer: AudioMixerService, tokens: HydraThemeTokens) {
        self.mixer = mixer
        self.tokens = tokens
    }

    private var currentOutputName: String {
        mixer.outputDevices.first { $0.id == mixer.selectedOutputDeviceID }?.name ?? "Output"
    }

    private var currentOutputSymbol: String {
        mixer.outputDevices.first { $0.id == mixer.selectedOutputDeviceID }?.symbolName ?? "hifispeaker"
    }

    private var currentInputName: String {
        mixer.inputDevices.first { $0.id == mixer.selectedInputDeviceID }?.name ?? "Mic"
    }

    public var body: some View {
        VStack(spacing: 7) {
            // Compact top strip: quick Output/Input device switchers + Master/Mic mute without hogging space
            HStack(spacing: 8) {
                Menu {
                    ForEach(mixer.outputDevices) { dev in
                        Button {
                            mixer.selectOutputDevice(dev.id)
                        } label: {
                            HStack {
                                Text(dev.name)
                                if dev.id == mixer.selectedOutputDeviceID {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: currentOutputSymbol)
                            .font(.system(size: 10))
                            .foregroundColor(tokens.accentText)
                        Text(currentOutputName)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(tokens.textPrimary)
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8.5))
                            .foregroundColor(tokens.textSecondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(tokens.surface)
                    .cornerRadius(7)
                }
                .menuStyle(.borderlessButton)
                .frame(maxWidth: 195)
                .accessibilityLabel("Perangkat output")

                HStack(spacing: 5) {
                    Button {
                        mixer.toggleMute()
                    } label: {
                        Image(systemName: mixer.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 10.5))
                            .foregroundColor(mixer.isMuted ? HydraColors.amberAlert : tokens.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mute master Mac")

                    HydraSleekSlider(
                        value: Binding(get: { mixer.masterVolume }, set: { mixer.setMasterVolume($0) }),
                        in: 0...1,
                        fillColor: mixer.isMuted ? tokens.textSecondary.opacity(0.4) : tokens.textSecondary,
                        trackColor: tokens.subtle,
                        height: 4.5
                    )
                    .frame(width: 78)

                    Text("\(Int(round(mixer.masterVolume * 100)))%")
                        .font(.system(size: 9.5, design: .monospaced))
                        .monospacedDigit()
                        .foregroundColor(tokens.textSecondary)
                        .frame(width: 28, alignment: .trailing)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(tokens.surface)
                .cornerRadius(7)
                .help("Volume Master Mac")

                Spacer(minLength: 4)

                Menu {
                    ForEach(mixer.inputDevices) { dev in
                        Button {
                            mixer.selectInputDevice(dev.id)
                        } label: {
                            HStack {
                                Text(dev.name)
                                if dev.id == mixer.selectedInputDeviceID {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Button {
                            mixer.toggleInputMute()
                        } label: {
                            Image(systemName: mixer.isInputMuted ? "mic.slash.fill" : "mic.fill")
                                .font(.system(size: 10))
                                .foregroundColor(mixer.isInputMuted ? HydraColors.amberAlert : tokens.textSecondary)
                        }
                        .buttonStyle(.plain)
                        Text(currentInputName)
                            .font(.system(size: 10))
                            .foregroundColor(tokens.textSecondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .background(tokens.surface)
                    .cornerRadius(7)
                }
                .menuStyle(.borderlessButton)
                .frame(maxWidth: 165)

                Button {
                    mixer.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5))
                        .foregroundColor(tokens.textSecondary)
                        .frame(width: 24, height: 24)
                        .background(tokens.surface)
                        .cornerRadius(7)
                }
                .buttonStyle(.plain)
                .help("Segarkan daftar aplikasi audio")
                .accessibilityLabel("Segarkan daftar aplikasi audio")
            }

            if let err = mixer.tapErrorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundColor(HydraColors.amberAlert)
                    Text(err)
                        .font(.system(size: 10))
                        .foregroundColor(tokens.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    Button("Buka Privasi") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(HydraColors.amberAlert.opacity(0.16))
                .cornerRadius(7)
            }

            // Main area: Per-App Independent Volume Mixer (CoreAudio Process Tap)
            if mixer.appChannels.isEmpty {
                VStack(spacing: 4) {
                    Text("Belum ada aplikasi audio terbuka")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(tokens.textPrimary)
                    Text("Buka atau putar audio di Zen, Brave, Spotify, atau aplikasi lain untuk mengatur volume masing-masing tanpa mengubah volume Mac.")
                        .font(.system(size: 10))
                        .foregroundColor(tokens.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 16)
                .background(tokens.surface)
                .cornerRadius(9)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 6) {
                        ForEach(mixer.appChannels) { ch in
                            appChannelCard(ch)
                        }
                    }
                }
            }
        }
    }

    private func appChannelCard(_ ch: AppMixerChannel) -> some View {
        let pct = ch.isMuted ? 0 : Int(round(ch.volume * 100))
        return HStack(spacing: 8) {
            appIconView(bundleID: ch.bundleIdentifier, pid: ch.pid)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(ch.name)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(tokens.textPrimary)
                        .lineLimit(1)
                    if ch.isRunningOutput {
                        Circle()
                            .fill(tokens.accentFill)
                            .frame(width: 5, height: 5)
                    }
                    Spacer()
                    Button {
                        mixer.resetChannelVolume(bundleID: ch.bundleIdentifier)
                    } label: {
                        Text("\(pct)%")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundColor(ch.isTapActive ? tokens.accentText : tokens.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help("Klik untuk reset volume \(ch.name) ke 100%")
                }

                HStack(spacing: 6) {
                    Button {
                        mixer.toggleChannelMute(bundleID: ch.bundleIdentifier)
                    } label: {
                        Image(systemName: ch.isMuted || ch.volume <= 0.005 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 10.5))
                            .foregroundColor(ch.isMuted ? HydraColors.amberAlert : tokens.accentText)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ch.isMuted ? "Bunyikan \(ch.name)" : "Bisukan \(ch.name)")

                    HydraSleekSlider(
                        value: Binding(
                            get: { ch.isMuted ? 0.0 : ch.volume },
                            set: { mixer.setChannelVolume($0, bundleID: ch.bundleIdentifier) }
                        ),
                        in: 0...1,
                        fillColor: ch.isMuted ? tokens.textSecondary.opacity(0.4) : tokens.accentFill,
                        trackColor: tokens.subtle,
                        height: 6
                    )
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(tokens.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(ch.isTapActive ? tokens.accentText.opacity(0.45) : Color.clear, lineWidth: 1)
        )
        .cornerRadius(8)
    }

    @ViewBuilder
    private func appIconView(bundleID: String, pid: pid_t) -> some View {
        let app = NSRunningApplication(processIdentifier: pid)
            ?? NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        if let icon = app?.icon {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 24, height: 24)
                .cornerRadius(5)
        } else {
            Image(systemName: "app.fill")
                .font(.system(size: 15))
                .foregroundColor(tokens.accentText)
                .frame(width: 24, height: 24)
        }
    }
}
