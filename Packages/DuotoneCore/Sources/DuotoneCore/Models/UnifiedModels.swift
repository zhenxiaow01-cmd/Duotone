import Foundation

/// Supported streaming music sources.
public enum MusicPlatform: String, Codable, CaseIterable, Sendable, Identifiable {
    case appleMusic
    case netease

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .appleMusic: return "Apple Music"
        case .netease: return "网易云音乐"
        }
    }

    public var shortTag: String {
        switch self {
        case .appleMusic: return "AM"
        case .netease: return "NCM"
        }
    }

    /// Canonical hex accent color used across subtle platform badges.
    public var accentHex: String {
        switch self {
        case .appleMusic: return "#FA2D48"
        case .netease: return "#E60026"
        }
    }
}

/// Playback audio quality descriptor.
public enum AudioQuality: String, Codable, Sendable, CaseIterable {
    case master = "母带"
    case hiRes = "Hi-Res"
    case lossless = "FLAC"
    case high = "320k"
    case webAAC = "AAC"
    case standard = "标准"

    public var isLosslessOrHigher: Bool {
        self == .master || self == .hiRes || self == .lossless
    }
}

/// Platform-agnostic track model unifying Apple Music & NetEase Cloud Music.
public struct UnifiedTrack: Identifiable, Codable, Hashable, Sendable {
    public let id: String               // Canonical ID: "am:<id>" or "ncm:<id>"
    public let platform: MusicPlatform
    public let platformId: String
    public var title: String
    public var artist: String
    public var album: String
    public var duration: TimeInterval
    public var artworkURL: URL?
    public var isExplicit: Bool
    public var quality: AudioQuality
    public var isFavorited: Bool
    public var releaseYear: Int?
    public var genre: String?
    public var mirrorTrackId: String?   // Optional cross-platform match ID

    public init(
        platform: MusicPlatform,
        platformId: String,
        title: String,
        artist: String,
        album: String,
        duration: TimeInterval,
        artworkURL: URL? = nil,
        isExplicit: Bool = false,
        quality: AudioQuality = .high,
        isFavorited: Bool = false,
        releaseYear: Int? = nil,
        genre: String? = nil,
        mirrorTrackId: String? = nil
    ) {
        self.id = "\(platform.shortTag.lowercased()):\(platformId)"
        self.platform = platform
        self.platformId = platformId
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.artworkURL = artworkURL
        self.isExplicit = isExplicit
        self.quality = quality
        self.isFavorited = isFavorited
        self.releaseYear = releaseYear
        self.genre = genre
        self.mirrorTrackId = mirrorTrackId
    }

    public var formattedDuration: String {
        let total = max(0, Int(duration.rounded()))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

/// Snapshot captured before/after an AI playlist sequencing operation for one-tap undo.
public struct CurationSnapshot: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public let promptSummary: String
    public let editorialNote: String
    public let previousTrackIds: [String]
    public let newTrackIds: [String]
    public let energyCurve: [Int]

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        promptSummary: String,
        editorialNote: String,
        previousTrackIds: [String],
        newTrackIds: [String],
        energyCurve: [Int]
    ) {
        self.id = id
        self.createdAt = createdAt
        self.promptSummary = promptSummary
        self.editorialNote = editorialNote
        self.previousTrackIds = previousTrackIds
        self.newTrackIds = newTrackIds
        self.energyCurve = energyCurve
    }
}

/// Origin type for playlists displayed in Duotone.
public enum PlaylistOrigin: String, Codable, Sendable {
    case hybridLocal      // Created in Duotone; can freely mix Apple Music + NetEase tracks
    case appleMusicRemote // Synced from Apple Music library
    case neteaseRemote    // Synced from NetEase Cloud Music
}

/// Unified playlist supporting single-platform and cross-platform hybrid collections.
public struct UnifiedPlaylist: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public var name: String
    public var description: String
    public var origin: PlaylistOrigin
    public var remoteId: String?
    public var coverURL: URL?
    public var tracks: [UnifiedTrack]
    public var updatedAt: Date
    public var curationHistory: [CurationSnapshot]

    public init(
        id: String = UUID().uuidString,
        name: String,
        description: String = "",
        origin: PlaylistOrigin = .hybridLocal,
        remoteId: String? = nil,
        coverURL: URL? = nil,
        tracks: [UnifiedTrack] = [],
        updatedAt: Date = Date(),
        curationHistory: [CurationSnapshot] = []
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.origin = origin
        self.remoteId = remoteId
        self.coverURL = coverURL
        self.tracks = tracks
        self.updatedAt = updatedAt
        self.curationHistory = curationHistory
    }

    public var platformComposition: (appleMusic: Int, netease: Int) {
        var am = 0
        var ncm = 0
        for track in tracks {
            switch track.platform {
            case .appleMusic: am += 1
            case .netease: ncm += 1
            }
        }
        return (am, ncm)
    }

    public var isHybrid: Bool {
        let comp = platformComposition
        return comp.appleMusic > 0 && comp.netease > 0
    }

    public var collageArtworkURLs: [URL] {
        var urls: [URL] = []
        var seen = Set<URL>()
        for track in tracks {
            if let url = track.artworkURL, !seen.contains(url) {
                seen.insert(url)
                urls.append(url)
                if urls.count == 4 { break }
            }
        }
        return urls
    }
}

/// Authenticated user profile summary for either platform.
public struct AccountProfile: Codable, Equatable, Sendable {
    public let platform: MusicPlatform
    public let userId: String
    public let nickname: String
    public let avatarURL: URL?
    public let isVIP: Bool

    public init(
        platform: MusicPlatform,
        userId: String,
        nickname: String,
        avatarURL: URL? = nil,
        isVIP: Bool = false
    ) {
        self.platform = platform
        self.userId = userId
        self.nickname = nickname
        self.avatarURL = avatarURL
        self.isVIP = isVIP
    }
}

/// Real-time audio spectrum frame powering Metal shaders & VU meters.
public struct AudioSpectrumFrame: Equatable, Sendable {
    public var bass: Float
    public var mid: Float
    public var treble: Float
    public var peakLeft: Float
    public var peakRight: Float
    public var bands: [Float]

    public static let silence = AudioSpectrumFrame(
        bass: 0,
        mid: 0,
        treble: 0,
        peakLeft: 0,
        peakRight: 0,
        bands: Array(repeating: 0, count: 16)
    )

    public init(
        bass: Float,
        mid: Float,
        treble: Float,
        peakLeft: Float,
        peakRight: Float,
        bands: [Float]
    ) {
        self.bass = bass
        self.mid = mid
        self.treble = treble
        self.peakLeft = peakLeft
        self.peakRight = peakRight
        self.bands = bands
    }
}
