import Foundation

/// Persists local hybrid playlists, unified favorites, recent plays, and AI curation snapshots
/// as atomic JSON in Application Support (fast, reliable, easy to export/backup across reinstalls).
public actor LocalLibraryRepository {
    public static let shared = LocalLibraryRepository()

    public struct Snapshot: Codable, Sendable {
        public var hybridPlaylists: [UnifiedPlaylist]
        public var favoriteTracks: [UnifiedTrack]
        public var recentTracks: [UnifiedTrack]
        public var aiConfig: AIConfiguration

        public init(
            hybridPlaylists: [UnifiedPlaylist],
            favoriteTracks: [UnifiedTrack],
            recentTracks: [UnifiedTrack],
            aiConfig: AIConfiguration
        ) {
            self.hybridPlaylists = hybridPlaylists
            self.favoriteTracks = favoriteTracks
            self.recentTracks = recentTracks
            self.aiConfig = aiConfig
        }

        public static let empty = Snapshot(
            hybridPlaylists: [],
            favoriteTracks: [],
            recentTracks: [],
            aiConfig: .default
        )
    }

    private let fileURL: URL

    public init(directory: URL? = nil) {
        let baseDir: URL
        if let directory {
            baseDir = directory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            baseDir = appSupport.appendingPathComponent("Duotone", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        self.fileURL = baseDir.appendingPathComponent("library_v1.json")
    }

    public func load() -> Snapshot {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            return .empty
        }
        return decoded
    }

    public func save(_ snapshot: Snapshot) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    public func removeTracks(for platform: MusicPlatform) -> Snapshot {
        var current = load()
        current.recentTracks.removeAll { $0.platform == platform }
        save(current)
        return current
    }
}
