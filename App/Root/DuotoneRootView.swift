import DuotoneCore
import DuotoneShaders
import SwiftUI
import UIKit
import simd

enum InspectorTab: String, CaseIterable, Identifiable {
    case lyrics = "歌词"
    case library = "歌单"
    case search = "搜索"
    case queue = "队列"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .lyrics: return "quote.bubble"
        case .library: return "square.stack.3d.forward.dottedline"
        case .search: return "magnifyingglass"
        case .queue: return "list.bullet"
        }
    }
}

/// Authentic MineRadio single-bar minimalist architecture adapted natively for iPhone Duo (3 postures):
/// - Deep cold obsidian space (`#05070A`)
/// - 14,400-point 3D GPU Album Cover Particle Cloud (drag to orbit, tap to scatter!)
/// - Floating minimalist top search pill + FX / 3D Shelf / Account / Settings micro-buttons
/// - Signature single-bar smoked-glass bottom player (integrated hairline cyan scrubber + mini cover + controls)
struct DuotoneRootView: View {
    @StateObject private var player = UnifiedPlayerController.shared
    @StateObject private var libraryVM = LibraryViewModel()
    @StateObject private var colorExtractor = AlbumColorExtractor()
    @ObservedObject private var tilt = GlassTiltMotion.shared

    @AppStorage("visualStageModeV3") private var stageModeRaw: String = VisualStageMode.particleStage.rawValue
    @AppStorage("shaderPresetV3") private var shaderPresetRaw: Int = ShaderStagePreset.coverRelief.rawValue
    @AppStorage("particleDensity") private var particleDensity: Double = 1.0
    @AppStorage("bloomIntensity") private var bloomIntensity: Double = 1.05
    @AppStorage("motionSpeed") private var motionSpeed: Double = 1.0
    @AppStorage("spatial3DLyrics") private var spatial3DLyrics: Bool = true

    @Environment(\.scenePhase) private var scenePhase

    @State private var hingeDegrees: Double?
    @State private var hingeClosed: Bool = false
    @State private var manualTabletopPreview: Bool = false
    @State private var immersiveMode: Bool = false

    @State private var activeTab: InspectorTab = .library
    @State private var showCompactDrawer: Bool = false
    @State private var showLoginSheet: Bool = false
    @State private var showSettingsSheet: Bool = false
    @State private var showVisualStudio: Bool = false
    @State private var trackForPlaylistSheet: UnifiedTrack?
    @State private var showQuickAICurator: Bool = false

    private var stageMode: Binding<VisualStageMode> {
        Binding(
            get: { VisualStageMode(rawValue: stageModeRaw) ?? .particleStage },
            set: { stageModeRaw = $0.rawValue }
        )
    }

    private var shaderPreset: Binding<ShaderStagePreset> {
        Binding(
            get: { ShaderStagePreset(rawValue: shaderPresetRaw) ?? .coverRelief },
            set: { shaderPresetRaw = $0.rawValue }
        )
    }

    private var windowSafeInsets: UIEdgeInsets {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        return scene?.keyWindow?.safeAreaInsets ?? UIEdgeInsets(top: 54, left: 0, bottom: 24, right: 0)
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
                // 1. Persistent 1x1 Apple Music Web Engine host
                AppleMusicHiddenHostView(bridge: player.appleBridge)
                    .frame(width: 1, height: 1)
                    .opacity(0.01)

                // 2. Full-bleed 120Hz MineRadio 14,400-Point 3D Cover Particle Engine
                // Dynamically centers & scales the 3D particle cloud for iPhone Duo Outer / Split-Left / Tabletop-Top!
                let particleTarget = Self.particleStageTransform(for: duo)
                MetalStageView(
                    preset: shaderPreset.wrappedValue,
                    palette: colorExtractor.palette,
                    artwork: colorExtractor.artworkImage,
                    showParticles: stageMode.wrappedValue == .particleStage,
                    bass: player.spectrum.bass,
                    mid: player.spectrum.mid,
                    treble: player.spectrum.treble,
                    density: Float(particleDensity),
                    bloom: Float(bloomIntensity),
                    speed: Float(motionSpeed),
                    tiltX: Float(tilt.tiltX),
                    tiltY: Float(tilt.tiltY),
                    stageCenterNDC: particleTarget.centerNDC,
                    stageScale: particleTarget.scale
                )
                .frame(width: geo.size.width, height: geo.size.height)
                .onTapGesture {
                    if immersiveMode {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                            immersiveMode = false
                        }
                    }
                }

                // 3. Adaptive 3-Posture MineRadio Layout
                switch duo.posture {
                case .compactOuter:
                    compactMineRadioLayout(duo: duo, safeArea: geo.safeAreaInsets)

                case .unfoldedFlat, .bookVertical:
                    splitEditorialLayout(duo: duo, safeArea: geo.safeAreaInsets)

                case .tabletopHorizontal:
                    tabletopHalfFoldLayout(duo: duo, safeArea: geo.safeAreaInsets)
                }

                // 4. Non-obstructive top toast
                if let banner = player.errorBanner {
                    VStack {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(DuotoneDesign.cyanAccent)
                            Text(banner)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(DuotoneDesign.ink)
                                .lineLimit(2)
                            Button { player.errorBanner = nil } label: {
                                Image(systemName: "xmark")
                                    .font(.caption)
                                    .foregroundStyle(DuotoneDesign.muted)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .liquidGlassCapsule()
                        .padding(.top, max(geo.safeAreaInsets.top, windowSafeInsets.top, duo.topSafeInsetForCamera) + 52)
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
                .presentationBackground(DuotoneDesign.obsidian.opacity(0.94))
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

    // MARK: - Posture 1: Authentic MineRadio Single-Bar Minimalist Layout (Outer Screen / iPhone)

    private func compactMineRadioLayout(duo: DuoStageGeometry, safeArea: EdgeInsets) -> some View {
        let winInsets = windowSafeInsets
        let topPad = max(safeArea.top, winInsets.top, duo.topSafeInsetForCamera, 20) + 6
        let bottomPad = max(safeArea.bottom, winInsets.bottom, 14)

        return VStack(spacing: 8) {
            if !immersiveMode {
                mineRadioTopBar(compact: true)
                    .padding(.top, topPad)
                    .padding(.horizontal, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
            } else {
                Spacer().frame(height: topPad)
            }

            // 75% Open Breathing Pitch-Black 3D Particle Space + Frameless Floating Lyrics
            GeometryReader { stageGeo in
                stageCenterpiece(size: stageGeo.size, lyricsTapAction: {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                        stageMode.wrappedValue = stageMode.wrappedValue == .lyricsStage ? .particleStage : .lyricsStage
                    }
                })
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !immersiveMode {
                mineRadioBottomPlayerBar(compact: duo.canvasSize.height < 710)
                    .padding(.horizontal, 14)
                    .padding(.bottom, bottomPad)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                        immersiveMode = false
                    }
                } label: {
                    Label("退出沉浸", systemImage: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(DuotoneDesign.muted.opacity(0.75))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .liquidGlassCapsule()
                }
                .buttonStyle(.plain)
                .padding(.bottom, bottomPad + 4)
            }
        }
        .frame(width: duo.canvasSize.width, height: duo.canvasSize.height)
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: immersiveMode)
    }

    // MARK: - Posture 2: Unfolded Flat (7.6" Inner Screen) / Book Fold

    private func splitEditorialLayout(duo: DuoStageGeometry, safeArea: EdgeInsets) -> some View {
        let winInsets = windowSafeInsets
        let topPad = max(safeArea.top, winInsets.top, 18) + 4
        let bottomPad = max(safeArea.bottom, winInsets.bottom, 14)

        return ZStack(alignment: .topLeading) {
            VStack(spacing: 10) {
                mineRadioTopBar(compact: false)
                    .padding(.top, topPad)
                    .padding(.horizontal, 16)

                GeometryReader { stageGeo in
                    stageCenterpiece(size: stageGeo.size, lyricsTapAction: {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            activeTab = .lyrics
                        }
                    })
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                mineRadioBottomPlayerBar(compact: duo.stageRect.height < 640)
                    .padding(.horizontal, 14)
                    .padding(.bottom, bottomPad)
            }
            .frame(width: duo.stageRect.width, height: duo.stageRect.height)
            .offset(x: duo.stageRect.minX, y: duo.stageRect.minY)

            if let right = duo.inspectorRect {
                VStack(spacing: 12) {
                    inspectorTabBar
                        .padding(.top, topPad)
                        .padding(.horizontal, 14)
                    inspectorContent
                }
                .frame(width: right.width - 10, height: right.height - 16)
                .liquidGlassCard(cornerRadius: 24)
                .offset(x: right.minX + 2, y: right.minY + 8)
            }
        }
    }

    // MARK: - Posture 3: Half-Folded Tabletop

    private func tabletopHalfFoldLayout(duo: DuoStageGeometry, safeArea: EdgeInsets) -> some View {
        ZStack(alignment: .topLeading) {
            GeometryReader { upperGeo in
                stageCenterpiece(size: upperGeo.size, lyricsTapAction: {
                    stageMode.wrappedValue = stageMode.wrappedValue == .lyricsStage ? .particleStage : .lyricsStage
                })
            }
            .padding(12)
            .frame(width: duo.stageRect.width, height: duo.stageRect.height)
            .offset(x: duo.stageRect.minX, y: duo.stageRect.minY)

            if let seam = duo.hingeSeamRect {
                Rectangle()
                    .fill(Color.black.opacity(0.7))
                    .frame(width: seam.width, height: seam.height)
                    .offset(x: seam.minX, y: seam.minY)
            }

            if let bottom = duo.inspectorRect {
                VStack(spacing: 10) {
                    mineRadioTopBar(compact: true)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                    mineRadioBottomPlayerBar(compact: true)
                        .padding(.horizontal, 14)
                    inspectorTabBar
                        .padding(.horizontal, 16)
                    inspectorContent
                        .padding(.bottom, max(safeArea.bottom, 8))
                }
                .frame(width: bottom.width, height: bottom.height)
                .background(DuotoneDesign.obsidian.opacity(0.88))
                .offset(x: bottom.minX, y: bottom.minY)
            }
        }
    }

    private func stageCenterpiece(size: CGSize, lyricsTapAction: @escaping () -> Void) -> some View {
        VisualStageCenterpiece(
            track: player.currentTrack,
            artwork: colorExtractor.artworkImage,
            isPlaying: player.isPlaying,
            stageMode: stageMode.wrappedValue,
            spectrum: player.spectrum,
            accentColor: DuotoneDesign.cyanAccent,
            availableSize: size,
            lyrics: player.lyrics,
            isLoadingLyrics: player.isLoadingLyrics,
            spatial3DLyrics: spatial3DLyrics,
            currentTime: player.currentTime,
            onSeek: { player.seek(to: $0) },
            onSkipNext: { player.nextTrack() },
            onSkipPrevious: { player.previousTrack() },
            onTapLyrics: lyricsTapAction,
            onRetryLyrics: { player.reloadLyrics() }
        )
    }

    // MARK: - MineRadio Floating Top Search Bar + Minimal Icon Cluster

    private func mineRadioTopBar(compact: Bool) -> some View {
        HStack(spacing: 8) {
            // MineRadio `#search-area` floating smoked-glass search capsule
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                activeTab = .search
                showCompactDrawer = true
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DuotoneDesign.muted)
                    Text("搜索 Apple Music / 网易云")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DuotoneDesign.muted)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .frame(height: 34)
                .liquidGlassCapsule()
            }
            .buttonStyle(.plain)

            // FX Visual Console Button (MineRadio `#fx-fab`)
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showVisualStudio = true
            } label: {
                Text("FX")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(DuotoneDesign.cyanAccent)
                    .frame(width: 34, height: 34)
                    .liquidGlassCapsule()
            }

            // 3D Playlist Shelf & AI Curator Button
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                activeTab = .library
                showCompactDrawer = true
            } label: {
                Image(systemName: "square.stack.3d.forward.dottedline")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DuotoneDesign.ink.opacity(0.88))
                    .frame(width: 34, height: 34)
                    .liquidGlassCapsule()
            }

            // Dual Account Dots
            Button {
                showLoginSheet = true
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(libraryVM.appleMusicConnected ? DuotoneDesign.cyanAccent : DuotoneDesign.muted.opacity(0.4))
                        .frame(width: 5.5, height: 5.5)
                    Circle()
                        .fill(libraryVM.neteaseProfile != nil ? DuotoneDesign.cyanAccent : DuotoneDesign.muted.opacity(0.4))
                        .frame(width: 5.5, height: 5.5)
                }
                .padding(.horizontal, 9)
                .frame(height: 34)
                .liquidGlassCapsule()
            }

            // Settings & Sleep Timer Menu
            Button {
                showSettingsSheet = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DuotoneDesign.ink.opacity(0.85))
                    .frame(width: 34, height: 34)
                    .liquidGlassCapsule()
            }
        }
    }

    // MARK: - Signature MineRadio Single-Bar Smoked-Glass Player (`#bottom-bar`)

    private func mineRadioBottomPlayerBar(compact: Bool) -> some View {
        VStack(spacing: compact ? 8 : 10) {
            // Integrated MineRadio razor-thin Arctic Cyan progress hairline
            DuotoneScrubber(
                currentTime: player.currentTime,
                duration: player.duration,
                accentColor: DuotoneDesign.cyanAccent,
                qualityLabel: player.activeQualityLabel ?? player.currentTrack?.quality.rawValue,
                onSeek: { player.seek(to: $0) }
            )

            // Row 1: Mini Album Cover + Title / Platform / Artist + Heart + Collect
            HStack(spacing: 11) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        switch stageMode.wrappedValue {
                        case .particleStage: stageMode.wrappedValue = .lyricsStage
                        case .lyricsStage: stageMode.wrappedValue = .vinylAtelier
                        case .vinylAtelier: stageMode.wrappedValue = .particleStage
                        }
                    }
                } label: {
                    Group {
                        if let img = colorExtractor.artworkImage {
                            Image(uiImage: img).resizable().scaledToFill()
                        } else {
                            ZStack {
                                DuotoneDesign.charcoal
                                Image(systemName: "waveform")
                                    .font(.system(size: 16, weight: .light))
                                    .foregroundStyle(DuotoneDesign.cyanAccent)
                            }
                        }
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7)
                    )
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 6) {
                        Text(player.currentTrack?.title ?? "双韵 · Duotone")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(DuotoneDesign.ink)
                            .lineLimit(1)
                        if let platform = player.currentTrack?.platform {
                            PlatformBadge(platform: platform)
                        }
                    }
                    Text(player.currentTrack?.artist ?? "Apple Music × 网易云 · 私人视觉电台")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(DuotoneDesign.muted)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if let track = player.currentTrack {
                    let liked = libraryVM.isFavorited(track)
                    Button { libraryVM.toggleFavorite(track) } label: {
                        Image(systemName: liked ? "heart.fill" : "heart")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(liked ? DuotoneDesign.appleRose : DuotoneDesign.muted)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)

                    Button { trackForPlaylistSheet = track } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(DuotoneDesign.ink.opacity(0.8))
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                }
            }

            // Row 2: Crisp Monochrome Transport + Lyrics + Queue/AI + Immersive Toggle
            HStack {
                Button {
                    player.repeatMode.cycle()
                } label: {
                    Image(systemName: player.repeatMode.iconName)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(player.repeatMode == .off ? DuotoneDesign.muted : DuotoneDesign.cyanAccent)
                        .frame(width: 34, height: 34)
                }

                Spacer()

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    player.previousTrack()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(DuotoneDesign.ink)
                        .frame(width: 36, height: 36)
                }

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    player.togglePlayPause()
                } label: {
                    ZStack {
                        Circle()
                            .fill(DuotoneDesign.ink)
                            .frame(width: 44, height: 44)
                            .shadow(color: DuotoneDesign.cyanAccent.opacity(0.28), radius: 10)
                        if player.isLoadingTrack {
                            ProgressView().tint(.black)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(DuotoneDesign.obsidian)
                                .offset(x: player.isPlaying ? 0 : 1)
                        }
                    }
                }
                .padding(.horizontal, 10)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    player.nextTrack()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(DuotoneDesign.ink)
                        .frame(width: 36, height: 36)
                }

                Spacer()

                // Toggle 3D Lyrics Stage
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        stageMode.wrappedValue = stageMode.wrappedValue == .lyricsStage ? .particleStage : .lyricsStage
                    }
                } label: {
                    Text("词")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(stageMode.wrappedValue == .lyricsStage ? DuotoneDesign.cyanAccent : DuotoneDesign.muted)
                        .frame(width: 32, height: 32)
                }

                // Queue & AI Sequencing Drawer
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    activeTab = .queue
                    showCompactDrawer = true
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(DuotoneDesign.muted)
                        .frame(width: 32, height: 32)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .liquidGlassCard(cornerRadius: 24)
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
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(tab.rawValue)
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundStyle(selected ? DuotoneDesign.obsidian : DuotoneDesign.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(selected ? DuotoneDesign.cyanAccent : Color.white.opacity(0.06), in: Capsule())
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
                accentColor: DuotoneDesign.cyanAccent,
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
                    .foregroundStyle(DuotoneDesign.ink)
                Spacer()
                if player.queue.count >= 2 {
                    Button {
                        let temp = UnifiedPlaylist(name: "当前待播队列", tracks: player.queue)
                        _ = libraryVM.createHybridPlaylist(name: "待播队列快照", initialTracks: temp.tracks)
                        showQuickAICurator = true
                    } label: {
                        Label("AI 排队列", systemImage: "wand.and.stars")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(DuotoneDesign.cyanAccent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(DuotoneDesign.cyanAccent.opacity(0.14), in: Capsule())
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)

            if player.queue.isEmpty {
                Spacer()
                Text("队列空空如也，点顶部搜索或歌单开始播放")
                    .font(.system(size: 13))
                    .foregroundStyle(DuotoneDesign.muted)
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

    /// Simulator screenshot preview hook (ONLY active when launched with `DUOTONE_DEMO=1`).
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
        // Render an editorial high-contrast cover image directly into the 14,400-particle Metal engine for preview
        if let demoImg = Self.makeDemoCoverImage() {
            colorExtractor.setDirectArtwork(demoImg)
        }
        libraryVM.appleMusicConnected = true
        libraryVM.neteaseProfile = AccountProfile(platform: .netease, userId: "0", nickname: "双韵试听", isVIP: true)
    }

    /// Computes exact Metal NDC projection center & scale so the 14,400-point 3D cover
    /// stays dead-center in the active pane across all 3 iPhone Duo postures (never straddling the crease!).
    private static func particleStageTransform(for duo: DuoStageGeometry) -> (centerNDC: SIMD2<Float>, scale: Float) {
        let w = max(duo.canvasSize.width, 1)
        let h = max(duo.canvasSize.height, 1)
        switch duo.posture {
        case .compactOuter:
            return (SIMD2<Float>(0, 0.14), 1.0)
        case .unfoldedFlat, .bookVertical:
            let cx = Float((duo.stageRect.midX / w) * 2.0 - 1.0)
            return (SIMD2<Float>(cx, 0.12), 0.78)
        case .tabletopHorizontal:
            let cy = Float(1.0 - (duo.stageRect.midY / h) * 2.0)
            return (SIMD2<Float>(0, cy), 0.66)
        }
    }

    private static func makeDemoCoverImage() -> UIImage? {
        let size = CGSize(width: 256, height: 256)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            // Deep obsidian canvas
            cg.setFillColor(UIColor(red: 0.03, green: 0.04, blue: 0.06, alpha: 1).cgColor)
            cg.fill(CGRect(origin: .zero, size: size))

            // Luminous celestial dual-ring + acoustic prism silhouette (looks breathtaking as 14,400 3D particles!)
            let colors = [
                UIColor(red: 0.0, green: 0.96, blue: 0.83, alpha: 1).cgColor,
                UIColor(red: 0.56, green: 0.91, blue: 1.0, alpha: 1).cgColor,
                UIColor(red: 0.96, green: 0.82, blue: 0.54, alpha: 1).cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.5, 1]) {
                cg.drawRadialGradient(
                    grad,
                    startCenter: CGPoint(x: 112, y: 118),
                    startRadius: 10,
                    endCenter: CGPoint(x: 128, y: 128),
                    endRadius: 116,
                    options: []
                )
            }
            // Sculpted monochrome contrast rings & central diamond wave
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.92).cgColor)
            cg.setLineWidth(8)
            cg.strokeEllipse(in: CGRect(x: 34, y: 54, width: 132, height: 132))
            cg.setStrokeColor(UIColor(red: 0.96, green: 0.82, blue: 0.54, alpha: 0.95).cgColor)
            cg.setLineWidth(7)
            cg.strokeEllipse(in: CGRect(x: 90, y: 54, width: 132, height: 132))
            cg.setFillColor(UIColor(red: 0.03, green: 0.04, blue: 0.06, alpha: 0.82).cgColor)
            cg.fillEllipse(in: CGRect(x: 68, y: 88, width: 64, height: 64))
            cg.fillEllipse(in: CGRect(x: 124, y: 88, width: 64, height: 64))
        }
    }
}
