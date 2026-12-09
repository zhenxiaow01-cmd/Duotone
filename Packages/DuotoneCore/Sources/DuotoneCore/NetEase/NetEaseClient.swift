import Foundation

public enum NetEaseQRStatus: Equatable, Sendable {
    case expired          // 800
    case waitingForScan   // 801
    case waitingConfirm(nickname: String?, avatarURL: URL?) // 802
    case authorized(cookie: String) // 803
    case unknown(code: Int, message: String)
}

public enum NetEaseError: LocalizedError {
    case encodingFailed
    case invalidResponse
    case notLoggedIn
    case apiError(code: Int, message: String)
    case streamUnavailable

    public var errorDescription: String? {
        switch self {
        case .encodingFailed: return "网易云请求加密失败"
        case .invalidResponse: return "网易云返回数据格式异常"
        case .notLoggedIn: return "请先登录网易云音乐账号"
        case .apiError(let code, let message): return "网易云接口错误 (\(code)): \(message)"
        case .streamUnavailable: return "当前歌曲暂无可用音源（可能受版权或会员限制）"
        }
    }
}

/// Official web API client for NetEase Cloud Music.
/// Credentials stay strictly on-device in KeychainStore.
public actor NetEaseClient {
    public static let shared = NetEaseClient()

    private let session: URLSession
    private let cookieStorage: HTTPCookieStorage
    private var cookieString: String
    private let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    public init(session: URLSession? = nil, initialCookie: String? = nil) {
        let storage = HTTPCookieStorage()
        storage.cookieAcceptPolicy = .always
        self.cookieStorage = storage
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = storage
            config.httpShouldSetCookies = true
            config.httpCookieAcceptPolicy = .always
            self.session = URLSession(configuration: config)
        }
        self.cookieString = initialCookie ?? KeychainStore.shared.get(.neteaseCookie) ?? ""
    }

    public var isLoggedIn: Bool {
        cookieString.contains("MUSIC_U=")
    }

    public func setCookie(_ rawCookie: String) {
        let normalized = Self.normalizeCookie(rawCookie)
        self.cookieString = normalized
        KeychainStore.shared.set(normalized, for: .neteaseCookie)
    }

    public func logout() {
        self.cookieString = ""
        if let existing = cookieStorage.cookies {
            for c in existing { cookieStorage.deleteCookie(c) }
        }
        KeychainStore.shared.clearPlatform(.netease)
    }

    // MARK: - QR Login Flow

    public func createQRKey() async throws -> (key: String, qrURL: String) {
        let json = try await postWeapi(path: "/weapi/login/qrcode/unikey", body: ["type": 1])
        guard let unikey = json["unikey"] as? String, !unikey.isEmpty else {
            throw NetEaseError.invalidResponse
        }
        return (unikey, "https://music.163.com/login?codekey=\(unikey)")
    }

    public func pollQRStatus(key: String) async throws -> NetEaseQRStatus {
        let (json, response) = try await postWeapiWithResponse(
            path: "/weapi/login/qrcode/client/login",
            body: ["key": key, "type": 1]
        )
        let code = json["code"] as? Int ?? -1
        let msg = json["message"] as? String ?? ""
        switch code {
        case 800:
            return .expired
        case 801:
            return .waitingForScan
        case 802:
            let nick = json["nickname"] as? String
            let avatar = (json["avatarUrl"] as? String).flatMap(URL.init(string:))
            return .waitingConfirm(nickname: nick, avatarURL: avatar)
        case 803:
            let cookie = extractAllCookies(from: response, jsonBody: json)
            if !cookie.isEmpty {
                setCookie(cookie)
            }
            return .authorized(cookie: self.cookieString)
        default:
            return .unknown(code: code, message: msg)
        }
    }

    // MARK: - Account & Library

    public func fetchProfile() async throws -> AccountProfile {
        var json = try await postWeapi(path: "/weapi/w/nuser/account/get", body: [:])
        var profile = json["profile"] as? [String: Any]
        if profile == nil {
            json = try await postWeapi(path: "/weapi/nuser/account/get", body: [:])
            profile = json["profile"] as? [String: Any]
        }
        let accountDict = json["account"] as? [String: Any]
        let uidNum = (profile?["userId"] as? NSNumber) ?? (accountDict?["id"] as? NSNumber)
        guard let uid = uidNum?.int64Value, uid > 0 else {
            throw NetEaseError.notLoggedIn
        }
        let nickname = (profile?["nickname"] as? String)
            ?? (accountDict?["userName"] as? String)
            ?? "网易云用户"
        let avatar = (profile?["avatarUrl"] as? String).flatMap { Self.httpsURL($0) }
        let vipType = (profile?["vipType"] as? NSNumber)?.intValue
            ?? (accountDict?["vipType"] as? NSNumber)?.intValue
            ?? 0
        let account = AccountProfile(
            platform: .netease,
            userId: String(uid),
            nickname: nickname,
            avatarURL: avatar,
            isVIP: vipType > 0
        )
        KeychainStore.shared.setCodable(account, for: .neteaseProfile)
        return account
    }

    public func fetchUserPlaylists(userId: String) async throws -> [UnifiedPlaylist] {
        let json = try await postWeapi(
            path: "/weapi/user/playlist",
            body: ["uid": userId, "limit": 60, "offset": 0, "includeVideo": false]
        )
        let list = json["playlist"] as? [[String: Any]] ?? []
        return list.compactMap { item -> UnifiedPlaylist? in
            guard let pid = item["id"] as? Int else { return nil }
            let name = item["name"] as? String ?? "未命名歌单"
            let desc = item["description"] as? String ?? ""
            let cover = (item["coverImgUrl"] as? String).flatMap { Self.httpsURL($0) }
            return UnifiedPlaylist(
                id: "ncm-pl:\(pid)",
                name: name,
                description: desc,
                origin: .neteaseRemote,
                remoteId: String(pid),
                coverURL: cover,
                tracks: []
            )
        }
    }

    public func fetchPlaylistTracks(playlistId: String) async throws -> [UnifiedTrack] {
        let json = try await postWeapi(
            path: "/weapi/v6/playlist/detail",
            body: ["id": playlistId, "n": 1000, "s": 8]
        )
        guard let playlist = json["playlist"] as? [String: Any] else { return [] }
        let rawTracks = playlist["tracks"] as? [[String: Any]] ?? []
        let trackIds = (playlist["trackIds"] as? [[String: Any]] ?? [])
            .compactMap { ($0["id"] as? NSNumber)?.intValue }

        // NetEase often truncates `tracks` to 10-20 songs while `trackIds` has the full list; batch-load all!
        if trackIds.count > rawTracks.count {
            let cappedIds = Array(trackIds.prefix(300))
            var all: [UnifiedTrack] = []
            for start in stride(from: 0, to: cappedIds.count, by: 100) {
                let end = min(start + 100, cappedIds.count)
                if let batch = try? await fetchTrackDetails(ids: Array(cappedIds[start..<end])) {
                    all.append(contentsOf: batch)
                }
            }
            if !all.isEmpty { return all }
        }
        return rawTracks.compactMap(Self.parseTrack)
    }

    public func fetchTrackDetails(ids: [Int]) async throws -> [UnifiedTrack] {
        guard !ids.isEmpty else { return [] }
        let cArray = ids.map { "{\"id\":\($0)}" }.joined(separator: ",")
        let json = try await postWeapi(
            path: "/weapi/v3/song/detail",
            body: ["c": "[\(cArray)]"]
        )
        let songs = json["songs"] as? [[String: Any]] ?? []
        return songs.compactMap(Self.parseTrack)
    }

    public func fetchDailyRecommendations() async throws -> [UnifiedTrack] {
        let json = try await postWeapi(path: "/weapi/v3/discovery/recommend/songs", body: [:])
        let data = json["data"] as? [String: Any]
        let songs = data?["dailySongs"] as? [[String: Any]] ?? []
        return songs.compactMap(Self.parseTrack)
    }

    public func fetchLikedSongIds(userId: String) async throws -> Set<String> {
        let json = try await postWeapi(path: "/weapi/song/like/get", body: ["uid": userId])
        let ids = json["ids"] as? [Int] ?? []
        return Set(ids.map { "ncm:\($0)" })
    }

    // MARK: - Search

    public func searchTracks(query: String, limit: Int = 30, offset: Int = 0) async throws -> [UnifiedTrack] {
        let json = try await postWeapi(
            path: "/weapi/cloudsearch/get/web",
            body: [
                "s": query,
                "type": 1,
                "limit": limit,
                "offset": offset,
                "total": true
            ]
        )
        let result = json["result"] as? [String: Any]
        let songs = result?["songs"] as? [[String: Any]] ?? []
        return songs.compactMap(Self.parseTrack)
    }

    // MARK: - Playback URL & Verbatim Lyrics

    public struct StreamResult: Sendable {
        public let url: URL
        public let quality: AudioQuality
        public let bitrateKbps: Int
        public let isTrial: Bool
    }

    public func fetchStreamURL(
        songId: String,
        level: String = "hires",
        allowTrial: Bool = true,
        allowLossless: Bool = true
    ) async throws -> StreamResult {
        let ladder = allowLossless
            ? ["jymaster", "hires", "lossless", "exhigh", "higher", "standard"]
            : ["exhigh", "higher", "standard"]
        let startIdx = ladder.firstIndex(of: level) ?? (allowLossless ? 1 : 0)
        let fallbackLevels = Array(ladder[startIdx...])

        for attempt in fallbackLevels {
            let wantsFlac = (attempt == "jymaster" || attempt == "hires" || attempt == "lossless" || attempt == "sky")
            let payload: [String: Any] = [
                "ids": "[\(songId)]",
                "level": attempt,
                "encodeType": wantsFlac ? "flac" : "mp3"
            ]
            if let json = try? await postWeapi(path: "/weapi/song/enhance/player/url/v1", body: payload),
               let result = Self.parseStreamResult(from: json, fallbackAttempt: attempt, allowTrial: allowTrial) {
                return result
            }
        }

        // Legacy v0 endpoint fallback (frequently succeeds on older catalog tracks where v1 returns null)
        let legacyPayload: [String: Any] = [
            "ids": "[\(songId)]",
            "br": allowLossless ? 999000 : 320000
        ]
        if let json = try? await postWeapi(path: "/weapi/song/enhance/player/url", body: legacyPayload),
           let result = Self.parseStreamResult(from: json, fallbackAttempt: "exhigh", allowTrial: allowTrial) {
            return result
        }

        throw NetEaseError.streamUnavailable
    }

    private static func parseStreamResult(
        from json: [String: Any],
        fallbackAttempt: String,
        allowTrial: Bool
    ) -> StreamResult? {
        guard let list = json["data"] as? [[String: Any]],
              let first = list.first,
              let urlStr = first["url"] as? String,
              !urlStr.isEmpty,
              let url = Self.httpsURL(urlStr) else {
            return nil
        }
        let code = (first["code"] as? NSNumber)?.intValue ?? 200
        if code != 200 && code != 0 { return nil }
        let size = (first["size"] as? NSNumber)?.int64Value ?? 1
        if size == 0 { return nil }

        let isTrial = (first["freeTrialInfo"] as? [String: Any]) != nil
        if isTrial && !allowTrial {
            return nil
        }
        let levelStr = (first["level"] as? String ?? fallbackAttempt).lowercased()
        let typeStr = (first["type"] as? String ?? "").lowercased()
        let brRaw = (first["br"] as? NSNumber)?.intValue ?? 0
        let brKbps = brRaw > 1000 ? brRaw / 1000 : brRaw

        let quality: AudioQuality
        if levelStr.contains("jymaster") || levelStr.contains("sky") {
            quality = .master
        } else if levelStr.contains("hires") {
            quality = .hiRes
        } else if levelStr.contains("lossless") || typeStr == "flac" || brKbps >= 700 {
            quality = .lossless
        } else if levelStr.contains("exhigh") || brKbps >= 300 {
            quality = .high
        } else {
            quality = .standard
        }
        return StreamResult(url: url, quality: quality, bitrateKbps: brKbps, isTrial: isTrial)
    }

    public func fetchLyrics(songId: String) async throws -> [LyricLine] {
        let json = try await postWeapi(
            path: "/weapi/song/lyric/v1",
            body: [
                "id": songId,
                "cp": false,
                "tv": 0,
                "lv": 0,
                "rv": 0,
                "kv": 0,
                "yv": 0,
                "ytv": 0,
                "yrv": 0
            ]
        )
        let yrc = (json["yrc"] as? [String: Any])?["lyric"] as? String
        let lrc = (json["lrc"] as? [String: Any])?["lyric"] as? String
        let tlyric = (json["tlyric"] as? [String: Any])?["lyric"] as? String
        return LyricsParser.parse(yrc: yrc, lrc: lrc, translatedLrc: tlyric)
    }

    // MARK: - Write Actions (Favorite & Playlist Manipulation)

    public func setLike(songId: String, like: Bool) async throws {
        guard isLoggedIn else { throw NetEaseError.notLoggedIn }
        let json = try await postWeapi(
            path: "/weapi/radio/like",
            body: ["alg": "itembased", "trackId": songId, "like": like, "time": "3"]
        )
        let code = json["code"] as? Int ?? 200
        if code != 200 {
            throw NetEaseError.apiError(code: code, message: json["message"] as? String ?? "红心操作失败")
        }
    }

    public func addTracks(songIds: [String], toPlaylist playlistId: String) async throws {
        guard isLoggedIn else { throw NetEaseError.notLoggedIn }
        let tracksParam = "[\(songIds.joined(separator: ","))]"
        let json = try await postWeapi(
            path: "/weapi/playlist/manipulate/tracks",
            body: ["op": "add", "pid": playlistId, "trackIds": tracksParam, "imme": "true"]
        )
        let code = json["code"] as? Int ?? 200
        if code != 200 {
            throw NetEaseError.apiError(code: code, message: json["message"] as? String ?? "添加到歌单失败")
        }
    }

    // MARK: - Transport

    private func postWeapi(path: String, body: [String: Any]) async throws -> [String: Any] {
        let (json, _) = try await postWeapiWithResponse(path: path, body: body)
        return json
    }

    private func postWeapiWithResponse(path: String, body: [String: Any]) async throws -> ([String: Any], HTTPURLResponse) {
        var mergedBody = body
        let csrf = extractCSRFToken(from: cookieString)
        mergedBody["csrf_token"] = csrf

        guard let encrypted = NetEaseCrypto.encryptWeapi(jsonObject: mergedBody) else {
            throw NetEaseError.encodingFailed
        }

        let suffix = csrf.isEmpty ? "" : "?csrf_token=\(csrf)"
        guard let url = URL(string: "https://music.163.com\(path)\(suffix)") else {
            throw NetEaseError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let effectiveCookie = cookieString.isEmpty ? "os=pc; appver=2.9.7" : cookieString
        request.setValue(effectiveCookie, forHTTPHeaderField: "Cookie")
        request.httpBody = NetEaseCrypto.formEncode([
            ("params", encrypted.params),
            ("encSecKey", encrypted.encSecKey)
        ])

        let (data, rawResp) = try await session.data(for: request)
        guard let httpResp = rawResp as? HTTPURLResponse,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NetEaseError.invalidResponse
        }
        return (json, httpResp)
    }

    // MARK: - Parsers

    private static func parseTrack(_ item: [String: Any]) -> UnifiedTrack? {
        guard let idVal = item["id"] as? Int else { return nil }
        let title = item["name"] as? String ?? "未知歌曲"
        let arList = item["ar"] as? [[String: Any]] ?? item["artists"] as? [[String: Any]] ?? []
        let artist = arList.compactMap { $0["name"] as? String }.joined(separator: " / ")
        let alDict = item["al"] as? [String: Any] ?? item["album"] as? [String: Any] ?? [:]
        let album = alDict["name"] as? String ?? ""
        let picUrl = (alDict["picUrl"] as? String).flatMap { httpsURL($0 + "?param=800y800") }
        let dtMs = (item["dt"] as? Double) ?? (item["duration"] as? Double) ?? 0

        return UnifiedTrack(
            platform: .netease,
            platformId: String(idVal),
            title: title,
            artist: artist.isEmpty ? "未知歌手" : artist,
            album: album,
            duration: dtMs / 1000.0,
            artworkURL: picUrl,
            isExplicit: false,
            quality: .high
        )
    }

    private func extractAllCookies(from response: HTTPURLResponse, jsonBody: [String: Any]) -> String {
        var map: [String: String] = ["os": "pc", "appver": "2.9.7"]

        func absorb(_ raw: String) {
            for part in raw.split(separator: ";") {
                let kv = part.trimmingCharacters(in: .whitespaces).split(separator: "=", maxSplits: 1)
                guard kv.count == 2 else { continue }
                let k = String(kv[0]).trimmingCharacters(in: .whitespaces)
                let v = String(kv[1]).trimmingCharacters(in: .whitespaces)
                let lower = k.lowercased()
                if ["path", "domain", "expires", "max-age", "samesite", "secure", "httponly"].contains(lower) {
                    continue
                }
                if !k.isEmpty && !v.isEmpty {
                    map[k] = v
                }
            }
        }

        // 1. Existing stored cookie pairs
        if !cookieString.isEmpty { absorb(cookieString) }

        // 2. Dedicated URLSession cookie jar (most reliable on iOS for multiple Set-Cookie / HttpOnly headers)
        if let stored = cookieStorage.cookies {
            for cookie in stored {
                map[cookie.name] = cookie.value
            }
        }

        // 3. Parse HTTPURLResponse headers case-insensitively
        var stringHeaders: [String: String] = [:]
        for (k, v) in response.allHeaderFields {
            let ks = String(describing: k)
            let vs = String(describing: v)
            stringHeaders[ks] = vs
            if ks.lowercased() == "set-cookie" {
                // Extract MUSIC_U and __csrf directly in case HTTPCookie skips comma-joined cookies
                for key in ["MUSIC_U", "__csrf", "NMTID", "MUSIC_A_T", "MUSIC_R_T"] {
                    if let range = vs.range(of: "\(key)=[^;,\r\n]+", options: .regularExpression) {
                        absorb(String(vs[range]))
                    }
                }
            }
        }
        if let url = response.url {
            for cookie in HTTPCookie.cookies(withResponseHeaderFields: stringHeaders, for: url) {
                map[cookie.name] = cookie.value
            }
        }

        // 4. Optional JSON body cookie string
        if let bodyCookie = jsonBody["cookie"] as? String, !bodyCookie.isEmpty {
            absorb(bodyCookie)
        }

        return map.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: "; ")
    }

    private func extractCSRFToken(from cookie: String) -> String {
        for part in cookie.split(separator: ";") {
            let pair = part.trimmingCharacters(in: .whitespaces).split(separator: "=", maxSplits: 1)
            if pair.count == 2 && pair[0] == "__csrf" {
                return String(pair[1])
            }
        }
        return ""
    }

    private static func normalizeCookie(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var base = trimmed.contains("MUSIC_U=") ? trimmed : "MUSIC_U=\(trimmed)"
        if !base.contains("os=") {
            base += "; os=pc; appver=2.9.7"
        }
        return base
    }

    private static func httpsURL(_ raw: String) -> URL? {
        if raw.hasPrefix("http://") {
            return URL(string: "https://" + raw.dropFirst(7))
        }
        return URL(string: raw)
    }
}
