import AVFoundation
import DuotoneCore
import MediaPlayer
import SwiftUI
import UIKit

enum RepeatMode: String, CaseIterable, Codable {
    case off = "顺序播放"
    case all = "列表循环"
    case one = "单曲循环"

    var iconName: String {
        switch self {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    mutating func cycle() {
        switch self {
        case .off: self = .all
        case .all: self = .one
        case .one: self = .off
        }
    }
}

/// Master playback coordinator seamlessly unifying Apple Music (Web Bridge) and NetEase Cloud Music (AVPlayer)
/// into a single queue, lock screen Now Playing controller, lyric feed, and real-time audio spectrum pulse.
@MainActor
final class UnifiedPlayerController: ObservableObject {
    static let shared = UnifiedPlayerController()

    @Published private(set) var currentTrack: UnifiedTrack?
    @Published private(set) var activeAudioPlatform: MusicPlatform?
    @Published private(set) var activeQualityLabel: String?
    @Published private(set) var queue: [UnifiedTrack] = []
    @Published private(set) var currentIndex: Int = 0
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var isLoadingTrack: Bool = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var lyrics: [LyricLine] = []
    @Published private(set) var isLoadingLyrics: Bool = false
    @Published private(set) var spectrum: AudioSpectrumFrame = .silence
    @Published private(set) var isLiveFFTActive: Bool = false
    @Published private(set) var eqSettings: AudiophileEQSettings = .default
    @Published var errorBanner: String?
    @Published private(set) var sleepRemainingSeconds: Int?

    @Published var shuffleEnabled: Bool = false
    @Published var repeatMode: RepeatMode = .all
    @AppStorage("crossfadeSeconds") var crossfadeSeconds: Double = 2.0
    @AppStorage("preferredNetEaseQuality") var preferredNetEaseQuality: String = "hires"
    @AppStorage("preferLosslessCrossSource") var preferLosslessCrossSource: Bool = true
    @AppStorage("lockScreenLiveLyrics") var lockScreenLiveLyrics: Bool = true

    var onTrackPlayed: ((UnifiedTrack) -> Void)?
    var fallbackTracksProvider: (() -> [UnifiedTrack])?

    let appleBridge = AppleMusicWebBridge.shared
    let neteaseEngine = NativeAVPlayerEngine()

    private var spectrumTask: Task<Void, Never>?
    private var lyricTask: Task<Void, Never>?
    private var startTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var bannerDismissTask: Task<Void, Never>?
    private var audioSessionConfigured = false
    private var loadedTrackId: String?
    private var isUsingNetEaseMirrorForAM = false
    private var hasRetriedStandardFallback = false
    private var playRequestToken = UUID()
    private var cachedNowPlayingArtwork: MPMediaItemArtwork?
    private var cachedNowPlayingArtworkTrackId: String?
    private var lastNowPlayingLyricIndex: Int?

    private static let eqStorageKey = "duotone.audiophile.eq.v1"

    private init() {
        loadSavedEQSettings()
        configureAudioSession()
        configureInterruptionObserver()
        configureRemoteCommands()
        bindEngineCallbacks()
        startSpectrumPulseLoop()
    }

    // MARK: - 10-Band Audiophile Parametric EQ

    func applyEQPreset(_ preset: AudiophileEQPreset) {
        let updated = AudiophileEQSettings(
            isEnabled: preset != .flat,
            preset: preset,
            bandGainsDB: preset.defaultGains,
            spatialWidth: preset.defaultSpatialWidth
        )
        updateEQSettings(updated)
    }

    func updateEQSettings(_ settings: AudiophileEQSettings) {
        eqSettings = settings
        AudioDSPProcessor.shared.updateSettings(settings)
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.eqStorageKey)
        }
    }

    private func loadSavedEQSettings() {
        if let data = UserDefaults.standard.data(forKey: Self.eqStorageKey),
           let decoded = try? JSONDecoder().decode(AudiophileEQSettings.self, from: data) {
            eqSettings = decoded
        } else {
            eqSettings = .default
        }
        AudioDSPProcessor.shared.updateSettings(eqSettings)
    }

    // MARK: - Queue & Playback Control

    func play(track: UnifiedTrack, in tracks: [UnifiedTrack]? = nil) {
        if let tracks, !tracks.isEmpty {
            self.queue = tracks
            self.currentIndex = tracks.firstIndex(where: { $0.id == track.id }) ?? 0
        } else if let existingIdx = queue.firstIndex(where: { $0.id == track.id }) {
            self.currentIndex = existingIdx
        } else {
            self.queue = [track]
            self.currentIndex = 0
        }
        startTrack(track)
    }

    func playNext(_ track: UnifiedTrack) {
        guard !queue.isEmpty else {
            play(track: track)
            return
        }
        let insertIndex = min(currentIndex + 1, queue.count)
        queue.insert(track, at: insertIndex)
    }

    func togglePlayPause() {
        guard let currentTrack else { return }
        if isPlaying {
            pause()
        } else if loadedTrackId != currentTrack.id ||
                    ((activeAudioPlatform ?? currentTrack.platform) == .netease && !neteaseEngine.hasActiveItem) {
            // Cold-launched restored track wasn't loaded into the audio engine yet — start it properly!
            startTrack(currentTrack)
        } else {
            resume(platform: activeAudioPlatform ?? currentTrack.platform)
        }
    }

    func pause() {
        isPlaying = false
        appleBridge.pause()
        neteaseEngine.pause()
        updateNowPlayingInfo()
    }

    func resume(platform: MusicPlatform) {
        configureAudioSession()
        isPlaying = true
        switch platform {
        case .appleMusic:
            neteaseEngine.pause()
            appleBridge.resume()
        case .netease:
            appleBridge.pause()
            neteaseEngine.resume()
        }
        updateNowPlayingInfo()
    }

    func nextTrack(userInitiated: Bool = true) {
        ensureQueuePopulated()
        guard !queue.isEmpty else {
            showBanner("暂无可切换的下一首，请先从歌单或搜索播放歌曲")
            return
        }
        if !userInitiated && repeatMode == .one, let currentTrack {
            startTrack(currentTrack)
            return
        }
        if queue.count == 1 {
            // Try appending more tracks from library recommendations so Next actually changes song
            if let extras = fallbackTracksProvider?(), !extras.isEmpty {
                let currentId = currentTrack?.id
                let newOnes = extras.filter { $0.id != currentId }
                if !newOnes.isEmpty {
                    queue.append(contentsOf: newOnes)
                }
            }
        }
        if shuffleEnabled && queue.count > 1 {
            var nextIdx = Int.random(in: 0..<queue.count)
            if nextIdx == currentIndex { nextIdx = (currentIndex + 1) % queue.count }
            currentIndex = nextIdx
        } else if currentIndex + 1 < queue.count {
            currentIndex += 1
        } else if repeatMode == .all || userInitiated {
            currentIndex = 0
        } else {
            pause()
            return
        }
        startTrack(queue[currentIndex])
    }

    func previousTrack() {
        ensureQueuePopulated()
        guard !queue.isEmpty else { return }
        if currentTime > 3.5 {
            seek(to: 0)
            return
        }
        if currentIndex > 0 {
            currentIndex -= 1
        } else {
            currentIndex = queue.count - 1
        }
        startTrack(queue[currentIndex])
    }

    private func ensureQueuePopulated() {
        if queue.count > 1 { return }
        guard let fallback = fallbackTracksProvider?(), !fallback.isEmpty else { return }
        var combined: [UnifiedTrack] = []
        var seen = Set<String>()
        if let cur = currentTrack {
            combined.append(cur)
            seen.insert(cur.id)
        }
        for t in queue where seen.insert(t.id).inserted {
            combined.append(t)
        }
        for t in fallback where seen.insert(t.id).inserted {
            combined.append(t)
        }
        if !combined.isEmpty {
            queue = combined
            if let curId = currentTrack?.id, let idx = queue.firstIndex(where: { $0.id == curId }) {
                currentIndex = idx
            } else {
                currentIndex = 0
            }
        }
    }

    func seek(to seconds: TimeInterval) {
        let clamped = max(0, min(duration > 0 ? duration : seconds, seconds))
        currentTime = clamped
        guard let platform = activeAudioPlatform ?? currentTrack?.platform else { return }
        switch platform {
        case .appleMusic:
            appleBridge.seek(to: clamped)
        case .netease:
            neteaseEngine.seek(to: clamped)
        }
        updateNowPlayingInfo()
    }

    func removePlatformTracks(_ platform: MusicPlatform) {
        queue.removeAll { $0.platform == platform }
        if currentTrack?.platform == platform {
            pause()
            neteaseEngine.stop()
            currentTrack = nil
            lyrics = []
        }
    }

    func setSleepTimer(minutes: Int?) {
        sleepTask?.cancel()
        sleepTask = nil
        guard let minutes, minutes > 0 else {
            sleepRemainingSeconds = nil
            return
        }
        sleepRemainingSeconds = minutes * 60
        sleepTask = Task { [weak self] in
            while let remaining = self?.sleepRemainingSeconds, remaining > 0, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                let next = (self.sleepRemainingSeconds ?? 1) - 1
                self.sleepRemainingSeconds = next
                if next <= 0 {
                    self.pause()
                    self.sleepRemainingSeconds = nil
                    return
                }
            }
        }
    }

    func restoreLastTrackIfIdle(_ track: UnifiedTrack, initialQueue: [UnifiedTrack] = []) {
        guard currentTrack == nil else { return }
        currentTrack = track
        duration = track.duration
        if !initialQueue.isEmpty {
            queue = initialQueue
            currentIndex = initialQueue.firstIndex(where: { $0.id == track.id }) ?? 0
        } else {
            queue = [track]
            currentIndex = 0
        }
        loadLyrics(for: track, forceRefresh: false)
    }

    /// Populates a deterministic preview state solely for automated CI simulator screenshots (`DUOTONE_DEMO=1`).
    func loadDemoPreviewState(track: UnifiedTrack) {
        currentTrack = track
        activeAudioPlatform = track.platform
        activeQualityLabel = "Hi-Res · 1820k"
        queue = [track]
        currentTime = 46.5
        duration = track.duration
        isPlaying = true
        isLoadingLyrics = false
        lyrics = [
            LyricLine(id: 0, startTime: 22, duration: 7, text: "最後のキスはタバコの flavor がした", translation: "最后的吻带着淡淡烟草的味道"),
            LyricLine(id: 1, startTime: 30, duration: 8, text: "ニガくてせつない香り", translation: "苦涩却又令人心痛的香气"),
            LyricLine(
                id: 2,
                startTime: 42,
                duration: 9,
                text: "明日の今頃には あなたはどこにいるんだろう",
                translation: "明天的这个时候 你又会在哪里呢",
                words: [
                    LyricWord(id: 0, text: "明日の今頃には ", startTime: 42.0, duration: 3.5),
                    LyricWord(id: 1, text: "あなたは", startTime: 45.5, duration: 1.8),
                    LyricWord(id: 2, text: "どこにいるんだろう", startTime: 47.3, duration: 3.2)
                ]
            ),
            LyricLine(id: 3, startTime: 52, duration: 8, text: "誰を想ってるんだろう", translation: "心里又在想着谁呢"),
            LyricLine(id: 4, startTime: 61, duration: 9, text: "You are always gonna be my love", translation: "你永远都是我的挚爱")
        ]
        spectrum = AudioSpectrumFrame(
            bass: 0.62,
            mid: 0.54,
            treble: 0.48,
            peakLeft: 0.72,
            peakRight: 0.66,
            bands: [0.35, 0.52, 0.74, 0.88, 0.68, 0.92, 0.78, 0.60, 0.84, 0.70, 0.55, 0.76, 0.62, 0.48, 0.36, 0.28]
        )
    }

    func reloadLyrics() {
        guard let track = currentTrack else { return }
        loadLyrics(for: track, forceRefresh: true)
    }

    func showBanner(_ message: String) {
        errorBanner = message
        bannerDismissTask?.cancel()
        bannerDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4.0))
            guard !Task.isCancelled else { return }
            self?.errorBanner = nil
        }
    }

    // MARK: - Internal Track Startup

    private func startTrack(_ track: UnifiedTrack) {
        startTask?.cancel()
        let token = UUID()
        playRequestToken = token
        isUsingNetEaseMirrorForAM = false
        hasRetriedStandardFallback = false
        loadedTrackId = track.id

        configureAudioSession()
        currentTrack = track
        activeAudioPlatform = track.platform
        activeQualityLabel = track.quality.rawValue
        currentTime = 0
        duration = track.duration
        isLoadingTrack = true
        errorBanner = nil
        lyrics = []
        onTrackPlayed?(track)
        updateNowPlayingInfo()
        loadLyrics(for: track, forceRefresh: false)

        let desiredQuality = preferredNetEaseQuality
        let wantLosslessUpgrade = preferLosslessCrossSource

        switch track.platform {
        case .appleMusic:
            startTask = Task {
                // YinDuo-style Audiophile Source Priority with strict 2.2s timeout so playback NEVER stalls:
                // If NetEase holds a verified full lossless/Hi-Res FLAC stream of this song, upgrade transparently!
                if wantLosslessUpgrade, await NetEaseClient.shared.isLoggedIn,
                   let upgrade = await findLosslessNetEaseMirrorWithTimeout(for: track, level: desiredQuality, timeoutSeconds: 2.2) {
                    guard !Task.isCancelled, self.playRequestToken == token, self.currentTrack?.id == track.id else { return }
                    self.appleBridge.pause()
                    self.activeAudioPlatform = .netease
                    self.isUsingNetEaseMirrorForAM = true
                    let brTag = upgrade.bitrateKbps > 0 ? " · \(upgrade.bitrateKbps)k" : ""
                    self.activeQualityLabel = "\(upgrade.quality.rawValue)\(brTag)"
                    self.neteaseEngine.play(
                        url: upgrade.url,
                        cacheKey: "ncm_mirror_\(track.id)",
                        crossfadeSeconds: self.crossfadeSeconds
                    )
                    self.isPlaying = true
                    self.isLoadingTrack = false
                    self.updateNowPlayingInfo()
                    return
                }

                guard !Task.isCancelled, self.playRequestToken == token, self.currentTrack?.id == track.id else { return }
                self.playViaAppleMusicBridge(track)
            }

        case .netease:
            appleBridge.pause()
            startTask = Task {
                await self.playViaNetEaseEngine(track, level: desiredQuality, allowLossless: true, token: token)
            }
        }
    }

    private func playViaAppleMusicBridge(_ track: UnifiedTrack) {
        neteaseEngine.pause()
        isUsingNetEaseMirrorForAM = false
        activeAudioPlatform = .appleMusic
        activeQualityLabel = "AM AAC"
        appleBridge.play(songId: track.platformId)
        isPlaying = true
        isLoadingTrack = false
        updateNowPlayingInfo()
    }

    private func playViaNetEaseEngine(_ track: UnifiedTrack, level: String, allowLossless: Bool, token: UUID) async {
        do {
            let stream = try await NetEaseClient.shared.fetchStreamURL(
                songId: track.platformId,
                level: level,
                allowTrial: true,
                allowLossless: allowLossless
            )
            guard !Task.isCancelled, self.playRequestToken == token, self.currentTrack?.id == track.id else { return }
            self.activeAudioPlatform = .netease
            let brTag = stream.bitrateKbps > 0 ? " · \(stream.bitrateKbps)k" : ""
            self.activeQualityLabel = "\(stream.quality.rawValue)\(brTag)"
            self.neteaseEngine.play(
                url: stream.url,
                cacheKey: allowLossless ? track.id : "\(track.id)_std",
                crossfadeSeconds: allowLossless ? self.crossfadeSeconds : 0,
                skipLocalCache: !allowLossless
            )
            self.isPlaying = true
            self.isLoadingTrack = false
            self.updateNowPlayingInfo()
        } catch {
            guard !Task.isCancelled, self.playRequestToken == token, self.currentTrack?.id == track.id else { return }
            self.isLoadingTrack = false
            self.isPlaying = false
            self.showBanner("网易云音源暂时受限：\(error.localizedDescription)")
        }
    }

    /// Races NetEase mirror lookup against a tight timeout so Apple Music playback never hangs on slow networks.
    private func findLosslessNetEaseMirrorWithTimeout(
        for track: UnifiedTrack,
        level: String,
        timeoutSeconds: Double,
        requireLossless: Bool = true
    ) async -> NetEaseClient.StreamResult? {
        await withTaskGroup(of: NetEaseClient.StreamResult?.self) { group in
            group.addTask {
                await self.findLosslessNetEaseMirror(for: track, level: level, requireLossless: requireLossless)
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(timeoutSeconds))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// Searches NetEase for an exact title+artist+duration match with a full (non-trial) stream.
    private func findLosslessNetEaseMirror(
        for track: UnifiedTrack,
        level: String,
        requireLossless: Bool = true
    ) async -> NetEaseClient.StreamResult? {
        let cleanTitle = LyricsParser.cleanTitleForMatching(track.title)
        let primaryArtist = track.artist.components(separatedBy: CharacterSet(charactersIn: "/,&、")).first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? track.artist
        let query = "\(cleanTitle) \(primaryArtist)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty,
              let candidates = try? await NetEaseClient.shared.searchTracks(query: query, limit: 5) else {
            return nil
        }

        let targetTitle = cleanTitle.lowercased()
        let targetArtist = primaryArtist.lowercased()
        let best = candidates.first { cand in
            let ct = LyricsParser.cleanTitleForMatching(cand.title).lowercased()
            let ca = cand.artist.lowercased()
            let titleMatch = (ct == targetTitle || ct.contains(targetTitle) || targetTitle.contains(ct))
            let artistMatch = targetArtist.isEmpty || ca.contains(targetArtist) || targetArtist.contains(ca)
            let durOk = track.duration <= 10 || cand.duration <= 10 || abs(cand.duration - track.duration) <= 7.0
            return titleMatch && artistMatch && durOk
        }
        guard let match = best,
              let stream = try? await NetEaseClient.shared.fetchStreamURL(songId: match.platformId, level: level, allowTrial: false) else {
            return nil
        }
        if requireLossless && !stream.quality.isLosslessOrHigher {
            return nil
        }
        return stream
    }

    private func loadLyrics(for track: UnifiedTrack, forceRefresh: Bool) {
        lyricTask?.cancel()
        isLoadingLyrics = true
        lyricTask = Task {
            let parsed = await UnifiedLyricsService.shared.fetchLyrics(for: track, forceRefresh: forceRefresh)
            guard !Task.isCancelled, self.currentTrack?.id == track.id else { return }
            self.lyrics = parsed
            self.isLoadingLyrics = false
        }
    }

    // MARK: - Audio Session, Interruptions, Remote Commands & Now Playing

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            if !audioSessionConfigured {
                // Bit-perfect high-sample-rate `.playback` session (AirPlay enabled natively; never pass `.allowAirPlay`!)
                try session.setCategory(.playback, mode: .default, options: [])
                try? session.setPreferredSampleRate(96000)
                try? session.setPreferredIOBufferDuration(0.01)
                audioSessionConfigured = true
            }
            try session.setActive(true)
        } catch {
            audioSessionConfigured = false
            // Retry with basic playback category cleanly without spamming user
            try? session.setCategory(.playback)
            try? session.setActive(true)
        }
    }

    private func configureInterruptionObserver() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            guard let info = note.userInfo,
                  let typeVal = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeVal) else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch type {
                case .began:
                    self.pause()
                case .ended:
                    if let optVal = info[AVAudioSessionInterruptionOptionKey] as? UInt,
                       AVAudioSession.InterruptionOptions(rawValue: optVal).contains(.shouldResume),
                       let track = self.currentTrack {
                        self.resume(platform: self.activeAudioPlatform ?? track.platform)
                    }
                @unknown default:
                    break
                }
            }
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if let self, let track = self.currentTrack {
                    if self.loadedTrackId != track.id {
                        self.startTrack(track)
                    } else {
                        self.resume(platform: self.activeAudioPlatform ?? track.platform)
                    }
                }
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextTrack() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previousTrack() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: posEvent.positionTime) }
            return .success
        }
    }

    private func bindEngineCallbacks() {
        neteaseEngine.onTimeUpdate = { [weak self] cur, dur in
            guard let self, self.activeAudioPlatform == .netease else { return }
            self.currentTime = cur
            if dur > 0 && abs(self.duration - dur) > 1.0 {
                self.duration = dur
                self.updateNowPlayingInfo()
            }
            self.syncLockScreenLiveLyricIfNeeded()
        }
        neteaseEngine.onTrackEnded = { [weak self] in
            guard let self, self.activeAudioPlatform == .netease else { return }
            self.nextTrack(userInitiated: false)
        }
        neteaseEngine.onError = { [weak self] reason in
            guard let self, self.activeAudioPlatform == .netease, let track = self.currentTrack else { return }
            let token = self.playRequestToken
            // 1. If we were playing a NetEase lossless mirror of an Apple Music track, fall back directly to Apple Music!
            if self.isUsingNetEaseMirrorForAM && track.platform == .appleMusic {
                self.playViaAppleMusicBridge(track)
                return
            }
            // 2. If a native NetEase FLAC/Hi-Res stream failed, fall back cleanly once to 320k MP3/AAC!
            if !self.hasRetriedStandardFallback && track.platform == .netease {
                self.hasRetriedStandardFallback = true
                self.startTask = Task {
                    await self.playViaNetEaseEngine(track, level: "exhigh", allowLossless: false, token: token)
                }
                return
            }
            self.isPlaying = false
            self.isLoadingTrack = false
            self.showBanner("播放失败：\(reason)")
        }

        appleBridge.onTimeUpdate = { [weak self] cur, dur in
            guard let self, self.activeAudioPlatform == .appleMusic else { return }
            self.currentTime = cur
            if dur > 0 && abs(self.duration - dur) > 1.0 {
                self.duration = dur
                self.updateNowPlayingInfo()
            }
            self.syncLockScreenLiveLyricIfNeeded()
        }
        appleBridge.onPlaybackStateChanged = { [weak self] playing in
            guard let self, self.activeAudioPlatform == .appleMusic else { return }
            self.isPlaying = playing
            self.updateNowPlayingInfo()
        }
        appleBridge.onTrackEnded = { [weak self] in
            guard let self, self.activeAudioPlatform == .appleMusic else { return }
            self.nextTrack(userInitiated: false)
        }
        appleBridge.onError = { [weak self] reason in
            guard let self, self.activeAudioPlatform == .appleMusic, let track = self.currentTrack else { return }
            let token = self.playRequestToken
            // Automatic fallback: if Apple Music Web Bridge rejects this track, try a full NetEase stream!
            if !self.hasRetriedStandardFallback {
                self.hasRetriedStandardFallback = true
                self.startTask = Task {
                    if let fallback = await self.findLosslessNetEaseMirrorWithTimeout(
                        for: track,
                        level: self.preferredNetEaseQuality,
                        timeoutSeconds: 3.0,
                        requireLossless: false
                    ) {
                        guard !Task.isCancelled, self.playRequestToken == token, self.currentTrack?.id == track.id else { return }
                        self.activeAudioPlatform = .netease
                        self.isUsingNetEaseMirrorForAM = true
                        let brTag = fallback.bitrateKbps > 0 ? " · \(fallback.bitrateKbps)k" : ""
                        self.activeQualityLabel = "\(fallback.quality.rawValue)\(brTag)"
                        self.neteaseEngine.play(
                            url: fallback.url,
                            cacheKey: "ncm_fallback_\(track.id)",
                            crossfadeSeconds: 0
                        )
                        self.isPlaying = true
                        self.isLoadingTrack = false
                        self.updateNowPlayingInfo()
                        return
                    }
                    guard !Task.isCancelled, self.playRequestToken == token else { return }
                    self.isPlaying = false
                    self.isLoadingTrack = false
                    self.showBanner("Apple Music 播放失败：\(reason)")
                }
            } else {
                self.isPlaying = false
                self.isLoadingTrack = false
                self.showBanner("Apple Music 播放失败：\(reason)")
            }
        }
    }

    private func syncLockScreenLiveLyricIfNeeded() {
        guard lockScreenLiveLyrics, isPlaying, !lyrics.isEmpty else { return }
        let idx = LyricsParser.activeLineIndex(in: lyrics, at: currentTime)
        guard idx != lastNowPlayingLyricIndex else { return }
        lastNowPlayingLyricIndex = idx
        updateNowPlayingInfo()
    }

    func updateNowPlayingInfo() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            lastNowPlayingLyricIndex = nil
            LiveActivityLyricManager.shared.endAll()
            return
        }

        var displayTitle = track.title
        var displayArtist = track.artist
        var displayAlbum = track.album
        var activeLineText = ""
        var activeTransText = ""
        var nextLineText = ""

        if let idx = LyricsParser.activeLineIndex(in: lyrics, at: currentTime),
           idx < lyrics.count {
            let line = lyrics[idx]
            activeLineText = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            activeTransText = line.translation ?? ""
            if idx + 1 < lyrics.count {
                nextLineText = lyrics[idx + 1].text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            // Sideload-safe Lock Screen, StandBy, CarPlay & Bluetooth real-time lyrics
            if lockScreenLiveLyrics, isPlaying, !activeLineText.isEmpty {
                displayTitle = "♪ \(activeLineText)"
                if !activeTransText.isEmpty {
                    displayArtist = "\(activeTransText) · \(track.title)"
                } else {
                    displayArtist = "\(track.title) · \(track.artist)"
                }
                displayAlbum = track.artist
            }
        }

        // Sync true ActivityKit Dynamic Island + Lock Screen Live Activity & Home Screen Widget!
        LiveActivityLyricManager.shared.sync(
            track: track,
            lyricLine: activeLineText,
            translation: activeTransText,
            nextLyricLine: nextLineText,
            qualityBadge: activeQualityLabel ?? track.quality.rawValue,
            isPlaying: isPlaying,
            currentTime: currentTime,
            duration: duration > 0 ? duration : track.duration,
            enabled: lockScreenLiveLyrics
        )

        // Sync native iOS Picture-in-Picture Floating Desktop Lyrics Bar (no long-press required!)
        let progress = (duration > 1 ? duration : track.duration) > 1
            ? currentTime / (duration > 1 ? duration : track.duration)
            : 0
        PiPLyricsController.shared.update(
            trackTitle: track.title,
            artist: track.artist,
            lyricLine: activeLineText,
            translation: activeTransText,
            nextLyricLine: nextLineText,
            qualityBadge: activeQualityLabel ?? track.quality.rawValue,
            isPlaying: isPlaying,
            progress: progress
        )

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: displayTitle,
            MPMediaItemPropertyArtist: displayArtist,
            MPMediaItemPropertyAlbumTitle: displayAlbum,
            MPMediaItemPropertyPlaybackDuration: duration > 0 ? duration : track.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]

        if cachedNowPlayingArtworkTrackId == track.id, let cached = cachedNowPlayingArtwork {
            info[MPMediaItemPropertyArtwork] = cached
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            return
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info

        if let artworkURL = track.artworkURL {
            let trackId = track.id
            Task {
                guard let (data, _) = try? await URLSession.shared.data(from: artworkURL),
                      let image = UIImage(data: data),
                      self.currentTrack?.id == trackId else { return }
                let art = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                self.cachedNowPlayingArtwork = art
                self.cachedNowPlayingArtworkTrackId = trackId
                var latest = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? info
                latest[MPMediaItemPropertyArtwork] = art
                MPNowPlayingInfoCenter.default().nowPlayingInfo = latest
            }
        }
    }

    /// Drives live fluid motion for Metal shaders & dual-channel VU meters:
    /// Uses REAL-TIME vDSP FFT frames from `MTAudioProcessingTap` whenever active on native AVPlayer,
    /// falling back smoothly to harmonic synthesis only on WebKit Apple Music Web AAC.
    private func startSpectrumPulseLoop() {
        spectrumTask = Task { [weak self] in
            var phase: Float = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(38))
                guard let self else { break }
                if self.isPlaying {
                    if let realFrame = AudioDSPProcessor.shared.liveSpectrumIfFresh() {
                        if !self.isLiveFFTActive { self.isLiveFFTActive = true }
                        self.spectrum = realFrame
                    } else {
                        if self.isLiveFFTActive { self.isLiveFFTActive = false }
                        phase += 0.22
                        let bass = max(0.08, min(1.0, 0.42 + 0.34 * sin(phase * 1.1) + 0.16 * cos(phase * 2.7)))
                        let mid = max(0.08, min(1.0, 0.38 + 0.28 * sin(phase * 1.7 + 1.2) + 0.15 * sin(phase * 3.1)))
                        let treble = max(0.05, min(1.0, 0.30 + 0.26 * cos(phase * 2.4 + 0.5)))
                        let peakL = min(1.0, bass * 0.55 + mid * 0.45)
                        let peakR = min(1.0, bass * 0.48 + mid * 0.38 + treble * 0.22)
                        let bands = (0..<16).map { i -> Float in
                            let fi = Float(i) / 15.0
                            return max(0.05, min(1.0, 0.3 + 0.45 * abs(sin(phase * (1.0 + fi) + fi * 2.1))))
                        }
                        self.spectrum = AudioSpectrumFrame(
                            bass: bass,
                            mid: mid,
                            treble: treble,
                            peakLeft: peakL,
                            peakRight: peakR,
                            bands: bands
                        )
                    }
                } else {
                    if self.isLiveFFTActive { self.isLiveFFTActive = false }
                    if self.spectrum.bass > 0.005 || self.spectrum.mid > 0.005 {
                        self.spectrum = AudioSpectrumFrame(
                            bass: self.spectrum.bass * 0.80,
                            mid: self.spectrum.mid * 0.80,
                            treble: self.spectrum.treble * 0.80,
                            peakLeft: self.spectrum.peakLeft * 0.76,
                            peakRight: self.spectrum.peakRight * 0.76,
                            bands: self.spectrum.bands.map { $0 * 0.80 }
                        )
                    }
                }
            }
        }
    }
}
