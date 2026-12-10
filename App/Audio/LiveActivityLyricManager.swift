import ActivityKit
import DuotoneCore
import Foundation
import WidgetKit

/// Manages real-time Dynamic Island & Lock Screen Live Activity lyrics (`ActivityKit`)
/// plus WidgetKit Home Screen snapshot refreshes.
@MainActor
final class LiveActivityLyricManager: ObservableObject {
    static let shared = LiveActivityLyricManager()

    @Published private(set) var isActive: Bool = false
    @Published private(set) var statusSummary: String = "播放音乐后自动激活灵动岛歌词"

    private var currentActivity: Activity<DuotoneLyricsAttributes>?
    private var lastPushedKey: String = ""
    private var lastWidgetTrackId: String = ""

    private init() {
        // Reattach to any existing activity if the app relaunched while audio was alive
        if let existing = Activity<DuotoneLyricsAttributes>.activities.first {
            currentActivity = existing
            isActive = true
            statusSummary = "灵动岛实时歌词运行中"
        }
    }

    func sync(
        track: UnifiedTrack?,
        lyricLine: String,
        translation: String,
        nextLyricLine: String,
        qualityBadge: String,
        isPlaying: Bool,
        currentTime: TimeInterval,
        duration: TimeInterval,
        enabled: Bool
    ) {
        guard enabled, let track else {
            endAll()
            return
        }

        let progress = duration > 1 ? min(1, max(0, currentTime / duration)) : 0
        let cleanLyric = lyricLine.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayLyric = cleanLyric.isEmpty ? "♪ \(track.title)" : cleanLyric

        // Save snapshot for Home Screen / Lock Screen WidgetKit widget (reloads on track/lyric change)
        let snapshotKey = "\(track.id)|\(displayLyric)|\(isPlaying)"
        if snapshotKey != lastWidgetTrackId {
            lastWidgetTrackId = snapshotKey
            DuotoneWidgetSnapshot.save(DuotoneWidgetSnapshot(
                trackTitle: track.title,
                artist: track.artist,
                lyricLine: displayLyric,
                translation: translation,
                qualityBadge: qualityBadge,
                isPlaying: isPlaying
            ))
            WidgetCenter.shared.reloadAllTimelines()
        }

        let authInfo = ActivityAuthorizationInfo()
        guard authInfo.areActivitiesEnabled else {
            statusSummary = "请在系统「设置 → 双韵 → 实时活动」开启权限"
            isActive = false
            return
        }

        // Quantize progress to 5% buckets when lyric text hasn't changed to preserve ActivityKit update budget
        let progressBucket = Int((progress * 20).rounded())
        let stateKey = "\(track.id)|\(displayLyric)|\(translation)|\(isPlaying)|\(progressBucket)"
        guard stateKey != lastPushedKey else { return }
        lastPushedKey = stateKey

        let state = DuotoneLyricsAttributes.ContentState(
            trackTitle: track.title,
            artist: track.artist,
            lyricLine: displayLyric,
            translation: translation,
            nextLyricLine: nextLyricLine,
            qualityBadge: qualityBadge,
            isPlaying: isPlaying,
            progress: progress
        )

        if let activity = currentActivity, activity.activityState == .active {
            Task {
                let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(30))
                await activity.update(content)
            }
            isActive = true
            statusSummary = "灵动岛实时歌词运行中"
        } else {
            startNewActivity(platformTag: track.platform.shortTag, state: state)
        }
    }

    func endAll() {
        lastPushedKey = ""
        currentActivity = nil
        isActive = false
        statusSummary = "已暂停灵动岛实时歌词"
        Task {
            for activity in Activity<DuotoneLyricsAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private func startNewActivity(platformTag: String, state: DuotoneLyricsAttributes.ContentState) {
        // End stale duplicates first so only one Dynamic Island lyric pill exists
        let stale = Activity<DuotoneLyricsAttributes>.activities
        if !stale.isEmpty {
            Task {
                for old in stale {
                    await old.end(nil, dismissalPolicy: .immediate)
                }
            }
        }

        do {
            let attributes = DuotoneLyricsAttributes(platformTag: platformTag)
            let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(30))
            let activity = try Activity<DuotoneLyricsAttributes>.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
            currentActivity = activity
            isActive = true
            statusSummary = "灵动岛实时歌词运行中"
        } catch {
            isActive = false
            statusSummary = "灵动岛启动受限（签名时请保留插件）：\(error.localizedDescription)"
        }
    }
}
