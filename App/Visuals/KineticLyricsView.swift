import DuotoneCore
import SwiftUI
import UIKit

/// Immersive Apple-Music-grade synced lyrics view supporting verbatim word-by-word karaoke (YRC/TTML),
/// depth-of-field blur on inactive lines, translated subtitles, retry matching, and tap-to-seek.
struct KineticLyricsView: View {
    let lines: [LyricLine]
    var isLoading: Bool = false
    let currentTime: TimeInterval
    let accentColor: Color
    var onSeek: (TimeInterval) -> Void
    var onRetry: (() -> Void)? = nil

    private var activeIndex: Int? {
        LyricsParser.activeLineIndex(in: lines, at: currentTime)
    }

    private var hasVerbatim: Bool {
        lines.contains { !$0.words.isEmpty }
    }

    private var hasTranslation: Bool {
        lines.contains { ($0.translation?.isEmpty == false) }
    }

    var body: some View {
        if isLoading && lines.isEmpty {
            VStack(spacing: 14) {
                ProgressView()
                    .tint(DuotoneDesign.champagne)
                    .scaleEffect(1.1)
                Text("正在匹配全平台同步歌词与翻译...")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.68))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if lines.isEmpty {
            VStack(spacing: 14) {
                Image(systemName: "quote.opening")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(.white.opacity(0.35))
                Text("纯音乐或暂未匹配到同步歌词")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.62))
                if let onRetry {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onRetry()
                    } label: {
                        Label("重新跨平台匹配歌词", systemImage: "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DuotoneDesign.champagne)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .liquidGlassCapsule()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                // Subtle lyrics capability strip
                HStack(spacing: 8) {
                    if hasVerbatim {
                        badge("逐字同步")
                    }
                    if hasTranslation {
                        badge("双语翻译")
                    }
                    Spacer()
                    if let onRetry {
                        Button(action: onRetry) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.5))
                                .padding(6)
                                .background(Color.white.opacity(0.08), in: Circle())
                        }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 6)

                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 22) {
                            Spacer().frame(height: 28)
                            ForEach(lines) { line in
                                let isActive = line.id == activeIndex
                                let distance = abs((activeIndex ?? 0) - line.id)
                                lyricRow(line: line, isActive: isActive, distance: distance)
                                    .id(line.id)
                                    .onTapGesture {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        onSeek(line.startTime)
                                    }
                            }
                            Spacer().frame(height: 120)
                        }
                        .padding(.horizontal, 22)
                    }
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .white, location: 0.10),
                                .init(color: .white, location: 0.86),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .onChange(of: activeIndex) { _, newIdx in
                        guard let newIdx else { return }
                        withAnimation(.spring(response: 0.55, dampingFraction: 0.84)) {
                            proxy.scrollTo(newIdx, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(DuotoneDesign.champagne.opacity(0.85))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.white.opacity(0.08), in: Capsule())
    }

    @ViewBuilder
    private func lyricRow(line: LyricLine, isActive: Bool, distance: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if isActive && !line.words.isEmpty {
                verbatimText(words: line.words)
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                    .lineSpacing(4)
            } else {
                Text(line.text)
                    .font(.system(size: isActive ? 25 : 20, weight: isActive ? .bold : .semibold, design: .rounded))
                    .foregroundStyle(isActive ? .white : .white.opacity(max(0.22, 0.54 - Double(distance) * 0.08)))
                    .lineSpacing(4)
            }

            if let translation = line.translation, !translation.isEmpty {
                Text(translation)
                    .font(.system(size: isActive ? 15 : 13, weight: .medium))
                    .foregroundStyle(isActive ? DuotoneDesign.champagne.opacity(0.92) : .white.opacity(0.30))
            }
        }
        .scaleEffect(isActive ? 1.0 : 0.94, anchor: .leading)
        .blur(radius: isActive ? 0 : min(2.2, Double(distance) * 0.5))
        .shadow(color: isActive ? accentColor.opacity(0.50) : .clear, radius: 14, x: 0, y: 4)
        .animation(.easeOut(duration: 0.28), value: isActive)
    }

    private func verbatimText(words: [LyricWord]) -> Text {
        var composed = Text("")
        for word in words {
            let sung = currentTime >= word.startTime
            let piece = Text(word.text)
                .foregroundColor(sung ? .white : .white.opacity(0.38))
            composed = composed + piece
        }
        return composed
    }
}
