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

/// True edge-to-edge native HStack/VStack iPhone Duo root (matching MangoDuo's verified Duo layout pattern):
/// - Outer 5.4" Display: 100% full-bleed MineRadio single-bar stage
/// - Unfolded 7.6" Landscape / Book Fold: HStack(56% MineRadio 3D Particle/Topography Stage | 44% Live Smoked-Glass Panel)
/// - Unfolded 7.6" Portrait: VStack(54% Wide 3D Particle/Topography Stage + Player | 46% Live Smoked-Glass Panel)
/// - Half-Folded Tabletop: VStack strictly split at physical hinge crease (Upper 3D Cinema | Lower Console + Panel)
struct DuotoneRootView: View {
    @StateObject private var player = UnifiedPlayerController.shared
    @ObservedObject private var pipLyrics = PiPLyricsController.shared
    @StateObject private var libraryVM = LibraryViewModel()
    @StateObject private var colorExtractor = AlbumColorExtractor()
    @ObservedObject private var tilt = GlassTiltMotion.shared

    @AppStorage("visualStageModeV4") private var stageModeRaw: String = VisualStageMode.particleStage.rawValue
    @AppStorage("shaderPresetV4") private var shaderPresetRaw: Int = ShaderStagePreset.coverRelief.rawValue
    @AppStorage("particleDensity") private var particleDensity: Double = 1.0
    @AppStorage("bloomIntensity") private var bloomIntensity: Double = 1.08
    @AppStorage("motionSpeed") private var motionSpeed: Double = 1.0
    @AppStorage("spatial3DLyrics") private var spatial3DLyrics: Bool = true
    @AppStorage("duoShowSplitPanel") private var showSplitPanel: Bool = true

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var hingeDegrees: Double?
    @State private var hingeClosed: Bool = false
    @State private var manualTabletopPreview: Bool = false
    @State private var immersiveMode: Bool = false

    @State private var activeTab: InspectorTab = .lyrics
    @State private var showCompactDrawer: Bool = false
    @State private var showLoginSheet: Bool = false
    @State private var showSettingsSheet: Bool = false
    @State private var showVisualStudio: Bool = false
    @State private var showEqualizerSheet: Bool = false
    @State private var showDeskWidget: Bool = false
    @State private var showHeartBurst: Bool = false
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
        return scene?.keyWindow?.safeAreaInsets ?? UIEdgeInsets(top: 44, left: 0, bottom: 20, right: 0)
    }

    private enum ResolvedLayoutMode: Equatable {
        case singlePane(isLargeCanvas: Bool, isLandscape: Bool)
        case unfoldedLandscapeSplit(leftWidth: CGFloat, rightWidth: CGFloat, creaseWidth: CGFloat)
        case unfoldedPortraitSplit(topHeight: CGFloat, bottomHeight: CGFloat)
        case tabletopHalfFold(topHeight: CGFloat, bottomHeight: CGFloat, creaseHeight: CGFloat)

        var hasVisibleSplitPanel: Bool {
            switch self {
            case .singlePane: return false
            default: return true
            }
        }

        var supportsSplitToggle: Bool {
            switch self {
            case .singlePane(let isLarge, _): return isLarge
            case .unfoldedLandscapeSplit, .unfoldedPortraitSplit: return true
            case .tabletopHalfFold: return false
            }
        }
    }

    private func resolveLayoutMode(geo: GeometryProxy) -> (mode: ResolvedLayoutMode, cameraTopInset: CGFloat) {
        let w = max(geo.size.width, 1)
        let h = max(geo.size.height, 1)
        let division = DuoHardwareProbe.divisionRect(from: geo)
        let cam = DuoHardwareProbe.cameraOcclusionRect(from: geo)
        let camInset: CGFloat = cam.map { max(0, $0.maxY + 8) } ?? 0

        let isPartiallyOpen = (hingeDegrees != nil && (hingeDegrees ?? 180) > 25 && (hingeDegrees ?? 180) < 158)
        let forceFold = manualTabletopPreview || ProcessInfo.processInfo.environment["DUO_FOLD"] == "1"

        // 1. Physical half-folded horizontal hinge (Tabletop)
        if !hingeClosed, (isPartiallyOpen || forceFold) {
            if let div = division, div.width >= div.height {
                let ch = max(div.height, 10)
                let topH = max(140, div.minY)
                let botH = max(140, h - topH - ch)
                return (.tabletopHalfFold(topHeight: topH, bottomHeight: botH, creaseHeight: ch), camInset)
            } else if let div = division, div.height > div.width {
                let cw = max(div.width, 10)
                let leftW = max(200, div.minX)
                let rightW = max(200, w - leftW - cw)
                return (.unfoldedLandscapeSplit(leftWidth: leftW, rightWidth: rightW, creaseWidth: cw), camInset)
            } else if forceFold {
                let ch: CGFloat = 10
                let topH = floor((h - ch) * 0.5)
                return (.tabletopHalfFold(topHeight: topH, bottomHeight: h - topH - ch, creaseHeight: ch), camInset)
            }
        }

        // 2. Unfolded 7.6" iPhone Duo Inner Screen / iPad (matches MangoDuo's verified DuoLayoutMetrics!)
        let isLargeCanvas = (horizontalSizeClass == .regular || w >= 540)
        if isLargeCanvas && showSplitPanel && !immersiveMode {
            if w > h {
                // Inner Landscape (e.g. 890x626 pt): 55% Left 3D Stage + 45% Right Studio Panel
                let creaseW: CGFloat = (division != nil && division!.height > division!.width) ? max(division!.width, 12) : 12
                let leftW = floor((w - creaseW) * 0.55)
                let rightW = max(260, w - leftW - creaseW)
                return (.unfoldedLandscapeSplit(leftWidth: w - rightW - creaseW, rightWidth: rightW, creaseWidth: creaseW), camInset)
            } else {
                // Inner Portrait (e.g. 626x890 pt): Top 56% Hero 3D Stage + Player, Bottom 44% Studio Panel
                let topH = floor(h * 0.56)
                return (.unfoldedPortraitSplit(topHeight: topH, bottomHeight: h - topH), camInset)
            }
        }

        // 3. Folded 5.4" Outer Screen, standard iPhone, or Full-Screen Cinema mode on unfolded Duo
        return (.singlePane(isLargeCanvas: isLargeCanvas, isLandscape: w > h), camInset)
    }

    var body: some View {
        GeometryReader { geo in
            let resolved = resolveLayoutMode(geo: geo)

            ZStack {
                // 0. Deep MineRadio obsidian base matching Metal deepInk exactly (zero seam!)
                DuotoneDesign.obsidian
                    .ignoresSafeArea()

                // 1. Persistent 1x1 Apple Music Web Engine host & invisible PiP floating lyrics layer host
                AppleMusicHiddenHostView(bridge: player.appleBridge)
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .allowsHitTesting(false)

                PiPLyricsHostView(controller: pipLyrics)
                    .frame(width: 320, height: 68)
                    .opacity(0.001)
                    .allowsHitTesting(false)

                // 2. True Edge-to-Edge Adaptive HStack/VStack Layout with Embedded Dead-Center 120Hz Metal Stage!
                // Because MetalStageView lives directly inside the active stage container with stageCenterNDC = (0,0),
                // the 14,400-point 3D cover portrait and 64-segment halo are MATHEMATICALLY GUARANTEED dead-center
                // and can NEVER collide with the top search bar or drift off-axis in any posture!
                switch resolved.mode {
                case .singlePane(let isLarge, let isLandscape):
                    singlePaneLayout(geo: geo, camInset: resolved.cameraTopInset, showSplitToggle: isLarge, isLandscape: isLandscape)

                case .unfoldedLandscapeSplit(let leftW, let rightW, let creaseW):
                    HStack(spacing: 0) {
                        unfoldedLeftStagePane(width: leftW, height: geo.size.height, safeArea: geo.safeAreaInsets)
                            .frame(width: leftW, height: geo.size.height)

                        Color.clear
                            .frame(width: creaseW)

                        studioInspectorCard(
                            topPad: max(geo.safeAreaInsets.top, windowSafeInsets.top, 14),
                            bottomPad: max(geo.safeAreaInsets.bottom, windowSafeInsets.bottom, 12)
                        )
                        .frame(width: rightW, height: geo.size.height)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .unfoldedPortraitSplit(let topH, let bottomH):
                    VStack(spacing: 0) {
                        unfoldedPortraitTopPane(width: geo.size.width, height: topH, safeArea: geo.safeAreaInsets, camInset: resolved.cameraTopInset)
                            .frame(width: geo.size.width, height: topH)

                        studioInspectorCard(
                            topPad: 6,
                            bottomPad: max(geo.safeAreaInsets.bottom, windowSafeInsets.bottom, 12),
                            leadingPad: 12
                        )
                        .frame(width: geo.size.width, height: bottomH)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .tabletopHalfFold(let topH, let bottomH, let creaseH):
                    VStack(spacing: 0) {
                        embeddedMineRadioStage(lyricsTapAction: {
                            stageMode.wrappedValue = stageMode.wrappedValue == .lyricsStage ? .particleStage : .lyricsStage
                        })
                        .frame(width: geo.size.width, height: topH)

                        Color.black.opacity(0.85)
                            .frame(width: geo.size.width, height: creaseH)

                        VStack(spacing: 8) {
                            mineRadioTopBar(isSplitVisible: true, showSplitToggle: false, isLandscape: false)
                                .padding(.horizontal, 16)
                                .padding(.top, 8)
                            mineRadioBottomPlayerBar(compact: true, isSplitVisible: true)
                                .padding(.horizontal, 14)
                            inspectorTabBar
                                .padding(.horizontal, 16)
                            inspectorContent
                                .padding(.bottom, max(geo.safeAreaInsets.bottom, 8))
                        }
                        .frame(width: geo.size.width, height: bottomH)
                        .background(DuotoneDesign.obsidian)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                // 4. Non-obstructive top toast banner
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
                        .padding(.top, max(geo.safeAreaInsets.top, windowSafeInsets.top, resolved.cameraTopInset) + 52)
                        .padding(.horizontal, 20)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .presentationBackground(DuotoneDesign.obsidian.opacity(0.95))
        }
        .sheet(isPresented: $showLoginSheet) {
            DualAccountLoginView(libraryVM: libraryVM)
        }
        .sheet(isPresented: $showSettingsSheet) {
            SettingsView(
                libraryVM: libraryVM,
                stageMode: stageMode,
                shaderPreset: shaderPreset,
                showLoginSheet: $showLoginSheet,
                onOpenEqualizer: { showEqualizerSheet = true },
                onOpenDeskWidget: { showDeskWidget = true }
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
                immersiveMode: $immersiveMode,
                onOpenEqualizer: { showEqualizerSheet = true },
                onOpenDeskWidget: { showDeskWidget = true }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showEqualizerSheet) {
            AudioEqualizerSheet(player: player)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $showDeskWidget) {
            DuoDeskWidgetView(player: player, artwork: colorExtractor.artworkImage)
        }
        .onOpenURL { url in
            if url.scheme == "duotone" && url.host == "desk-widget" {
                showDeskWidget = true
            }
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

    // MARK: - Posture Sub-Layouts

    /// Embedded dead-center 120Hz Metal 3D Stage + Lyrics/Vinyl overlay.
    /// Always fills the exact open space between the top bar and bottom player bar with `stageCenterNDC = (0, 0)`.
    private func embeddedMineRadioStage(lyricsTapAction: @escaping () -> Void) -> some View {
        ZStack {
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
                stageCenterNDC: SIMD2<Float>(0, 0),
                stageScale: 1.0
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            GeometryReader { stageGeo in
                stageCenterpiece(size: stageGeo.size, lyricsTapAction: lyricsTapAction)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showHeartBurst {
                Image(systemName: "heart.fill")
                    .font(.system(size: 64, weight: .bold))
                    .foregroundStyle(DuotoneDesign.appleRose)
                    .shadow(color: DuotoneDesign.appleRose.opacity(0.6), radius: 22)
                    .transition(.scale.combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .simultaneousGesture(
            TapGesture(count: 2)
                .onEnded {
                    guard let track = player.currentTrack else { return }
                    let alreadyLiked = libraryVM.isFavorited(track)
                    if !alreadyLiked {
                        libraryVM.toggleFavorite(track)
                    } else {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.65)) {
                        showHeartBurst = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
                        withAnimation(.easeOut(duration: 0.25)) {
                            showHeartBurst = false
                        }
                    }
                }
        )
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.55)
                .onEnded { _ in
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                        immersiveMode.toggle()
                    }
                }
        )
    }

    private func singlePaneLayout(
        geo: GeometryProxy,
        camInset: CGFloat,
        showSplitToggle: Bool,
        isLandscape: Bool
    ) -> some View {
        let winInsets = windowSafeInsets
        let topPad = max(geo.safeAreaInsets.top, winInsets.top, camInset, 20) + 6
        let bottomPad = max(geo.safeAreaInsets.bottom, winInsets.bottom, 14)

        return VStack(spacing: 4) {
            if !immersiveMode {
                mineRadioTopBar(isSplitVisible: false, showSplitToggle: showSplitToggle, isLandscape: isLandscape)
                    .padding(.top, topPad)
                    .padding(.horizontal, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
            } else {
                Spacer().frame(height: topPad)
            }

            embeddedMineRadioStage(lyricsTapAction: {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                    stageMode.wrappedValue = stageMode.wrappedValue == .lyricsStage ? .particleStage : .lyricsStage
                }
            })

            if !immersiveMode {
                mineRadioBottomPlayerBar(compact: geo.size.height < 710, isSplitVisible: false)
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
                        .foregroundStyle(DuotoneDesign.muted.opacity(0.8))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .liquidGlassCapsule()
                }
                .buttonStyle(.plain)
                .padding(.bottom, bottomPad + 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: immersiveMode)
    }

    private func unfoldedLeftStagePane(width: CGFloat, height: CGFloat, safeArea: EdgeInsets) -> some View {
        let winInsets = windowSafeInsets
        let topPad = max(safeArea.top, winInsets.top, 14) + 4
        let bottomPad = max(safeArea.bottom, winInsets.bottom, 14)

        return VStack(spacing: 6) {
            mineRadioTopBar(isSplitVisible: true, showSplitToggle: true, isLandscape: true)
                .padding(.top, topPad)
                .padding(.horizontal, 16)

            embeddedMineRadioStage(lyricsTapAction: {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    activeTab = .lyrics
                }
            })

            mineRadioBottomPlayerBar(compact: height < 660, isSplitVisible: true)
                .padding(.horizontal, 14)
                .padding(.bottom, bottomPad)
        }
    }

    private func unfoldedPortraitTopPane(width: CGFloat, height: CGFloat, safeArea: EdgeInsets, camInset: CGFloat) -> some View {
        let winInsets = windowSafeInsets
        let topPad = max(safeArea.top, winInsets.top, camInset, 16) + 4

        return VStack(spacing: 4) {
            mineRadioTopBar(isSplitVisible: true, showSplitToggle: true, isLandscape: false)
                .padding(.top, topPad)
                .padding(.horizontal, 16)

            embeddedMineRadioStage(lyricsTapAction: {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    activeTab = .lyrics
                }
            })

            mineRadioBottomPlayerBar(compact: true, isSplitVisible: true)
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
        }
    }

    /// Always-visible MineRadio Smoked-Glass Studio Panel on unfolded 7.6" iPhone Duo (Lyrics / 3D Shelf / Search / Queue & AI).
    private func studioInspectorCard(topPad: CGFloat, bottomPad: CGFloat, leadingPad: CGFloat = 4) -> some View {
        VStack(spacing: 10) {
            inspectorTabBar
                .padding(.top, 12)
                .padding(.horizontal, 14)
            inspectorContent
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .liquidGlassCard(cornerRadius: 24)
        .padding(.top, topPad)
        .padding(.bottom, bottomPad)
        .padding(.trailing, 12)
        .padding(.leading, leadingPad)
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

    // MARK: - MineRadio Floating Top Search Bar + Quick Visual Preset Cycle + FX Cluster

    private func mineRadioTopBar(isSplitVisible: Bool, showSplitToggle: Bool, isLandscape: Bool) -> some View {
        HStack(spacing: 7) {
            // MineRadio floating search capsule
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                activeTab = .search
                if !isSplitVisible {
                    showCompactDrawer = true
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DuotoneDesign.muted)
                    Text("搜索双平台")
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

            // 1-Tap Quick Visual Scene Switcher (Cycles Cover Particles -> Sonic Topography -> Planet -> Vinyl -> Star River -> Ink Ripple!)
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                stageMode.wrappedValue = .particleStage
                shaderPreset.wrappedValue = shaderPreset.wrappedValue.nextPreset()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: shaderPreset.wrappedValue.iconName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DuotoneDesign.cyanAccent)
                    Text(shaderPreset.wrappedValue.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DuotoneDesign.ink)
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 11)
                .frame(height: 34)
                .liquidGlassCapsule()
            }
            .buttonStyle(.plain)

            // iPhone Duo Unfolded Split-Panel Toggle (Dual-Pane Studio <-> Full-Screen Cinema)
            if showSplitToggle {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                        showSplitPanel.toggle()
                    }
                } label: {
                    Image(systemName: isLandscape ? "sidebar.right" : "rectangle.split.1x2")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(showSplitPanel ? DuotoneDesign.cyanAccent : DuotoneDesign.muted)
                        .frame(width: 34, height: 34)
                        .liquidGlassCapsule()
                }
                .buttonStyle(.plain)
            }

            // 1-Tap iPhone Duo Desk Clock & Live Lyrics Widget Mode
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showDeskWidget = true
            } label: {
                Image(systemName: "clock")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DuotoneDesign.champagne)
                    .frame(width: 34, height: 34)
                    .liquidGlassCapsule()
            }
            .buttonStyle(.plain)

            // FX Visual Console Button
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
                .padding(.horizontal, 8)
                .frame(height: 34)
                .liquidGlassCapsule()
            }

            // Settings
            Button {
                showSettingsSheet = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DuotoneDesign.ink.opacity(0.85))
                    .frame(width: 34, height: 34)
                    .liquidGlassCapsule()
            }
        }
    }

    // MARK: - Signature MineRadio Single-Bar Smoked-Glass Player (`#bottom-bar`)

    private func mineRadioBottomPlayerBar(compact: Bool, isSplitVisible: Bool) -> some View {
        VStack(spacing: compact ? 7 : 10) {
            DuotoneScrubber(
                currentTime: player.currentTime,
                duration: player.duration,
                accentColor: DuotoneDesign.cyanAccent,
                qualityLabel: player.activeQualityLabel ?? player.currentTrack?.quality.rawValue,
                onSeek: { player.seek(to: $0) }
            )

            HStack(spacing: 10) {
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
                    .frame(width: 42, height: 42)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7)
                    )
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(player.currentTrack?.title ?? "双韵 · Duotone")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(DuotoneDesign.ink)
                            .lineLimit(1)
                        if let platform = player.currentTrack?.platform {
                            PlatformBadge(platform: platform)
                        }
                    }
                    Text(player.currentTrack?.artist ?? "Apple Music × 网易云 · 私人视觉电台")
                        .font(.system(size: 11.5, weight: .regular))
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
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)

                    Button { trackForPlaylistSheet = track } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(DuotoneDesign.ink.opacity(0.8))
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Button {
                    player.repeatMode.cycle()
                } label: {
                    Image(systemName: player.repeatMode.iconName)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(player.repeatMode == .off ? DuotoneDesign.muted : DuotoneDesign.cyanAccent)
                        .frame(width: 32, height: 32)
                }

                // 3D Playlist Shelf / AI Library shortcut
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    activeTab = .library
                    if !isSplitVisible {
                        showCompactDrawer = true
                    }
                } label: {
                    Image(systemName: "square.stack.3d.forward.dottedline")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isSplitVisible && activeTab == .library ? DuotoneDesign.cyanAccent : DuotoneDesign.muted)
                        .frame(width: 32, height: 32)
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
                            .frame(width: 42, height: 42)
                            .shadow(color: DuotoneDesign.cyanAccent.opacity(0.28), radius: 10)
                        if player.isLoadingTrack {
                            ProgressView().tint(.black)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(DuotoneDesign.obsidian)
                                .offset(x: player.isPlaying ? 0 : 1)
                        }
                    }
                }
                .padding(.horizontal, 8)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    player.nextTrack(userInitiated: true)
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(DuotoneDesign.ink)
                        .frame(width: 36, height: 36)
                }

                Spacer()

                // 1-Tap Native PiP Floating Desktop Lyrics (always-visible over Home Screen & any app!)
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    pipLyrics.toggleFloatingLyrics()
                } label: {
                    Image(systemName: pipLyrics.isActive ? "pip.exit" : "pip.enter")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(pipLyrics.isActive ? DuotoneDesign.cyanAccent : DuotoneDesign.muted)
                        .frame(width: 30, height: 32)
                }

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        stageMode.wrappedValue = stageMode.wrappedValue == .lyricsStage ? .particleStage : .lyricsStage
                    }
                } label: {
                    Text("词")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(stageMode.wrappedValue == .lyricsStage ? DuotoneDesign.cyanAccent : DuotoneDesign.muted)
                        .frame(width: 30, height: 32)
                }

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    activeTab = .queue
                    if !isSplitVisible {
                        showCompactDrawer = true
                    }
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isSplitVisible && activeTab == .queue ? DuotoneDesign.cyanAccent : DuotoneDesign.muted)
                        .frame(width: 32, height: 32)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .liquidGlassCard(cornerRadius: 22)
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
            quality: .hiRes
        )
        player.loadDemoPreviewState(track: demoTrack)
        if let demoImg = Self.makeDemoCoverImage() {
            colorExtractor.setDirectArtwork(demoImg)
        }
        libraryVM.appleMusicConnected = true
        libraryVM.neteaseProfile = AccountProfile(platform: .netease, userId: "0", nickname: "双韵试听", isVIP: true)
    }

    private static func makeDemoCoverImage() -> UIImage? {
        let size = CGSize(width: 256, height: 256)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor(red: 0.03, green: 0.04, blue: 0.06, alpha: 1).cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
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
