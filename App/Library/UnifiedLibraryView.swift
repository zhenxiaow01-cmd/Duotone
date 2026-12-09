import DuotoneCore
import SwiftUI

enum SearchPlatformFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case appleMusic = "Apple Music"
    case netease = "网易云"
    var id: String { rawValue }
}

/// Unified Library view displaying Hybrid Playlists, Unified Favorites, Apple Music & NetEase Playlists,
/// and Interleaved Daily Recommendations.
struct UnifiedLibraryView: View {
    @ObservedObject var libraryVM: LibraryViewModel
    @ObservedObject var player = UnifiedPlayerController.shared
    var onOpenLogin: () -> Void

    @State private var showCreateAlert = false
    @State private var newPlaylistTitle = ""
    @State private var trackForPlaylistSheet: UnifiedTrack?

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    // Quick account banner when neither account is logged in
                    if !libraryVM.appleMusicConnected && libraryVM.neteaseProfile == nil {
                        Button(action: onOpenLogin) {
                            HStack(spacing: 12) {
                                Image(systemName: "person.2.circle.fill")
                                    .font(.system(size: 26))
                                    .foregroundStyle(DuotoneDesign.cyanAccent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("连接 Apple Music 与网易云账号")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(.white)
                                    Text("登录即可同步两家歌单、日推并自由混编")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(.white.opacity(0.4))
                            }
                            .padding(14)
                            .liquidGlassCard(cornerRadius: 18, tint: DuotoneDesign.cyanAccent)
                        }
                        .buttonStyle(.plain)
                    }

                    // 1. Hybrid Playlists + Unified Favorites
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("双源混合歌单")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.white)
                            Spacer()
                            Button {
                                newPlaylistTitle = ""
                                showCreateAlert = true
                            } label: {
                                Label("新建歌单", systemImage: "plus")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(DuotoneDesign.champagne)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.white.opacity(0.1), in: Capsule())
                            }
                        }

                        // Favorites shortcut card
                        let favPlaylist = UnifiedPlaylist(
                            id: "duotone-favorites",
                            name: "双韵红心收藏",
                            description: "跨 Apple Music 与网易云的所有喜欢歌曲",
                            origin: .hybridLocal,
                            tracks: libraryVM.favoriteTracks
                        )
                        NavigationLink {
                            PlaylistDetailView(playlist: favPlaylist, libraryVM: libraryVM)
                        } label: {
                            HStack(spacing: 14) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [DuotoneDesign.appleRose, DuotoneDesign.neteaseVermilion],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 56, height: 56)
                                    Image(systemName: "heart.fill")
                                        .font(.system(size: 22))
                                        .foregroundStyle(.white)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("双韵红心收藏")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(.white)
                                    Text("\(libraryVM.favoriteTracks.count) 首喜欢 · 支持 AI 智能排歌")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.35))
                            }
                            .padding(12)
                            .liquidGlassCard(cornerRadius: 18)
                        }
                        .buttonStyle(.plain)

                        // 3D CoverFlow Hybrid Playlist Shelf (MineRadio-inspired spatial vinyl sleeves)
                        if !libraryVM.hybridPlaylists.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 16) {
                                    ForEach(libraryVM.hybridPlaylists) { pl in
                                        NavigationLink {
                                            PlaylistDetailView(playlist: pl, libraryVM: libraryVM)
                                        } label: {
                                            VStack(alignment: .leading, spacing: 8) {
                                                PlaylistCoverCollage(playlist: pl, size: 132)
                                                    .shadow(color: .black.opacity(0.55), radius: 14, y: 8)
                                                Text(pl.name)
                                                    .font(.system(size: 13, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                                Text("\(pl.tracks.count) 首 · 双源混合")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(DuotoneDesign.champagne.opacity(0.8))
                                            }
                                            .frame(width: 132)
                                            .visualEffect { content, proxy in
                                                let midX = proxy.frame(in: .scrollView).midX
                                                let viewW = max(proxy.bounds(of: .scrollView)?.width ?? 360, 1)
                                                let norm = (midX - viewW * 0.5) / (viewW * 0.5)
                                                return content
                                                    .rotation3DEffect(.degrees(Double(-norm) * 14), axis: (x: 0, y: 1, z: 0), perspective: 0.65)
                                                    .scaleEffect(max(0.88, 1.0 - abs(norm) * 0.09))
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.vertical, 8)
                                .padding(.horizontal, 4)
                            }
                        }
                    }

                    // 1.5 Recently Played Horizontal Cover Strip
                    if !libraryVM.recentTracks.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("最近播放")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.white)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(libraryVM.recentTracks.prefix(12)) { track in
                                        Button {
                                            player.play(track: track, in: libraryVM.recentTracks)
                                        } label: {
                                            VStack(alignment: .leading, spacing: 6) {
                                                AsyncImage(url: track.artworkURL) { phase in
                                                    switch phase {
                                                    case .success(let img): img.resizable().scaledToFill()
                                                    default: Color.white.opacity(0.1)
                                                    }
                                                }
                                                .frame(width: 88, height: 88)
                                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                                .overlay(alignment: .topTrailing) {
                                                    PlatformBadge(platform: track.platform, compact: true)
                                                        .padding(5)
                                                }
                                                Text(track.title)
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                                Text(track.artist)
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(.white.opacity(0.55))
                                                    .lineLimit(1)
                                            }
                                            .frame(width: 88)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    // 2. Interleaved Daily Recommendations
                    if !libraryVM.dailyRecommendations.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("今日双源融合推荐")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.white)
                            ForEach(libraryVM.dailyRecommendations.prefix(8)) { track in
                                TrackRowView(
                                    track: track,
                                    isCurrent: player.currentTrack?.id == track.id,
                                    isFavorited: libraryVM.isFavorited(track),
                                    onPlay: { player.play(track: track, in: libraryVM.dailyRecommendations) },
                                    onToggleFavorite: { libraryVM.toggleFavorite(track) },
                                    onAddToPlaylist: { trackForPlaylistSheet = track },
                                    onPlayNext: { player.playNext(track) }
                                )
                            }
                        }
                    }

                    // 3. Apple Music Remote Playlists
                    if !libraryVM.appleMusicPlaylists.isEmpty {
                        playlistShelf(title: "Apple Music 歌单", playlists: libraryVM.appleMusicPlaylists)
                    }

                    // 4. NetEase Remote Playlists
                    if !libraryVM.neteasePlaylists.isEmpty {
                        playlistShelf(title: "网易云音乐歌单", playlists: libraryVM.neteasePlaylists)
                    }

                    Spacer().frame(height: 60)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            .refreshable {
                await libraryVM.bootstrap()
            }
            .background(Color.clear)
            .alert("新建双源混合歌单", isPresented: $showCreateAlert) {
                TextField("歌单名称（例如：深夜车内氛围）", text: $newPlaylistTitle)
                Button("取消", role: .cancel) {}
                Button("创建") {
                    libraryVM.createHybridPlaylist(name: newPlaylistTitle)
                }
            }
            .sheet(item: $trackForPlaylistSheet) { track in
                AddToPlaylistSheet(track: track, libraryVM: libraryVM)
            }
        }
    }

    private func playlistShelf(title: String, playlists: [UnifiedPlaylist]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
            ForEach(playlists) { pl in
                playlistRowLink(pl)
            }
        }
    }

    private func playlistRowLink(_ pl: UnifiedPlaylist) -> some View {
        NavigationLink {
            PlaylistDetailView(playlist: pl, libraryVM: libraryVM)
        } label: {
            HStack(spacing: 12) {
                PlaylistCoverCollage(playlist: pl, size: 54)
                VStack(alignment: .leading, spacing: 3) {
                    Text(pl.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if pl.origin == .hybridLocal {
                            Text("混合 · \(pl.tracks.count) 首")
                                .font(.system(size: 12))
                                .foregroundStyle(DuotoneDesign.champagne.opacity(0.8))
                        } else {
                            PlatformBadge(platform: pl.origin == .appleMusicRemote ? .appleMusic : .netease)
                        }
                        if !pl.curationHistory.isEmpty {
                            Label("AI 已编排", systemImage: "sparkles")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(DuotoneDesign.appleRose)
                        }
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.35))
            }
            .padding(10)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Dual-platform parallel search view (Apple Music Catalog + NetEase Cloud Music).
struct UnifiedSearchView: View {
    @ObservedObject var libraryVM: LibraryViewModel
    @ObservedObject var player = UnifiedPlayerController.shared

    @State private var query: String = ""
    @State private var filter: SearchPlatformFilter = .all
    @State private var results: [UnifiedTrack] = []
    @State private var isSearching = false
    @State private var trackForPlaylistSheet: UnifiedTrack?

    private var filteredResults: [UnifiedTrack] {
        switch filter {
        case .all: return results
        case .appleMusic: return results.filter { $0.platform == .appleMusic }
        case .netease: return results.filter { $0.platform == .netease }
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            // Search input bar
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.white.opacity(0.5))
                TextField("一次搜索 Apple Music 与网易云...", text: $query)
                    .submitLabel(.search)
                    .onSubmit { triggerSearch() }
                    .foregroundStyle(.white)
                if !query.isEmpty {
                    Button {
                        query = ""
                        results = []
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .liquidGlassCard(cornerRadius: 16)
            .padding(.horizontal, 16)

            // Platform filter capsules
            HStack(spacing: 8) {
                ForEach(SearchPlatformFilter.allCases) { item in
                    Button {
                        filter = item
                    } label: {
                        Text(item.rawValue)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(filter == item ? .black : .white.opacity(0.75))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(filter == item ? Color.white : Color.white.opacity(0.1), in: Capsule())
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 16)

            if isSearching {
                Spacer()
                ProgressView("正在并行检索双平台曲库...")
                Spacer()
            } else if filteredResults.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "music.magnifyingglass")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(.white.opacity(0.3))
                    Text(query.isEmpty ? "输入歌名、歌手或专辑开始搜索" : "暂无匹配歌曲")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 4) {
                        ForEach(filteredResults) { track in
                            TrackRowView(
                                track: track,
                                isCurrent: player.currentTrack?.id == track.id,
                                isFavorited: libraryVM.isFavorited(track),
                                onPlay: { player.play(track: track, in: filteredResults) },
                                onToggleFavorite: { libraryVM.toggleFavorite(track) },
                                onAddToPlaylist: { trackForPlaylistSheet = track },
                                onPlayNext: { player.playNext(track) }
                            )
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 60)
                }
            }
        }
        .padding(.top, 8)
        .sheet(item: $trackForPlaylistSheet) { track in
            AddToPlaylistSheet(track: track, libraryVM: libraryVM)
        }
    }

    private func triggerSearch() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        isSearching = true
        Task {
            results = await libraryVM.searchUnified(query: q)
            isSearching = false
        }
    }
}
