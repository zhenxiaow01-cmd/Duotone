import DuotoneCore
import SwiftUI
import UIKit

/// Braun SK-4 / Teenage Engineering inspired precision Hi-Fi vinyl turntable deck.
/// Features anisotropic vinyl grooves, articulated tonearm physics, and dual-channel LED VU meters.
struct VinylAtelierView: View {
    let artwork: UIImage?
    let isPlaying: Bool
    let spectrum: AudioSpectrumFrame
    let accentColor: Color
    var diameter: CGFloat = 260

    @State private var rotationDegrees: Double = 0

    var body: some View {
        VStack(spacing: 18) {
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
                            startRadius: diameter * 0.42,
                            endRadius: diameter * 0.54
                        )
                    )
                    .frame(width: diameter + 22, height: diameter + 22)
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
                    .shadow(color: .black.opacity(0.65), radius: 24, x: 0, y: 14)

                // Spinning vinyl disc
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isPlaying)) { timeline in
                    let angle = isPlaying ? (timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 18.0) * 20.0) : rotationDegrees
                    vinylDisc
                        .rotationEffect(.degrees(angle))
                        .onChange(of: isPlaying) { _, playing in
                            if !playing {
                                rotationDegrees = angle
                            }
                        }
                }

                // Articulated metallic tonearm (lifts off record on pause, settles into groove on play)
                tonearm
                    .frame(width: diameter + 34, height: diameter + 34, alignment: .topTrailing)
            }

            // Precision dual-channel amber/rose LED VU meter
            PrecisionVUMeter(
                leftLevel: spectrum.peakLeft,
                rightLevel: spectrum.peakRight,
                accent: accentColor
            )
            .frame(maxWidth: min(diameter + 10, 290))
        }
    }

    private var vinylDisc: some View {
        ZStack {
            // Base obsidian vinyl body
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

            // Anisotropic metallic sheen sweep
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

            // Micro-grooves
            ForEach(0..<10, id: \.self) { idx in
                let ratio = 0.44 + Double(idx) * 0.055
                Circle()
                    .strokeBorder(Color.white.opacity(idx % 3 == 0 ? 0.075 : 0.035), lineWidth: 0.6)
                    .frame(width: diameter * ratio, height: diameter * ratio)
            }

            // Center album art label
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

            // Machined brass spindle pin
            Circle()
                .fill(
                    RadialGradient(
                        colors: [DuotoneDesign.champagne, Color(white: 0.35)],
                        center: .topLeading,
                        startRadius: 1,
                        endRadius: 8
                    )
                )
                .frame(width: 11, height: 11)
                .overlay(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 0.8))
        }
    }

    private var tonearm: some View {
        ZStack(alignment: .top) {
            // Pivot housing
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.48), Color(white: 0.16)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 28, height: 28)
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.8))
                .shadow(color: .black.opacity(0.55), radius: 6, y: 3)

            // Brushed aluminum arm shaft + cartridge head
            VStack(spacing: 0) {
                Spacer().frame(height: 14)
                RoundedRectangle(cornerRadius: 2)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.78), Color(white: 0.42)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 4.5, height: diameter * 0.46)
                // Headshell cartridge
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(white: 0.18))
                    .overlay(
                        RoundedRectangle(cornerRadius: 3)
                            .strokeBorder(DuotoneDesign.champagne.opacity(0.6), lineWidth: 0.8)
                    )
                    .frame(width: 13, height: 22)
                    .rotationEffect(.degrees(18))
                    .offset(x: -3, y: -2)
            }
            .rotationEffect(.degrees(isPlaying ? 24 : 4), anchor: UnitPoint(x: 0.5, y: 0.08))
            .animation(.spring(response: 0.65, dampingFraction: 0.76), value: isPlaying)
        }
        .padding(.top, 6)
        .padding(.trailing, 8)
        .allowsHitTesting(false)
    }
}

/// Precision dual-channel segmented LED VU meter inspired by studio mastering consoles.
struct PrecisionVUMeter: View {
    let leftLevel: Float
    let rightLevel: Float
    let accent: Color

    private let segmentCount = 20

    var body: some View {
        VStack(spacing: 5) {
            channelRow(label: "L", level: leftLevel)
            channelRow(label: "R", level: rightLevel)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .liquidGlassCard(cornerRadius: 14)
    }

    private func channelRow(label: String, level: Float) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 10)

            HStack(spacing: 3) {
                ForEach(0..<segmentCount, id: \.self) { idx in
                    let threshold = Float(idx + 1) / Float(segmentCount)
                    let lit = level >= threshold * 0.92
                    let segColor: Color = {
                        if idx >= segmentCount - 3 { return DuotoneDesign.appleRose }
                        if idx >= segmentCount - 7 { return DuotoneDesign.champagne }
                        return accent.opacity(0.92)
                    }()
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(lit ? segColor : Color.white.opacity(0.09))
                        .frame(height: 5)
                        .shadow(color: lit ? segColor.opacity(0.65) : .clear, radius: 3)
                }
            }
        }
    }
}
