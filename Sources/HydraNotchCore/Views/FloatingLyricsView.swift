import SwiftUI

public struct FloatingLyricsView: View {
    @ObservedObject public var appState: AppState
    @ObservedObject public var media: MediaService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let rowHeight: CGFloat = 19
    private let rowSpacing: CGFloat = 2

    public init(appState: AppState, media: MediaService) {
        self.appState = appState
        self.media = media
    }

    // Virtual lines list prepends an intro cue when synced lyrics haven't started yet (e.g. 0:22 intro)
    private var displayRows: [(text: String, isActiveHighlight: Bool)] {
        if !media.lyrics.isEmpty {
            var rows: [(String, Bool)] = []
            if media.activeLyricIndex == nil, let first = media.lyrics.first {
                rows.append(("Intro (\(formatTime(first.timeSeconds)))", true))
                for line in media.lyrics {
                    rows.append((line.text, false))
                }
                return rows
            }
            let current = media.activeLyricIndex ?? 0
            for (idx, line) in media.lyrics.enumerated() {
                rows.append((line.text, idx == current))
            }
            return rows
        }

        if !media.plainLyrics.isEmpty {
            let count = media.plainLyrics.count
            let idx: Int
            if media.track.durationSeconds > 5, count > 1 {
                let ratio = min(1.0, max(0.0, (media.track.positionSeconds + media.lyricsOffsetSeconds) / media.track.durationSeconds))
                idx = min(count - 1, Int(floor(ratio * Double(count))))
            } else {
                idx = Int(floor(max(0, media.track.positionSeconds) / 4.0)) % count
            }
            return media.plainLyrics.enumerated().map { ($0.element, $0.offset == idx) }
        }

        return []
    }

    private var activeRowIndex: Int {
        let rows = displayRows
        guard !rows.isEmpty else { return 0 }
        return rows.firstIndex(where: \.isActiveHighlight) ?? 0
    }

    public var body: some View {
        let tokens = HydraThemeTokens.forNotch(settings: appState.settings)
        let surfaceStyle = appState.settings.notchSurfaceStyle
        let waveColor = appState.settings.coloredWaveform ? tokens.accentText : tokens.textPrimary
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        HStack(spacing: 10) {
            ZStack {
                if let art = media.artworkImage {
                    Image(nsImage: art)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 28, height: 28)
                        .cornerRadius(7)
                } else {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(tokens.surface)
                        .frame(width: 28, height: 28)
                    MiniWaveformView(isPlaying: media.track.isPlaying, accentColor: waveColor)
                }
            }

            lyricsViewport(tokens: tokens)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            ZStack {
                switch surfaceStyle {
                case .pureBlack:
                    HydraColors.notchHardwareBlack
                case .obsidianGlass:
                    GlassBackdropView(material: .hudWindow, blendingMode: .behindWindow, isDark: true)
                    HydraColors.notchObsidian.opacity(0.76)
                case .frostedLight:
                    GlassBackdropView(material: .hudWindow, blendingMode: .behindWindow, isDark: false)
                    HydraColors.frostLight.opacity(0.84)
                }
            }
        )
        .clipShape(shape)
        .overlay(
            shape.stroke(
                LinearGradient(
                    colors: [
                        (surfaceStyle.isDark ? Color.white : Color.black).opacity(0.22),
                        (surfaceStyle.isDark ? Color.white : Color.black).opacity(0.06)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 1
            )
        )
        .preferredColorScheme(surfaceStyle.isDark ? .dark : .light)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func lyricsViewport(tokens: HydraThemeTokens) -> some View {
        let viewportHeight = rowHeight * 2 + rowSpacing // Strictly 2 vertical lines (40pt)
        let stride = rowHeight + rowSpacing

        switch media.lyricsStatus {
        case .idle, .loading:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Mencari lirik untuk \(media.track.title)...")
                    .font(.system(size: 11))
                    .foregroundColor(tokens.textSecondary)
                    .lineLimit(1)
            }
            .frame(height: viewportHeight, alignment: .center)

        case .empty(let reason), .error(let reason):
            Text(reason)
                .font(.system(size: 11))
                .foregroundColor(tokens.textSecondary)
                .lineLimit(2)
                .frame(height: viewportHeight, alignment: .center)

        case .loaded:
            let rows = displayRows
            if rows.isEmpty {
                Text("Lirik belum tersedia.")
                    .font(.system(size: 11))
                    .foregroundColor(tokens.textSecondary)
                    .frame(height: viewportHeight, alignment: .center)
            } else {
                let focusIdx = activeRowIndex
                // Pin Color.clear to exact 40pt height and overlay VStack at topLeading so y=0 never drifts
                Color.clear
                    .frame(height: viewportHeight)
                    .overlay(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: rowSpacing) {
                            ForEach(Array(rows.enumerated()), id: \.offset) { idx, row in
                                let isActive = (idx == focusIdx)
                                Text(row.text)
                                    .font(.system(size: isActive ? 12 : 10.5, weight: isActive ? .semibold : .regular))
                                    .foregroundColor(isActive ? tokens.textPrimary : tokens.textSecondary.opacity(0.75))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .frame(height: rowHeight, alignment: .leading)
                            }
                        }
                        .offset(y: -CGFloat(focusIdx) * stride)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.36), value: focusIdx)
                    }
                    .clipped()
            }
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
