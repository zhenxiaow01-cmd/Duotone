import DuotoneCore
import SwiftUI
import UIKit

/// Braun SK-4 / Teenage Engineering inspired precision Hi-Fi vinyl turntable deck.
/// Self-sizes strictly inside `availableSize` so plinth, tonearm, and VU meter never overflow any screen or Duo posture.
struct VinylAtelierView: View {
    let artwork: UIImage?
    let isPlaying: Bool
    let spectrum: AudioSpectrumFrame
    let accentColor: Color
    var availableSize: CGSize

    @State private var rotationDegrees: Double = 0

    private var showVUMeter: Bool {
        availableSize.height >= 215 && availableSize.width >= 180
    }

    private var discDiameter: CGFloat {
        let vuReserve: CGFloat = showVUMeter ? 62 : 0
        let maxW = availableSize.width - 36
        let maxH = availableSize.height - vuReserve - 28
        return max(96, min(maxW, maxH, 236))
    }

    var body: some View {
        let d = discDiameter
        let deckSize = d + 20

        VStack(spacing: 12) {
            ZStack {
                // Brushed anodized aluminum plinth ring
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(white: 0.14),
                                Color(white: 0.07),
                                Color(white: 0.04)
                            ],
                            center: .center,
                            startRadius: d * 0.42,
                            endRadius: deckSize * 0.5
                        )
                    )
                    .frame(width: deckSize, height: deckSize)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(0.28), .white.opacity(0.04), .white.opacity(0.18)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.1
                            )
                    )
                    .shadow(color: .black.opacity(0.6), radius: 18, x: 0, y: 10)

                // Spinning vinyl disc
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isPlaying)) { timeline in
                    let angle = isPlaying ? (timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 18.0) * 20.0) : rotationDegrees
                    vinylDisc(diameter: d)
                        .rotationEffect(.degrees(angle))
                        .onChange(of: isPlaying) { _, playing in
                            if !playing {
                                rotationDegrees = angle
                            }
                        }
                }

                // Articulated metallic tonearm strictly contained inside deck bounds
                tonearm(diameter: d)
                    .frame(width: deckSize + 12, height: deckSize, alignment: .topTrailing)
            }
            .frame(width: deckSize + 12, height: deckSize)

            if showVUMeter {
                PrecisionVUMeter(
                    leftLevel: spectrum.peakLeft,
                    rightLevel: spectrum.peakRight,
                    accent: accentColor
                )
                .frame(maxWidth: min(deckSize + 16, availableSize.width - 12, 270))
            }
        }
        .frame(width: availableSize.width, height: availableSize.height)
        .clipped()
    }

    private func vinylDisc(diameter: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(white: 0.09), Color(white: 0.04), Color(white: 0.08), Color(white: 0.03)],
                        center: .center,
                        startRadius: diameter * 0.16,
                        endRadius: diameter * 0.5
                    )
                )
                .frame(width: diameter, height: diameter)

            Circle()
                .fill(
                    AngularGradient(
                        colors: [
                            .clear,
                            .white.opacity(0.11),
                            .clear,
                            .clear,
                            accentColor.opacity(0.10),
                            .clear,
                            .white.opacity(0.09),
                            .clear
                        ],
                        center: .center
                    )
                )
                .frame(width: diameter, height: diameter)

            ForEach(0..<9, id: \.self) { idx in
                let ratio = 0.44 + Double(idx) * 0.06
                Circle()
                    .strokeBorder(Color.white.opacity(idx % 3 == 0 ? 0.075 : 0.035), lineWidth: 0.6)
                    .frame(width: diameter * ratio, height: diameter * ratio)
            }

            Group {
                if let artwork {
                    Image(uiImage: artwork)
                        .resizable()
                        .scaledToFill()
                } else {
                    LinearGradient(
                        colors: [DuotoneDesign.appleRose, DuotoneDesign.neteaseVermilion, .black],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
            .frame(width: diameter * 0.36, height: diameter * 0.36)
            .clipShape(Circle())
            .overlay(
                Circle()
                    .strokeBorder(Color.white.opacity(0.30), lineWidth: 1.0)
            )

            Circle()
                .fill(
                    RadialGradient(
                        colors: [DuotoneDesign.champagne, Color(white: 0.35)],
                        center: .topLeading,
                        startRadius: 1,
                        endRadius: 8
                    )
                )
                .frame(width: max(8, diameter * 0.045), height: max(8, diameter * 0.045))
                .overlay(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 0.8))
        }
    }

    private func tonearm(diameter: CGFloat) -> some View {
        let pivotSize = max(18, diameter * 0.105)
        let armLength = diameter * 0.43
        return ZStack(alignment: .top) {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.48), Color(white: 0.16)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: pivotSize, height: pivotSize)
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.8))
                .shadow(color: .black.opacity(0.55), radius: 5, y: 2)

            VStack(spacing: 0) {
                Spacer().frame(height: pivotSize * 0.5)
                RoundedRectangle(cornerRadius: 2)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.78), Color(white: 0.42)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(3, diameter * 0.018), height: armLength)
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(Color(white: 0.18))
                    .overlay(
                        RoundedRectangle(cornerRadius: 2.5)
                            .strokeBorder(DuotoneDesign.champagne.opacity(0.6), lineWidth: 0.8)
                    )
                    .frame(width: max(9, diameter * 0.05), height: max(14, diameter * 0.085))
                    .rotationEffect(.degrees(18))
                    .offset(x: -2, y: -2)
            }
            .rotationEffect(.degrees(isPlaying ? 23 : 5), anchor: UnitPoint(x: 0.5, y: 0.06))
            .animation(.spring(response: 0.65, dampingFraction: 0.76), value: isPlaying)
        }
        .padding(.top, 2)
        .padding(.trailing, 2)
        .allowsHitTesting(false)
    }
}

/// Precision dual-channel segmented LED VU meter inspired by studio mastering consoles.
struct PrecisionVUMeter: View {
    let leftLevel: Float
    let rightLevel: Float
    let accent: Color

    private let segmentCount = 18

    var body: some View {
        VStack(spacing: 4) {
            channelRow(label: "L", level: leftLevel)
            channelRow(label: "R", level: rightLevel)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .liquidGlassCard(cornerRadius: 12)
    }

    private func channelRow(label: String, level: Float) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 9)

            HStack(spacing: 2.5) {
                ForEach(0..<segmentCount, id: \.self) { idx in
                    let threshold = Float(idx + 1) / Float(segmentCount)
                    let lit = level >= threshold * 0.92
                    let segColor: Color = {
                        if idx >= segmentCount - 3 { return DuotoneDesign.appleRose }
                        if idx >= segmentCount - 6 { return DuotoneDesign.champagne }
                        return accent.opacity(0.92)
                    }()
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(lit ? segColor : Color.white.opacity(0.09))
                        .frame(height: 4.5)
                        .shadow(color: lit ? segColor.opacity(0.65) : .clear, radius: 2.5)
                }
            }
        }
    }
}
