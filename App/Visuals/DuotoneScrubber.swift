import DuotoneCore
import SwiftUI
import UIKit

/// YinDuo-inspired precision hairline magnetic scrubber:
/// Replaces generic iOS white slider thumb with a sleek translucent track that expands smoothly
/// on touch/drag with glowing accent progress, tap-anywhere seeking, and monospaced time readouts.
struct DuotoneScrubber: View {
    let currentTime: TimeInterval
    let duration: TimeInterval
    let accentColor: Color
    let quality: AudioQuality?
    var onSeek: (TimeInterval) -> Void

    @State private var dragFraction: CGFloat?

    private var safeDuration: TimeInterval { max(duration, 1) }

    private var displayFraction: CGFloat {
        dragFraction ?? CGFloat(min(1, max(0, currentTime / safeDuration)))
    }

    private var displayedCurrentTime: TimeInterval {
        if let dragFraction {
            return TimeInterval(dragFraction) * safeDuration
        }
        return currentTime
    }

    var body: some View {
        let isDragging = dragFraction != nil
        VStack(spacing: 6) {
            GeometryReader { geo in
                let w = max(geo.size.width, 1)
                let trackH: CGFloat = isDragging ? 7.0 : 4.2
                let knobD: CGFloat = isDragging ? 14.0 : 9.0
                let fillW = max(trackH, w * displayFraction)

                ZStack(alignment: .leading) {
                    // Frosted inactive track
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                        .frame(height: trackH)

                    // Luminous champagne-to-accent active track
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [DuotoneDesign.champagne, accentColor, .white],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: fillW, height: trackH)
                        .shadow(color: accentColor.opacity(isDragging ? 0.85 : 0.45), radius: isDragging ? 8 : 4)

                    // Precision specular micro-knob
                    Circle()
                        .fill(.white)
                        .frame(width: knobD, height: knobD)
                        .shadow(color: accentColor.opacity(0.75), radius: isDragging ? 8 : 3)
                        .offset(x: min(w - knobD, max(0, fillW - knobD * 0.5)))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if dragFraction == nil {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                            let frac = min(1, max(0, value.location.x / w))
                            dragFraction = frac
                        }
                        .onEnded { value in
                            let frac = min(1, max(0, value.location.x / w))
                            dragFraction = nil
                            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                            onSeek(TimeInterval(frac) * safeDuration)
                        }
                )
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isDragging)
            }
            .frame(height: 22)

            HStack {
                Text(formatTime(displayedCurrentTime))
                    .foregroundStyle(isDragging ? DuotoneDesign.champagne : .white.opacity(0.58))
                Spacer()
                if let quality {
                    Text(quality.rawValue)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(DuotoneDesign.champagne.opacity(0.88))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.09), in: Capsule())
                        .overlay(Capsule().strokeBorder(DuotoneDesign.champagne.opacity(0.25), lineWidth: 0.6))
                }
                Spacer()
                Text(formatTime(duration))
                    .foregroundStyle(.white.opacity(0.48))
            }
            .font(.system(size: 11, weight: .medium, design: .monospaced))
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.isFinite ? seconds : 0))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Delicate 16-bar glowing acoustic spectrum micro-visualizer dancing with the current track.
struct MicroSpectrumStrip: View {
    let bands: [Float]
    let accentColor: Color
    let isPlaying: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 3.5) {
            ForEach(0..<min(16, max(bands.count, 16)), id: \.self) { idx in
                let raw = idx < bands.count ? CGFloat(bands[idx]) : 0.1
                let h = isPlaying ? max(3, min(18, raw * 18)) : 3
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [DuotoneDesign.champagne.opacity(0.9), accentColor.opacity(0.85)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 2.5, height: h)
                    .shadow(color: accentColor.opacity(0.45), radius: 3)
            }
        }
        .frame(height: 20)
        .animation(.easeOut(duration: 0.08), value: bands)
    }
}
