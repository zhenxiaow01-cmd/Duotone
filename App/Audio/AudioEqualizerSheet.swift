import DuotoneCore
import SwiftUI
import UIKit

/// Audiophile 10-band parametric EQ + M/S stereo spatializer + real-time 16-band FFT spectrum monitor.
struct AudioEqualizerSheet: View {
    @ObservedObject var player: UnifiedPlayerController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                DuotoneDesign.obsidian.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 18) {
                        liveFFTMonitorCard
                        masterToggleCard
                        presetGridSection
                        tenBandSlidersCard
                        spatialWidthCard
                    }
                    .padding(18)
                }
            }
            .navigationTitle("发烧级 10 段参量 EQ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("重置") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        player.applyEQPreset(.flat)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DuotoneDesign.muted)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(DuotoneDesign.cyanAccent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    /// Real-time 16-band FFT bar visualizer proving live PCM audio analysis.
    private var liveFFTMonitorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(player.isLiveFFTActive ? DuotoneDesign.cyanAccent : DuotoneDesign.champagne)
                        .frame(width: 7, height: 7)
                    Text(player.isLiveFFTActive ? "真·音频 FFT 实时频谱" : "合成频谱（切至网易云/无损流自动激活真 FFT）")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(DuotoneDesign.ink)
                }
                Spacer()
                Text(player.activeQualityLabel ?? "Hi-Fi")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(DuotoneDesign.champagne)
            }

            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<16, id: \.self) { idx in
                    let val = idx < player.spectrum.bands.count ? CGFloat(player.spectrum.bands[idx]) : 0.05
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [DuotoneDesign.champagne, DuotoneDesign.cyanAccent],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: max(5, val * 56))
                }
            }
            .frame(height: 60, alignment: .bottom)
            .animation(.linear(duration: 0.06), value: player.spectrum.bands)
        }
        .padding(14)
        .liquidGlassCard(cornerRadius: 18)
    }

    private var masterToggleCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("启用 10 段参量均衡器 & 声场")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(DuotoneDesign.ink)
                Text("基于原生音频链实时 Biquad IIR 处理，带软限幅防破音")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DuotoneDesign.muted)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { player.eqSettings.isEnabled },
                set: { enabled in
                    var copy = player.eqSettings
                    copy.isEnabled = enabled
                    player.updateEQSettings(copy)
                }
            ))
            .labelsHidden()
            .tint(DuotoneDesign.cyanAccent)
        }
        .padding(14)
        .liquidGlassCard(cornerRadius: 18)
    }

    private var presetGridSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("调音预设")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(DuotoneDesign.muted)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(AudiophileEQPreset.allCases) { preset in
                    let selected = player.eqSettings.preset == preset
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        player.applyEQPreset(preset)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: preset.iconName)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(selected ? DuotoneDesign.cyanAccent : DuotoneDesign.muted)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.rawValue)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(DuotoneDesign.ink)
                                Text(preset.subtitle)
                                    .font(.system(size: 10))
                                    .foregroundStyle(DuotoneDesign.muted)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(11)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(selected ? DuotoneDesign.cyanAccent.opacity(0.14) : Color.white.opacity(0.05))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(selected ? DuotoneDesign.cyanAccent.opacity(0.7) : Color.white.opacity(0.1), lineWidth: 1)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var tenBandSlidersCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("10 段频响曲线（-12 dB ~ +12 dB）")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(DuotoneDesign.ink)
                Spacer()
                Text(player.eqSettings.isEnabled ? "已生效" : "直通")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(player.eqSettings.isEnabled ? DuotoneDesign.cyanAccent : DuotoneDesign.muted)
            }

            ForEach(0..<10, id: \.self) { idx in
                let gain = idx < player.eqSettings.bandGainsDB.count ? player.eqSettings.bandGainsDB[idx] : 0
                HStack(spacing: 10) {
                    Text(AudiophileEQSettings.bandLabels[idx])
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(DuotoneDesign.muted)
                        .frame(width: 34, alignment: .leading)

                    Slider(
                        value: Binding(
                            get: { Double(gain) },
                            set: { newVal in
                                var copy = player.eqSettings
                                copy.isEnabled = true
                                copy.preset = .custom
                                copy.bandGainsDB[idx] = Float(newVal)
                                player.updateEQSettings(copy)
                            }
                        ),
                        in: -12...12,
                        step: 0.5
                    )
                    .tint(gain >= 0 ? DuotoneDesign.cyanAccent : DuotoneDesign.champagne)

                    Text(String(format: "%+.1f", gain))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(abs(gain) < 0.1 ? DuotoneDesign.muted : DuotoneDesign.ink)
                        .frame(width: 42, alignment: .trailing)
                }
            }
        }
        .padding(14)
        .liquidGlassCard(cornerRadius: 18)
    }

    private var spatialWidthCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("立体声场宽广度（M/S Spatial）", systemImage: "dot.radiowaves.left.and.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(DuotoneDesign.ink)
                Spacer()
                Text("\(Int(player.eqSettings.spatialWidth * 100))%")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(DuotoneDesign.champagne)
            }
            Slider(
                value: Binding(
                    get: { Double(player.eqSettings.spatialWidth) },
                    set: { newVal in
                        var copy = player.eqSettings
                        copy.isEnabled = true
                        copy.spatialWidth = Float(newVal)
                        player.updateEQSettings(copy)
                    }
                ),
                in: 0.8...1.4,
                step: 0.02
            )
            .tint(DuotoneDesign.champagne)
        }
        .padding(14)
        .liquidGlassCard(cornerRadius: 18)
    }
}
