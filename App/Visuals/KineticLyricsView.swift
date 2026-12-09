import DuotoneCore
import SwiftUI
import UIKit

/// Immersive Apple-Music-grade synced lyrics view supporting verbatim word-by-word karaoke (YRC),
/// depth-of-field blur on inactive lines, translated subtitles, and tap-to-seek.
struct KineticLyricsView: View {
    let lines: [LyricLine]
    let currentTime: TimeInterval
    let accentColor: Color
    var onSeek: (TimeInterval) -> Void

    private var activeIndex: Int? {
        LyricsParser.activeLineIndex(in: lines, at: currentTime)
    }

    var body: some View {
        if lines.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "quote.opening")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(.white.opacity(0.35))
                Text("纯音乐或暂无同步歌词")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        Spacer().frame(height: 36)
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
                            .init(color: .white, location: 0.12),
                            .init(color: .white, location: 0.85),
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

    @ViewBuilder
    private func lyricRow(line: LyricLine, isActive: Bool, distance: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if isActive && !line.words.isEmpty {
                verbatimText(words: line.words)
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                    .lineSpacing(4)
            } else {
                Text(line.text)
                    .font(.system(size: isActive ? 25 : 21, weight: isActive ? .bold : .semibold, design: .rounded))
                    .foregroundStyle(isActive ? .white : .white.opacity(max(0.22, 0.52 - Double(distance) * 0.08)))
                    .lineSpacing(4)
            }

            if let translation = line.translation, !translation.isEmpty {
                Text(translation)
                    .font(.system(size: isActive ? 15 : 13, weight: .medium))
                    .foregroundStyle(isActive ? DuotoneDesign.champagne.opacity(0.88) : .white.opacity(0.28))
            }
        }
        .scaleEffect(isActive ? 1.0 : 0.94, anchor: .leading)
        .blur(radius: isActive ? 0 : min(2.4, Double(distance) * 0.55))
        .shadow(color: isActive ? accentColor.opacity(0.45) : .clear, radius: 14, x: 0, y: 4)
        .animation(.easeOut(duration: 0.3), value: isActive)
    }

    /// Renders karaoke word-by-word illumination for NetEase YRC lines.
    private func verbatimText(words: [LyricWord]) -> Text {
        var composed = Text("")
        for word in words {
            let sung = currentTime >= word.startTime
            let piece = Text(word.text)
                .foregroundColor(sung ? .white : .white.opacity(0.40))
            composed = composed + piece
        }
        return composed
    }
}
