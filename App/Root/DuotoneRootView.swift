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
/// (Full-bleed Compact Outer / Unfolded Flat Dual-Pane / Tabletop Half-Folded) without tearing down audio or Metal rendering.
struct DuotoneRootView: View {
    @StateObject private var player = UnifiedPlayerController.shared
    @StateObject private var libraryVM = LibraryViewModel()
    @StateObject private var colorExtractor = AlbumColorExtractor()

    @AppStorage("visualStageMode") private var stageModeRaw: String = VisualStageMode.auraGlass.rawValue
    @AppStorage("shaderPreset") private var shaderPresetRaw: Int = ShaderStagePreset.particleGalaxy.rawValue
    @AppStorage("particleDensity") private var particleDensity: Double = 1.05
    @AppStorage("bloomIntensity") private var bloomIntensity: Double = 1.15
    @AppStorage("motionSpeed") private var motionSpeed: Double = 1.0
    @AppStorage("spatial3DLyrics") private var spatial3DLyrics: Bool = true
    @State private var immersiveMode: Bool = false
    @State private var showVisualStudio: Bool = false

    @Environment(\.scenePhase) private var scenePhase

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
            get: { ShaderStagePreset(rawValue: shaderPresetRaw) ?? .particleGalaxy },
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

                // 2. Edge-to-edge 120Hz MineRadio Particle Galaxy & Audio-Reactive Metal Background
                MetalStageView(
                    preset: shaderPreset.wrappedValue,
                    palette: colorExtractor.palette,
                    bass: player.spectrum.bass,
                    mid: player.spectrum.mid,
                    treble: player.spectrum.treble,
                    density: Float(particleDensity),
                    bloom: Float(bloomIntensity),
                    speed: Float(motionSpeed)
                )
                .frame(width: geo.size.width, height: geo.size.height)
                .onTapGesture {
                    if immersiveMode {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                            immersiveMode = false
                        }
                    }
                }

                // 3. Adaptive 3-Posture Full-Bleed Layout Engine
                switch duo.posture {
                case .compactOuter:
                    compactOuterLayout(duo: duo, safeArea: geo.safeAreaInsets)

                case .unfoldedFlat, .bookVertical:
                    splitEditorialLayout(duo: duo, safeArea: geo.safeAreaInsets)

                case .tabletopHorizontal:
                    tabletopHalfFoldLayout(duo: duo, safeArea: geo.safeAreaInsets)
                }

                // 4. Non-obstructive top toast banner (never covers transport controls!)
                if let banner = player.errorBanner {
                    VStack {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(DuotoneDesign.champagne)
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
                        .padding(.vertical, 9)
                        .liquidGlassCapsule()
                        .padding(.top, max(geo.safeAreaInsets.top, duo.topSafeInsetForCamera) + 52)
                        .padding(.horizontal, 20)
                        Spacer()
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .observeDuoHinge(degrees: $hingeDegrees, isClosed: $hingeClosed)
        .task {
            applyPreviewEnvironmentIfRequested()
            await libraryVM.bootstrap()
            GlassTiltMotion.shared.startIfAllowed()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                GlassTiltMotion.shared.startIfAllowed()
            } else {
                GlassTiltMotion.shared.stop()
            }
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
        .sheet(isPresented: $showVisualStudio) {
            VisualStudioSheet(
                stageMode: stageMode,
                shaderPreset: shaderPreset,
                particleDensity: $particleDensity,
                bloomIntensity: $bloomIntensity,
                motionSpeed: $motionSpeed,
                spatial3DLyrics: $spatial3DLyrics,
                immersiveMode: $immersiveMode
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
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

    // MARK: - Window Safe Area Insets (prevents Dynamic Island & home bar overlap while staying full-bleed!)

    private var windowSafeInsets: UIEdgeInsets {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        return scene?.keyWindow?.safeAreaInsets ?? UIEdgeInsets(top: 54, left: 0, bottom: 24, right: 0)
    }

    // MARK: - Posture 1: Edge-to-Edge Outer Display (5.4" Compact / Standard iPhone)

    private func compactOuterLayout(duo: DuoStageGeometry, safeArea: EdgeInsets) -> some View {
        let winInsets = windowSafeInsets
        let topPad = max(safeArea.top, winInsets.top, duo.topSafeInsetForCamera, 20) + 6
        let bottomPad = max(safeArea.bottom, winInsets.bottom, 14)

        return VStack(spacing: 10) {
            if !immersiveMode {
                topChromeBar(showPostureToggle: true)
                    .padding(.top, topPad)
                    .padding(.horizontal, 18)
                    .transition(.move(edge: .top).combined(with: .opacity))
            } else {
                Spacer().frame(height: topPad)
            }

            GeometryReader { stageGeo in
                stageCenterpiece(size: stageGeo.size, compactLyricsAction: {
                    if stageMode.wrappedValue == .shaderStage {
                        stageMode.wrappedValue = .auraGlass
                    } else {
                        activeTab = .lyrics
                        showCompactDrawer = true
                    }
                })
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 14)

            if !immersiveMode {
                transportConsole(compact: duo.canvasSize.height < 710)
                    .padding(.horizontal, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))

                // Airy Liquid Glass Floating Navigation Dock
                HStack(spacing: 0) {
                    ForEach(InspectorTab.allCases) { tab in
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            activeTab = tab
                            showCompactDrawer = true
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: tab.iconName)
                                    .font(.system(size: 15, weight: .semibold))
                                Text(tab.rawValue)
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .liquidGlassCapsule(tint: colorExtractor.accentColor)
                .padding(.horizontal, 22)
                .padding(.bottom, bottomPad)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                Text("轻点屏幕恢复控制栏")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.32))
                    .padding(.bottom, bottomPad + 6)
            }
        }
        .frame(width: duo.canvasSize.width, height: duo.canvasSize.height)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: immersiveMode)
    }

    // MARK: - Posture 2: Unfolded Flat (7.6" Inner Screen) / Book Vertical Fold

    private func splitEditorialLayout(duo: DuoStageGeometry, safeArea: EdgeInsets) -> some View {
        let winInsets = windowSafeInsets
        let topPad = max(safeArea.top, winInsets.top, 18) + 4
        let bottomPad = max(safeArea.bottom, winInsets.bottom, 14)

        return ZStack(alignment: .topLeading) {
            // Left Pane: Luxury Visual Stage + Airy Transport Controls
            VStack(spacing: 12) {
                topChromeBar(showPostureToggle: true)
                    .padding(.top, topPad)
                    .padding(.horizontal, 18)

                GeometryReader { stageGeo in
                    stageCenterpiece(size: stageGeo.size, compactLyricsAction: {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            activeTab = .lyrics
                        }
                    })
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 10)

                transportConsole(compact: duo.stageRect.height < 640)
                    .padding(.horizontal, 18)
                    .padding(.bottom, bottomPad)
            }
            .frame(width: duo.stageRect.width, height: duo.stageRect.height)
            .offset(x: duo.stageRect.minX, y: duo.stageRect.minY)

            // Right Pane: Liquid Glass Tabbed Inspector (strictly avoids central fold seam)
            if let right = duo.inspectorRect {
                VStack(spacing: 12) {
                    inspectorTabBar
                        .padding(.top, topPad)
                        .padding(.horizontal, 14)

                    inspectorContent
                }
                .frame(width: right.width - 10, height: right.height - 16)
                .liquidGlassCard(cornerRadius: 28, tint: colorExtractor.accentColor)
                .offset(x: right.minX + 2, y: right.minY + 8)
            }
        }
    }

    // MARK: - Posture 3: Tabletop Half-Folded (Upper Display Stage + Lower Hi-Fi Console)

    private func tabletopHalfFoldLayout(duo: DuoStageGeometry, safeArea: EdgeInsets) -> some View {
        ZStack(alignment: .topLeading) {
            // Upper Half: Pure Gallery Display Stage (Artwork / Vinyl / Metal Lyrics, zero clutter)
            GeometryReader { upperGeo in
                stageCenterpiece(size: upperGeo.size, compactLyricsAction: {
                    stageMode.wrappedValue = stageMode.wrappedValue == .shaderStage ? .auraGlass : .shaderStage
                })
            }
            .padding(14)
            .frame(width: duo.stageRect.width, height: duo.stageRect.height)
            .offset(x: duo.stageRect.minX, y: duo.stageRect.minY)

            // Subtle physical hinge matte seam
            if let seam = duo.hingeSeamRect {
                Rectangle()
                    .fill(Color.black.opacity(0.65))
                    .frame(width: seam.width, height: seam.height)
                    .offset(x: seam.minX, y: seam.minY)
            }

            // Lower Half: Tactile Hi-Fi Console + Inspector
            if let bottom = duo.inspectorRect {
                VStack(spacing: 10) {
                    topChromeBar(showPostureToggle: true)
                        .padding(.horizontal, 18)
                        .padding(.top, 10)

                    transportConsole(compact: true)
                        .padding(.horizontal, 18)

                    inspectorTabBar
                        .padding(.horizontal, 18)

                    inspectorContent
                        .padding(.bottom, max(safeArea.bottom, 8))
                }
                .frame(width: bottom.width, height: bottom.height)
                .background(Color.black.opacity(0.42))
                .offset(x: bottom.minX, y: bottom.minY)
            }
        }
    }

    private func stageCenterpiece(size: CGSize, compactLyricsAction: @escaping () -> Void) -> some View {
        VisualStageCenterpiece(
            track: player.currentTrack,
            artwork: colorExtractor.artworkImage,
            isPlaying: player.isPlaying,
            stageMode: stageMode.wrappedValue,
            spectrum: player.spectrum,
            accentColor: colorExtractor.accentColor,
            availableSize: size,
            lyrics: player.lyrics,
            isLoadingLyrics: player.isLoadingLyrics,
            spatial3DLyrics: spatial3DLyrics,
            currentTime: player.currentTime,
            onSeek: { player.seek(to: $0) },
            onSkipNext: { player.nextTrack() },
            onSkipPrevious: { player.previousTrack() },
            onTapLyrics: compactLyricsAction,
            onRetryLyrics: { player.reloadLyrics() }
        )
    }

    // MARK: - Shared Luxury Chrome & Transport

    private func topChromeBar(showPostureToggle: Bool) -> some View {
        HStack(spacing: 8) {
            // MineRadio-inspired Live Visual Studio Console Trigger
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showVisualStudio = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: shaderPreset.wrappedValue.iconName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DuotoneDesign.champagne)
                    Text(stageMode.wrappedValue.rawValue)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .liquidGlassCapsule()
            }

            // Immersive Concert Mode Quick Toggle (MineRadio signature)
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                    immersiveMode.toggle()
                }
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 34, height: 34)
                    .liquidGlassCapsule()
            }
            .accessibilityLabel("纯净沉浸观演模式")

            // Sleep Timer Quick Menu (inspired by YinDuo)
            Menu {
                Button("关闭定时") { player.setSleepTimer(minutes: nil) }
                Button("15 分钟后暂停") { player.setSleepTimer(minutes: 15) }
                Button("30 分钟后暂停") { player.setSleepTimer(minutes: 30) }
                Button("60 分钟后暂停") { player.setSleepTimer(minutes: 60) }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: player.sleepRemainingSeconds != nil ? "moon.zzz.fill" : "moon.stars")
                        .font(.system(size: 12, weight: .semibold))
                    if let secs = player.sleepRemainingSeconds {
                        Text("\(max(1, (secs + 59) / 60))m")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                    }
                }
                .foregroundStyle(player.sleepRemainingSeconds != nil ? DuotoneDesign.champagne : .white.opacity(0.82))
                .padding(.horizontal, player.sleepRemainingSeconds != nil ? 10 : 0)
                .frame(minWidth: 34, minHeight: 34)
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
                        .foregroundStyle(manualTabletopPreview ? DuotoneDesign.champagne : .white.opacity(0.82))
                        .frame(width: 34, height: 34)
                        .liquidGlassCapsule()
                }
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

    /// Airy, open editorial transport console (no heavy boxy gray card; lets the 120Hz Metal stage shine through!).
    private func transportConsole(compact: Bool) -> some View {
        VStack(spacing: compact ? 8 : 12) {
            // Track Meta + Heart + Add to Hybrid Playlist
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(player.currentTrack?.title ?? "双韵 Duotone")
                            .font(.system(size: compact ? 18 : 21, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let platform = player.currentTrack?.platform {
                            PlatformBadge(platform: platform)
                        }
                    }
                    Text(player.currentTrack?.artist ?? "Apple Music × 网易云双源无界融合")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DuotoneDesign.champagne.opacity(0.78))
                        .lineLimit(1)
                }

                Spacer()

                if let track = player.currentTrack {
                    let liked = libraryVM.isFavorited(track)
                    Button {
                        libraryVM.toggleFavorite(track)
                    } label: {
                        Image(systemName: liked ? "heart.fill" : "heart")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(liked ? DuotoneDesign.appleRose : .white.opacity(0.85))
                            .frame(width: 36, height: 36)
                            .liquidGlassCapsule()
                    }

                    Button {
                        trackForPlaylistSheet = track
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 36, height: 36)
                            .liquidGlassCapsule()
                    }
                }
            }

            // Custom Magnetic Hairline Scrubber
            DuotoneScrubber(
                currentTime: player.currentTime,
                duration: player.duration,
                accentColor: colorExtractor.accentColor,
                quality: player.currentTrack?.quality,
                onSeek: { player.seek(to: $0) }
            )

            // Primary Playback Controls
            HStack(spacing: compact ? 24 : 30) {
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
                        .shadow(color: .black.opacity(0.35), radius: 6)
                }

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    player.togglePlayPause()
                } label: {
                    ZStack {
                        Circle()
                            .fill(.white)
                            .frame(width: compact ? 50 : 58, height: compact ? 50 : 58)
                            .shadow(color: colorExtractor.accentColor.opacity(0.55), radius: 18, y: 5)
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
                        .shadow(color: .black.opacity(0.35), radius: 6)
                }

                Button {
                    player.repeatMode.cycle()
                } label: {
                    Image(systemName: player.repeatMode.iconName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.55) : DuotoneDesign.champagne)
                }
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 6)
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
                isLoading: player.isLoadingLyrics,
                currentTime: player.currentTime,
                accentColor: colorExtractor.accentColor,
                spatial3D: spatial3DLyrics,
                onSeek: { player.seek(to: $0) },
                onRetry: { player.reloadLyrics() }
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

    /// Optional simulator screenshot preview hook (ONLY active when launched with `DUOTONE_DEMO=1`).
    private func applyPreviewEnvironmentIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard env["DUOTONE_DEMO"] == "1" else { return }
        if let mode = env["DUOTONE_STAGE"], let parsed = VisualStageMode(rawValue: mode) {
            stageModeRaw = parsed.rawValue
        }
        if let shader = env["DUOTONE_SHADER"], let idx = Int(shader) {
            shaderPresetRaw = idx
        }
        let demoTrack = UnifiedTrack(
            platform: .appleMusic,
            platformId: "demo-first-love",
            title: "First Love (Remastered)",
            artist: "宇多田光 · Utada Hikaru",
            album: "First Love",
            duration: 258,
            artworkURL: nil,
            quality: .lossless
        )
        player.loadDemoPreviewState(track: demoTrack)
        libraryVM.appleMusicConnected = true
        libraryVM.neteaseProfile = AccountProfile(platform: .netease, userId: "0", nickname: "双韵试听", isVIP: true)
    }
}
