import DuotoneCore
import DuotoneShaders
import SwiftUI
import UIKit

/// Authentic MineRadio open center stage:
/// - `.particleStage`: 100% open pitch-black 3D space showcasing the 14,400-particle Metal album cover
///   (drag anywhere to orbit 3D particles!) with whisper-clean floating live lyrics at the bottom edge.
/// - `.lyricsStage`: Full-bleed MineRadio 3D spatial verbatim lyrics floating in deep dark space.
/// - `.vinylAtelier`: Minimalist matte obsidian vinyl deck suspended in pure dark space.
struct VisualStageCenterpiece: View {
    let track: UnifiedTrack?
    let artwork: UIImage?
    let isPlaying: Bool
    let stageMode: VisualStageMode
    let spectrum: AudioSpectrumFrame
    let accentColor: Color
    let availableSize: CGSize
    let lyrics: [LyricLine]
    let isLoadingLyrics: Bool
    var spatial3DLyrics: Bool = true
    let currentTime: TimeInterval
    var onSeek: (TimeInterval) -> Void
    var onSkipNext: () -> Void
    var onSkipPrevious: () -> Void
    var onTapLyrics: () -> Void
    var onRetryLyrics: () -> Void

    @ObservedObject private var tilt = GlassTiltMotion.shared

    private var activeLyricLine: LyricLine? {
        guard let idx = LyricsParser.activeLineIndex(in: lyrics, at: currentTime),
              idx < lyrics.count else { return nil }
        return lyrics[idx]
    }

    var body: some View {
        Group {
            switch stageMode {
            case .particleStage:
                // Open transparent window over the 14,400-point 3D Metal Cover Particle Cloud!
                // Touch gestures pass directly through to MetalStageView for 3D orbit & particle repulsion.
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                        .allowsHitTesting(false)

                    if availableSize.height >= 160 {
                        floatingMineRadioLyric
                            .padding(.bottom, 10)
                    }
                }
                .transition(.opacity)

            case .lyricsStage:
                KineticLyricsView(
                    lines: lyrics,
                    isLoading: isLoadingLyrics,
                    currentTime: currentTime,
                    accentColor: DuotoneDesign.cyanAccent,
                    spatial3D: spatial3DLyrics,
                    onSeek: onSeek,
                    onRetry: onRetryLyrics
                )
                .transition(.opacity)

            case .vinylAtelier:
                VStack(spacing: 8) {
                    VinylAtelierView(
                        artwork: artwork,
                        isPlaying: isPlaying,
                        spectrum: spectrum,
                        accentColor: DuotoneDesign.cyanAccent,
                        availableSize: CGSize(
                            width: availableSize.width,
                            height: max(120, availableSize.height - (availableSize.height >= 240 ? 64 : 0))
                        )
                    )
                    .rotation3DEffect(.degrees(tilt.tiltX * 6.5), axis: (x: 0, y: 1, z: 0), perspective: 0.65)
                    .rotation3DEffect(.degrees(-tilt.tiltY * 5.0), axis: (x: 1, y: 0, z: 0), perspective: 0.65)

                    if availableSize.height >= 240 {
                        floatingMineRadioLyric
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .frame(width: availableSize.width, height: availableSize.height)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: stageMode)
    }

    /// Pure frameless MineRadio floating subtitle hovering quietly in dark space above the player bar.
    private var floatingMineRadioLyric: some View {
        Button(action: onTapLyrics) {
            VStack(spacing: 4) {
                if let active = activeLyricLine {
                    Text(active.text)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(DuotoneDesign.ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .shadow(color: DuotoneDesign.cyanAccent.opacity(0.32), radius: 10)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))

                    if let trans = active.translation, !trans.isEmpty {
                        Text(trans)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(DuotoneDesign.champagne.opacity(0.86))
                            .lineLimit(1)
                    }
                } else if isLoadingLyrics {
                    Text("正在同步全平台歌词...")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DuotoneDesign.muted)
                } else if track != nil {
                    Text("拖动画面可 3D 旋转封面粒子 · 轻点查看歌词")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(DuotoneDesign.muted.opacity(0.75))
                } else {
                    Text("PRIVATE VISUAL RADIO · 拖动画布探索 3D 粒子")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(DuotoneDesign.muted.opacity(0.65))
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.25), value: activeLyricLine?.id)
    }
}
