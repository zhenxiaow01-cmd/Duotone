import DuotoneCore
import DuotoneShaders
import SwiftUI
import UIKit

/// Authentic MineRadio open center stage with zero particle-text overlap:
/// - `.particleStage`: Open 3D Metal stage (14,400-point Cover Relief / Sonic Topography / 3D Planet /
///   Vinyl Vortex / Star River / Ink Ripple) with clean bottom-anchored live lyrics only (never overlapping artwork!).
/// - `.lyricsStage`: Full-bleed MineRadio 3D spatial verbatim lyrics floating in pitch-black space.
/// - `.vinylAtelier`: Minimalist obsidian Hi-Fi vinyl deck suspended in deep dark space.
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
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                        .allowsHitTesting(false)

                    if activeLyricLine != nil || isLoadingLyrics {
                        floatingMineRadioLyric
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
                .simultaneousGesture(
                    DragGesture(minimumDistance: 56)
                        .onEnded { value in
                            if abs(value.translation.width) > abs(value.translation.height) * 1.4 {
                                if value.translation.width < -56 {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    onSkipNext()
                                } else if value.translation.width > 56 {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    onSkipPrevious()
                                }
                            }
                        }
                )
                .transition(.opacity)

            case .vinylAtelier:
                VStack(spacing: 6) {
                    VinylAtelierView(
                        artwork: artwork,
                        isPlaying: isPlaying,
                        spectrum: spectrum,
                        accentColor: DuotoneDesign.cyanAccent,
                        availableSize: CGSize(
                            width: availableSize.width,
                            height: max(120, availableSize.height - (activeLyricLine != nil && availableSize.height >= 240 ? 58 : 0))
                        )
                    )
                    .rotation3DEffect(.degrees(tilt.tiltX * 6.5), axis: (x: 0, y: 1, z: 0), perspective: 0.65)
                    .rotation3DEffect(.degrees(-tilt.tiltY * 5.0), axis: (x: 1, y: 0, z: 0), perspective: 0.65)

                    if activeLyricLine != nil && availableSize.height >= 240 {
                        floatingMineRadioLyric
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 48)
                        .onEnded { value in
                            if abs(value.translation.width) > abs(value.translation.height) * 1.3 {
                                if value.translation.width < -48 {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    onSkipNext()
                                } else if value.translation.width > 48 {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    onSkipPrevious()
                                }
                            }
                        }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .frame(width: availableSize.width, height: availableSize.height)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: stageMode)
    }

    /// Crisp bottom-scrimmed live bilingual lyric (never overlaps the 3D portrait!).
    private var floatingMineRadioLyric: some View {
        Button(action: onTapLyrics) {
            VStack(spacing: 3) {
                if let active = activeLyricLine {
                    Text(active.text)
                        .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(DuotoneDesign.ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .shadow(color: .black.opacity(0.85), radius: 6, y: 2)
                        .shadow(color: DuotoneDesign.cyanAccent.opacity(0.28), radius: 10)

                    if let trans = active.translation, !trans.isEmpty {
                        Text(trans)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(DuotoneDesign.champagne.opacity(0.9))
                            .lineLimit(1)
                            .shadow(color: .black.opacity(0.85), radius: 4, y: 1)
                    }
                } else if isLoadingLyrics {
                    Text("正在匹配全平台同步歌词...")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DuotoneDesign.muted)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .background(
                LinearGradient(
                    colors: [.clear, DuotoneDesign.obsidian.opacity(0.72), DuotoneDesign.obsidian.opacity(0.85)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.25), value: activeLyricLine?.id)
    }
}
