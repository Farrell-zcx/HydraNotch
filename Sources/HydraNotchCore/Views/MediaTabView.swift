import SwiftUI

public struct MediaTabView: View {
    @ObservedObject public var media: MediaService
    public let settings: AppSettings
    public let tokens: HydraThemeTokens

    public init(media: MediaService, settings: AppSettings, tokens: HydraThemeTokens) {
        self.media = media
        self.settings = settings
        self.tokens = tokens
    }

    public var body: some View {
        let waveColor = settings.coloredWaveform ? tokens.accentText : tokens.textPrimary
        if media.track.title.isEmpty {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(tokens.surface)
                        .frame(width: 56, height: 56)
                    Image(systemName: "music.quarternote.3")
                        .font(.system(size: 22))
                        .foregroundColor(tokens.textSecondary)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Belum ada media yang diputar")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(tokens.textPrimary)
                    Text("Otomatis terhubung ke Zen, Brave, Safari, Spotify, Apple Music, dan sumber suara lainnya.")
                        .font(.system(size: 10.5))
                        .foregroundColor(tokens.textSecondary)
                        .lineLimit(2)
                }
                Spacer()
                Button {
                    media.refreshNow()
                } label: {
                    Text("Segarkan")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(tokens.accentFill)
                        .foregroundColor(tokens.accentForeground)
                        .cornerRadius(7)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(alignment: .center, spacing: 12) {
                // Left: Sleek Gliese-compact artwork + track info + custom pill scrubber + controls
                HStack(spacing: 12) {
                    artworkView

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(media.track.sourceName.isEmpty ? "Now Playing" : media.track.sourceName)
                                .font(.system(size: 9.5, weight: .semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(tokens.subtle)
                                .foregroundColor(tokens.accentText)
                                .cornerRadius(4)
                            if media.track.isPlaying {
                                MiniWaveformView(isPlaying: true, accentColor: waveColor)
                            }
                        }

                        Text(media.track.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(tokens.textPrimary)
                            .lineLimit(1)

                        Text(media.track.artist.isEmpty ? "Audio aktif" : media.track.artist)
                            .font(.system(size: 10.5))
                            .foregroundColor(tokens.textSecondary)
                            .lineLimit(1)

                        if media.track.durationSeconds > 1 {
                            HStack(spacing: 6) {
                                Text(formatTime(media.track.positionSeconds))
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundColor(tokens.textSecondary)
                                HydraSleekSlider(
                                    value: Binding(
                                        get: { min(media.track.positionSeconds, media.track.durationSeconds) },
                                        set: { media.seek(to: $0) }
                                    ),
                                    in: 0...max(1, media.track.durationSeconds),
                                    fillColor: tokens.accentFill,
                                    trackColor: tokens.subtle,
                                    height: 5,
                                    isEnabled: media.track.canSeek
                                )
                                Text(formatTime(media.track.durationSeconds))
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundColor(tokens.textSecondary)
                            }
                        }

                        HStack(spacing: 8) {
                            Button {
                                media.previousTrack()
                            } label: {
                                Image(systemName: "backward.fill")
                                    .font(.system(size: 11))
                                    .frame(width: 28, height: 24)
                                    .background(tokens.surface)
                                    .foregroundColor(tokens.textPrimary)
                                    .cornerRadius(6)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Sebelumnya")

                            Button {
                                media.togglePlayPause()
                            } label: {
                                Image(systemName: media.track.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 12))
                                    .frame(width: 38, height: 24)
                                    .background(tokens.accentFill)
                                    .foregroundColor(tokens.accentForeground)
                                    .cornerRadius(6)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(media.track.isPlaying ? "Jeda" : "Putar")

                            Button {
                                media.nextTrack()
                            } label: {
                                Image(systemName: "forward.fill")
                                    .font(.system(size: 11))
                                    .frame(width: 28, height: 24)
                                    .background(tokens.surface)
                                    .foregroundColor(tokens.textPrimary)
                                    .cornerRadius(6)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Berikutnya")
                        }
                    }
                }
                .frame(maxWidth: settings.showLyricsInMedia ? 330 : .infinity, alignment: .leading)

                if settings.showLyricsInMedia {
                    Divider().background(tokens.border)
                    lyricsPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    @ViewBuilder
    private var artworkView: some View {
        if let img = media.artworkImage {
            Image(nsImage: img)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 82, height: 82)
                .cornerRadius(11)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 11)
                    .fill(tokens.surface)
                    .frame(width: 82, height: 82)
                Image(systemName: "music.note")
                    .font(.system(size: 26))
                    .foregroundColor(tokens.textSecondary)
            }
        }
    }

    @ViewBuilder
    private var lyricsPane: some View {
        switch media.lyricsStatus {
        case .idle, .loading:
            VStack(spacing: 5) {
                ProgressView().controlSize(.small)
                Text("Memuat lirik...")
                    .font(.system(size: 10))
                    .foregroundColor(tokens.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .empty(let reason):
            VStack(spacing: 5) {
                Text(reason)
                    .font(.system(size: 10))
                    .foregroundColor(tokens.textSecondary)
                    .multilineTextAlignment(.center)
                Button("Cari Ulang") {
                    media.retryLyrics()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .error(let msg):
            VStack(spacing: 5) {
                Text(msg)
                    .font(.system(size: 10))
                    .foregroundColor(tokens.alertText)
                    .multilineTextAlignment(.center)
                Button("Coba Lagi") {
                    media.retryLyrics()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded:
            if !media.lyrics.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(media.lyrics.enumerated()), id: \.element.id) { idx, line in
                                let active = idx == media.activeLyricIndex
                                let highlightColor = (media.activeLyricIndex == nil) ? tokens.textPrimary : (active ? tokens.accentText : tokens.textSecondary)
                                Text(line.text)
                                    .font(.system(size: active ? 11.5 : 10, weight: active ? .semibold : .regular))
                                    .foregroundColor(highlightColor)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(idx)
                            }
                        }
                        .padding(6)
                    }
                    .background(tokens.surface)
                    .cornerRadius(8)
                    .onChange(of: media.activeLyricIndex) { _, newIdx in
                        if let idx = newIdx {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                proxy.scrollTo(idx, anchor: .center)
                            }
                        }
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(media.plainLyrics.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 10))
                                .foregroundColor(tokens.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(6)
                }
                .background(tokens.surface)
                .cornerRadius(8)
            }
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
