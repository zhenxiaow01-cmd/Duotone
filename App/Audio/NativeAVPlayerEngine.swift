import AVFoundation
import DuotoneCore
import Foundation

/// Native AVPlayer engine for NetEase Cloud Music streams with equal-power crossfade,
/// warm local disk caching for instant replay, and smooth playback time / completion callbacks.
@MainActor
final class NativeAVPlayerEngine {
    private var primaryPlayer = AVPlayer()
    private var secondaryPlayer = AVPlayer()
    private var timeObserver: Any?
    nonisolated(unsafe) private var endObserver: NSObjectProtocol?
    private var fadeTask: Task<Void, Never>?

    var onTimeUpdate: ((TimeInterval, TimeInterval) -> Void)?
    var onTrackEnded: (() -> Void)?
    var onError: ((String) -> Void)?

    private let cacheDirectory: URL

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheDirectory = caches.appendingPathComponent("DuotoneAudioCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        primaryPlayer.automaticallyWaitsToMinimizeStalling = true
        secondaryPlayer.automaticallyWaitsToMinimizeStalling = true
    }

    deinit {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
    }

    func play(url: URL, cacheKey: String, crossfadeSeconds: Double) {
        fadeTask?.cancel()
        detachObservers()

        // Prefer cached file for instant zero-latency start
        let localURL = cachedFileURL(for: cacheKey)
        let playbackURL: URL
        if FileManager.default.fileExists(atPath: localURL.path) {
            playbackURL = localURL
        } else {
            playbackURL = url
            warmCacheInBackground(remoteURL: url, destination: localURL)
        }

        let item = AVPlayerItem(url: playbackURL)

        if crossfadeSeconds > 0.2 && primaryPlayer.timeControlStatus == .playing {
            // Swap players for smooth equal-power crossfade
            let outgoing = primaryPlayer
            let incoming = secondaryPlayer
            primaryPlayer = incoming
            secondaryPlayer = outgoing

            incoming.replaceCurrentItem(with: item)
            incoming.volume = 0
            incoming.play()

            fadeTask = Task { [weak self] in
                let steps = 24
                let interval = crossfadeSeconds / Double(steps)
                for step in 1...steps {
                    if Task.isCancelled { return }
                    let progress = Float(step) / Float(steps)
                    let fadeIn = sin(progress * .pi * 0.5)
                    let fadeOut = cos(progress * .pi * 0.5)
                    incoming.volume = fadeIn
                    outgoing.volume = fadeOut
                    try? await Task.sleep(for: .seconds(interval))
                }
                outgoing.pause()
                outgoing.replaceCurrentItem(with: nil)
                outgoing.volume = 1.0
                _ = self
            }
        } else {
            secondaryPlayer.pause()
            secondaryPlayer.replaceCurrentItem(with: nil)
            primaryPlayer.replaceCurrentItem(with: item)
            primaryPlayer.volume = 1.0
            primaryPlayer.play()
        }

        attachObservers(to: primaryPlayer, item: item)
    }

    func pause() {
        fadeTask?.cancel()
        primaryPlayer.pause()
        secondaryPlayer.pause()
    }

    func resume() {
        primaryPlayer.play()
    }

    func stop() {
        fadeTask?.cancel()
        detachObservers()
        primaryPlayer.pause()
        primaryPlayer.replaceCurrentItem(with: nil)
        secondaryPlayer.pause()
        secondaryPlayer.replaceCurrentItem(with: nil)
    }

    func seek(to seconds: TimeInterval) {
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        primaryPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func setVolume(_ volume: Float) {
        primaryPlayer.volume = max(0, min(1, volume))
    }

    func clearCache() {
        try? FileManager.default.removeItem(at: cacheDirectory)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    func cacheSizeBytes() -> Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else { return 0 }
        return files.reduce(0) { sum, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(size)
        }
    }

    // MARK: - Observers & Caching

    private func attachObservers(to player: AVPlayer, item: AVPlayerItem) {
        let interval = CMTime(seconds: 0.2, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self, weak item] time in
            let cur = time.seconds.isFinite ? time.seconds : 0
            let dur = (item?.duration.seconds ?? 0).isFinite ? (item?.duration.seconds ?? 0) : 0
            Task { @MainActor [weak self] in
                self?.onTimeUpdate?(cur, dur)
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.onTrackEnded?()
            }
        }
    }

    private func detachObservers() {
        if let obs = timeObserver {
            primaryPlayer.removeTimeObserver(obs)
            timeObserver = nil
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
    }

    private func cachedFileURL(for key: String) -> URL {
        let safe = key.replacingOccurrences(of: ":", with: "_")
        return cacheDirectory.appendingPathComponent("\(safe).audio")
    }

    private func warmCacheInBackground(remoteURL: URL, destination: URL) {
        Task.detached(priority: .utility) {
            guard let (tempURL, response) = try? await URLSession.shared.download(from: remoteURL),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else { return }
            try? FileManager.default.removeItem(at: destination)
            try? FileManager.default.moveItem(at: tempURL, to: destination)
        }
    }
}
