import DuotoneCore
import SwiftUI

/// Master visual stage themes combining all three luxury aesthetics requested by the user.
enum VisualStageMode: String, CaseIterable, Identifiable, Codable {
    case auraGlass = "流光液态"
    case vinylAtelier = "精密黑胶"
    case shaderStage = "艺术舞台"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .auraGlass: return "sparkles.rectangle.stack"
        case .vinylAtelier: return "opticaldisc"
        case .shaderStage: return "wand.and.stars"
        }
    }
}

/// Editorial design tokens for Duotone's dark obsidian × Liquid Glass luxury identity.
enum DuotoneDesign {
    static let obsidian = Color(red: 0.035, green: 0.035, blue: 0.048)
    static let charcoal = Color(red: 0.075, green: 0.075, blue: 0.095)
    static let appleRose = Color(red: 0.98, green: 0.18, blue: 0.30)
    static let neteaseVermilion = Color(red: 0.92, green: 0.10, blue: 0.18)
    static let champagne = Color(red: 0.95, green: 0.87, blue: 0.74)

    static func platformColor(_ platform: MusicPlatform) -> Color {
        switch platform {
        case .appleMusic: return appleRose
        case .netease: return neteaseVermilion
        }
    }
}

/// Cross-version Liquid Glass surface modifier:
/// Uses native iOS 26/27 `.glassEffect(...)` when available, with a hand-crafted specular glass fallback on iOS 17-25.
struct LiquidGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat
    var tint: Color?
    var interactive: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(
                    (tint != nil ? Glass.regular.tint(tint!.opacity(0.22)) : Glass.regular)
                        .interactive(interactive),
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
        } else {
            fallbackGlass(content)
        }
    }

    @ViewBuilder
    private func fallbackGlass(_ content: Content) -> some View {
        content
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                    if let tint {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(tint.opacity(0.10))
                    }
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.32),
                                    Color.white.opacity(0.08),
                                    Color.white.opacity(0.16)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.85
                        )
                }
            }
            .shadow(color: .black.opacity(0.36), radius: 18, x: 0, y: 10)
    }
}

struct LiquidGlassCapsuleModifier: ViewModifier {
    var tint: Color?

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(
                (tint != nil ? Glass.regular.tint(tint!.opacity(0.24)) : Glass.regular).interactive(true),
                in: Capsule()
            )
        } else {
            fallbackCapsule(content)
        }
    }

    @ViewBuilder
    private func fallbackCapsule(_ content: Content) -> some View {
        content
            .background {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(
                        Capsule()
                            .fill((tint ?? .clear).opacity(tint == nil ? 0 : 0.14))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(0.34), .white.opacity(0.08)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.8
                            )
                    )
            }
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

/// Subtle, refined source dot + short label indicating Apple Music vs NetEase Cloud Music.
struct PlatformBadge: View {
    let platform: MusicPlatform
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(DuotoneDesign.platformColor(platform))
                .frame(width: 6, height: 6)
                .shadow(color: DuotoneDesign.platformColor(platform).opacity(0.75), radius: 3)
            if !compact {
                Text(platform.shortTag)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.78))
            }
        }
        .padding(.horizontal, compact ? 5 : 7)
        .padding(.vertical, 3)
        .background(Color.white.opacity(0.08), in: Capsule())
    }
}
