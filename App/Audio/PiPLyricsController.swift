import AVFoundation
import AVKit
import CoreMedia
import CoreVideo
import DuotoneCore
import SwiftUI
import UIKit

/// Native iOS Picture-in-Picture (`AVPictureInPictureController`) Floating Desktop Lyrics Bar.
/// Renders a crisp MineRadio obsidian-glass 640x136 floating lyrics strip that stays live
/// on the Home Screen and over any app (WeChat, Safari, etc.) — ZERO long-pressing Dynamic Island required!
@MainActor
final class PiPLyricsController: NSObject, ObservableObject, AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
    static let shared = PiPLyricsController()

    @Published private(set) var isActive: Bool = false
    @Published private(set) var isPossible: Bool = false
    @Published var autoStartOnBackground: Bool = false {
        didSet {
            pipController?.canStartPictureInPictureAutomaticallyFromInline = autoStartOnBackground
            UserDefaults.standard.set(autoStartOnBackground, forKey: "duotone.pip.autostart")
        }
    }

    let displayLayer = AVSampleBufferDisplayLayer()
    private var pipController: AVPictureInPictureController?
    private var heartbeatTask: Task<Void, Never>?

    private var lastTitle: String = "双韵 · Duotone"
    private var lastArtist: String = "Apple Music × 网易云"
    private var lastLyric: String = "准备播放同步歌词..."
    private var lastTranslation: String = ""
    private var lastNextLyric: String = ""
    private var lastQuality: String = "Hi-Res"
    private var lastProgress: Double = 0
    private var lastIsPlaying: Bool = false
    nonisolated(unsafe) private var mirrorIsPlaying: Bool = false
    private var lastRenderKey: String = ""

    private override init() {
        super.init()
        self.autoStartOnBackground = UserDefaults.standard.bool(forKey: "duotone.pip.autostart")
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = UIColor(red: 0.02, green: 0.03, blue: 0.05, alpha: 1.0).cgColor
        setupPiPControllerIfSupported()
    }

    private func setupPiPControllerIfSupported() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isPossible = false
            return
        }
        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: displayLayer,
            playbackDelegate: self
        )
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = autoStartOnBackground
        controller.requiresLinearPlayback = false
        self.pipController = controller
        self.isPossible = true
        renderFrame(force: true)
    }

    func toggleFloatingLyrics() {
        guard let pipController else {
            UnifiedPlayerController.shared.showBanner("当前设备暂不支持画中画悬浮歌词")
            return
        }
        if pipController.isPictureInPictureActive {
            pipController.stopPictureInPicture()
        } else {
            // Ensure an initial valid frame is queued in displayLayer before starting PiP
            renderFrame(force: true)
            pipController.startPictureInPicture()
        }
    }

    func startIfNeeded() {
        guard let pipController, !pipController.isPictureInPictureActive else { return }
        renderFrame(force: true)
        pipController.startPictureInPicture()
    }

    func stop() {
        pipController?.stopPictureInPicture()
    }

    func update(
        trackTitle: String,
        artist: String,
        lyricLine: String,
        translation: String,
        nextLyricLine: String,
        qualityBadge: String,
        isPlaying: Bool,
        progress: Double
    ) {
        self.lastTitle = trackTitle
        self.lastArtist = artist
        self.lastLyric = lyricLine.trimmingCharacters(in: .whitespacesAndNewlines)
        self.lastTranslation = translation.trimmingCharacters(in: .whitespacesAndNewlines)
        self.lastNextLyric = nextLyricLine.trimmingCharacters(in: .whitespacesAndNewlines)
        self.lastQuality = qualityBadge
        self.lastIsPlaying = isPlaying
        self.mirrorIsPlaying = isPlaying
        self.lastProgress = min(1, max(0, progress))

        // Only re-render when PiP is active or auto-start is armed
        if isActive || autoStartOnBackground {
            renderFrame(force: false)
        }
        pipController?.invalidatePlaybackState()
    }

    private func startHeartbeat() {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(650))
                guard let self, self.isActive else { break }
                self.renderFrame(force: true)
            }
        }
    }

    private func renderFrame(force: Bool) {
        let progressStep = Int((lastProgress * 60).rounded())
        let key = "\(lastTitle)|\(lastLyric)|\(lastTranslation)|\(lastNextLyric)|\(lastIsPlaying)|\(progressStep)"
        if !force && key == lastRenderKey { return }
        lastRenderKey = key

        if displayLayer.sampleBufferRenderer.status == .failed {
            displayLayer.sampleBufferRenderer.flush()
        }
        guard let sample = makeSampleBuffer() else { return }
        displayLayer.sampleBufferRenderer.enqueue(sample)
    }

    // MARK: - CoreGraphics 640x136 Obsidian Glass Lyrics Renderer

    private func makeSampleBuffer() -> CMSampleBuffer? {
        let width = 640
        let height = 136
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:]
        ]
        var pixelBufferOut: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &pixelBufferOut
        )
        guard status == kCVReturnSuccess, let pixelBuffer = pixelBufferOut else { return nil }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        guard let ctx = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        // Flip to standard UIKit top-left coordinates for clean NSString/UIKit drawing
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }

        let rect = CGRect(x: 0, y: 0, width: width, height: height)

        // 1. Deep MineRadio obsidian gradient background
        let bgColors = [
            UIColor(red: 0.025, green: 0.036, blue: 0.055, alpha: 1).cgColor,
            UIColor(red: 0.012, green: 0.016, blue: 0.026, alpha: 1).cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: width, y: height), options: [])
        }

        // 2. Subtle top cyan-to-champagne progress bar
        ctx.setFillColor(UIColor.white.withAlphaComponent(0.10).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: 4))
        let progW = max(12, CGFloat(width) * CGFloat(lastProgress))
        ctx.setFillColor(UIColor(red: 0.0, green: 0.96, blue: 0.83, alpha: 0.95).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: progW, height: 4))

        // 3. Left luminous accent bar
        let accentRect = CGRect(x: 20, y: 26, width: 5, height: 84)
        let accentPath = UIBezierPath(roundedRect: accentRect, cornerRadius: 2.5)
        UIColor(red: 0.0, green: 0.96, blue: 0.83, alpha: lastIsPlaying ? 0.95 : 0.4).setFill()
        accentPath.fill()

        // 4. Header metadata (Track · Artist + Quality)
        let headerStr = "\(lastTitle) · \(lastArtist)" as NSString
        let headerStyle = NSMutableParagraphStyle()
        headerStyle.lineBreakMode = .byTruncatingTail
        let headerAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 18, weight: .medium),
            .foregroundColor: UIColor(white: 0.62, alpha: 1),
            .paragraphStyle: headerStyle
        ]
        headerStr.draw(in: CGRect(x: 38, y: 16, width: 470, height: 24), withAttributes: headerAttrs)

        let badgeStr = lastQuality as NSString
        let badgeStyle = NSMutableParagraphStyle()
        badgeStyle.alignment = .right
        let badgeAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedSystemFont(ofSize: 15, weight: .bold),
            .foregroundColor: UIColor(red: 0.96, green: 0.82, blue: 0.54, alpha: 0.95),
            .paragraphStyle: badgeStyle
        ]
        badgeStr.draw(in: CGRect(x: 500, y: 18, width: 120, height: 22), withAttributes: badgeAttrs)

        // 5. Primary Active Lyric Line (auto-scaled so long lyrics always remain readable)
        let primaryText = lastLyric.isEmpty ? "♪ \(lastTitle)" : lastLyric
        let primaryFontSize: CGFloat = primaryText.count > 22 ? 25 : (primaryText.count > 15 ? 29 : 33)
        let lyricStyle = NSMutableParagraphStyle()
        lyricStyle.lineBreakMode = .byTruncatingTail
        let lyricAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: primaryFontSize, weight: .bold),
            .foregroundColor: UIColor.white,
            .paragraphStyle: lyricStyle
        ]
        (primaryText as NSString).draw(in: CGRect(x: 38, y: 46, width: 582, height: 44), withAttributes: lyricAttrs)

        // 6. Translation or Next Lyric Line
        let secondaryText = !lastTranslation.isEmpty ? lastTranslation : lastNextLyric
        if !secondaryText.isEmpty {
            let subColor = !lastTranslation.isEmpty
                ? UIColor(red: 0.96, green: 0.82, blue: 0.54, alpha: 0.92)
                : UIColor(white: 0.55, alpha: 0.9)
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 20, weight: .medium),
                .foregroundColor: subColor,
                .paragraphStyle: lyricStyle
            ]
            (secondaryText as NSString).draw(in: CGRect(x: 38, y: 94, width: 582, height: 28), withAttributes: subAttrs)
        }
        _ = rect

        // Package CVPixelBuffer into CMSampleBuffer
        var formatDescOut: CMVideoFormatDescription?
        let fmtStatus = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDescOut
        )
        guard fmtStatus == noErr, let formatDesc = formatDescOut else { return nil }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 30),
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
            decodeTimeStamp: .invalid
        )
        var sampleOut: CMSampleBuffer?
        let sbStatus = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDesc,
            sampleTiming: &timing,
            sampleBufferOut: &sampleOut
        )
        guard sbStatus == noErr, let sample = sampleOut else { return nil }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        return sample
    }

    // MARK: - AVPictureInPictureControllerDelegate

    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isActive = true
            self.renderFrame(force: true)
            self.startHeartbeat()
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isActive = false
            self.heartbeatTask?.cancel()
            self.heartbeatTask = nil
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor in
            self.isActive = false
            UnifiedPlayerController.shared.showBanner("悬浮歌词启动失败：\(error.localizedDescription)")
        }
    }

    // MARK: - AVPictureInPictureSampleBufferPlaybackDelegate

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        setPlaying playing: Bool
    ) {
        Task { @MainActor in
            let player = UnifiedPlayerController.shared
            if playing != player.isPlaying {
                player.togglePlayPause()
            }
        }
    }

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: CMTime(seconds: 3600, preferredTimescale: 600))
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        !mirrorIsPlaying
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {
        Task { @MainActor in
            self.renderFrame(force: true)
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void
    ) {
        Task { @MainActor in
            if skipInterval.seconds >= 0 {
                UnifiedPlayerController.shared.nextTrack(userInitiated: true)
            } else {
                UnifiedPlayerController.shared.previousTrack()
            }
            completionHandler()
        }
    }
}

/// Invisible 1x1 host view attaching `PiPLyricsController.shared.displayLayer` to the window hierarchy
/// (required by AVKit so `AVPictureInPictureController` can transition cleanly from inline to floating!).
struct PiPLyricsHostView: UIViewRepresentable {
    let controller: PiPLyricsController

    final class HostUIView: UIView {
        var sampleLayer: AVSampleBufferDisplayLayer?
        override func layoutSubviews() {
            super.layoutSubviews()
            sampleLayer?.frame = bounds
        }
    }

    func makeUIView(context: Context) -> HostUIView {
        let view = HostUIView(frame: CGRect(x: 0, y: 0, width: 320, height: 68))
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        controller.displayLayer.frame = view.bounds
        if controller.displayLayer.superlayer !== view.layer {
            controller.displayLayer.removeFromSuperlayer()
            view.layer.addSublayer(controller.displayLayer)
        }
        view.sampleLayer = controller.displayLayer
        return view
    }

    func updateUIView(_ uiView: HostUIView, context: Context) {
        uiView.sampleLayer = controller.displayLayer
        if controller.displayLayer.superlayer !== uiView.layer {
            controller.displayLayer.removeFromSuperlayer()
            uiView.layer.addSublayer(controller.displayLayer)
        }
        controller.displayLayer.frame = uiView.bounds
    }
}
