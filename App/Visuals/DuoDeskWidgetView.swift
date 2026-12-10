import Combine
import DuotoneCore
import SwiftUI
import UIKit

private enum DeskClockStyle: Int, CaseIterable {
    case vinylSleeve = 0     // Luxury Glass Album Sleeve + Peeking Spinning Grooved Vinyl
    case editorialClock = 1  // Giant Apple StandBy Architectural Clock + Glass Cover
    case turntable = 2       // Precision Grooved Platter + Brushed Titanium Tonearm

    var title: String {
        switch self {
        case .vinylSleeve: return "唱片套"
        case .editorialClock: return "大时钟"
        case .turntable: return "黑胶盘"
        }
    }

    func next() -> DeskClockStyle {
        let all = Self.allCases
        return all[(rawValue + 1) % all.count]
    }
}

/// Museum-grade iPhone Duo StandBy & Desk Clock Lyrics Mode:
/// - Real blurred album-cover ambient cinema backdrop
/// - Glass Album Sleeve with smoothly rotating grooved vinyl disc peeking from behind (never covers artist face!)
/// - 3 tap-to-cycle luxury styles (Vinyl Sleeve / Giant Editorial Clock / Precision Turntable)
/// - Multi-line synced lyrics + localized Chinese horology + razor-thin 32-bar real FFT hairline spectrum
struct DuoDeskWidgetView: View {
    @ObservedObject var player: UnifiedPlayerController
    @ObservedObject var pip = PiPLyricsController.shared
    let artwork: UIImage?
    @Environment(\.dismiss) private var dismiss

    @AppStorage("duoDeskClockStyle") private var styleRaw: Int = 0
    @State private var now: Date = Date()
    private let clockTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var style: DeskClockStyle {
        DeskClockStyle(rawValue: styleRaw) ?? .vinylSleeve
    }

    private var activeIndex: Int? {
        LyricsParser.activeLineIndex(in: player.lyrics, at: player.currentTime)
    }

    private var activeLyric: LyricLine? {
        guard let idx = activeIndex, idx < player.lyrics.count else { return nil }
        return player.lyrics[idx]
    }

    private var previousLyric: LyricLine? {
        guard let idx = activeIndex, idx > 0 else { return nil }
        return player.lyrics[idx - 1]
    }

    private var nextLyric: LyricLine? {
        guard let idx = activeIndex, idx + 1 < player.lyrics.count else { return nil }
        return player.lyrics[idx + 1]
    }

    private var chineseDateString: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 · EEEE"
        return f.string(from: now)
    }

    private var timeHourMinute: (hour: String, minute: String, second: Int) {
        let cal = Calendar.current
        let h = cal.component(.hour, from: now)
        let m = cal.component(.minute, from: now)
        let s = cal.component(.second, from: now)
        return (String(format: "%02d", h), String(format: "%02d", m), s)
    }

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let topPad = max(geo.safeAreaInsets.top, 16)
            let bottomPad = max(geo.safeAreaInsets.bottom, 16)

            ZStack {
                // 1. Real Blurred Album Cover Cinema Backdrop (rich atmospheric warmth, zero flat neon!)
                ambientArtworkBackdrop(size: geo.size)

                VStack(spacing: 0) {
                    // 2. Refined Horological Top Bar
                    topBar(isLandscape: isLandscape)
                        .padding(.top, topPad + 4)
                        .padding(.horizontal, isLandscape ? 28 : 20)

                    Spacer(minLength: 8)

                    // 3. Main Showcase Area
                    if isLandscape {
                        HStack(spacing: 32) {
                            heroCenterpiece(
                                available: CGSize(width: geo.size.width * 0.44, height: geo.size.height * 0.66),
                                isLandscape: true
                            )
                            .frame(maxWidth: geo.size.width * 0.45)

                            rightLyricsAndConsole(isLandscape: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 32)
                    } else {
                        VStack(spacing: 22) {
                            heroCenterpiece(
                                available: CGSize(width: geo.size.width - 48, height: geo.size.height * 0.36),
                                isLandscape: false
                            )

                            rightLyricsAndConsole(isLandscape: false)
                                .padding(.horizontal, 24)
                        }
                    }

                    Spacer(minLength: 10)
                }
                .padding(.bottom, bottomPad)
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
        }
    }

    // MARK: - Ambient Blurred Artwork Backdrop

    @ViewBuilder
    private func ambientArtworkBackdrop(size: CGSize) -> some View {
        ZStack {
            DuotoneDesign.obsidian.ignoresSafeArea()

            if let artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width * 1.25, height: size.height * 1.25)
                    .saturation(1.22)
                    .blur(radius: 68)
                    .opacity(0.42 + Double(player.spectrum.bass) * 0.12)
                    .clipped()
            } else {
                RadialGradient(
                    colors: [
                        Color(red: 0.04, green: 0.09, blue: 0.11).opacity(0.65),
                        DuotoneDesign.obsidian
                    ],
                    center: .topLeading,
                    startRadius: 40,
                    endRadius: max(size.width, size.height) * 0.9
                )
            }

            // Editorial cinema vignette so white typography always has razor-sharp contrast
            LinearGradient(
                colors: [
                    Color.black.opacity(0.58),
                    Color.black.opacity(0.38),
                    Color.black.opacity(0.76)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        }
    }

    // MARK: - Top Horology & Quick Controls Bar

    private func topBar(isLandscape: Bool) -> some View {
        let t = timeHourMinute
        return HStack(spacing: 10) {
            if style != .editorialClock {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    HStack(spacing: 2) {
                        Text(t.hour)
                        Text(":")
                            .opacity(t.second % 2 == 0 ? 0.95 : 0.35)
                        Text(t.minute)
                    }
                    .font(.system(size: isLandscape ? 30 : 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color(white: 0.95))

                    Text(chineseDateString)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.56))
                }
            } else {
                Text(chineseDateString)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DuotoneDesign.champagne.opacity(0.9))
            }

            Spacer()

            // Quality Pill
            if let q = player.activeQualityLabel ?? player.currentTrack?.quality.rawValue {
                Text(q)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(DuotoneDesign.champagne)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.08), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6))
            }

            // Style Switcher Pill
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
                    styleRaw = style.next().rawValue
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.system(size: 11, weight: .semibold))
                    Text(style.title)
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(DuotoneDesign.ink)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .liquidGlassCapsule()
            }
            .buttonStyle(.plain)

            // Floating PiP Lyrics shortcut
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                pip.toggleFloatingLyrics()
            } label: {
                Image(systemName: pip.isActive ? "pip.exit" : "pip.enter")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(pip.isActive ? DuotoneDesign.cyanAccent : DuotoneDesign.ink.opacity(0.85))
                    .frame(width: 32, height: 32)
                    .liquidGlassCapsule()
            }
            .buttonStyle(.plain)

            // Close
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(DuotoneDesign.ink.opacity(0.8))
                    .frame(width: 32, height: 32)
                    .liquidGlassCapsule()
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 3 Luxury Centerpiece Styles

    @ViewBuilder
    private func heroCenterpiece(available: CGSize, isLandscape: Bool) -> some View {
        let side = min(available.width * 0.72, available.height * 0.88, isLandscape ? 250 : 210)
        Group {
            switch style {
            case .vinylSleeve:
                luxuryVinylSleeve(side: side)
            case .editorialClock:
                giantEditorialClock(available: available, isLandscape: isLandscape)
            case .turntable:
                precisionTurntable(diameter: min(available.width * 0.86, available.height * 0.92, isLandscape ? 270 : 225))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.45, dampingFraction: 0.84)) {
                styleRaw = style.next().rawValue
            }
        }
    }

    /// Style 0 (Default): Full Glass Album Sleeve + Smoothly Rotating Grooved Vinyl Peeking Out (NO face obstruction!).
    private func luxuryVinylSleeve(side: CGFloat) -> some View {
        let discSize = side * 0.92
        return ZStack(alignment: .leading) {
            // Smooth 60/120fps rotating realistic grooved obsidian vinyl disc peeking 35% to the right
            TimelineView(.animation(paused: !player.isPlaying)) { context in
                let angle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600) * 32.0
                realisticGroovedVinyl(diameter: discSize, showCenterArt: false)
                    .rotationEffect(.degrees(angle))
            }
            .offset(x: side * 0.36)

            // Crisp Glass Album Cover Sleeve in front (singer's artwork stays 100% pristine & unobstructed!)
            Group {
                if let artwork {
                    Image(uiImage: artwork)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        DuotoneDesign.charcoal
                        Image(systemName: "waveform")
                            .font(.system(size: side * 0.22, weight: .ultraLight))
                            .foregroundStyle(DuotoneDesign.cyanAccent.opacity(0.85))
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.34), .white.opacity(0.06), .white.opacity(0.14)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.0
                    )
            )
            .shadow(color: .black.opacity(0.62), radius: 26, x: 0, y: 14)
        }
        .frame(width: side * 1.32, height: side, alignment: .leading)
    }

    /// Style 1: Oversized Apple StandBy Architectural Typography Clock + Mini Glass Cover.
    private func giantEditorialClock(available: CGSize, isLandscape: Bool) -> some View {
        let t = timeHourMinute
        return VStack(alignment: isLandscape ? .leading : .center, spacing: 14) {
            HStack(spacing: 4) {
                Text(t.hour)
                Text(":")
                    .foregroundStyle(DuotoneDesign.champagne.opacity(t.second % 2 == 0 ? 0.9 : 0.28))
                Text(t.minute)
            }
            .font(.system(size: isLandscape ? 92 : 76, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(
                LinearGradient(
                    colors: [.white, Color(white: 0.78)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .shadow(color: .black.opacity(0.45), radius: 18, y: 8)

            HStack(spacing: 12) {
                if let artwork {
                    Image(uiImage: artwork)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
                        )
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.currentTrack?.title ?? "双韵 · Duotone")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(player.currentTrack?.artist ?? "私人无损音乐电台")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .liquidGlassCard(cornerRadius: 16)
        }
    }

    /// Style 2: Precision Grooved Turntable Platter with Metallic Sheen & Subtle Spindle.
    private func precisionTurntable(diameter: CGFloat) -> some View {
        ZStack {
            // Outer machined aluminum platter rim
            Circle()
                .fill(Color.white.opacity(0.05))
                .frame(width: diameter + 10, height: diameter + 10)
                .overlay(
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.28), .white.opacity(0.05), DuotoneDesign.champagne.opacity(0.25)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.2
                        )
                )

            TimelineView(.animation(paused: !player.isPlaying)) { context in
                let angle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600) * 36.0
                realisticGroovedVinyl(diameter: diameter, showCenterArt: true)
                    .rotationEffect(.degrees(angle))
            }
        }
    }

    /// Realistic micro-grooved obsidian vinyl disc with diagonal conic specular light sheen.
    private func realisticGroovedVinyl(diameter: CGFloat, showCenterArt: Bool) -> some View {
        ZStack {
            // Base deep matte vinyl black
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(white: 0.12), Color(white: 0.045), Color(white: 0.02)],
                        center: .center,
                        startRadius: diameter * 0.14,
                        endRadius: diameter * 0.5
                    )
                )
                .frame(width: diameter, height: diameter)

            // Diagonal optical specular light reflection (gives true vinyl realism!)
            Circle()
                .fill(
                    AngularGradient(
                        colors: [
                            .clear,
                            Color.white.opacity(0.14),
                            .clear,
                            .clear,
                            Color.white.opacity(0.11),
                            .clear
                        ],
                        center: .center
                    )
                )
                .frame(width: diameter, height: diameter)

            // Fine concentric micro-grooves
            ForEach(0..<10, id: \.self) { ring in
                let frac = 0.44 + CGFloat(ring) * 0.052
                Circle()
                    .strokeBorder(Color.white.opacity(ring % 3 == 0 ? 0.075 : 0.032), lineWidth: 0.6)
                    .frame(width: diameter * frac, height: diameter * frac)
            }

            // Outer bevel edge
            Circle()
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.9)
                .frame(width: diameter, height: diameter)

            if showCenterArt {
                if let artwork {
                    Image(uiImage: artwork)
                        .resizable()
                        .scaledToFill()
                        .frame(width: diameter * 0.42, height: diameter * 0.42)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8))
                } else {
                    Circle()
                        .fill(DuotoneDesign.charcoal)
                        .frame(width: diameter * 0.42, height: diameter * 0.42)
                }
                // Delicate brushed-titanium micro-spindle (small & subtle, never a huge black blotch!)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(white: 0.85), Color(white: 0.35)],
                            center: .topLeading,
                            startRadius: 1,
                            endRadius: 6
                        )
                    )
                    .frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.6), lineWidth: 1))
            } else {
                // Inner champagne label peek
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [DuotoneDesign.champagne.opacity(0.85), DuotoneDesign.cyanAccent.opacity(0.55)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: diameter * 0.34, height: diameter * 0.34)
                Circle()
                    .fill(DuotoneDesign.obsidian)
                    .frame(width: 10, height: 10)
            }
        }
        .shadow(color: .black.opacity(0.65), radius: 22, y: 10)
    }

    // MARK: - Right / Bottom Multi-Line Lyrics + Micro-Hairline Spectrum + Console

    private func rightLyricsAndConsole(isLandscape: Bool) -> some View {
        VStack(alignment: isLandscape ? .leading : .center, spacing: 14) {
            // Track Header (only show once when lyrics are present; clean hierarchy!)
            if style != .editorialClock {
                HStack(spacing: 6) {
                    Text(player.currentTrack?.title ?? "双韵 · Duotone")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.86))
                        .lineLimit(1)
                    if let artist = player.currentTrack?.artist, !artist.isEmpty {
                        Text("· \(artist)")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.white.opacity(0.48))
                            .lineLimit(1)
                    }
                }
            }

            // Multi-Line Ambient Synced Lyrics Block
            VStack(alignment: isLandscape ? .leading : .center, spacing: 7) {
                if let prev = previousLyric, !prev.text.isEmpty {
                    Text(prev.text)
                        .font(.system(size: isLandscape ? 14 : 13, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.28))
                        .lineLimit(1)
                }

                if let active = activeLyric, !active.text.isEmpty {
                    Text(active.text)
                        .font(.system(size: isLandscape ? 26 : 22, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(isLandscape ? .leading : .center)
                        .lineLimit(3)
                        .shadow(color: .black.opacity(0.55), radius: 10, y: 2)
                        .animation(.easeInOut(duration: 0.25), value: active.id)

                    if let trans = active.translation, !trans.isEmpty {
                        Text(trans)
                            .font(.system(size: isLandscape ? 14.5 : 13, weight: .medium))
                            .foregroundStyle(DuotoneDesign.champagne.opacity(0.9))
                            .multilineTextAlignment(isLandscape ? .leading : .center)
                            .lineLimit(2)
                    }
                } else {
                    Text(player.isLoadingLyrics ? "正在匹配全平台同步歌词..." : "沉浸聆听 · 纯享时光")
                        .font(.system(size: isLandscape ? 22 : 19, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.75))
                }

                if let next = nextLyric, !next.text.isEmpty {
                    Text(next.text)
                        .font(.system(size: isLandscape ? 14 : 13, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.32))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: isLandscape ? .leading : .center)

            // Razor-thin 32-bar refined micro-hairline FFT spectrum (elegant & understated!)
            HStack(alignment: .bottom, spacing: 3.5) {
                ForEach(0..<32, id: \.self) { idx in
                    let bandIdx = min(15, idx / 2)
                    let base = bandIdx < player.spectrum.bands.count ? CGFloat(player.spectrum.bands[bandIdx]) : 0.06
                    let ripple = idx % 2 == 0 ? base : base * 0.78
                    Capsule()
                        .fill(Color.white.opacity(0.24 + Double(ripple) * 0.56))
                        .frame(width: 2.0, height: max(3, ripple * 22))
                }
            }
            .frame(height: 24, alignment: .bottom)
            .animation(.linear(duration: 0.06), value: player.spectrum.bands)

            // Hairline Progress Bar
            VStack(spacing: 4) {
                GeometryReader { pGeo in
                    let ratio = player.duration > 1 ? min(1, max(0, player.currentTime / player.duration)) : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14))
                        Capsule()
                            .fill(Color.white.opacity(0.85))
                            .frame(width: max(4, pGeo.size.width * ratio))
                    }
                }
                .frame(height: 2.5)

                HStack {
                    Text(formatMMSS(player.currentTime))
                    Spacer()
                    Text(formatMMSS(player.duration))
                }
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Color.white.opacity(0.45))
            }
            .frame(maxWidth: isLandscape ? 320 : .infinity)

            // Minimalist Tactile Transport Controls
            HStack(spacing: 28) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    player.previousTrack()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.white.opacity(0.82))
                }

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    player.togglePlayPause()
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.16))
                            .frame(width: 50, height: 50)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.9))
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .offset(x: player.isPlaying ? 0 : 1.5)
                    }
                }

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    player.nextTrack(userInitiated: true)
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.white.opacity(0.82))
                }
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
    }

    private func formatMMSS(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
