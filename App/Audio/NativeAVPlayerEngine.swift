import AVFoundation
import CoreAudio
import DuotoneCore
import Foundation
import MediaToolbox

/// Native AVPlayer engine for NetEase Cloud Music streams with equal-power crossfade,
/// real-extension disk caching (so AVPlayer always recognizes FLAC/MP3/M4A), CDN headers,
/// automatic corrupt-cache recovery, and full KVO status/error reporting.
@MainActor
final class NativeAVPlayerEngine {
    private var primaryPlayer = AVPlayer()
    private var secondaryPlayer = AVPlayer()
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    nonisolated(unsafe) private var endObserver: NSObjectProtocol?
    nonisolated(unsafe) private var failObserver: NSObjectProtocol?
    private var fadeTask: Task<Void, Never>?
    private var stallWatchdogTask: Task<Void, Never>?

    private var activeRemoteURL: URL?
    private var activeCacheURL: URL?
    private var activeCacheKey: String?
    private var playingFromLocalCache = false
    private var activeSessionToken = UUID()

    var onTimeUpdate: ((TimeInterval, TimeInterval) -> Void)?
    var onTrackEnded: (() -> Void)?
    var onError: ((String) -> Void)?

    private let cacheDirectory: URL

    private static let netEaseHeaders: [String: String] = [
        "Referer": "https://music.163.com/",
        "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    ]

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheDirectory = caches.appendingPathComponent("DuotoneAudioCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        purgeLegacyInvalidCacheFiles()
        primaryPlayer.automaticallyWaitsToMinimizeStalling = true
        secondaryPlayer.automaticallyWaitsToMinimizeStalling = true
    }

    deinit {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        if let failObserver {
            NotificationCenter.default.removeObserver(failObserver)
        }
    }

    var hasActiveItem: Bool {
        primaryPlayer.currentItem != nil
    }

    func play(url: URL, cacheKey: String, crossfadeSeconds: Double, skipLocalCache: Bool = false) {
        fadeTask?.cancel()
        stallWatchdogTask?.cancel()
        detachObservers()

        let token = UUID()
        activeSessionToken = token
        activeRemoteURL = url
        activeCacheKey = cacheKey

        let localURL = cachedFileURL(for: cacheKey, remoteURL: url)
        activeCacheURL = localURL

        let item: AVPlayerItem
        if !skipLocalCache && isValidCachedAudio(at: localURL) {
            playingFromLocalCache = true
            item = AVPlayerItem(url: localURL)
        } else {
            playingFromLocalCache = false
            // Always send NetEase Referer + UA headers so CDN never rejects with HTTP 403
            let asset = AVURLAsset(
                url: url,
                options: ["AVURLAssetHTTPHeaderFieldsKey": Self.netEaseHeaders]
            )
            item = AVPlayerItem(asset: asset)
            warmCacheInBackground(remoteURL: url, destination: localURL)
        }

        if crossfadeSeconds > 0.2 && primaryPlayer.timeControlStatus == .playing && !skipLocalCache {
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
                    incoming.volume = sin(progress * .pi * 0.5)
                    outgoing.volume = cos(progress * .pi * 0.5)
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

        attachObservers(to: primaryPlayer, item: item, token: token)
        attachRealtimeDSPAndFFT(to: item, token: token)
        startStartupWatchdog(for: item, token: token)
    }

    func pause() {
        fadeTask?.cancel()
        stallWatchdogTask?.cancel()
        primaryPlayer.pause()
        secondaryPlayer.pause()
    }

    func resume() {
        primaryPlayer.play()
    }

    func stop() {
        fadeTask?.cancel()
        stallWatchdogTask?.cancel()
        activeSessionToken = UUID()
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

    // MARK: - Observers, Error Recovery & Caching

    private func attachObservers(to player: AVPlayer, item: AVPlayerItem, token: UUID) {
        let interval = CMTime(seconds: 0.2, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self, weak item] time in
            let cur = time.seconds.isFinite ? time.seconds : 0
            let dur = (item?.duration.seconds ?? 0).isFinite ? (item?.duration.seconds ?? 0) : 0
            Task { @MainActor [weak self] in
                guard let self, self.activeSessionToken == token else { return }
                if cur > 0.15 {
                    self.stallWatchdogTask?.cancel()
                }
                self.onTimeUpdate?(cur, dur)
            }
        }

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            let status = observedItem.status
            let errMsg = observedItem.error?.localizedDescription ?? "音频流解码失败"
            Task { @MainActor [weak self] in
                guard let self, self.activeSessionToken == token else { return }
                if status == .failed {
                    self.handleItemFailure(reason: errMsg, token: token)
                } else if status == .readyToPlay {
                    self.stallWatchdogTask?.cancel()
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.activeSessionToken == token else { return }
                self.onTrackEnded?()
            }
        }

        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] note in
            let err = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
                ?? "音频流中断"
            Task { @MainActor in
                guard let self, self.activeSessionToken == token else { return }
                self.handleItemFailure(reason: err, token: token)
            }
        }
    }

    private func startStartupWatchdog(for item: AVPlayerItem, token: UUID) {
        stallWatchdogTask?.cancel()
        stallWatchdogTask = Task { [weak self, weak item] in
            try? await Task.sleep(for: .seconds(12))
            guard let self, !Task.isCancelled, self.activeSessionToken == token else { return }
            let cur = item?.currentTime().seconds ?? 0
            let status = item?.status ?? .unknown
            if status == .failed || (cur < 0.1 && self.primaryPlayer.timeControlStatus != .playing) {
                self.handleItemFailure(reason: "音频流加载超时", token: token)
            }
        }
    }

    private func handleItemFailure(reason: String, token: UUID) {
        guard activeSessionToken == token else { return }
        stallWatchdogTask?.cancel()

        // If a local cached file failed, immediately purge it and fall back cleanly to remote streaming!
        if playingFromLocalCache, let remote = activeRemoteURL, let key = activeCacheKey {
            if let badCache = activeCacheURL {
                try? FileManager.default.removeItem(at: badCache)
            }
            playingFromLocalCache = false
            play(url: remote, cacheKey: key, crossfadeSeconds: 0, skipLocalCache: true)
            return
        }

        onError?(reason)
    }

    // MARK: - Real-Time MTAudioProcessingTap (Live vDSP FFT + 10-Band Parametric EQ)

    private func attachRealtimeDSPAndFFT(to item: AVPlayerItem, token: UUID) {
        AudioDSPProcessor.shared.resetState()
        Task { [weak self, weak item] in
            guard let item,
                  let tracks = try? await item.asset.loadTracks(withMediaType: .audio),
                  let audioTrack = tracks.first else {
                return
            }
            guard let self, self.activeSessionToken == token else { return }

            let retainedPtr = Unmanaged.passRetained(AudioDSPProcessor.shared).toOpaque()
            var callbacks = MTAudioProcessingTapCallbacks(
                version: kMTAudioProcessingTapCallbacksVersion_0,
                clientInfo: retainedPtr,
                init: { tap, clientInfo, tapStorageOut in
                    tapStorageOut.pointee = clientInfo
                },
                finalize: { tap in
                    let storage = MTAudioProcessingTapGetStorage(tap)
                    Unmanaged<AudioDSPProcessor>.fromOpaque(storage).release()
                },
                prepare: { tap, _, processingFormat in
                    let storage = MTAudioProcessingTapGetStorage(tap)
                    let dsp = Unmanaged<AudioDSPProcessor>.fromOpaque(storage).takeUnretainedValue()
                    dsp.configure(sampleRate: processingFormat.pointee.mSampleRate)
                },
                unprepare: { _ in },
                process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                    let status = MTAudioProcessingTapGetSourceAudio(
                        tap,
                        numberFrames,
                        bufferListInOut,
                        flagsOut,
                        nil,
                        numberFramesOut
                    )
                    guard status == noErr else { return }
                    let frames = Int(numberFramesOut.pointee)
                    guard frames > 0 else { return }

                    let storage = MTAudioProcessingTapGetStorage(tap)
                    let dsp = Unmanaged<AudioDSPProcessor>.fromOpaque(storage).takeUnretainedValue()
                    let abl = UnsafeMutableAudioBufferListPointer(bufferListInOut)
                    guard !abl.isEmpty, let leftRaw = abl[0].mData else { return }

                    let requiredBytes = frames * MemoryLayout<Float>.size
                    if abl.count >= 2, let rightRaw = abl[1].mData,
                       Int(abl[0].mDataByteSize) >= requiredBytes,
                       Int(abl[1].mDataByteSize) >= requiredBytes {
                        let leftPtr = leftRaw.assumingMemoryBound(to: Float.self)
                        let rightPtr = rightRaw.assumingMemoryBound(to: Float.self)
                        dsp.processStereoInPlace(left: leftPtr, right: rightPtr, frameCount: frames)
                    } else if abl[0].mNumberChannels == 1, Int(abl[0].mDataByteSize) >= requiredBytes {
                        let leftPtr = leftRaw.assumingMemoryBound(to: Float.self)
                        dsp.processStereoInPlace(left: leftPtr, right: nil, frameCount: frames)
                    }
                }
            )

            var tapOut: Unmanaged<MTAudioProcessingTap>?
            let err = MTAudioProcessingTapCreate(
                kCFAllocatorDefault,
                &callbacks,
                kMTAudioProcessingTapCreationFlag_PostEffects,
                &tapOut
            )
            guard err == noErr, let tap = tapOut?.takeRetainedValue() else {
                Unmanaged<AudioDSPProcessor>.fromOpaque(retainedPtr).release()
                return
            }

            let params = AVMutableAudioMixInputParameters(track: audioTrack)
            params.audioTapProcessor = tap
            let mix = AVMutableAudioMix()
            mix.inputParameters = [params]
            if self.activeSessionToken == token {
                item.audioMix = mix
            }
        }
    }

    private func detachObservers() {
        if let obs = timeObserver {
            primaryPlayer.removeTimeObserver(obs)
            timeObserver = nil
        }
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let failObserver {
            NotificationCenter.default.removeObserver(failObserver)
            self.failObserver = nil
        }
    }

    /// Removes any broken `.audio` files created by earlier app versions (AVPlayer rejects `.audio` extension!).
    private func purgeLegacyInvalidCacheFiles() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: [.fileSizeKey]) else {
            return
        }
        for file in files {
            let ext = file.pathExtension.lowercased()
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if ext == "audio" || ext.isEmpty || size < 32_768 {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    private func isValidCachedAudio(at url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path),
              let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let size = values.fileSize else {
            return false
        }
        return size >= 32_768
    }

    private func cachedFileURL(for key: String, remoteURL: URL) -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-"))
        let safe = key.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let safeKey = String(safe)
        let rawExt = remoteURL.pathExtension.lowercased()
        let validExts: Set<String> = ["flac", "mp3", "m4a", "aac", "mp4", "wav", "alac"]
        let ext = validExts.contains(rawExt) ? rawExt : "mp3"
        return cacheDirectory.appendingPathComponent("\(safeKey).\(ext)")
    }

    private func warmCacheInBackground(remoteURL: URL, destination: URL) {
        let headers = Self.netEaseHeaders
        Task.detached(priority: .utility) {
            var req = URLRequest(url: remoteURL)
            for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
            guard let (tempURL, response) = try? await URLSession.shared.download(for: req),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else { return }
            let mime = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if mime.contains("text/html") || mime.contains("application/json") {
                try? FileManager.default.removeItem(at: tempURL)
                return
            }
            let size = (try? tempURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size >= 32_768 else {
                try? FileManager.default.removeItem(at: tempURL)
                return
            }
            try? FileManager.default.removeItem(at: destination)
            try? FileManager.default.moveItem(at: tempURL, to: destination)
        }
    }
}
