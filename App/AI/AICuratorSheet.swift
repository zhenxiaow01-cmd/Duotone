import DuotoneCore
import SwiftUI
import UIKit

/// Interactive AI Music Director sheet that curates playlists into harmonious listening arcs,
/// visualizes before/after energy curves, and applies or forks the sequence with one tap.
struct AICuratorSheet: View {
    let playlist: UnifiedPlaylist
    let tracks: [UnifiedTrack]
    @ObservedObject var libraryVM: LibraryViewModel
    var onApplied: ((UnifiedPlaylist) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var selectedStyle: CurationStyle = .goldenArc
    @State private var customPrompt: String = ""
    @State private var isGenerating: Bool = false
    @State private var plan: CurationPlan?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                DuotoneDesign.obsidian.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 20) {
                        playlistOverviewCard
                        styleSelectorSection
                        customPromptField

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.system(size: 13))
                                .foregroundStyle(.red.opacity(0.9))
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                        }

                        generateButton

                        if let plan {
                            curationResultSection(plan: plan)
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("AI 歌单导演台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var playlistOverviewCard: some View {
        let comp = UnifiedPlaylist(name: playlist.name, tracks: tracks).platformComposition
        return HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [DuotoneDesign.cyanAccent, DuotoneDesign.iceCyan],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 52, height: 52)
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(DuotoneDesign.obsidian)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(playlist.name)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                Text("共 \(tracks.count) 首 · AM \(comp.appleMusic) 首 / 网易云 \(comp.netease) 首")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.65))
                Text("当前模型：\(libraryVM.aiConfig.preset.rawValue) (\(libraryVM.aiConfig.model))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(DuotoneDesign.champagne.opacity(0.85))
            }
            Spacer()
        }
        .padding(16)
        .liquidGlassCard(cornerRadius: 20)
    }

    private var styleSelectorSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("选择排歌氛围曲线")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(CurationStyle.allCases) { style in
                    let active = selectedStyle == style
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        selectedStyle = style
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: style.iconName)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(active ? DuotoneDesign.champagne : .white.opacity(0.7))
                                Spacer()
                                if active {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 14))
                                        .foregroundStyle(DuotoneDesign.cyanAccent)
                                }
                            }
                            Text(style.rawValue)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                            Text(style.subtitle)
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.58))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(active ? DuotoneDesign.cyanAccent.opacity(0.14) : Color.white.opacity(0.05))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(active ? DuotoneDesign.cyanAccent.opacity(0.65) : Color.white.opacity(0.1), lineWidth: 1)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var customPromptField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("补充导演指令（可选）")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            TextField("例如：前3首放温柔粤语老歌，中段切到 City Pop，最后用安静纯音乐收尾...", text: $customPrompt, axis: .vertical)
                .lineLimit(2...4)
                .font(.system(size: 14))
                .padding(14)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                )
        }
    }

    private var generateButton: some View {
        Button {
            runCuration()
        } label: {
            HStack(spacing: 10) {
                if isGenerating {
                    ProgressView().tint(DuotoneDesign.obsidian)
                    Text("AI 音乐总监正在试听编排...")
                } else {
                    Image(systemName: "sparkles")
                    Text(plan == nil ? "开始 AI 智能排歌" : "重新编排方案")
                }
            }
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(DuotoneDesign.obsidian)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                LinearGradient(
                    colors: [DuotoneDesign.cyanAccent, DuotoneDesign.iceCyan],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .shadow(color: DuotoneDesign.cyanAccent.opacity(0.32), radius: 16, y: 6)
        }
        .disabled(isGenerating || tracks.count < 2)
    }

    @ViewBuilder
    private func curationResultSection(plan: CurationPlan) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // Editorial note
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("AI 总监导语")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(DuotoneDesign.champagne)
                    Spacer()
                    if !plan.titleSuggestion.isEmpty {
                        Text("建议标题：\(plan.titleSuggestion)")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                Text(plan.editorialNote)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineSpacing(3)
            }
            .padding(16)
            .liquidGlassCard(cornerRadius: 18)

            // Energy Arc Comparison Curve
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("情绪能量曲线对比")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                    Spacer()
                    HStack(spacing: 12) {
                        Label("原顺序", systemImage: "circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.45))
                        Label("AI 编排", systemImage: "circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(DuotoneDesign.cyanAccent)
                    }
                }
                EnergyArcChart(
                    original: plan.originalEnergyBaseline,
                    curated: plan.curatedEnergyCurve
                )
                .frame(height: 112)
            }
            .padding(16)
            .liquidGlassCard(cornerRadius: 18)

            // Action Buttons
            HStack(spacing: 12) {
                if playlist.origin == .hybridLocal {
                    Button {
                        let updated = libraryVM.applyCurationPlan(
                            plan,
                            sourcePlaylist: playlist,
                            saveAsNew: false,
                            promptSummary: selectedStyle.rawValue
                        )
                        onApplied?(updated)
                        dismiss()
                    } label: {
                        Text("应用到当前歌单")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(DuotoneDesign.obsidian)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(DuotoneDesign.cyanAccent, in: RoundedRectangle(cornerRadius: 14))
                    }
                }

                Button {
                    let created = libraryVM.applyCurationPlan(
                        plan,
                        sourcePlaylist: playlist,
                        saveAsNew: true,
                        promptSummary: selectedStyle.rawValue
                    )
                    onApplied?(created)
                    dismiss()
                } label: {
                    Text("另存为新歌单")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                }
            }

            // Track-by-track preview
            VStack(alignment: .leading, spacing: 8) {
                Text("编排预览（共 \(plan.orderedTracks.count) 首）")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))

                ForEach(Array(zip(plan.orderedTracks.indices, plan.orderedTracks)), id: \.1.id) { idx, track in
                    let entry = idx < plan.entries.count ? plan.entries[idx] : nil
                    HStack(spacing: 12) {
                        Text(String(format: "%02d", idx + 1))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(DuotoneDesign.champagne.opacity(0.8))
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(track.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                PlatformBadge(platform: track.platform, compact: true)
                            }
                            HStack(spacing: 6) {
                                Text(track.artist)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.white.opacity(0.55))
                                    .lineLimit(1)
                                if let note = entry?.transitionNote, !note.isEmpty {
                                    Text("· \(note)")
                                        .font(.system(size: 11))
                                        .foregroundStyle(DuotoneDesign.champagne.opacity(0.85))
                                        .lineLimit(1)
                                }
                            }
                        }
                        Spacer()
                        if let entry {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(entry.mood)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.white.opacity(0.1), in: Capsule())
                                Text("E \(entry.energy)")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.45))
                            }
                        }
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 12)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private func runCuration() {
        errorMessage = nil
        isGenerating = true
        let apiKey = KeychainStore.shared.get(.aiApiKey) ?? ""
        let config = libraryVM.aiConfig

        Task {
            do {
                let result = try await AICuratorService.shared.curatePlaylist(
                    tracks: tracks,
                    playlistName: playlist.name,
                    style: selectedStyle,
                    customInstruction: customPrompt,
                    config: config,
                    apiKey: apiKey
                )
                withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                    self.plan = result
                    self.isGenerating = false
                }
            } catch {
                self.errorMessage = error.localizedDescription
                self.isGenerating = false
            }
        }
    }
}

/// Custom dual-line smooth energy curve chart comparing original vs AI-curated flow.
struct EnergyArcChart: View {
    let original: [Int]
    let curated: [Int]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Subtle horizontal reference grid
                VStack {
                    Divider().overlay(Color.white.opacity(0.08))
                    Spacer()
                    Divider().overlay(Color.white.opacity(0.08))
                    Spacer()
                    Divider().overlay(Color.white.opacity(0.08))
                }

                curvePath(values: original, in: geo.size)
                    .stroke(Color.white.opacity(0.32), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))

                filledAreaPath(values: curated, in: geo.size)
                    .fill(
                        LinearGradient(
                            colors: [DuotoneDesign.cyanAccent.opacity(0.32), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                curvePath(values: curated, in: geo.size)
                    .stroke(
                        LinearGradient(
                            colors: [DuotoneDesign.champagne, DuotoneDesign.cyanAccent, DuotoneDesign.iceCyan],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                    )
            }
        }
    }

    private func points(for values: [Int], in size: CGSize) -> [CGPoint] {
        guard values.count > 1 else { return [] }
        let stepX = size.width / CGFloat(values.count - 1)
        return values.enumerated().map { idx, val in
            let norm = CGFloat(min(100, max(0, val))) / 100.0
            let y = size.height * (1.0 - norm * 0.85 - 0.08)
            return CGPoint(x: CGFloat(idx) * stepX, y: y)
        }
    }

    private func curvePath(values: [Int], in size: CGSize) -> Path {
        let pts = points(for: values, in: size)
        var path = Path()
        guard let first = pts.first else { return path }
        path.move(to: first)
        for i in 1..<pts.count {
            let prev = pts[i - 1]
            let cur = pts[i]
            let mid = CGPoint(x: (prev.x + cur.x) * 0.5, y: (prev.y + cur.y) * 0.5)
            path.addQuadCurve(to: mid, control: prev)
        }
        if let last = pts.last { path.addLine(to: last) }
        return path
    }

    private func filledAreaPath(values: [Int], in size: CGSize) -> Path {
        var path = curvePath(values: values, in: size)
        guard !values.isEmpty else { return path }
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.addLine(to: CGPoint(x: 0, y: size.height))
        path.closeSubpath()
        return path
    }
}
