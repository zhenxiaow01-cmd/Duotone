import ActivityKit
import DuotoneCore
import SwiftUI
import WidgetKit

private enum WidgetPalette {
    static let obsidian = Color(red: 0.014, green: 0.018, blue: 0.028)
    static let charcoal = Color(red: 0.06, green: 0.075, blue: 0.098)
    static let ink = Color(red: 0.91, green: 0.93, blue: 0.95)
    static let muted = Color(red: 0.54, green: 0.57, blue: 0.62)
    static let cyan = Color(red: 0.0, green: 0.96, blue: 0.83)
    static let champagne = Color(red: 0.96, green: 0.82, blue: 0.54)
}

@main
struct DuotoneWidgetBundle: WidgetBundle {
    var body: some Widget {
        DuotoneLyricsLiveActivity()
        DuotoneVinylClockWidget()
    }
}

// MARK: - 1. Dynamic Island & Lock Screen Live Activity (Real-Time Lyrics!)

struct DuotoneLyricsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DuotoneLyricsAttributes.self) { context in
            // Lock Screen / Banner Live Activity
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(WidgetPalette.charcoal)
                            .frame(width: 34, height: 34)
                            .overlay(
                                Circle()
                                    .strokeBorder(WidgetPalette.cyan.opacity(0.65), lineWidth: 1.2)
                            )
                        Image(systemName: context.state.isPlaying ? "opticaldisc" : "pause.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(WidgetPalette.cyan)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(context.state.trackTitle)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(WidgetPalette.ink)
                            .lineLimit(1)
                        Text(context.state.artist)
                            .font(.system(size: 11))
                            .foregroundStyle(WidgetPalette.muted)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    Text(context.state.qualityBadge)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(WidgetPalette.champagne)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(WidgetPalette.champagne.opacity(0.14), in: Capsule())
                }

                // Oversized Real-Time Active Lyric Line + Translation
                VStack(alignment: .leading, spacing: 3) {
                    Text(context.state.lyricLine.isEmpty ? "♪ \(context.state.trackTitle)" : context.state.lyricLine)
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(2)

                    if !context.state.translation.isEmpty {
                        Text(context.state.translation)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(WidgetPalette.champagne.opacity(0.92))
                            .lineLimit(1)
                    } else if !context.state.nextLyricLine.isEmpty {
                        Text(context.state.nextLyricLine)
                            .font(.system(size: 12))
                            .foregroundStyle(WidgetPalette.muted)
                            .lineLimit(1)
                    }
                }

                // Hairline Cyan Progress Bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [WidgetPalette.cyan, WidgetPalette.champagne],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(6, geo.size.width * context.state.progress))
                    }
                }
                .frame(height: 3)
            }
            .padding(16)
            .activityBackgroundTint(WidgetPalette.obsidian.opacity(0.92))
            .activitySystemActionForegroundColor(WidgetPalette.cyan)
            .widgetURL(URL(string: "duotone://player"))
        } dynamicIsland: { context in
            DynamicIsland {
                // Expanded Dynamic Island
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .fill(WidgetPalette.charcoal)
                                .frame(width: 28, height: 28)
                                .overlay(Circle().strokeBorder(WidgetPalette.cyan.opacity(0.65), lineWidth: 1))
                            Image(systemName: context.state.isPlaying ? "opticaldisc" : "pause.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(WidgetPalette.cyan)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(context.state.trackTitle)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(WidgetPalette.ink)
                                .lineLimit(1)
                            Text(context.state.artist)
                                .font(.system(size: 10))
                                .foregroundStyle(WidgetPalette.muted)
                                .lineLimit(1)
                        }
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 5) {
                        Text(context.state.qualityBadge)
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(WidgetPalette.champagne)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(WidgetPalette.champagne.opacity(0.16), in: Capsule())
                        Image(systemName: context.state.isPlaying ? "waveform" : "pause.circle")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WidgetPalette.cyan)
                    }
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(context.state.lyricLine.isEmpty ? "♪ \(context.state.trackTitle)" : context.state.lyricLine)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if !context.state.translation.isEmpty {
                            Text(context.state.translation)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(WidgetPalette.champagne.opacity(0.9))
                                .lineLimit(1)
                        } else if !context.state.nextLyricLine.isEmpty {
                            Text(context.state.nextLyricLine)
                                .font(.system(size: 11))
                                .foregroundStyle(WidgetPalette.muted)
                                .lineLimit(1)
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.14))
                                Capsule()
                                    .fill(WidgetPalette.cyan)
                                    .frame(width: max(4, geo.size.width * context.state.progress))
                            }
                        }
                        .frame(height: 2.5)
                        .padding(.top, 2)
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: context.state.isPlaying ? "opticaldisc" : "pause.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(WidgetPalette.cyan)
            } compactTrailing: {
                Text(compactLyricSnippet(from: context.state))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(WidgetPalette.ink)
                    .lineLimit(1)
                    .frame(maxWidth: 118, alignment: .trailing)
            } minimal: {
                let mini = minimalLyricChar(from: context.state)
                if !mini.isEmpty {
                    Text(mini)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(WidgetPalette.cyan)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } else {
                    Image(systemName: "opticaldisc")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(WidgetPalette.cyan)
                }
            }
            .keylineTint(WidgetPalette.cyan)
            .widgetURL(URL(string: "duotone://player"))
        }
    }

    private func compactLyricSnippet(from state: DuotoneLyricsAttributes.ContentState) -> String {
        let raw = state.lyricLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty {
            return raw
        }
        return state.trackTitle
    }

    private func minimalLyricChar(from state: DuotoneLyricsAttributes.ContentState) -> String {
        let cleaned = state.lyricLine
            .replacingOccurrences(of: "♪", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "" }
        return String(cleaned.prefix(2))
    }
}

// MARK: - 2. Real iOS Home Screen / StandBy / Lock Screen Glass Vinyl Clock Widget

struct DuotoneClockEntry: TimelineEntry {
    let date: Date
    let snapshot: DuotoneWidgetSnapshot
}

struct DuotoneClockProvider: TimelineProvider {
    func placeholder(in context: Context) -> DuotoneClockEntry {
        DuotoneClockEntry(
            date: Date(),
            snapshot: DuotoneWidgetSnapshot(
                trackTitle: "双韵 · Duotone",
                artist: "Apple Music × 网易云",
                lyricLine: "点击进入桌面黑胶时钟舞台",
                qualityBadge: "Hi-Res"
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (DuotoneClockEntry) -> Void) {
        let snap = DuotoneWidgetSnapshot.load() ?? placeholder(in: context).snapshot
        completion(DuotoneClockEntry(date: Date(), snapshot: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DuotoneClockEntry>) -> Void) {
        let snap = DuotoneWidgetSnapshot.load() ?? placeholder(in: context).snapshot
        let now = Date()
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        completion(Timeline(entries: [DuotoneClockEntry(date: now, snapshot: snap)], policy: .after(next)))
    }
}

struct DuotoneVinylClockWidgetView: View {
    let entry: DuotoneClockEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "opticaldisc")
                        .font(.system(size: 10, weight: .bold))
                    Text("双韵 · \(entry.snapshot.qualityBadge)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                }
                Text(entry.snapshot.lyricLine.isEmpty ? entry.snapshot.trackTitle : entry.snapshot.lyricLine)
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)
                Text(entry.snapshot.artist)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .widgetURL(URL(string: "duotone://desk-widget"))

        case .systemSmall:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    ZStack {
                        Circle()
                            .fill(WidgetPalette.charcoal)
                            .frame(width: 34, height: 34)
                            .overlay(Circle().strokeBorder(WidgetPalette.cyan.opacity(0.6), lineWidth: 1.2))
                        Image(systemName: "opticaldisc")
                            .font(.system(size: 17, weight: .light))
                            .foregroundStyle(WidgetPalette.cyan)
                    }
                    Spacer()
                    Text(entry.snapshot.qualityBadge)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(WidgetPalette.champagne)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(WidgetPalette.champagne.opacity(0.14), in: Capsule())
                }

                Text(entry.date, style: .time)
                    .font(.system(size: 28, weight: .thin, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(WidgetPalette.ink)

                Spacer(minLength: 0)

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.snapshot.trackTitle)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(WidgetPalette.ink)
                        .lineLimit(1)
                    Text(entry.snapshot.lyricLine.isEmpty ? entry.snapshot.artist : entry.snapshot.lyricLine)
                        .font(.system(size: 10.5))
                        .foregroundStyle(WidgetPalette.cyan.opacity(0.85))
                        .lineLimit(1)
                }
            }
            .padding(14)
            .widgetURL(URL(string: "duotone://desk-widget"))

        default:
            // Medium / Large Luxury Album Sleeve + Peeking Grooved Vinyl Clock Widget
            HStack(spacing: 16) {
                ZStack(alignment: .leading) {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(white: 0.14), Color(white: 0.04), .black],
                                center: .center,
                                startRadius: 8,
                                endRadius: 42
                            )
                        )
                        .frame(width: 78, height: 78)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.06), lineWidth: 0.6).frame(width: 58, height: 58))
                        .offset(x: 24)

                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [WidgetPalette.charcoal, WidgetPalette.obsidian],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 82, height: 82)
                        .overlay(
                            VStack(spacing: 4) {
                                Image(systemName: "waveform")
                                    .font(.system(size: 22, weight: .light))
                                    .foregroundStyle(WidgetPalette.cyan)
                                Text("DUOTONE")
                                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                                    .foregroundStyle(WidgetPalette.champagne.opacity(0.85))
                            }
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.9)
                        )
                        .shadow(color: .black.opacity(0.55), radius: 10, y: 4)
                }
                .frame(width: 104, height: 84, alignment: .leading)

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(entry.date, style: .time)
                            .font(.system(size: 30, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(WidgetPalette.ink)
                        Spacer()
                        Text(entry.snapshot.qualityBadge)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(WidgetPalette.champagne)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(WidgetPalette.champagne.opacity(0.14), in: Capsule())
                    }

                    Text(entry.snapshot.lyricLine.isEmpty ? entry.snapshot.trackTitle : entry.snapshot.lyricLine)
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(2)

                    Text("\(entry.snapshot.trackTitle) · \(entry.snapshot.artist)")
                        .font(.system(size: 11))
                        .foregroundStyle(WidgetPalette.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .widgetURL(URL(string: "duotone://desk-widget"))
        }
    }
}

struct DuotoneVinylClockWidget: Widget {
    let kind: String = "DuotoneVinylClockWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DuotoneClockProvider()) { entry in
            DuotoneVinylClockWidgetView(entry: entry)
                .containerBackground(WidgetPalette.obsidian, for: .widget)
        }
        .configurationDisplayName("双韵 · 黑胶时钟与歌词")
        .description("MineRadio 黑曜石玻璃质感黑胶时钟，轻点直达 iPhone Duo 桌面歌词摆件模式。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
        .contentMarginsDisabled()
    }
}
