import DuotoneCore
import SwiftUI
import UIKit

/// Refined editorial track row used across Playlists, Search, Daily Mix, and Up-Next Queue.
struct TrackRowView: View {
    let track: UnifiedTrack
    let isCurrent: Bool
    let isFavorited: Bool
    var onPlay: () -> Void
    var onToggleFavorite: () -> Void
    var onAddToPlaylist: () -> Void
    var onPlayNext: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            // Album thumbnail
            AsyncImage(url: track.artworkURL) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    ZStack {
                        Color.white.opacity(0.08)
                        Image(systemName: "music.note")
                            .font(.system(size: 16))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isCurrent ? DuotoneDesign.appleRose : Color.white.opacity(0.12), lineWidth: isCurrent ? 1.4 : 0.6)
            )

            // Title + artist + platform source badge
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(track.title)
                        .font(.system(size: 15, weight: isCurrent ? .bold : .semibold))
                        .foregroundStyle(isCurrent ? DuotoneDesign.champagne : .white)
                        .lineLimit(1)
                    PlatformBadge(platform: track.platform, compact: true)
                }

                HStack(spacing: 5) {
                    Text(track.artist)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.58))
                        .lineLimit(1)
                    if !track.album.isEmpty {
                        Text("· \(track.album)")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.38))
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 6)

            Button(action: onToggleFavorite) {
                Image(systemName: isFavorited ? "heart.fill" : "heart")
                    .font(.system(size: 15))
                    .foregroundStyle(isFavorited ? DuotoneDesign.appleRose : .white.opacity(0.38))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)

            Menu {
                Button { onPlay() } label: {
                    Label("立即播放", systemImage: "play.fill")
                }
                Button { onPlayNext() } label: {
                    Label("下一首播放", systemImage: "text.insert")
                }
                Button { onAddToPlaylist() } label: {
                    Label("加入混合歌单", systemImage: "plus.square.on.square")
                }
                Button { onToggleFavorite() } label: {
                    Label(isFavorited ? "取消红心收藏" : "添加红心收藏", systemImage: isFavorited ? "heart.slash" : "heart")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(width: 28, height: 30)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isCurrent ? Color.white.opacity(0.09) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onPlay)
    }
}

/// Editorial 2x2 mosaic artwork cover for cross-platform Hybrid Playlists.
struct PlaylistCoverCollage: View {
    let playlist: UnifiedPlaylist
    var size: CGFloat = 64

    var body: some View {
        let urls = playlist.collageArtworkURLs
        Group {
            if let coverURL = playlist.coverURL {
                artworkTile(url: coverURL)
            } else if urls.count >= 4 {
                VStack(spacing: 1) {
                    HStack(spacing: 1) {
                        artworkTile(url: urls[0])
                        artworkTile(url: urls[1])
                    }
                    HStack(spacing: 1) {
                        artworkTile(url: urls[2])
                        artworkTile(url: urls[3])
                    }
                }
            } else if let first = urls.first {
                artworkTile(url: first)
            } else {
                ZStack {
                    LinearGradient(
                        colors: [DuotoneDesign.appleRose.opacity(0.75), DuotoneDesign.charcoal, DuotoneDesign.neteaseVermilion.opacity(0.75)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "music.note.list")
                        .font(.system(size: size * 0.34, weight: .light))
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7)
        )
    }

    private func artworkTile(url: URL) -> some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            default:
                Color.white.opacity(0.08)
            }
        }
        .clipped()
    }
}

/// Sheet for adding any Apple Music or NetEase song to an existing or brand-new Hybrid Playlist.
struct AddToPlaylistSheet: View {
    let track: UnifiedTrack
    @ObservedObject var libraryVM: LibraryViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var newPlaylistName: String = ""

    var body: some View {
        NavigationStack {
            ZStack {
                DuotoneDesign.obsidian.ignoresSafeArea()
                List {
                    Section {
                        HStack(spacing: 10) {
                            TextField("输入新混合歌单名称...", text: $newPlaylistName)
                            Button("创建并加入") {
                                let created = libraryVM.createHybridPlaylist(
                                    name: newPlaylistName.isEmpty ? "\(track.title) 精选" : newPlaylistName,
                                    initialTracks: [track]
                                )
                                _ = created
                                dismiss()
                            }
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(DuotoneDesign.champagne)
                        }
                    } header: {
                        Text("新建混合歌单")
                    }

                    Section("添加到已有混合歌单") {
                        ForEach(libraryVM.hybridPlaylists) { playlist in
                            Button {
                                libraryVM.addTrack(track, toHybridPlaylistId: playlist.id)
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    PlaylistCoverCollage(playlist: playlist, size: 42)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(playlist.name)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(.white)
                                        Text("\(playlist.tracks.count) 首曲目")
                                            .font(.system(size: 12))
                                            .foregroundStyle(.white.opacity(0.55))
                                    }
                                    Spacer()
                                    if playlist.tracks.contains(where: { $0.id == track.id }) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.green)
                                    }
                                }
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("加入歌单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
