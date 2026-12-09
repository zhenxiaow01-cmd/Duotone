import DuotoneCore
import SwiftUI

/// Detailed view for any Hybrid, Apple Music, or NetEase playlist with direct AI Smart Sequencing,
/// one-tap undo, cross-platform forking, and drag reordering.
struct PlaylistDetailView: View {
    let playlist: UnifiedPlaylist
    @ObservedObject var libraryVM: LibraryViewModel
    @ObservedObject var player = UnifiedPlayerController.shared

    @State private var tracks: [UnifiedTrack] = []
    @State private var isLoading = false
    @State private var showAICurator = false
    @State private var trackForPlaylistSheet: UnifiedTrack?
    @State private var forkedToast: String?

    private var livePlaylist: UnifiedPlaylist {
        if playlist.id == "duotone-favorites" {
            return UnifiedPlaylist(
                id: "duotone-favorites",
                name: playlist.name,
                description: playlist.description,
                origin: .hybridLocal,
                tracks: libraryVM.favoriteTracks
            )
        }
        if playlist.origin == .hybridLocal,
           let latest = libraryVM.hybridPlaylists.first(where: { $0.id == playlist.id }) {
            return latest
        }
        return playlist
    }

    var body: some View {
        ZStack {
            DuotoneDesign.obsidian.ignoresSafeArea()

            List {
                Section {
                    headerCard
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 12, trailing: 16))
                        .listRowSeparator(.hidden)
                }

                if isLoading {
                    HStack {
                        Spacer()
                        ProgressView("正在加载双源曲目...")
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                } else if tracks.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "sparkles.rectangle.stack")
                            .font(.system(size: 32, weight: .light))
                            .foregroundStyle(.white.opacity(0.35))
                        Text("歌单还没有歌曲")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.65))
                        Text("去「双源搜索」或「每日推荐」把 Apple Music 和网易云的歌都加进来吧")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.45))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(tracks) { track in
                            TrackRowView(
                                track: track,
                                isCurrent: player.currentTrack?.id == track.id,
                                isFavorited: libraryVM.isFavorited(track),
                                onPlay: { player.play(track: track, in: tracks) },
                                onToggleFavorite: { libraryVM.toggleFavorite(track) },
                                onAddToPlaylist: { trackForPlaylistSheet = track },
                                onPlayNext: { player.playNext(track) }
                            )
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 2, leading: 10, bottom: 2, trailing: 10))
                            .listRowSeparator(.hidden)
                        }
                        .onMove { source, destination in
                            guard livePlaylist.origin == .hybridLocal else { return }
                            tracks.move(fromOffsets: source, toOffset: destination)
                            libraryVM.moveTracks(inHybridPlaylistId: livePlaylist.id, from: source, to: destination)
                        }
                        .onDelete { offsets in
                            guard livePlaylist.origin == .hybridLocal else { return }
                            let removedIds = offsets.map { tracks[$0].id }
                            tracks.remove(atOffsets: offsets)
                            for id in removedIds {
                                libraryVM.removeTrack(trackId: id, fromHybridPlaylistId: livePlaylist.id)
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .navigationTitle(livePlaylist.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if livePlaylist.origin == .hybridLocal {
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                        .foregroundStyle(DuotoneDesign.champagne)
                }
            }
        }
        .task(id: livePlaylist.id) {
            await reloadTracks()
        }
        .onChange(of: livePlaylist.tracks) { _, newTracks in
            if livePlaylist.origin == .hybridLocal {
                tracks = newTracks
            }
        }
        .sheet(isPresented: $showAICurator) {
            AICuratorSheet(playlist: livePlaylist, tracks: tracks, libraryVM: libraryVM) { updated in
                if updated.id == livePlaylist.id {
                    tracks = updated.tracks
                } else {
                    forkedToast = "已另存 AI 编排歌单：\(updated.name)"
                }
            }
        }
        .sheet(item: $trackForPlaylistSheet) { track in
            AddToPlaylistSheet(track: track, libraryVM: libraryVM)
        }
    }

    private var headerCard: some View {
        let comp = UnifiedPlaylist(name: livePlaylist.name, tracks: tracks).platformComposition
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                PlaylistCoverCollage(playlist: UnifiedPlaylist(name: livePlaylist.name, coverURL: livePlaylist.coverURL, tracks: tracks), size: 96)

                VStack(alignment: .leading, spacing: 6) {
                    Text(livePlaylist.name)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)

                    if !livePlaylist.description.isEmpty {
                        Text(livePlaylist.description)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(2)
                    }

                    HStack(spacing: 8) {
                        Text("\(tracks.count) 首")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                        if comp.appleMusic > 0 {
                            Text("AM \(comp.appleMusic)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(DuotoneDesign.appleRose)
                        }
                        if comp.netease > 0 {
                            Text("网易云 \(comp.netease)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(DuotoneDesign.neteaseVermilion)
                        }
                    }
                }
            }

            if let latestSnap = livePlaylist.curationHistory.first {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12))
                        .foregroundStyle(DuotoneDesign.champagne)
                    Text("AI 编排（\(latestSnap.promptSummary)）：\(latestSnap.editorialNote)")
                        .font(.system(size: 11))
                        .foregroundStyle(DuotoneDesign.champagne.opacity(0.9))
                        .lineLimit(2)
                    Spacer()
                    Button("撤销") {
                        libraryVM.undoLastCuration(playlistId: livePlaylist.id)
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.14), in: Capsule())
                }
                .padding(10)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            }

            if let forkedToast {
                Text(forkedToast)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.green)
            }

            // Primary action buttons
            HStack(spacing: 10) {
                Button {
                    if let first = tracks.first {
                        player.play(track: first, in: tracks)
                    }
                } label: {
                    Label("播放全部", systemImage: "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .disabled(tracks.isEmpty)

                Button {
                    showAICurator = true
                } label: {
                    Label("AI 智能排歌", systemImage: "wand.and.stars")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            LinearGradient(
                                colors: [DuotoneDesign.appleRose, DuotoneDesign.neteaseVermilion],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                }
                .disabled(tracks.count < 2)
            }

            if livePlaylist.origin != .hybridLocal && !tracks.isEmpty {
                Button {
                    let created = libraryVM.forkIntoHybridPlaylist(from: livePlaylist, tracks: tracks)
                    forkedToast = "已克隆为混合歌单「\(created.name)」，可自由混入另一平台歌曲"
                } label: {
                    Label("克隆为双源混合歌单（支持混入另一平台歌曲）", systemImage: "square.on.square.dashed")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DuotoneDesign.champagne)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .padding(16)
        .liquidGlassCard(cornerRadius: 22)
    }

    private func reloadTracks() async {
        isLoading = true
        tracks = await libraryVM.loadTracks(for: livePlaylist)
        isLoading = false
    }
}
