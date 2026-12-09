import DuotoneCore
import SwiftUI
import UIKit

/// Authentic MineRadio integrated hairline progress bar (`#progress-fill` with Arctic Cyan #00F5D4 -> Ice White glow).
struct DuotoneScrubber: View {
    let currentTime: TimeInterval
    let duration: TimeInterval
    let accentColor: Color
    let qualityLabel: String?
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
        VStack(spacing: 4) {
            GeometryReader { geo in
                let w = max(geo.size.width, 1)
                let trackH: CGFloat = isDragging ? 5.0 : 2.6
                let knobD: CGFloat = isDragging ? 11.0 : 6.0
                let fillW = max(trackH, w * displayFraction)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.12))
                        .frame(height: trackH)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [DuotoneDesign.cyanAccent, DuotoneDesign.iceCyan, .white],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: fillW, height: trackH)
                        .shadow(color: DuotoneDesign.cyanAccent.opacity(isDragging ? 0.8 : 0.45), radius: isDragging ? 7 : 3)

                    Circle()
                        .fill(.white)
                        .frame(width: knobD, height: knobD)
                        .shadow(color: DuotoneDesign.cyanAccent.opacity(0.85), radius: isDragging ? 6 : 2)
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
                            dragFraction = min(1, max(0, value.location.x / w))
                        }
                        .onEnded { value in
                            let frac = min(1, max(0, value.location.x / w))
                            dragFraction = nil
                            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                            onSeek(TimeInterval(frac) * safeDuration)
                        }
                )
                .animation(.spring(response: 0.22, dampingFraction: 0.8), value: isDragging)
            }
            .frame(height: 16)

            HStack {
                Text(formatTime(displayedCurrentTime))
                    .foregroundStyle(isDragging ? DuotoneDesign.cyanAccent : DuotoneDesign.muted)
                Spacer()
                if let qualityLabel, !qualityLabel.isEmpty {
                    Text(qualityLabel)
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(DuotoneDesign.champagne.opacity(0.9))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(DuotoneDesign.champagne.opacity(0.10), in: Capsule())
                        .overlay(Capsule().strokeBorder(DuotoneDesign.champagne.opacity(0.28), lineWidth: 0.5))
                }
                Spacer()
                Text(formatTime(duration))
                    .foregroundStyle(DuotoneDesign.muted.opacity(0.8))
            }
            .font(.system(size: 10, weight: .medium, design: .monospaced))
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.isFinite ? seconds : 0))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Delicate MineRadio-style Arctic Cyan micro-spectrum strip.
struct MicroSpectrumStrip: View {
    let bands: [Float]
    let accentColor: Color
    let isPlaying: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<min(16, max(bands.count, 16)), id: \.self) { idx in
                let raw = idx < bands.count ? CGFloat(bands[idx]) : 0.1
                let h = isPlaying ? max(2.5, min(14, raw * 14)) : 2.5
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [DuotoneDesign.cyanAccent.opacity(0.9), DuotoneDesign.iceCyan.opacity(0.65)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 2, height: h)
            }
        }
        .frame(height: 16)
        .animation(.easeOut(duration: 0.08), value: bands)
    }
}
