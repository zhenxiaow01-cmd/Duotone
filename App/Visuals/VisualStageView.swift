import DuotoneCore
import DuotoneShaders
import SwiftUI
import UIKit

/// Unified visual centerpiece smoothly switching between Aura Glass, Hi-Fi Vinyl Atelier, and Metal Shader Stage.
struct VisualStageCenterpiece: View {
    let track: UnifiedTrack?
    let artwork: UIImage?
    let isPlaying: Bool
    let stageMode: VisualStageMode
    let spectrum: AudioSpectrumFrame
    let accentColor: Color
    let availableSize: CGSize
    let lyrics: [LyricLine]
    let currentTime: TimeInterval
    var onSeek: (TimeInterval) -> Void

    var body: some View {
        let coverSide = max(110, min(availableSize.width - 36, availableSize.height - 24, 300))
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
                    availableSize: availableSize
                )
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            case .shaderStage:
                // Open Metal art canvas with floating centered kinetic lyrics
                KineticLyricsView(
                    lines: lyrics,
                    currentTime: currentTime,
                    accentColor: accentColor,
                    onSeek: onSeek
                )
                .transition(.opacity)
            }
        }
        .frame(width: availableSize.width, height: availableSize.height)
        .animation(.spring(response: 0.55, dampingFraction: 0.85), value: stageMode)
    }

    private func auraCoverCard(side: CGFloat) -> some View {
        ZStack {
            // Reactive ambient halo behind cover
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(accentColor.opacity(0.32 + Double(spectrum.bass) * 0.28))
                .frame(width: side * 0.92, height: side * 0.92)
                .blur(radius: 36)
                .offset(y: 16)

            Group {
                if let artwork {
                    Image(uiImage: artwork)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [DuotoneDesign.appleRose.opacity(0.85), DuotoneDesign.charcoal, DuotoneDesign.neteaseVermilion.opacity(0.75)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: "waveform")
                            .font(.system(size: 48, weight: .ultraLight))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.45), .white.opacity(0.08), .white.opacity(0.22)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.0
                    )
            )
            .shadow(color: .black.opacity(0.55), radius: 28, x: 0, y: 18)
            .scaleEffect(isPlaying ? (1.0 + CGFloat(spectrum.bass) * 0.025) : 0.93)
            .animation(.spring(response: 0.45, dampingFraction: 0.78), value: isPlaying)
        }
    }
}
