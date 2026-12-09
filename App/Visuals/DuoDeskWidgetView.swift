import Combine
import DuotoneCore
import SwiftUI
import UIKit

/// iOS 27.2 StandBy & iPhone Duo Desk Widget mode:
/// Turns the outer screen or unfolded/tabletop display into a liquid-glass digital clock,
/// spinning obsidian vinyl disc, real-time 16-band FFT spectrum, and oversized synced lyrics.
struct DuoDeskWidgetView: View {
    @ObservedObject var player: UnifiedPlayerController
    let artwork: UIImage?
    @Environment(\.dismiss) private var dismiss

    @State private var spinAngle: Double = 0
    @State private var now: Date = Date()
    private let clockTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var activeLyric: LyricLine? {
        guard let idx = LyricsParser.activeLineIndex(in: player.lyrics, at: player.currentTime),
              idx < player.lyrics.count else { return nil }
        return player.lyrics[idx]
    }

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            ZStack {
                DuotoneDesign.obsidian.ignoresSafeArea()

                // Ambient subtle cyan/champagne desk aura driven by real bass FFT
                Circle()
                    .fill(DuotoneDesign.cyanAccent.opacity(0.10 + Double(player.spectrum.bass) * 0.14))
                    .frame(width: min(geo.size.width, geo.size.height) * 0.9)
                    .blur(radius: 90)
                    .offset(x: isLandscape ? -geo.size.width * 0.2 : 0, y: isLandscape ? 0 : -geo.size.height * 0.15)

                Group {
                    if isLandscape {
                        HStack(spacing: 28) {
                            vinylAndClockCluster(diameter: min(geo.size.height * 0.56, 230))
                                .frame(maxWidth: geo.size.width * 0.44)
                            lyricsAndControlsCluster(large: true)
                                .frame(maxWidth: .infinity)
                        }
                        .padding(.horizontal, 34)
                        .padding(.vertical, 24)
                    } else {
                        VStack(spacing: 20) {
                            clockHeader
                            vinylDisc(diameter: min(geo.size.width * 0.52, 220))
                            lyricsAndControlsCluster(large: false)
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 32)
                    }
                }

                // Subtle top-right close pill
                VStack {
                    HStack {
                        Spacer()
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(DuotoneDesign.muted)
                                .frame(width: 34, height: 34)
                                .liquidGlassCapsule()
                        }
                        .buttonStyle(.plain)
                        .padding(.top, max(geo.safeAreaInsets.top, 16))
                        .padding(.trailing, 18)
                    }
                    Spacer()
                }
            }
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .preferredColorScheme(.dark)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onReceive(clockTimer) { date in
            now = date
            if player.isPlaying {
                withAnimation(.linear(duration: 1.0)) {
                    spinAngle += 18
                }
            }
        }
    }

    private var clockHeader: some View {
        VStack(spacing: 2) {
            Text(now, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                .font(.system(size: 56, weight: .thin, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DuotoneDesign.ink)
            Text(now, format: .dateTime.month().day().weekday(.abbreviated))
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(DuotoneDesign.champagne.opacity(0.82))
        }
    }

    private func vinylAndClockCluster(diameter: CGFloat) -> some View {
        VStack(spacing: 16) {
            clockHeader
            vinylDisc(diameter: diameter)
        }
    }

    private func vinylDisc(diameter: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(white: 0.14), Color(white: 0.04), .black],
                        center: .center,
                        startRadius: diameter * 0.12,
                        endRadius: diameter * 0.5
                    )
                )
                .frame(width: diameter, height: diameter)
                .overlay(
                    Circle()
                        .strokeBorder(
                            DuotoneDesign.cyanAccent.opacity(0.24 + Double(player.spectrum.bass) * 0.35),
                            lineWidth: 1.5
                        )
                )
                .shadow(color: DuotoneDesign.cyanAccent.opacity(0.18), radius: 24)

            if let artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .scaledToFill()
                    .frame(width: diameter * 0.52, height: diameter * 0.52)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(DuotoneDesign.charcoal)
                    .frame(width: diameter * 0.52, height: diameter * 0.52)
                    .overlay(
                        Image(systemName: "waveform")
                            .font(.system(size: 28, weight: .ultraLight))
                            .foregroundStyle(DuotoneDesign.cyanAccent)
                    )
            }

            Circle()
                .fill(DuotoneDesign.obsidian)
                .frame(width: diameter * 0.11, height: diameter * 0.11)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
        }
        .rotationEffect(.degrees(spinAngle))
    }

    private func lyricsAndControlsCluster(large: Bool) -> some View {
        VStack(alignment: large ? .leading : .center, spacing: 14) {
            VStack(alignment: large ? .leading : .center, spacing: 6) {
                Text(activeLyric?.text ?? (player.currentTrack?.title ?? "双韵 · Duotone"))
                    .font(.system(size: large ? 26 : 22, weight: .bold, design: .rounded))
                    .foregroundStyle(DuotoneDesign.ink)
                    .multilineTextAlignment(large ? .leading : .center)
                    .lineLimit(3)
                    .shadow(color: DuotoneDesign.cyanAccent.opacity(0.25), radius: 10)
                    .animation(.easeInOut(duration: 0.25), value: activeLyric?.id)

                if let trans = activeLyric?.translation, !trans.isEmpty {
                    Text(trans)
                        .font(.system(size: large ? 15 : 13.5, weight: .regular))
                        .foregroundStyle(DuotoneDesign.champagne.opacity(0.88))
                        .multilineTextAlignment(large ? .leading : .center)
                        .lineLimit(2)
                } else if let track = player.currentTrack {
                    Text("\(track.title) · \(track.artist)")
                        .font(.system(size: 13))
                        .foregroundStyle(DuotoneDesign.muted)
                        .lineLimit(1)
                }
            }

            // Live 16-band real-time FFT bar visualizer
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<16, id: \.self) { idx in
                    let val = idx < player.spectrum.bands.count ? CGFloat(player.spectrum.bands[idx]) : 0.05
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [DuotoneDesign.champagne, DuotoneDesign.cyanAccent],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: large ? 7 : 6, height: max(4, val * 36))
                }
            }
            .frame(height: 38, alignment: .bottom)
            .animation(.linear(duration: 0.06), value: player.spectrum.bands)

            // Minimalist transport controls
            HStack(spacing: 24) {
                Button { player.previousTrack() } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(DuotoneDesign.ink.opacity(0.85))
                }
                Button { player.togglePlayPause() } label: {
                    ZStack {
                        Circle()
                            .fill(DuotoneDesign.ink)
                            .frame(width: 48, height: 48)
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(DuotoneDesign.obsidian)
                            .offset(x: player.isPlaying ? 0 : 1)
                    }
                }
                Button { player.nextTrack(userInitiated: true) } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(DuotoneDesign.ink.opacity(0.85))
                }
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
    }
}
