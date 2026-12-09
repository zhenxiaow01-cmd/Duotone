import Foundation

/// 3-Tier Unified Lyrics Engine ensuring EVERY track (Apple Music OR NetEase) gets rich synchronized
/// word-by-word lyrics and Chinese translations when available:
///   Tier 1: Native platform lyrics (NetEase YRC/LRC + translation, or Apple Music TTML syllable lyrics)
///   Tier 2: Cross-platform NetEase title+artist match (brings YRC + Chinese translation to Apple Music songs!)
///   Tier 3: LRCLIB open synced lyrics database fallback
public actor UnifiedLyricsService {
    public static let shared = UnifiedLyricsService()

    private var memoryCache: [String: [LyricLine]] = [:]
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetchLyrics(for track: UnifiedTrack, forceRefresh: Bool = false) async -> [LyricLine] {
        if !forceRefresh, let cached = memoryCache[track.id], !cached.isEmpty {
            return cached
        }

        var lines: [LyricLine] = []

        switch track.platform {
        case .netease:
            if let ncm = try? await NetEaseClient.shared.fetchLyrics(songId: track.platformId), !ncm.isEmpty {
                lines = ncm
            } else if let lrc = await fetchFromLRCLIB(track: track), !lrc.isEmpty {
                lines = lrc
            }

        case .appleMusic:
            // Tier 1: Apple Music official TTML syllable / line lyrics
            if let amLyrics = try? await AppleMusicAPIClient.shared.fetchLyrics(songId: track.platformId), !amLyrics.isEmpty {
                lines = amLyrics
            }

            // Tier 2: Cross-match on NetEase to obtain lyrics (if Tier 1 empty) OR attach Chinese translations
            let hasTranslation = lines.contains { ($0.translation?.isEmpty == false) }
            if lines.isEmpty || !hasTranslation {
                if let ncmMatch = await fetchNetEaseCrossMatchLyrics(for: track), !ncmMatch.isEmpty {
                    if lines.isEmpty {
                        lines = ncmMatch
                    } else {
                        lines = LyricsParser.attachTranslations(to: lines, from: ncmMatch)
                    }
                }
            }

            // Tier 3: LRCLIB open synced lyrics fallback
            if lines.isEmpty, let lrc = await fetchFromLRCLIB(track: track), !lrc.isEmpty {
                lines = lrc
            }
        }

        if !lines.isEmpty {
            memoryCache[track.id] = lines
        }
        return lines
    }

    private func fetchNetEaseCrossMatchLyrics(for track: UnifiedTrack) async -> [LyricLine]? {
        let cleanTitle = LyricsParser.cleanTitleForMatching(track.title)
        let primaryArtist = track.artist.components(separatedBy: CharacterSet(charactersIn: "/,&、")).first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? track.artist
        let query = "\(cleanTitle) \(primaryArtist)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }

        guard let candidates = try? await NetEaseClient.shared.searchTracks(query: query, limit: 8),
              !candidates.isEmpty else {
            return nil
        }

        // Score candidates by title similarity + artist overlap + duration closeness
        let targetTitle = cleanTitle.lowercased()
        let targetArtist = primaryArtist.lowercased()
        let best = candidates.max { a, b in
            score(candidate: a, targetTitle: targetTitle, targetArtist: targetArtist, targetDuration: track.duration)
                < score(candidate: b, targetTitle: targetTitle, targetArtist: targetArtist, targetDuration: track.duration)
        }

        guard let match = best else { return nil }
        return try? await NetEaseClient.shared.fetchLyrics(songId: match.platformId)
    }

    private func score(candidate: UnifiedTrack, targetTitle: String, targetArtist: String, targetDuration: TimeInterval) -> Double {
        var s = 0.0
        let cTitle = LyricsParser.cleanTitleForMatching(candidate.title).lowercased()
        let cArtist = candidate.artist.lowercased()
        if cTitle == targetTitle { s += 50 }
        else if cTitle.contains(targetTitle) || targetTitle.contains(cTitle) { s += 30 }

        if !targetArtist.isEmpty && (cArtist.contains(targetArtist) || targetArtist.contains(cArtist)) {
            s += 25
        }
        if targetDuration > 10 && candidate.duration > 10 {
            let diff = abs(candidate.duration - targetDuration)
            if diff <= 3 { s += 20 }
            else if diff <= 8 { s += 10 }
            else if diff > 25 { s -= 15 }
        }
        return s
    }

    private func fetchFromLRCLIB(track: UnifiedTrack) async -> [LyricLine]? {
        let cleanTitle = LyricsParser.cleanTitleForMatching(track.title)
        let primaryArtist = track.artist.components(separatedBy: CharacterSet(charactersIn: "/,&、")).first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? track.artist

        var comps = URLComponents(string: "https://lrclib.net/api/get")
        comps?.queryItems = [
            URLQueryItem(name: "track_name", value: cleanTitle),
            URLQueryItem(name: "artist_name", value: primaryArtist)
        ]
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue("Duotone/2.0 (iOS)", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        if let synced = json["syncedLyrics"] as? String, !synced.isEmpty {
            let parsed = LyricsParser.parseLRC(synced)
            if !parsed.isEmpty { return parsed }
        }
        if let plain = json["plainLyrics"] as? String, !plain.isEmpty {
            let rows = plain.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            let step = max(2.5, (track.duration > 0 ? track.duration : 200) / Double(max(rows.count, 1)))
            return rows.enumerated().map { idx, text in
                LyricLine(id: idx, startTime: Double(idx) * step, duration: step, text: text)
            }
        }
        return nil
    }
}
