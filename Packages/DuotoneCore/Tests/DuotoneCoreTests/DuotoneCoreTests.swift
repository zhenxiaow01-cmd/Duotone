import CoreGraphics
import XCTest
@testable import DuotoneCore

final class DuotoneCoreTests: XCTestCase {

    // MARK: - 1. Lyrics Parser Tests

    func testParseYRCVerbatimAndTranslation() {
        let yrc = """
        [12000,3500](12000,800,0)夜(12800,900,0)空(13700,1800,0)闪烁
        [16000,2500](16000,1000,0)微(17000,1500,0)光
        """
        let trans = """
        [00:12.10]Night sky glimmers
        [00:16.05]Faint light
        """
        let lines = LyricsParser.parse(yrc: yrc, lrc: nil, translatedLrc: trans)
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[0].text, "夜空闪烁")
        XCTAssertEqual(lines[0].words.count, 3)
        XCTAssertEqual(lines[0].translation, "Night sky glimmers")
        XCTAssertEqual(LyricsParser.activeLineIndex(in: lines, at: 16.2), 1)
    }

    func testParseMultiTimestampLRC() {
        let lrc = """
        [00:10.50][01:05.00]Chorus line
        [00:25.00]Verse two
        """
        let lines = LyricsParser.parseLRC(lrc)
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines[0].startTime, 10.5, accuracy: 0.01)
        XCTAssertEqual(lines[1].text, "Verse two")
        XCTAssertEqual(lines[2].startTime, 65.0, accuracy: 0.01)
    }

    func testParseAppleMusicTTMLSyllableLyricsAndTitleClean() {
        let ttml = """
        <tt><body><div>
          <p begin="00:15.200" end="00:19.500">
            <span begin="00:15.200" end="00:16.400">Saigo </span>
            <span begin="00:16.400" end="00:19.500">no kiss</span>
            <span x-role="translation">最后的吻</span>
          </p>
        </div></body></tt>
        """
        let lines = LyricsParser.parseTTML(ttml)
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(lines[0].startTime, 15.2, accuracy: 0.01)
        XCTAssertEqual(lines[0].words.count, 2)
        XCTAssertEqual(lines[0].translation, "最后的吻")
        XCTAssertEqual(LyricsParser.cleanTitleForMatching("First Love (Remastered 2022)"), "First Love")
    }

    // MARK: - 2. AI Curation Validator Tests

    func testCurationValidatorPreservesAllTracksAndStripsFences() throws {
        let t1 = UnifiedTrack(platform: .appleMusic, platformId: "101", title: "A", artist: "Artist 1", album: "Alb", duration: 200)
        let t2 = UnifiedTrack(platform: .netease, platformId: "202", title: "B", artist: "Artist 2", album: "Alb", duration: 210)
        let t3 = UnifiedTrack(platform: .netease, platformId: "303", title: "C", artist: "Artist 3", album: "Alb", duration: 190)

        // Deliberately omit t2, duplicate t1, and add a hallucinated id to verify validator safety
        let raw = """
        ```json
        {
          "titleSuggestion": "午夜双韵",
          "editorialNote": "由轻柔过渡到高潮",
          "sequence": [
            {"id": "ncm:303", "energy": 40, "mood": "沉静", "transitionNote": "轻柔开场"},
            {"id": "am:999999", "energy": 99, "mood": "幻觉", "transitionNote": "应忽略"},
            {"id": "am:101", "energy": 82, "mood": "高潮", "transitionNote": "情绪推升"},
            {"id": "am:101", "energy": 82, "mood": "重复", "transitionNote": "应去重"}
          ]
        }
        ```
        """
        let plan = try CurationValidator.validate(rawJSON: raw, inputTracks: [t1, t2, t3])
        XCTAssertEqual(plan.orderedTracks.map(\.id), ["ncm:303", "am:101", "ncm:202"])
        XCTAssertEqual(plan.entries.count, 3)
        XCTAssertEqual(plan.titleSuggestion, "午夜双韵")
    }

    func testCurationValidatorHandlesDeepSeekFloatEnergyThinkTagAndTruncatedTail() throws {
        let t1 = UnifiedTrack(platform: .appleMusic, platformId: "101", title: "A", artist: "Artist 1", album: "Alb", duration: 200)
        let t2 = UnifiedTrack(platform: .netease, platformId: "202", title: "B", artist: "Artist 2", album: "Alb", duration: 210)
        let t3 = UnifiedTrack(platform: .netease, platformId: "303", title: "C", artist: "Artist 3", album: "Alb", duration: 190)

        // Simulates DeepSeek returning <think> block, float/string energy, and hitting max_tokens mid-entry
        let truncatedRaw = """
        <think>Let me sequence these smoothly...</think>
        {
          "title_suggestion": "丝滑夜航",
          "editorial_note": "由柔和渐进过渡",
          "sequence": [
            {"id": "202", "energy": 42.6, "mood": "微醺", "transition_note": "柔和开场"},
            {"id": 3, "energy": "78", "mood": "律动", "transitionNote": "节奏自然抬升"},
            {"id": "am:101", "energy": 60, "mood": "收
        """
        let plan = try CurationValidator.validate(rawJSON: truncatedRaw, inputTracks: [t1, t2, t3])
        XCTAssertEqual(plan.orderedTracks.map(\.id), ["ncm:202", "ncm:303", "am:101"])
        XCTAssertEqual(plan.entries[0].energy, 43)
        XCTAssertEqual(plan.entries[1].energy, 78)
        XCTAssertEqual(plan.titleSuggestion, "丝滑夜航")
    }

    // MARK: - 3. iPhone Duo 3-Posture Geometry Tests

    func testDuoOuterCompactPosture() {
        let geo = DuoStageGeometry.compute(
            size: CGSize(width: 466, height: 678),
            divisionRect: nil,
            cameraOcclusionRect: CGRect(x: 215, y: 14, width: 36, height: 36),
            hingeDegrees: 0,
            isClosed: true
        )
        XCTAssertEqual(geo.posture, .compactOuter)
        XCTAssertFalse(geo.isSplit)
        XCTAssertEqual(geo.topSafeInsetForCamera, 58, accuracy: 0.5)
    }

    func testDuoTabletopHorizontalHalfFoldPosture() {
        let seam = CGRect(x: 0, y: 430, width: 626, height: 14)
        let geo = DuoStageGeometry.compute(
            size: CGSize(width: 626, height: 890),
            divisionRect: seam,
            cameraOcclusionRect: nil,
            hingeDegrees: 112,
            isClosed: false
        )
        XCTAssertEqual(geo.posture, .tabletopHorizontal)
        XCTAssertTrue(geo.isHalfFolded)
        XCTAssertEqual(geo.stageRect.maxY, 430, accuracy: 0.5)
        XCTAssertEqual(geo.inspectorRect?.minY ?? 0, 444, accuracy: 0.5)
    }

    func testDuoUnfoldedFlatPostureAvoidsCenterSeam() {
        let seam = CGRect(x: 308, y: 0, width: 10, height: 890)
        let geo = DuoStageGeometry.compute(
            size: CGSize(width: 626, height: 890),
            divisionRect: seam,
            cameraOcclusionRect: nil,
            hingeDegrees: 178,
            isClosed: false
        )
        XCTAssertEqual(geo.posture, .unfoldedFlat)
        XCTAssertTrue(geo.isSplit)
        XCTAssertLessThanOrEqual(geo.stageRect.maxX, seam.minX)
        XCTAssertGreaterThanOrEqual(geo.inspectorRect?.minX ?? 0, seam.maxX)
    }

    // MARK: - 4. NetEase Crypto Sanity Tests

    func testNetEaseWeapiEncryptionProducesValidPayload() {
        let fixedSecret = Data("0123456789abcdef".utf8)
        let payload = NetEaseCrypto.encryptWeapi(
            jsonObject: ["type": 1, "csrf_token": ""],
            secretKeyOverride: fixedSecret
        )
        XCTAssertNotNil(payload)
        XCTAssertFalse(payload?.params.isEmpty ?? true)
        XCTAssertEqual(payload?.encSecKey.count, 256)
    }

    // MARK: - 5. Real-Time Audio DSP & vDSP FFT Tests

    func testAudioDSPDetectsLowFrequencyBassAndAppliesEQSafely() {
        let dsp = AudioDSPProcessor()
        dsp.configure(sampleRate: 44100.0)
        dsp.updateSettings(AudiophileEQSettings(
            isEnabled: true,
            preset: .lateNightSub,
            bandGainsDB: AudiophileEQPreset.lateNightSub.defaultGains,
            spatialWidth: 1.15
        ))

        let count = 1024
        var left = [Float](repeating: 0, count: count)
        var right = [Float](repeating: 0, count: count)
        // Generate a clean 90 Hz bass sine wave
        for i in 0..<count {
            let v = sinf(2.0 * Float.pi * 90.0 * Float(i) / 44100.0) * 0.5
            left[i] = v
            right[i] = v
        }

        left.withUnsafeMutableBufferPointer { lBuf in
            right.withUnsafeMutableBufferPointer { rBuf in
                dsp.processStereoInPlace(left: lBuf.baseAddress!, right: rBuf.baseAddress!, frameCount: count)
            }
        }

        let frame = dsp.liveSpectrumIfFresh()
        XCTAssertNotNil(frame)
        XCTAssertGreaterThan(frame?.bass ?? 0, 0.25)
        XCTAssertGreaterThan(frame?.bass ?? 0, frame?.treble ?? 1.0)
        XCTAssertEqual(frame?.bands.count, 16)
        // Verify limiter kept output strictly finite and bounded
        XCTAssertTrue(left.allSatisfy { $0.isFinite && abs($0) <= 1.05 })
    }
}
