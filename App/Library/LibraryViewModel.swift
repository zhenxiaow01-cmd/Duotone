import DuotoneCore
import SwiftUI
import UIKit

/// Central library, playlist, favorites, search, and AI configuration state store.
@MainActor
final class LibraryViewModel: ObservableObject {
    @Published var neteaseProfile: AccountProfile?
    @Published var neteaseSyncError: String?
    @Published var appleMusicConnected: Bool = false

    @Published var hybridPlaylists: [UnifiedPlaylist] = []
    @Published var appleMusicPlaylists: [UnifiedPlaylist] = []
    @Published var neteasePlaylists: [UnifiedPlaylist] = []
    @Published var favoriteTracks: [UnifiedTrack] = []
    @Published var recentTracks: [UnifiedTrack] = []
    @Published var dailyRecommendations: [UnifiedTrack] = []
    @Published var aiConfig: AIConfiguration = .default
    @Published var isSyncing: Bool = false

    private var favoriteIdSet: Set<String> = []
    private var loadedPlaylistTracks: [String: [UnifiedTrack]] = [:]

    func bootstrap() async {
        let snapshot = await LocalLibraryRepository.shared.load()
        self.hybridPlaylists = snapshot.hybridPlaylists
        self.favoriteTracks = snapshot.favoriteTracks
        self.recentTracks = snapshot.recentTracks
        self.favoriteIdSet = Set(snapshot.favoriteTracks.map(\.id))
        self.aiConfig = snapshot.aiConfig
        self.neteaseProfile = KeychainStore.shared.getCodable(AccountProfile.self, for: .neteaseProfile)
        self.appleMusicConnected = await AppleMusicAPIClient.shared.isAuthenticated

        UnifiedPlayerController.shared.onTrackPlayed = { [weak self] track in
            self?.recordRecentPlay(track)
        }
        UnifiedPlayerController.shared.fallbackTracksProvider = { [weak self] in
            guard let self else { return [] }
            return self.allDiscoverableTracks()
        }
        if let lastPlayed = snapshot.recentTracks.first {
            UnifiedPlayerController.shared.restoreLastTrackIfIdle(
                lastPlayed,
                initialQueue: snapshot.recentTracks + snapshot.favoriteTracks
            )
        }

        // Provide an inviting starter hybrid playlist if user opens Duotone for the very first time
        if self.hybridPlaylists.isEmpty {
            let starter = UnifiedPlaylist(
                name: "我的双韵精选",
                description: "自由混搭 Apple Music 与网易云专属好歌，随时让 AI 编排顺滑顺序",
                origin: .hybridLocal,
                tracks: []
            )
            self.hybridPlaylists = [starter]
            persistLocal()
        }

        async let ncmTask: Void = syncNetEaseLibrary()
        async let amTask: Void = syncAppleMusicLibrary()
        _ = await (ncmTask, amTask)
    }

    func syncNetEaseLibrary() async {
        guard await NetEaseClient.shared.isLoggedIn else {
            neteaseSyncError = "未捕获到网易云登录凭证（MUSIC_U）"
            return
        }
        isSyncing = true
        neteaseSyncError = nil
        defer { isSyncing = false }

        do {
            let profile = try await NetEaseClient.shared.fetchProfile()
            self.neteaseProfile = profile

            // Load secondary shelves independently so a single API hiccup never invalidates login state
            async let playlistsTask = try? NetEaseClient.shared.fetchUserPlaylists(userId: profile.userId)
            async let dailyTask = try? NetEaseClient.shared.fetchDailyRecommendations()
            async let likedIdsTask = try? NetEaseClient.shared.fetchLikedSongIds(userId: profile.userId)

            if let playlists = await playlistsTask {
                self.neteasePlaylists = playlists
                // Automatically hydrate NetEase "喜欢的音乐" (primary liked playlist) into unified `双韵红心收藏`
                if let likedPlaylist = playlists.first(where: { $0.name.contains("喜欢") }) ?? playlists.first,
                   let rid = likedPlaylist.remoteId {
                    Task { [weak self] in
                        guard let self,
                              let ncmLiked = try? await NetEaseClient.shared.fetchPlaylistTracks(playlistId: rid),
                              !ncmLiked.isEmpty else { return }
                        self.mergeRemoteFavorites(ncmLiked)
                    }
                }
            }
            if let daily = await dailyTask, !daily.isEmpty {
                mergeRecommendations(daily)
            }
            if let likedIds = await likedIdsTask {
                self.favoriteIdSet.formUnion(likedIds)
            }
        } catch {
            self.neteaseSyncError = error.localizedDescription
        }
    }

    func syncAppleMusicLibrary() async {
        guard await AppleMusicAPIClient.shared.isAuthenticated else {
            appleMusicConnected = false
            return
        }
        appleMusicConnected = true
        isSyncing = true
        defer { isSyncing = false }

        do {
            _ = try? await AppleMusicAPIClient.shared.resolveStorefront()
            async let playlistsTask = AppleMusicAPIClient.shared.fetchLibraryPlaylists()
            async let recentTask = AppleMusicAPIClient.shared.fetchRecentlyPlayed()
            let (playlists, recent) = try await (playlistsTask, recentTask)
            self.appleMusicPlaylists = playlists
            mergeRecommendations(recent)
        } catch {
            // Ignore transient network errors
        }
    }

    func clearPlatformData(_ platform: MusicPlatform) {
        UnifiedPlayerController.shared.removePlatformTracks(platform)
        switch platform {
        case .appleMusic:
            appleMusicConnected = false
            appleMusicPlaylists = []
        case .netease:
            neteaseProfile = nil
            neteasePlaylists = []
        }
        dailyRecommendations.removeAll { $0.platform == platform }
        Task {
            _ = await LocalLibraryRepository.shared.removeTracks(for: platform)
        }
    }

    // MARK: - Unified Favorites

    func isFavorited(_ track: UnifiedTrack) -> Bool {
        favoriteIdSet.contains(track.id)
    }

    func toggleFavorite(_ track: UnifiedTrack) {
        let nowLiked = !favoriteIdSet.contains(track.id)
        if nowLiked {
            favoriteIdSet.insert(track.id)
            var updated = track
            updated.isFavorited = true
            favoriteTracks.removeAll { $0.id == track.id }
            favoriteTracks.insert(updated, at: 0)
        } else {
            favoriteIdSet.remove(track.id)
            favoriteTracks.removeAll { $0.id == track.id }
        }
        persistLocal()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        // Sync back to the track's native streaming platform
        Task {
            switch track.platform {
            case .netease:
                try? await NetEaseClient.shared.setLike(songId: track.platformId, like: nowLiked)
            case .appleMusic:
                try? await AppleMusicAPIClient.shared.setFavorite(songId: track.platformId, isFavorite: nowLiked)
                if nowLiked {
                    try? await AppleMusicAPIClient.shared.addToLibrary(songId: track.platformId)
                }
            }
        }
    }

    // MARK: - Hybrid Playlists & Remote Loading

    @discardableResult
    func createHybridPlaylist(name: String, description: String = "", initialTracks: [UnifiedTrack] = []) -> UnifiedPlaylist {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let playlist = UnifiedPlaylist(
            name: trimmed.isEmpty ? "新建混合歌单" : trimmed,
            description: description,
            origin: .hybridLocal,
            tracks: initialTracks
        )
        hybridPlaylists.insert(playlist, at: 0)
        persistLocal()
        return playlist
    }

    func deleteHybridPlaylist(id: String) {
        hybridPlaylists.removeAll { $0.id == id }
        persistLocal()
    }

    func addTrack(_ track: UnifiedTrack, toHybridPlaylistId playlistId: String) {
        guard let idx = hybridPlaylists.firstIndex(where: { $0.id == playlistId }) else { return }
        if !hybridPlaylists[idx].tracks.contains(where: { $0.id == track.id }) {
            hybridPlaylists[idx].tracks.append(track)
            hybridPlaylists[idx].updatedAt = Date()
            persistLocal()
        }
    }

    func removeTrack(trackId: String, fromHybridPlaylistId playlistId: String) {
        if playlistId == "duotone-favorites" {
            favoriteIdSet.remove(trackId)
            favoriteTracks.removeAll { $0.id == trackId }
            persistLocal()
            return
        }
        guard let idx = hybridPlaylists.firstIndex(where: { $0.id == playlistId }) else { return }
        hybridPlaylists[idx].tracks.removeAll { $0.id == trackId }
        hybridPlaylists[idx].updatedAt = Date()
        persistLocal()
    }

    func moveTracks(inHybridPlaylistId playlistId: String, from source: IndexSet, to destination: Int) {
        if playlistId == "duotone-favorites" {
            favoriteTracks.move(fromOffsets: source, toOffset: destination)
            persistLocal()
            return
        }
        guard let idx = hybridPlaylists.firstIndex(where: { $0.id == playlistId }) else { return }
        hybridPlaylists[idx].tracks.move(fromOffsets: source, toOffset: destination)
        hybridPlaylists[idx].updatedAt = Date()
        persistLocal()
    }

    /// Converts a remote Apple Music or NetEase playlist into a local hybrid copy so the user can mix sources & AI-curate it.
    func forkIntoHybridPlaylist(from source: UnifiedPlaylist, tracks: [UnifiedTrack]) -> UnifiedPlaylist {
        createHybridPlaylist(
            name: "\(source.name) · 双韵版",
            description: source.description.isEmpty ? "由 \(source.name) 克隆，可自由混入另一平台歌曲并交由 AI 排歌" : source.description,
            initialTracks: tracks
        )
    }

    /// Applies an AI curation result to an existing hybrid playlist or saves it as a new curated playlist.
    func applyCurationPlan(
        _ plan: CurationPlan,
        sourcePlaylist: UnifiedPlaylist,
        saveAsNew: Bool,
        promptSummary: String
    ) -> UnifiedPlaylist {
        let snapshot = CurationSnapshot(
            promptSummary: promptSummary,
            editorialNote: plan.editorialNote,
            previousTrackIds: sourcePlaylist.tracks.map(\.id),
            newTrackIds: plan.orderedTracks.map(\.id),
            energyCurve: plan.curatedEnergyCurve
        )

        if !saveAsNew && sourcePlaylist.id == "duotone-favorites" {
            self.favoriteTracks = plan.orderedTracks
            persistLocal()
            var updated = sourcePlaylist
            updated.tracks = plan.orderedTracks
            updated.curationHistory.insert(snapshot, at: 0)
            return updated
        } else if saveAsNew || sourcePlaylist.origin != .hybridLocal {
            let newName = plan.titleSuggestion.isEmpty ? "\(sourcePlaylist.name) · AI 编排" : plan.titleSuggestion
            var created = UnifiedPlaylist(
                name: newName,
                description: plan.editorialNote,
                origin: .hybridLocal,
                tracks: plan.orderedTracks,
                curationHistory: [snapshot]
            )
            created.updatedAt = Date()
            hybridPlaylists.insert(created, at: 0)
            persistLocal()
            return created
        } else if let idx = hybridPlaylists.firstIndex(where: { $0.id == sourcePlaylist.id }) {
            hybridPlaylists[idx].tracks = plan.orderedTracks
            hybridPlaylists[idx].updatedAt = Date()
            hybridPlaylists[idx].curationHistory.insert(snapshot, at: 0)
            persistLocal()
            return hybridPlaylists[idx]
        }
        return sourcePlaylist
    }

    func undoLastCuration(playlistId: String) {
        guard let idx = hybridPlaylists.firstIndex(where: { $0.id == playlistId }),
              let last = hybridPlaylists[idx].curationHistory.first else { return }
        let byId = Dictionary(uniqueKeysWithValues: hybridPlaylists[idx].tracks.map { ($0.id, $0) })
        let restored = last.previousTrackIds.compactMap { byId[$0] }
        if !restored.isEmpty {
            hybridPlaylists[idx].tracks = restored
        }
        hybridPlaylists[idx].curationHistory.removeFirst()
        hybridPlaylists[idx].updatedAt = Date()
        persistLocal()
    }

    func loadTracks(for playlist: UnifiedPlaylist) async -> [UnifiedTrack] {
        switch playlist.origin {
        case .hybridLocal:
            if playlist.id == "duotone-favorites" { return favoriteTracks }
            return hybridPlaylists.first(where: { $0.id == playlist.id })?.tracks ?? playlist.tracks
        case .neteaseRemote:
            if let cached = loadedPlaylistTracks[playlist.id], !cached.isEmpty { return cached }
            guard let rid = playlist.remoteId,
                  let fetched = try? await NetEaseClient.shared.fetchPlaylistTracks(playlistId: rid) else { return [] }
            loadedPlaylistTracks[playlist.id] = fetched
            return fetched
        case .appleMusicRemote:
            if let cached = loadedPlaylistTracks[playlist.id], !cached.isEmpty { return cached }
            guard let rid = playlist.remoteId,
                  let fetched = try? await AppleMusicAPIClient.shared.fetchPlaylistTracks(playlistId: rid) else { return [] }
            loadedPlaylistTracks[playlist.id] = fetched
            return fetched
        }
    }

    // MARK: - Parallel Cross-Platform Search

    func searchUnified(query: String) async -> [UnifiedTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        async let amResults: [UnifiedTrack] = {
            guard await AppleMusicAPIClient.shared.isAuthenticated else { return [] }
            return (try? await AppleMusicAPIClient.shared.searchCatalog(query: trimmed, limit: 20)) ?? []
        }()

        async let ncmResults: [UnifiedTrack] = {
            return (try? await NetEaseClient.shared.searchTracks(query: trimmed, limit: 20)) ?? []
        }()

        let (am, ncm) = await (amResults, ncmResults)
        return interleave(am, ncm)
    }

    func updateAIConfig(_ config: AIConfiguration) {
        self.aiConfig = config
        persistLocal()
    }

    // MARK: - Helpers

    private func mergeRemoteFavorites(_ incoming: [UnifiedTrack]) {
        var seen = Set(favoriteTracks.map(\.id))
        var appended = false
        for var track in incoming where seen.insert(track.id).inserted {
            track.isFavorited = true
            favoriteTracks.append(track)
            favoriteIdSet.insert(track.id)
            appended = true
        }
        if appended {
            persistLocal()
        }
    }

    private func mergeRecommendations(_ incoming: [UnifiedTrack]) {
        let existing = dailyRecommendations
        let combined = interleave(incoming, existing)
        var seen = Set<String>()
        dailyRecommendations = combined.filter { seen.insert($0.id).inserted }
    }

    private func interleave(_ a: [UnifiedTrack], _ b: [UnifiedTrack]) -> [UnifiedTrack] {
        var result: [UnifiedTrack] = []
        let count = max(a.count, b.count)
        for i in 0..<count {
            if i < a.count { result.append(a[i]) }
            if i < b.count { result.append(b[i]) }
        }
        return result
    }

    func allDiscoverableTracks() -> [UnifiedTrack] {
        var combined: [UnifiedTrack] = []
        var seen = Set<String>()
        let pools = [dailyRecommendations, favoriteTracks, recentTracks] + hybridPlaylists.map(\.tracks)
        for pool in pools {
            for t in pool where seen.insert(t.id).inserted {
                combined.append(t)
            }
        }
        return combined
    }

    func recordRecentPlay(_ track: UnifiedTrack) {
        recentTracks.removeAll { $0.id == track.id }
        recentTracks.insert(track, at: 0)
        if recentTracks.count > 50 {
            recentTracks = Array(recentTracks.prefix(50))
        }
        persistLocal()
    }

    private func persistLocal() {
        let snap = LocalLibraryRepository.Snapshot(
            hybridPlaylists: hybridPlaylists,
            favoriteTracks: favoriteTracks,
            recentTracks: recentTracks,
            aiConfig: aiConfig
        )
        Task {
            await LocalLibraryRepository.shared.save(snap)
        }
    }
}
