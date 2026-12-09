import DuotoneCore
import SwiftUI

/// Authentic MineRadio stage modes (14,400-particle 3D cover stage is the default hero!).
enum VisualStageMode: String, CaseIterable, Identifiable, Codable {
    case particleStage = "封面粒子"
    case lyricsStage = "歌词舞台"
    case vinylAtelier = "极简黑胶"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .particleStage: return "circle.grid.3x3.fill"
        case .lyricsStage: return "quote.bubble"
        case .vinylAtelier: return "opticaldisc"
        }
    }
}

/// Exact MineRadio CSS `:root` architectural palette (`public/css/index.css`):
/// Deep cold obsidian (`#05070A`), crisp ice-white (`#E8ECEF`), cool slate (`#8A9099`),
/// arctic cyan (`#00F5D4` / `#8FE9FF`), champagne (`#F4D28A`), and smoked dark glass.
enum DuotoneDesign {
    static let obsidian = Color(red: 0.014, green: 0.018, blue: 0.028)      // Exact match to Metal deepInk (#040507)
    static let charcoal = Color(red: 0.055, green: 0.063, blue: 0.078)      // #0E1014 (--fc-paper)
    static let ink = Color(red: 0.910, green: 0.925, blue: 0.937)           // #E8ECEF (--fc-ink)
    static let muted = Color(red: 0.541, green: 0.565, blue: 0.600)         // #8A9099 (--fc-muted)
    static let cyanAccent = Color(red: 0.000, green: 0.961, blue: 0.831)    // #00F5D4 (--home-accent)
    static let iceCyan = Color(red: 0.561, green: 0.914, blue: 1.000)       // #8FE9FF (--chill-cyan)
    static let champagne = Color(red: 0.957, green: 0.824, blue: 0.541)     // #F4D28A (--champagne)
    static let appleRose = Color(red: 0.96, green: 0.28, blue: 0.40)        // Restrained AM dot
    static let neteaseVermilion = Color(red: 0.85, green: 0.36, blue: 0.40) // MineRadio --source-netease (#d95b67)

    static func platformColor(_ platform: MusicPlatform) -> Color {
        switch platform {
        case .appleMusic: return appleRose
        case .netease: return neteaseVermilion
        }
    }
}

/// Authentic MineRadio Smoked Obsidian Glass (`rgba(8, 12, 16, 0.64)` + razor-thin `rgba(255,255,255,0.13)` rim).
/// Crisp, dark, and ultra-minimal — never washed-out or gaudy!
struct LiquidGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat
    var tint: Color?
    var interactive: Bool

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color(red: 0.031, green: 0.047, blue: 0.063).opacity(0.72))
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial.opacity(0.45))
                    if let tint {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(tint.opacity(0.045))
                    }
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.20),
                                    Color.white.opacity(0.06),
                                    DuotoneDesign.cyanAccent.opacity(0.10)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.8
                        )
                }
            }
            .shadow(color: .black.opacity(0.48), radius: 22, x: 0, y: 12)
    }
}

struct LiquidGlassCapsuleModifier: ViewModifier {
    var tint: Color?

    func body(content: Content) -> some View {
        content
            .background {
                Capsule()
                    .fill(Color(red: 0.031, green: 0.047, blue: 0.063).opacity(0.68))
                    .overlay(Capsule().fill(.ultraThinMaterial.opacity(0.40)))
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(0.22), .white.opacity(0.07)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.75
                            )
                    )
            }
            .shadow(color: .black.opacity(0.35), radius: 12, x: 0, y: 6)
    }
}

extension View {
    func liquidGlassCard(cornerRadius: CGFloat = 24, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius, tint: tint, interactive: interactive))
    }

    func liquidGlassCapsule(tint: Color? = nil) -> some View {
        modifier(LiquidGlassCapsuleModifier(tint: tint))
    }
}

/// Minimalist MineRadio-style source badge (subtle dot + mono tag).
struct PlatformBadge: View {
    let platform: MusicPlatform
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(DuotoneDesign.platformColor(platform))
                .frame(width: 5.5, height: 5.5)
            if !compact {
                Text(platform.shortTag)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DuotoneDesign.ink.opacity(0.75))
            }
        }
        .padding(.horizontal, compact ? 4 : 6)
        .padding(.vertical, 2.5)
        .background(Color.white.opacity(0.07), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
    }
}
