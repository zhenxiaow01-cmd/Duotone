import DuotoneCore
import DuotoneShaders
import SwiftUI
import UIKit

enum InspectorTab: String, CaseIterable, Identifiable {
    case lyrics = "歌词"
    case library = "歌单"
    case search = "搜索"
    case queue = "队列"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .lyrics: return "quote.bubble"
        case .library: return "music.note.list"
        case .search: return "magnifyingglass"
        case .queue: return "list.bullet"
        }
    }
}

/// Master single-view-tree root adapting fluidly across all 3 iPhone Duo postures
/// (Compact Outer / Unfolded Flat Dual-Pane / Tabletop Half-Folded) without tearing down audio or Metal rendering.
struct DuotoneRootView: View {
    @StateObject private var player = UnifiedPlayerController.shared
    @StateObject private var libraryVM = LibraryViewModel()
    @StateObject private var colorExtractor = AlbumColorExtractor()

    @AppStorage("visualStageMode") private var stageModeRaw: String = VisualStageMode.auraGlass.rawValue
    @AppStorage("shaderPreset") private var shaderPresetRaw: Int = ShaderStagePreset.auraMesh.rawValue

    @State private var hingeDegrees: Double?
    @State private var hingeClosed: Bool = false
    @State private var manualTabletopPreview: Bool = false

    @State private var activeTab: InspectorTab = .library
    @State private var showCompactDrawer: Bool = false
    @State private var showLoginSheet: Bool = false
    @State private var showSettingsSheet: Bool = false
    @State private var trackForPlaylistSheet: UnifiedTrack?
    @State private var showQuickAICurator: Bool = false

    private var stageMode: Binding<VisualStageMode> {
        Binding(
            get: { VisualStageMode(rawValue: stageModeRaw) ?? .auraGlass },
            set: { stageModeRaw = $0.rawValue }
        )
    }

    private var shaderPreset: Binding<ShaderStagePreset> {
        Binding(
            get: { ShaderStagePreset(rawValue: shaderPresetRaw) ?? .auraMesh },
            set: { shaderPresetRaw = $0.rawValue }
        )
    }

    var body: some View {
        GeometryReader { geo in
            let duo = DuoHardwareProbe.resolveLayout(
                geo: geo,
                hingeDegrees: hingeDegrees,
                isClosed: hingeClosed,
                manualTabletopPreview: manualTabletopPreview
            )

            ZStack(alignment: .topLeading) {
                // 1. Persistent 1x1 Apple Music Web Engine host (never rebuilt on fold/unfold)
                AppleMusicHiddenHostView(bridge: player.appleBridge)
                    .frame(width: 1, height: 1)
                    .opacity(0.01)

                // 2. Full-bleed audio-reactive Metal Stage Background
                MetalStageView(
                    preset: shaderPreset.wrappedValue,
                    palette: colorExtractor.palette,
                    bass: player.spectrum.bass,
                    mid: player.spectrum.mid,
                    treble: player.spectrum.treble
                )
                .ignoresSafeArea()

                // 3. Adaptive 3-Posture Layout Engine
                switch duo.posture {
                case .compactOuter:
                    compactOuterLayout(duo: duo, safeArea: geo.safeAreaInsets)

                case .unfoldedFlat, .bookVertical:
                    splitEditorialLayout(duo: duo, safeArea: geo.safeAreaInsets)

                case .tabletopHorizontal:
                    tabletopHalfFoldLayout(duo: duo, safeArea: geo.safeAreaInsets)
                }

                // Error toast overlay
                if let banner = player.errorBanner {
                    VStack {
                        Spacer()
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.yellow)
                            Text(banner)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                            Button {
                                player.errorBanner = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.7))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .liquidGlassCapsule()
                        .padding(.bottom, 96)
                    }
                    .frame(maxWidth: .infinity)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .observeDuoHinge(degrees: $hingeDegrees, isClosed: $hingeClosed)
        .task {
            await libraryVM.bootstrap()
        }
        .onChange(of: player.currentTrack?.artworkURL) { _, newURL in
            colorExtractor.update(artworkURL: newURL)
        }
        .sheet(isPresented: $showCompactDrawer) {
            compactDrawerSheet
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(.ultraThinMaterial)
        }
        .sheet(isPresented: $showLoginSheet) {
            DualAccountLoginView(libraryVM: libraryVM)
        }
        .sheet(isPresented: $showSettingsSheet) {
            SettingsView(
                libraryVM: libraryVM,
                stageMode: stageMode,
                shaderPreset: shaderPreset,
                showLoginSheet: $showLoginSheet
            )
        }
        .sheet(item: $trackForPlaylistSheet) { track in
            AddToPlaylistSheet(track: track, libraryVM: libraryVM)
        }
        .sheet(isPresented: $showQuickAICurator) {
            if let firstHybrid = libraryVM.hybridPlaylists.first {
                AICuratorSheet(playlist: firstHybrid, tracks: firstHybrid.tracks, libraryVM: libraryVM)
            }
        }
    }

    // MARK: - Posture 1: Outer Display (5.4" Compact / Standard iPhone)

    private func compactOuterLayout(duo: DuoStageGeometry, safeArea: EdgeInsets) -> some View {
        VStack(spacing: 10) {
            topChromeBar(showPostureToggle: true)
                .padding(.top, max(safeArea.top, duo.topSafeInsetForCamera) + 4)
                .padding(.horizontal, 16)

            GeometryReader { stageGeo in
                VisualStageCenterpiece(
                    track: player.currentTrack,
                    artwork: colorExtractor.artworkImage,
                    isPlaying: player.isPlaying,
                    stageMode: stageMode.wrappedValue,
                    spectrum: player.spectrum,
                    accentColor: colorExtractor.accentColor,
                    availableSize: stageGeo.size,
                    lyrics: player.lyrics,
                    currentTime: player.currentTime,
                    onSeek: { player.seek(to: $0) }
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 12)

            transportConsole(compact: duo.canvasSize.height < 720)
                .padding(.horizontal, 16)

            // Bottom Liquid Glass Dock
            HStack(spacing: 0) {
                ForEach(InspectorTab.allCases) { tab in
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        activeTab = tab
                        showCompactDrawer = true
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: tab.iconName)
                                .font(.system(size: 16, weight: .semibold))
                            Text(tab.rawValue)
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(.white.opacity(0.86))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .liquidGlassCapsule(tint: colorExtractor.accentColor)
            .padding(.horizontal, 20)
            .padding(.bottom, max(safeArea.bottom, 12))
        }
        .frame(width: duo.canvasSize.width, height: duo.canvasSize.height)
    }

    // MARK: - Posture 2: Unfolded Flat (7.6" Inner Screen) / Book Vertical Fold

    private func splitEditorialLayout(duo: DuoStageGeometry, safeArea: EdgeInsets) -> some View {
        ZStack(alignment: .topLeading) {
            // Left Pane: Luxury Visual Stage + Transport Controls
            VStack(spacing: 12) {
                topChromeBar(showPostureToggle: true)
                    .padding(.top, max(safeArea.top, 14))
                    .padding(.horizontal, 16)

                GeometryReader { stageGeo in
                    VisualStageCenterpiece(
                        track: player.currentTrack,
                        artwork: colorExtractor.artworkImage,
                        isPlaying: player.isPlaying,
                        stageMode: stageMode.wrappedValue,
                        spectrum: player.spectrum,
                        accentColor: colorExtractor.accentColor,
                        availableSize: stageGeo.size,
                        lyrics: player.lyrics,
                        currentTime: player.currentTime,
                        onSeek: { player.seek(to: $0) }
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 10)

                transportConsole(compact: duo.stageRect.height < 640)
                    .padding(.horizontal, 16)
                    .padding(.bottom, max(safeArea.bottom, 14))
            }
            .frame(width: duo.stageRect.width, height: duo.stageRect.height)
            .offset(x: duo.stageRect.minX, y: duo.stageRect.minY)

            // Right Pane: Liquid Glass Tabbed Inspector (strictly avoids central fold seam)
            if let right = duo.inspectorRect {
                VStack(spacing: 12) {
                    inspectorTabBar
                        .padding(.top, max(safeArea.top, 14))
                        .padding(.horizontal, 14)

                    inspectorContent
                }
                .frame(width: right.width, height: right.height)
                .liquidGlassCard(cornerRadius: 28, tint: colorExtractor.accentColor)
                .padding(.vertical, 8)
                .padding(.trailing, 8)
                .offset(x: right.minX, y: right.minY)
            }
        }
    }

    // MARK: - Posture 3: Tabletop Half-Folded (Upper Display Stage + Lower Hi-Fi Console)

    private func tabletopHalfFoldLayout(duo: DuoStageGeometry, safeArea: EdgeInsets) -> some View {
        ZStack(alignment: .topLeading) {
            // Upper Half: Pure Gallery Display Stage (Artwork / Vinyl / Metal Lyrics, zero clutter)
            ZStack {
                VisualStageCenterpiece(
                    track: player.currentTrack,
                    artwork: colorExtractor.artworkImage,
                    isPlaying: player.isPlaying,
                    stageMode: stageMode.wrappedValue,
                    spectrum: player.spectrum,
                    accentColor: colorExtractor.accentColor,
                    availableSize: CGSize(width: duo.stageRect.width - 36, height: duo.stageRect.height - 24),
                    lyrics: player.lyrics,
                    currentTime: player.currentTime,
                    onSeek: { player.seek(to: $0) }
                )
            }
            .frame(width: duo.stageRect.width, height: duo.stageRect.height)
            .offset(x: duo.stageRect.minX, y: duo.stageRect.minY)

            // Subtle physical hinge matte mask
            if let seam = duo.hingeSeamRect {
                Rectangle()
                    .fill(Color.black.opacity(0.65))
                    .frame(width: seam.width, height: seam.height)
                    .offset(x: seam.minX, y: seam.minY)
            }

            // Lower Half: Tactile Hi-Fi Console + Quick Controls + Inspector
            if let bottom = duo.inspectorRect {
                VStack(spacing: 12) {
                    topChromeBar(showPostureToggle: true)
                        .padding(.horizontal, 18)
                        .padding(.top, 12)

                    transportConsole(compact: true)
                        .padding(.horizontal, 18)

                    HStack(spacing: 10) {
                        inspectorTabBar
                    }
                    .padding(.horizontal, 18)

                    inspectorContent
                }
                .frame(width: bottom.width, height: bottom.height)
                .background(Color.black.opacity(0.45))
                .offset(x: bottom.minX, y: bottom.minY)
            }
        }
    }

    // MARK: - Shared Luxury Components

    private func topChromeBar(showPostureToggle: Bool) -> some View {
        HStack(spacing: 10) {
            // 3-Mode Visual Stage Switcher
            Menu {
                Section("视觉美学舞台") {
                    ForEach(VisualStageMode.allCases) { mode in
                        Button {
                            stageMode.wrappedValue = mode
                        } label: {
                            Label(mode.rawValue, systemImage: mode.iconName)
                        }
                    }
                }
                Section("Metal 动态画布") {
                    ForEach(ShaderStagePreset.allCases) { preset in
                        Button {
                            shaderPreset.wrappedValue = preset
                        } label: {
                            Text(preset.title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: stageMode.wrappedValue.iconName)
                        .font(.system(size: 13, weight: .semibold))
                    Text(stageMode.wrappedValue.rawValue)
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .liquidGlassCapsule()
            }

            Spacer()

            if showPostureToggle {
                Button {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                        manualTabletopPreview.toggle()
                    }
                } label: {
                    Image(systemName: manualTabletopPreview ? "rectangle.split.1x2.fill" : "rectangle.split.1x2")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(manualTabletopPreview ? DuotoneDesign.champagne : .white.opacity(0.8))
                        .frame(width: 34, height: 34)
                        .liquidGlassCapsule()
                }
                .accessibilityLabel("切换半折叠桌面态预览")
            }

            Button {
                showLoginSheet = true
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(libraryVM.appleMusicConnected ? Color.green : DuotoneDesign.appleRose.opacity(0.45))
                        .frame(width: 6, height: 6)
                    Circle()
                        .fill(libraryVM.neteaseProfile != nil ? Color.green : DuotoneDesign.neteaseVermilion.opacity(0.45))
                        .frame(width: 6, height: 6)
                }
                .padding(.horizontal, 10)
                .frame(height: 34)
                .liquidGlassCapsule()
            }

            Button {
                showSettingsSheet = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 34, height: 34)
                    .liquidGlassCapsule()
            }
        }
    }

    private func transportConsole(compact: Bool) -> some View {
        VStack(spacing: compact ? 10 : 14) {
            // Track Meta + Favorite + Add to Hybrid Playlist
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(player.currentTrack?.title ?? "双韵 Duotone")
                            .font(.system(size: compact ? 17 : 20, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let platform = player.currentTrack?.platform {
                            PlatformBadge(platform: platform)
                        }
                    }
                    Text(player.currentTrack?.artist ?? "登录 Apple Music 与网易云，开启双源音乐旅程")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }

                Spacer()

                if let track = player.currentTrack {
                    let liked = libraryVM.isFavorited(track)
                    Button {
                        libraryVM.toggleFavorite(track)
                    } label: {
                        Image(systemName: liked ? "heart.fill" : "heart")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(liked ? DuotoneDesign.appleRose : .white.opacity(0.75))
                            .frame(width: 36, height: 36)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }

                    Button {
                        trackForPlaylistSheet = track
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 36, height: 36)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                }
            }

            // Progress Scrubber
            VStack(spacing: 4) {
                Slider(
                    value: Binding(
                        get: { player.currentTime },
                        set: { player.seek(to: $0) }
                    ),
                    in: 0...max(player.duration, 1)
                )
                .tint(colorExtractor.accentColor)

                HStack {
                    Text(formatTime(player.currentTime))
                    Spacer()
                    if let quality = player.currentTrack?.quality {
                        Text(quality.rawValue)
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(DuotoneDesign.champagne.opacity(0.8))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.08), in: Capsule())
                    }
                    Spacer()
                    Text(formatTime(player.duration))
                }
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.5))
            }

            // Primary Playback Controls
            HStack(spacing: compact ? 22 : 28) {
                Button {
                    player.shuffleEnabled.toggle()
                } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(player.shuffleEnabled ? DuotoneDesign.champagne : .white.opacity(0.55))
                }

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    player.previousTrack()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.white)
                }

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    player.togglePlayPause()
                } label: {
                    ZStack {
                        Circle()
                            .fill(.white)
                            .frame(width: compact ? 50 : 58, height: compact ? 50 : 58)
                            .shadow(color: colorExtractor.accentColor.opacity(0.45), radius: 14, y: 4)
                        if player.isLoadingTrack {
                            ProgressView().tint(.black)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: compact ? 20 : 23, weight: .bold))
                                .foregroundStyle(.black)
                                .offset(x: player.isPlaying ? 0 : 1.5)
                        }
                    }
                }

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    player.nextTrack()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.white)
                }

                Button {
                    player.repeatMode.cycle()
                } label: {
                    Image(systemName: player.repeatMode.iconName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.55) : DuotoneDesign.champagne)
                }
            }
        }
        .padding(compact ? 14 : 18)
        .liquidGlassCard(cornerRadius: 26, tint: colorExtractor.accentColor)
    }

    private var inspectorTabBar: some View {
        HStack(spacing: 6) {
            ForEach(InspectorTab.allCases) { tab in
                let selected = activeTab == tab
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        activeTab = tab
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.iconName)
                            .font(.system(size: 12, weight: .semibold))
                        Text(tab.rawValue)
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundStyle(selected ? .black : .white.opacity(0.75))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(selected ? Color.white : Color.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var inspectorContent: some View {
        switch activeTab {
        case .lyrics:
            KineticLyricsView(
                lines: player.lyrics,
                currentTime: player.currentTime,
                accentColor: colorExtractor.accentColor,
                onSeek: { player.seek(to: $0) }
            )
        case .library:
            UnifiedLibraryView(libraryVM: libraryVM, onOpenLogin: { showLoginSheet = true })
        case .search:
            UnifiedSearchView(libraryVM: libraryVM)
        case .queue:
            queueListView
        }
    }

    private var queueListView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("待播队列（\(player.queue.count) 首）")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                if player.queue.count >= 2 {
                    Button {
                        let temp = UnifiedPlaylist(name: "当前待播队列", tracks: player.queue)
                        _ = libraryVM.createHybridPlaylist(name: "待播队列快照", initialTracks: temp.tracks)
                        showQuickAICurator = true
                    } label: {
                        Label("AI 排队列", systemImage: "wand.and.stars")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(DuotoneDesign.champagne)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.1), in: Capsule())
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)

            if player.queue.isEmpty {
                Spacer()
                Text("队列空空如也，去歌单或搜索点一首歌吧")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 4) {
                        ForEach(player.queue) { track in
                            TrackRowView(
                                track: track,
                                isCurrent: player.currentTrack?.id == track.id,
                                isFavorited: libraryVM.isFavorited(track),
                                onPlay: { player.play(track: track, in: player.queue) },
                                onToggleFavorite: { libraryVM.toggleFavorite(track) },
                                onAddToPlaylist: { trackForPlaylistSheet = track },
                                onPlayNext: { player.playNext(track) }
                            )
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
        }
    }

    private var compactDrawerSheet: some View {
        VStack(spacing: 12) {
            inspectorTabBar
                .padding(.horizontal, 16)
                .padding(.top, 18)
            inspectorContent
        }
        .preferredColorScheme(.dark)
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.isFinite ? seconds : 0))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
