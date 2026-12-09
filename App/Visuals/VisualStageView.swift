import DuotoneCore
import DuotoneShaders
import SwiftUI
import UIKit

/// Unified visual centerpiece combining:
/// - 3D gyroscope glass tilt & moving specular light sheen (inspired by YinDuo)
/// - Swipe left/right to skip tracks
/// - Inline 16-band micro spectrum + live 2-line floating synchronized lyrics (tap to expand!)
/// - Seamless switching between Aura Glass, Hi-Fi Vinyl Atelier, and full-screen Shader Lyrics Stage.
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
    @State private var swipeOffsetX: CGFloat = 0

    private var activeLyricLine: LyricLine? {
        guard let idx = LyricsParser.activeLineIndex(in: lyrics, at: currentTime),
              idx < lyrics.count else { return nil }
        return lyrics[idx]
    }

    private var showInlineLyricRibbon: Bool {
        stageMode != .shaderStage && availableSize.height >= 235
    }

    var body: some View {
        let lyricRibbonReserve: CGFloat = showInlineLyricRibbon ? 74 : 0
        let contentHeight = max(120, availableSize.height - lyricRibbonReserve)
        let coverSide = max(116, min(availableSize.width - 34, contentHeight - 16, 290))

        VStack(spacing: 12) {
            Group {
                switch stageMode {
                case .auraGlass:
                    auraCoverCard(side: coverSide)
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                case .vinylAtelier:
                    VinylAtelierView(
                        artwork: artwork,
                        isPlaying: isPlaying,
                        spectrum: spectrum,
                        accentColor: accentColor,
                        availableSize: CGSize(width: availableSize.width, height: contentHeight)
                    )
                    .rotation3DEffect(.degrees(tilt.tiltX * 7.5), axis: (x: 0, y: 1, z: 0), perspective: 0.65)
                    .rotation3DEffect(.degrees(-tilt.tiltY * 6.0), axis: (x: 1, y: 0, z: 0), perspective: 0.65)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                case .shaderStage:
                    KineticLyricsView(
                        lines: lyrics,
                        isLoading: isLoadingLyrics,
                        currentTime: currentTime,
                        accentColor: accentColor,
                        spatial3D: spatial3DLyrics,
                        onSeek: onSeek,
                        onRetry: onRetryLyrics
                    )
                    .transition(.opacity)
                }
            }
            .offset(x: stageMode == .shaderStage ? 0 : swipeOffsetX)
            .gesture(stageMode == .shaderStage ? nil : trackSwipeGesture)

            if showInlineLyricRibbon {
                inlineFloatingLyricBar
            }
        }
        .frame(width: availableSize.width, height: availableSize.height)
        .animation(.spring(response: 0.55, dampingFraction: 0.85), value: stageMode)
    }

    private func auraCoverCard(side: CGFloat) -> some View {
        ZStack {
            // Dynamic breathing luminous halo behind album glass
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(accentColor.opacity(0.36 + Double(spectrum.bass) * 0.34))
                .frame(width: side * 0.94, height: side * 0.94)
                .blur(radius: 38)
                .offset(x: tilt.tiltX * -14, y: 18 + tilt.tiltY * 10)

            Group {
                if let artwork {
                    Image(uiImage: artwork)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [DuotoneDesign.appleRose.opacity(0.88), DuotoneDesign.charcoal, DuotoneDesign.neteaseVermilion.opacity(0.78)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: "waveform")
                            .font(.system(size: 48, weight: .ultraLight))
                            .foregroundStyle(.white.opacity(0.72))
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            // Moving crystal specular reflection driven by gyroscope tilt
            .overlay {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                .white.opacity(0.24),
                                .clear,
                                .clear,
                                DuotoneDesign.champagne.opacity(0.14)
                            ],
                            startPoint: UnitPoint(x: 0.2 + tilt.tiltX * 0.45, y: 0.0 + tilt.tiltY * 0.35),
                            endPoint: UnitPoint(x: 0.9 + tilt.tiltX * 0.35, y: 1.0 + tilt.tiltY * 0.35)
                        )
                    )
                    .blendMode(.screen)
                    .allowsHitTesting(false)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.55), .white.opacity(0.10), DuotoneDesign.champagne.opacity(0.35)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.15
                    )
            )
            .shadow(color: .black.opacity(0.62), radius: 30, x: tilt.tiltX * -10, y: 18)
            .rotation3DEffect(.degrees(tilt.tiltX * 9.5), axis: (x: 0, y: 1, z: 0), perspective: 0.65)
            .rotation3DEffect(.degrees(-tilt.tiltY * 8.0), axis: (x: 1, y: 0, z: 0), perspective: 0.65)
            .scaleEffect(isPlaying ? (1.0 + CGFloat(spectrum.bass) * 0.022) : 0.94)
            .animation(.spring(response: 0.45, dampingFraction: 0.78), value: isPlaying)
            .onTapGesture {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onTapLyrics()
            }
        }
    }

    private var inlineFloatingLyricBar: some View {
        Button(action: onTapLyrics) {
            VStack(spacing: 5) {
                MicroSpectrumStrip(
                    bands: spectrum.bands,
                    accentColor: accentColor,
                    isPlaying: isPlaying
                )

                if let active = activeLyricLine {
                    Text(active.text)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.95))
                        .lineLimit(1)
                        .shadow(color: accentColor.opacity(0.55), radius: 8)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))

                    if let trans = active.translation, !trans.isEmpty {
                        Text(trans)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(DuotoneDesign.champagne.opacity(0.84))
                            .lineLimit(1)
                    } else if let nextIdx = LyricsParser.activeLineIndex(in: lyrics, at: currentTime).map({ $0 + 1 }),
                              nextIdx < lyrics.count {
                        Text(lyrics[nextIdx].text)
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundStyle(.white.opacity(0.42))
                            .lineLimit(1)
                    }
                } else if isLoadingLyrics {
                    Text("正在匹配双源同步歌词...")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.52))
                } else if track != nil {
                    Text("轻点封面或此处查看完整歌词")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.25), value: activeLyricLine?.id)
    }

    private var trackSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                swipeOffsetX = value.translation.width * 0.45
            }
            .onEnded { value in
                let dx = value.translation.width
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    swipeOffsetX = 0
                }
                if dx < -64 {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    onSkipNext()
                } else if dx > 64 {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    onSkipPrevious()
                }
            }
    }
}
