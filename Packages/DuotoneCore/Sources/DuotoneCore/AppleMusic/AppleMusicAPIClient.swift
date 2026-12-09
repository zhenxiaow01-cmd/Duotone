import Foundation

public enum AppleMusicAPIError: LocalizedError {
    case notAuthenticated
    case invalidResponse
    case httpError(status: Int, body: String)

    public var errorDescription: String? {
        switch self {
        case .notAuthenticated: return "请先登录 Apple Music 网页账号"
        case .invalidResponse: return "Apple Music 返回数据格式异常"
        case .httpError(let status, let body): return "Apple Music 接口错误 (\(status)): \(body)"
        }
    }
}

/// Native URLSession client talking to `amp-api.music.apple.com` using the `musicUserToken` & `developerToken`
/// captured seamlessly from the signed-in Apple Music Web session (zero paid Developer MusicKit entitlement required).
public actor AppleMusicAPIClient {
    public static let shared = AppleMusicAPIClient()

    private let session: URLSession
    private var developerToken: String
    private var musicUserToken: String
    private var storefront: String

    public init(session: URLSession = .shared) {
        self.session = session
        self.developerToken = KeychainStore.shared.get(.appleMusicDevToken) ?? ""
        self.musicUserToken = KeychainStore.shared.get(.appleMusicUserToken) ?? ""
        self.storefront = KeychainStore.shared.get(.appleMusicStorefront) ?? "cn"
    }

    public var isAuthenticated: Bool {
        !developerToken.isEmpty && !musicUserToken.isEmpty
    }

    public func updateCredentials(developerToken: String, musicUserToken: String, storefront: String? = nil) {
        self.developerToken = developerToken
        self.musicUserToken = musicUserToken
        if let storefront, !storefront.isEmpty {
            self.storefront = storefront
            KeychainStore.shared.set(storefront, for: .appleMusicStorefront)
        }
        KeychainStore.shared.set(developerToken, for: .appleMusicDevToken)
        KeychainStore.shared.set(musicUserToken, for: .appleMusicUserToken)
    }

    public func logout() {
        developerToken = ""
        musicUserToken = ""
        KeychainStore.shared.clearPlatform(.appleMusic)
    }

    public func resolveStorefront() async throws -> String {
        let json = try await requestJSON(path: "/v1/me/storefront")
        if let list = json["data"] as? [[String: Any]],
           let first = list.first,
           let id = first["id"] as? String {
            self.storefront = id
            KeychainStore.shared.set(id, for: .appleMusicStorefront)
            return id
        }
        return storefront
    }

    public func fetchLibraryPlaylists(limit: Int = 50) async throws -> [UnifiedPlaylist] {
        let json = try await requestJSON(path: "/v1/me/library/playlists?limit=\(limit)")
        let items = json["data"] as? [[String: Any]] ?? []
        return items.compactMap { item -> UnifiedPlaylist? in
            guard let id = item["id"] as? String,
                  let attr = item["attributes"] as? [String: Any] else { return nil }
            let name = attr["name"] as? String ?? "Apple Music 歌单"
            let desc = (attr["description"] as? [String: Any])?["standard"] as? String ?? ""
            let cover = Self.artworkURL(from: attr["artwork"] as? [String: Any])
            return UnifiedPlaylist(
                id: "am-pl:\(id)",
                name: name,
                description: desc,
                origin: .appleMusicRemote,
                remoteId: id,
                coverURL: cover,
                tracks: []
            )
        }
    }

    public func fetchPlaylistTracks(playlistId: String) async throws -> [UnifiedTrack] {
        var all: [UnifiedTrack] = []
        var nextPath: String? = "/v1/me/library/playlists/\(playlistId)/tracks?limit=100"
        var pages = 0
        while let path = nextPath, pages < 3 {
            let json = try await requestJSON(path: path)
            let items = json["data"] as? [[String: Any]] ?? []
            all.append(contentsOf: items.compactMap(Self.parseTrack))
            nextPath = json["next"] as? String
            pages += 1
        }
        return all
    }

    public func fetchRecentlyPlayed(limit: Int = 25) async throws -> [UnifiedTrack] {
        let json = try await requestJSON(path: "/v1/me/recent/played/tracks?limit=\(limit)")
        let items = json["data"] as? [[String: Any]] ?? []
        return items.compactMap(Self.parseTrack)
    }

    public func searchCatalog(query: String, limit: Int = 25) async throws -> [UnifiedTrack] {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return []
        }
        let json = try await requestJSON(
            path: "/v1/catalog/\(storefront)/search?term=\(encoded)&types=songs&limit=\(limit)"
        )
        let results = json["results"] as? [String: Any]
        let songs = (results?["songs"] as? [String: Any])?["data"] as? [[String: Any]] ?? []
        return songs.compactMap(Self.parseTrack)
    }

    /// Marks or removes Apple Music "Favorite" (rating value 1).
    public func setFavorite(songId: String, isFavorite: Bool) async throws {
        let path = "/v1/me/ratings/songs/\(songId)"
        if isFavorite {
            let body: [String: Any] = [
                "type": "rating",
                "attributes": ["value": 1]
            ]
            _ = try await requestJSON(path: path, method: "PUT", jsonBody: body)
        } else {
            _ = try await requestJSON(path: path, method: "DELETE")
        }
    }

    /// Adds a catalog song to the user's Apple Music Library.
    public func addToLibrary(songId: String) async throws {
        _ = try await requestJSON(path: "/v1/me/library?ids[songs]=\(songId)", method: "POST")
    }

    /// Adds a song to an existing Apple Music library playlist.
    public func addTrack(songId: String, toPlaylist playlistId: String) async throws {
        let body: [String: Any] = [
            "data": [["id": songId, "type": "songs"]]
        ]
        _ = try await requestJSON(path: "/v1/me/library/playlists/\(playlistId)/tracks", method: "POST", jsonBody: body)
    }

    /// Fetches official Apple Music syllable-synced or line-synced TTML lyrics.
    public func fetchLyrics(songId: String) async throws -> [LyricLine] {
        // 1. Try word-by-word syllable lyrics first
        if let ttml = try? await fetchTTMLString(path: "/v1/catalog/\(storefront)/songs/\(songId)/syllable-lyrics") {
            let parsed = LyricsParser.parseTTML(ttml)
            if !parsed.isEmpty { return parsed }
        }
        // 2. Fallback to standard line-synced lyrics
        if let ttml = try? await fetchTTMLString(path: "/v1/catalog/\(storefront)/songs/\(songId)/lyrics") {
            let parsed = LyricsParser.parseTTML(ttml)
            if !parsed.isEmpty { return parsed }
        }
        return []
    }

    private func fetchTTMLString(path: String) async throws -> String? {
        let json = try await requestJSON(path: path)
        guard let data = json["data"] as? [[String: Any]],
              let first = data.first,
              let attr = first["attributes"] as? [String: Any],
              let ttml = attr["ttml"] as? String,
              !ttml.isEmpty else {
            return nil
        }
        return ttml
    }

    // MARK: - HTTP Core

    private func requestJSON(path: String, method: String = "GET", jsonBody: [String: Any]? = nil) async throws -> [String: Any] {
        guard isAuthenticated else { throw AppleMusicAPIError.notAuthenticated }
        guard let url = URL(string: "https://amp-api.music.apple.com\(path)") else {
            throw AppleMusicAPIError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(developerToken)", forHTTPHeaderField: "Authorization")
        request.setValue(musicUserToken, forHTTPHeaderField: "Music-User-Token")
        request.setValue("https://music.apple.com", forHTTPHeaderField: "Origin")
        request.setValue("https://music.apple.com/", forHTTPHeaderField: "Referer")
        if let jsonBody {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: jsonBody)
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AppleMusicAPIError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw AppleMusicAPIError.httpError(status: http.statusCode, body: text)
        }
        if data.isEmpty { return [:] }
        guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AppleMusicAPIError.invalidResponse
        }
        return parsed
    }

    // MARK: - Parsers

    private static func parseTrack(_ item: [String: Any]) -> UnifiedTrack? {
        guard let attr = item["attributes"] as? [String: Any] else { return nil }
        let playParams = attr["playParams"] as? [String: Any]
        let catalogId = (playParams?["catalogId"] as? String)
            ?? (playParams?["id"] as? String)
            ?? (item["id"] as? String)
        guard let songId = catalogId, !songId.isEmpty else { return nil }

        let title = attr["name"] as? String ?? "Unknown Track"
        let artist = attr["artistName"] as? String ?? "Unknown Artist"
        let album = attr["albumName"] as? String ?? ""
        let durationMs = attr["durationInMillis"] as? Double ?? 0
        let rating = attr["contentRating"] as? String
        let genres = attr["genreNames"] as? [String]
        let releaseDate = attr["releaseDate"] as? String
        let year = releaseDate.flatMap { Int($0.prefix(4)) }

        return UnifiedTrack(
            platform: .appleMusic,
            platformId: songId,
            title: title,
            artist: artist,
            album: album,
            duration: durationMs / 1000.0,
            artworkURL: artworkURL(from: attr["artwork"] as? [String: Any]),
            isExplicit: rating == "explicit",
            quality: .webAAC,
            releaseYear: year,
            genre: genres?.first(where: { $0 != "Music" && $0 != "音乐" })
        )
    }

    private static func artworkURL(from artwork: [String: Any]?) -> URL? {
        guard let template = artwork?["url"] as? String else { return nil }
        let resolved = template
            .replacingOccurrences(of: "{w}", with: "800")
            .replacingOccurrences(of: "{h}", with: "800")
        return URL(string: resolved)
    }
}
