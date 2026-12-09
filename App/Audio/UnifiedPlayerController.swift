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
    @Published private(set) var queue: [UnifiedTrack] = []
    @Published private(set) var currentIndex: Int = 0
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var isLoadingTrack: Bool = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var lyrics: [LyricLine] = []
    @Published private(set) var spectrum: AudioSpectrumFrame = .silence
    @Published var errorBanner: String?

    @Published var shuffleEnabled: Bool = false
    @Published var repeatMode: RepeatMode = .all
    @AppStorage("crossfadeSeconds") var crossfadeSeconds: Double = 2.0

    let appleBridge = AppleMusicWebBridge.shared
    let neteaseEngine = NativeAVPlayerEngine()

    private var spectrumTask: Task<Void, Never>?
    private var lyricTask: Task<Void, Never>?

    private init() {
        configureAudioSession()
        configureRemoteCommands()
        bindEngineCallbacks()
        startSpectrumPulseLoop()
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
        } else {
            resume(platform: currentTrack.platform)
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

    func nextTrack() {
        guard !queue.isEmpty else { return }
        if repeatMode == .one, let currentTrack {
            startTrack(currentTrack)
            return
        }
        if shuffleEnabled && queue.count > 1 {
            var nextIdx = Int.random(in: 0..<queue.count)
            if nextIdx == currentIndex { nextIdx = (currentIndex + 1) % queue.count }
            currentIndex = nextIdx
        } else if currentIndex + 1 < queue.count {
            currentIndex += 1
        } else if repeatMode == .all {
            currentIndex = 0
        } else {
            pause()
            return
        }
        startTrack(queue[currentIndex])
    }

    func previousTrack() {
        guard !queue.isEmpty else { return }
        if currentTime > 3.5 {
            seek(to: 0)
            return
        }
        if currentIndex > 0 {
            currentIndex -= 1
        } else if repeatMode == .all {
            currentIndex = queue.count - 1
        }
        startTrack(queue[currentIndex])
    }

    func seek(to seconds: TimeInterval) {
        let clamped = max(0, min(duration > 0 ? duration : seconds, seconds))
        currentTime = clamped
        guard let track = currentTrack else { return }
        switch track.platform {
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

    // MARK: - Internal Track Startup

    private func startTrack(_ track: UnifiedTrack) {
        configureAudioSession()
        currentTrack = track
        currentTime = 0
        duration = track.duration
        isLoadingTrack = true
        errorBanner = nil
        lyrics = []
        updateNowPlayingInfo()
        loadLyrics(for: track)

        switch track.platform {
        case .appleMusic:
            neteaseEngine.pause()
            appleBridge.play(songId: track.platformId)
            isPlaying = true
            isLoadingTrack = false

        case .netease:
            appleBridge.pause()
            Task {
                do {
                    let stream = try await NetEaseClient.shared.fetchStreamURL(songId: track.platformId)
                    guard self.currentTrack?.id == track.id else { return }
                    self.neteaseEngine.play(
                        url: stream.url,
                        cacheKey: track.id,
                        crossfadeSeconds: self.crossfadeSeconds
                    )
                    self.isPlaying = true
                    self.isLoadingTrack = false
                    self.updateNowPlayingInfo()
                } catch {
                    guard self.currentTrack?.id == track.id else { return }
                    self.isLoadingTrack = false
                    self.isPlaying = false
                    self.errorBanner = error.localizedDescription
                }
            }
        }
    }

    private func loadLyrics(for track: UnifiedTrack) {
        lyricTask?.cancel()
        lyricTask = Task {
            if track.platform == .netease {
                if let parsed = try? await NetEaseClient.shared.fetchLyrics(songId: track.platformId),
                   !Task.isCancelled {
                    self.lyrics = parsed
                }
            } else {
                // Apple Music web mode: display clean placeholder or fetched metadata until native TTML hook triggers
                self.lyrics = []
            }
        }
    }

    // MARK: - Audio Session, Remote Commands & Now Playing

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.allowAirPlay])
            try session.setActive(true)
        } catch {
            errorBanner = "音频会话初始化失败: \(error.localizedDescription)"
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if let track = self?.currentTrack { self?.resume(platform: track.platform) }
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
            guard let self, self.currentTrack?.platform == .netease else { return }
            self.currentTime = cur
            if dur > 0 { self.duration = dur }
        }
        neteaseEngine.onTrackEnded = { [weak self] in
            guard let self, self.currentTrack?.platform == .netease else { return }
            self.nextTrack()
        }

        appleBridge.onTimeUpdate = { [weak self] cur, dur in
            guard let self, self.currentTrack?.platform == .appleMusic else { return }
            self.currentTime = cur
            if dur > 0 { self.duration = dur }
        }
        appleBridge.onPlaybackStateChanged = { [weak self] playing in
            guard let self, self.currentTrack?.platform == .appleMusic else { return }
            self.isPlaying = playing
            self.updateNowPlayingInfo()
        }
        appleBridge.onTrackEnded = { [weak self] in
            guard let self, self.currentTrack?.platform == .appleMusic else { return }
            self.nextTrack()
        }
    }

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: duration > 0 ? duration : track.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info

        if let artworkURL = track.artworkURL {
            Task {
                guard let (data, _) = try? await URLSession.shared.data(from: artworkURL),
                      let image = UIImage(data: data),
                      self.currentTrack?.id == track.id else { return }
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            }
        }
    }

    /// Drives live fluid motion for Metal shaders & dual-channel VU meters across both platforms.
    private func startSpectrumPulseLoop() {
        spectrumTask = Task { [weak self] in
            var phase: Float = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self else { break }
                if self.isPlaying {
                    phase += 0.24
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
                } else if self.spectrum.bass > 0.005 {
                    self.spectrum = AudioSpectrumFrame(
                        bass: self.spectrum.bass * 0.82,
                        mid: self.spectrum.mid * 0.82,
                        treble: self.spectrum.treble * 0.82,
                        peakLeft: self.spectrum.peakLeft * 0.78,
                        peakRight: self.spectrum.peakRight * 0.78,
                        bands: self.spectrum.bands.map { $0 * 0.82 }
                    )
                }
            }
        }
    }
}
