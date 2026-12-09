import DuotoneCore
import SwiftUI
import UIKit

/// High-resolution MineRadio Obsidian-Cyan Editorial Playlist Share Poster rendered via SwiftUI `ImageRenderer`.
struct PlaylistPosterCardView: View {
    let playlistName: String
    let styleName: String
    let plan: CurationPlan
    let coverImage: UIImage?

    var body: some View {
        ZStack {
            // Pitch-black MineRadio radial obsidian backdrop
            LinearGradient(
                colors: [
                    Color(red: 0.014, green: 0.022, blue: 0.036),
                    Color(red: 0.010, green: 0.014, blue: 0.022),
                    Color(red: 0.014, green: 0.018, blue: 0.028)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(DuotoneDesign.cyanAccent.opacity(0.16))
                .frame(width: 280, height: 280)
                .blur(radius: 72)
                .offset(x: -100, y: -220)

            Circle()
                .fill(DuotoneDesign.champagne.opacity(0.12))
                .frame(width: 260, height: 260)
                .blur(radius: 68)
                .offset(x: 110, y: 200)

            VStack(alignment: .leading, spacing: 18) {
                // Header
                HStack {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(DuotoneDesign.cyanAccent)
                            .frame(width: 8, height: 8)
                        Text("DUOTONE · 双韵 AI 导演")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(DuotoneDesign.cyanAccent)
                    }
                    Spacer()
                    Text(styleName)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(DuotoneDesign.champagne)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(DuotoneDesign.champagne.opacity(0.14), in: Capsule())
                }

                // Hero vinyl cover + title
                HStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .fill(Color.black)
                            .frame(width: 96, height: 96)
                            .overlay(Circle().strokeBorder(DuotoneDesign.cyanAccent.opacity(0.35), lineWidth: 1.5))
                        if let coverImage {
                            Image(uiImage: coverImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 72, height: 72)
                                .clipShape(Circle())
                        } else {
                            Image(systemName: "opticaldisc")
                                .font(.system(size: 38, weight: .ultraLight))
                                .foregroundStyle(DuotoneDesign.cyanAccent)
                        }
                        Circle()
                            .fill(Color(red: 0.014, green: 0.018, blue: 0.028))
                            .frame(width: 14, height: 14)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(plan.titleSuggestion.isEmpty ? playlistName : plan.titleSuggestion)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(DuotoneDesign.ink)
                            .lineLimit(2)
                        Text("原歌单：\(playlistName) · 共 \(plan.orderedTracks.count) 首")
                            .font(.system(size: 11.5))
                            .foregroundStyle(DuotoneDesign.muted)
                    }
                    Spacer(minLength: 0)
                }

                // Editorial Note
                Text("“\(plan.editorialNote)”")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(DuotoneDesign.ink.opacity(0.92))
                    .lineSpacing(4)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.7)
                    )

                // Energy Arc Chart
                VStack(alignment: .leading, spacing: 8) {
                    Text("情绪能量曲线")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(DuotoneDesign.muted)
                    EnergyArcChart(
                        original: plan.originalEnergyBaseline,
                        curated: plan.curatedEnergyCurve
                    )
                    .frame(height: 84)
                }
                .padding(12)
                .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                // Curated Top 8 Tracks Preview
                VStack(alignment: .leading, spacing: 7) {
                    Text("精选编程序列")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(DuotoneDesign.muted)

                    ForEach(Array(plan.orderedTracks.prefix(8).enumerated()), id: \.element.id) { idx, track in
                        let entry = idx < plan.entries.count ? plan.entries[idx] : nil
                        HStack(spacing: 10) {
                            Text(String(format: "%02d", idx + 1))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(DuotoneDesign.cyanAccent)
                                .frame(width: 22)
                            Text(track.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(DuotoneDesign.ink)
                                .lineLimit(1)
                            Text("— \(track.artist)")
                                .font(.system(size: 11))
                                .foregroundStyle(DuotoneDesign.muted)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if let mood = entry?.mood {
                                Text(mood)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(DuotoneDesign.champagne)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(DuotoneDesign.champagne.opacity(0.12), in: Capsule())
                            }
                        }
                    }
                    if plan.orderedTracks.count > 8 {
                        Text("… 完整编排共 \(plan.orderedTracks.count) 首跨平台无损曲目")
                            .font(.system(size: 10.5))
                            .foregroundStyle(DuotoneDesign.muted)
                            .padding(.top, 2)
                    }
                }

                Spacer(minLength: 8)

                // Footer
                HStack {
                    Text("Apple Music × 网易云双源无损")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(DuotoneDesign.muted)
                    Spacer()
                    Text("DUOTONE STUDIO")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(DuotoneDesign.cyanAccent.opacity(0.8))
                }
            }
            .padding(24)
        }
        .frame(width: 420, height: 720)
    }
}

@MainActor
enum PlaylistPosterRenderer {
    static func render(
        playlistName: String,
        styleName: String,
        plan: CurationPlan,
        coverImage: UIImage?
    ) -> UIImage? {
        let view = PlaylistPosterCardView(
            playlistName: playlistName,
            styleName: styleName,
            plan: plan,
            coverImage: coverImage
        )
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3.0
        return renderer.uiImage
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
