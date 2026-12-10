import Foundation

#if canImport(ActivityKit) && os(iOS)
import ActivityKit

/// Shared ActivityKit attributes for real-time Dynamic Island & Lock Screen Live Lyrics.
/// Uses direct `ActivityKit` IPC (`ContentState`) so real-time lyrics work with zero App Group entitlement!
@available(iOS 16.1, *)
public struct DuotoneLyricsAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public var trackTitle: String
        public var artist: String
        public var lyricLine: String
        public var translation: String
        public var nextLyricLine: String
        public var qualityBadge: String
        public var isPlaying: Bool
        public var progress: Double

        public init(
            trackTitle: String,
            artist: String,
            lyricLine: String,
            translation: String = "",
            nextLyricLine: String = "",
            qualityBadge: String = "FLAC",
            isPlaying: Bool = true,
            progress: Double = 0
        ) {
            self.trackTitle = trackTitle
            self.artist = artist
            self.lyricLine = lyricLine
            self.translation = translation
            self.nextLyricLine = nextLyricLine
            self.qualityBadge = qualityBadge
            self.isPlaying = isPlaying
            self.progress = min(1, max(0, progress))
        }
    }

    public var platformTag: String

    public init(platformTag: String = "双韵") {
        self.platformTag = platformTag
    }
}
#endif

/// Lightweight snapshot optionally shared to WidgetKit Home Screen / StandBy widgets when an App Group is signed.
public struct DuotoneWidgetSnapshot: Codable, Equatable, Sendable {
    public var trackTitle: String
    public var artist: String
    public var lyricLine: String
    public var translation: String
    public var qualityBadge: String
    public var isPlaying: Bool
    public var updatedAt: Date

    public static let appGroupSuite = "group.com.duotone.music"
    public static let storageKey = "duotone.widget.snapshot.v1"

    public init(
        trackTitle: String,
        artist: String,
        lyricLine: String,
        translation: String = "",
        qualityBadge: String = "Hi-Fi",
        isPlaying: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.trackTitle = trackTitle
        self.artist = artist
        self.lyricLine = lyricLine
        self.translation = translation
        self.qualityBadge = qualityBadge
        self.isPlaying = isPlaying
        self.updatedAt = updatedAt
    }

    public static func save(_ snapshot: DuotoneWidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults(suiteName: appGroupSuite)?.set(data, forKey: storageKey)
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    public static func load() -> DuotoneWidgetSnapshot? {
        if let data = UserDefaults(suiteName: appGroupSuite)?.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(DuotoneWidgetSnapshot.self, from: data) {
            return decoded
        }
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(DuotoneWidgetSnapshot.self, from: data) {
            return decoded
        }
        return nil
    }
}
