import DuotoneCore
import SwiftUI
import UIKit

private enum AIDirectorTab: String, CaseIterable, Identifiable {
    case sequence = "AI 智能排歌"
    case discover = "AI 懂你补歌"
    var id: String { rawValue }
}

private struct ResolvedCompanionSuggestion: Identifiable {
    let id: String
    let recommendation: AICompanionRecommendation
    let matchedTrack: UnifiedTrack?
    var added: Bool = false
}

/// Interactive AI Music Director sheet:
/// 1. Curates playlists into harmonious listening arcs with before/after energy curves & shareable 3x posters.
/// 2. Discovers matching companion tracks via AI and resolves them across both Apple Music & NetEase Cloud Music.
struct AICuratorSheet: View {
    let playlist: UnifiedPlaylist
    let tracks: [UnifiedTrack]
    @ObservedObject var libraryVM: LibraryViewModel
    var onApplied: ((UnifiedPlaylist) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var activeTab: AIDirectorTab = .sequence
    @State private var selectedStyle: CurationStyle = .goldenArc
    @State private var customPrompt: String = ""

    // Sequencing state
    @State private var isGenerating: Bool = false
    @State private var plan: CurationPlan?
    @State private var errorMessage: String?
    @State private var posterImage: UIImage?
    @State private var showPosterShare: Bool = false
    @State private var isRenderingPoster: Bool = false

    // Discovery ("AI 懂你补歌") state
    @State private var isDiscovering: Bool = false
    @State private var discoveryStatus: String = ""
    @State private var suggestions: [ResolvedCompanionSuggestion] = []
    @State private var discoveryError: String?

    var body: some View {
        NavigationStack {
            ZStack {
                DuotoneDesign.obsidian.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 18) {
                        playlistOverviewCard
                        directorModePicker
                        styleSelectorSection
                        customPromptField

                        if activeTab == .sequence {
                            if let errorMessage {
                                errorBox(errorMessage)
                            }
                            generateButton
                            if let plan {
                                curationResultSection(plan: plan)
                            }
                        } else {
                            if let discoveryError {
                                errorBox(discoveryError)
                            }
                            discoverButton
                            if !suggestions.isEmpty {
                                companionSuggestionsSection
                            }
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
                        .foregroundStyle(DuotoneDesign.cyanAccent)
                }
            }
            .sheet(isPresented: $showPosterShare) {
                if let posterImage {
                    ActivityShareSheet(items: [posterImage])
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var directorModePicker: some View {
        HStack(spacing: 6) {
            ForEach(AIDirectorTab.allCases) { tab in
                let selected = activeTab == tab
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        activeTab = tab
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab == .sequence ? "waveform.path.ecg" : "sparkle.magnifyingglass")
                            .font(.system(size: 12, weight: .bold))
                        Text(tab.rawValue)
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(selected ? DuotoneDesign.obsidian : DuotoneDesign.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(selected ? DuotoneDesign.cyanAccent : Color.white.opacity(0.06), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func errorBox(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 13))
            .foregroundStyle(.red.opacity(0.92))
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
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
            Text(activeTab == .sequence ? "选择排歌氛围曲线" : "选择补歌目标氛围")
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
            TextField(
                activeTab == .sequence
                    ? "例如：前3首放温柔粤语老歌，中段切到 City Pop，最后用安静纯音乐收尾..."
                    : "例如：帮我补几首 90 年代港风 R&B 或山下达郎风格的城市流行...",
                text: $customPrompt,
                axis: .vertical
            )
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

    private var discoverButton: some View {
        Button {
            runCompanionDiscovery()
        } label: {
            HStack(spacing: 10) {
                if isDiscovering {
                    ProgressView().tint(DuotoneDesign.obsidian)
                    Text(discoveryStatus.isEmpty ? "AI 正在分析曲风并跨平台检索..." : discoveryStatus)
                } else {
                    Image(systemName: "sparkle.magnifyingglass")
                    Text(suggestions.isEmpty ? "AI 懂你补歌（跨双平台匹配）" : "换一批 AI 补歌推荐")
                }
            }
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(DuotoneDesign.obsidian)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                LinearGradient(
                    colors: [DuotoneDesign.champagne, DuotoneDesign.cyanAccent],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .shadow(color: DuotoneDesign.cyanAccent.opacity(0.28), radius: 14, y: 6)
        }
        .disabled(isDiscovering || tracks.isEmpty)
    }

    // MARK: - Companion Discovery Results

    private var companionSuggestionsSection: some View {
        let playableUnadded = suggestions.filter { $0.matchedTrack != nil && !$0.added }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("跨平台匹配结果（\(suggestions.compactMap(\.matchedTrack).count)/\(suggestions.count) 可播）")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(DuotoneDesign.ink)
                Spacer()
                if !playableUnadded.isEmpty {
                    Button {
                        addAllMatchedSuggestions()
                    } label: {
                        Text("全部加入歌单")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(DuotoneDesign.obsidian)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(DuotoneDesign.cyanAccent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            ForEach(suggestions.indices, id: \.self) { idx in
                let item = suggestions[idx]
                HStack(spacing: 10) {
                    if let matched = item.matchedTrack {
                        Button {
                            UnifiedPlayerController.shared.play(track: matched)
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(DuotoneDesign.cyanAccent.opacity(0.16))
                                    .frame(width: 36, height: 36)
                                Image(systemName: "play.fill")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(DuotoneDesign.cyanAccent)
                            }
                        }
                        .buttonStyle(.plain)
                    } else {
                        Circle()
                            .fill(Color.white.opacity(0.06))
                            .frame(width: 36, height: 36)
                            .overlay(
                                Image(systemName: "music.note")
                                    .font(.system(size: 12))
                                    .foregroundStyle(DuotoneDesign.muted)
                            )
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(item.matchedTrack?.title ?? item.recommendation.title)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(DuotoneDesign.ink)
                                .lineLimit(1)
                            if let plat = item.matchedTrack?.platform {
                                PlatformBadge(platform: plat, compact: true)
                            }
                        }
                        Text("\(item.matchedTrack?.artist ?? item.recommendation.artist) · \(item.recommendation.reason)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(DuotoneDesign.champagne.opacity(0.86))
                            .lineLimit(2)
                    }

                    Spacer(minLength: 4)

                    if let matched = item.matchedTrack {
                        Button {
                            addSingleSuggestion(at: idx, track: matched)
                        } label: {
                            Image(systemName: item.added ? "checkmark.circle.fill" : "plus.circle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(item.added ? DuotoneDesign.muted : DuotoneDesign.cyanAccent)
                        }
                        .buttonStyle(.plain)
                        .disabled(item.added)
                    } else {
                        Text("未搜到")
                            .font(.system(size: 10))
                            .foregroundStyle(DuotoneDesign.muted)
                    }
                }
                .padding(12)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    // MARK: - Curation Plan Results & Poster Export

    @ViewBuilder
    private func curationResultSection(plan: CurationPlan) -> some View {
        VStack(alignment: .leading, spacing: 16) {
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

            // Action Buttons (Apply / Fork / Share Poster)
            HStack(spacing: 10) {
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
                        Text("应用到当前")
                            .font(.system(size: 13.5, weight: .bold))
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
                    Text("另存新歌单")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                }

                Button {
                    exportPoster(plan: plan)
                } label: {
                    HStack(spacing: 5) {
                        if isRenderingPoster {
                            ProgressView().scaleEffect(0.75).tint(DuotoneDesign.champagne)
                        } else {
                            Image(systemName: "photo.artframe")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        Text("分享海报")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(DuotoneDesign.champagne)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
                    .background(DuotoneDesign.champagne.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(DuotoneDesign.champagne.opacity(0.35), lineWidth: 0.8)
                    )
                }
                .disabled(isRenderingPoster)
            }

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

    // MARK: - Actions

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

    private func runCompanionDiscovery() {
        discoveryError = nil
        isDiscovering = true
        discoveryStatus = "AI 正在分析曲风并推荐补歌..."
        let apiKey = KeychainStore.shared.get(.aiApiKey) ?? ""
        let config = libraryVM.aiConfig

        Task {
            do {
                let recs = try await AICuratorService.shared.recommendCompanionTracks(
                    basedOn: tracks,
                    playlistName: playlist.name,
                    style: selectedStyle,
                    customInstruction: customPrompt,
                    count: 8,
                    config: config,
                    apiKey: apiKey
                )
                self.discoveryStatus = "正在跨 Apple Music & 网易云检索 \(recs.count) 首曲目..."
                var resolved: [ResolvedCompanionSuggestion] = []
                let amSignedIn = await AppleMusicAPIClient.shared.isAuthenticated

                for rec in recs {
                    let query = "\(rec.title) \(rec.artist)"
                    async let ncmTask: [UnifiedTrack] = {
                        (try? await NetEaseClient.shared.searchTracks(query: query, limit: 3)) ?? []
                    }()
                    async let amTask: [UnifiedTrack] = {
                        guard amSignedIn else { return [] }
                        return (try? await AppleMusicAPIClient.shared.searchCatalog(query: query, limit: 3)) ?? []
                    }()

                    let (ncmHits, amHits) = await (ncmTask, amTask)
                    let match = pickBestMatch(for: rec, candidates: ncmHits + amHits)
                    resolved.append(ResolvedCompanionSuggestion(id: rec.id, recommendation: rec, matchedTrack: match))
                }
                withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                    self.suggestions = resolved
                    self.isDiscovering = false
                    self.discoveryStatus = ""
                }
            } catch {
                self.discoveryError = error.localizedDescription
                self.isDiscovering = false
                self.discoveryStatus = ""
            }
        }
    }

    private func pickBestMatch(for rec: AICompanionRecommendation, candidates: [UnifiedTrack]) -> UnifiedTrack? {
        let targetT = LyricsParser.cleanTitleForMatching(rec.title).lowercased()
        let targetA = rec.artist.lowercased()
        return candidates.first { cand in
            let ct = LyricsParser.cleanTitleForMatching(cand.title).lowercased()
            let ca = cand.artist.lowercased()
            return (ct.contains(targetT) || targetT.contains(ct)) && (ca.contains(targetA) || targetA.contains(ca))
        } ?? candidates.first
    }

    private func ensureTargetHybridPlaylistId() -> String {
        if playlist.origin == .hybridLocal {
            return playlist.id
        }
        let existingName = "\(playlist.name) · AI 补歌版"
        if let existing = libraryVM.hybridPlaylists.first(where: { $0.name == existingName }) {
            return existing.id
        }
        let created = libraryVM.createHybridPlaylist(name: existingName, initialTracks: tracks)
        return created.id
    }

    private func addSingleSuggestion(at index: Int, track: UnifiedTrack) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let targetId = ensureTargetHybridPlaylistId()
        libraryVM.addTrack(track, toHybridPlaylistId: targetId)
        suggestions[index].added = true
        UnifiedPlayerController.shared.showBanner("已加入「\(track.title)」")
    }

    private func addAllMatchedSuggestions() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let targetId = ensureTargetHybridPlaylistId()
        var count = 0
        for idx in suggestions.indices {
            if let track = suggestions[idx].matchedTrack, !suggestions[idx].added {
                libraryVM.addTrack(track, toHybridPlaylistId: targetId)
                suggestions[idx].added = true
                count += 1
            }
        }
        if count > 0 {
            UnifiedPlayerController.shared.showBanner("已批量加入 \(count) 首 AI 补歌到歌单")
        }
    }

    private func exportPoster(plan: CurationPlan) {
        isRenderingPoster = true
        let coverURL = plan.orderedTracks.first?.artworkURL ?? playlist.coverURL
        Task {
            var coverImg: UIImage?
            if let coverURL, let (data, _) = try? await URLSession.shared.data(from: coverURL) {
                coverImg = UIImage(data: data)
            }
            let rendered = PlaylistPosterRenderer.render(
                playlistName: playlist.name,
                styleName: selectedStyle.rawValue,
                plan: plan,
                coverImage: coverImg
            )
            self.isRenderingPoster = false
            if let rendered {
                self.posterImage = rendered
                self.showPosterShare = true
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
