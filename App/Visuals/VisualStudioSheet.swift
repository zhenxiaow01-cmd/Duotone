import DuotoneShaders
import SwiftUI
import UIKit

/// MineRadio-inspired Live Visual Studio Console:
/// Real-time control over Stage Mode, 5 Metal 120Hz visualizers, Particle Density, Bloom, Speed,
/// 3D Spatial Lyrics, and Immersive Concert Mode.
struct VisualStudioSheet: View {
    @Binding var stageMode: VisualStageMode
    @Binding var shaderPreset: ShaderStagePreset
    @Binding var particleDensity: Double
    @Binding var bloomIntensity: Double
    @Binding var motionSpeed: Double
    @Binding var spatial3DLyrics: Bool
    @Binding var immersiveMode: Bool

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    // 1. Primary Stage Mode Selector
                    VStack(alignment: .leading, spacing: 10) {
                        Text("舞台形态")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(DuotoneDesign.champagne)

                        HStack(spacing: 10) {
                            ForEach(VisualStageMode.allCases) { mode in
                                let active = stageMode == mode
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                        stageMode = mode
                                    }
                                } label: {
                                    VStack(spacing: 6) {
                                        Image(systemName: mode.iconName)
                                            .font(.system(size: 18, weight: .semibold))
                                        Text(mode.rawValue)
                                            .font(.system(size: 12, weight: .bold))
                                    }
                                    .foregroundStyle(active ? .black : .white.opacity(0.85))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .fill(active ? Color.white : Color.white.opacity(0.08))
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // 2. 120Hz Metal Visual Scene Presets (MineRadio Galaxy + YinDuo Ripple + Silk Wave)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("120Hz 音频可视化背景")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(DuotoneDesign.champagne)

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(ShaderStagePreset.allCases) { preset in
                                let active = shaderPreset == preset
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    shaderPreset = preset
                                } label: {
                                    VStack(spacing: 6) {
                                        Image(systemName: preset.iconName)
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(active ? DuotoneDesign.champagne : .white.opacity(0.75))
                                        Text(preset.title)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(active ? DuotoneDesign.appleRose.opacity(0.24) : Color.white.opacity(0.06))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                    .strokeBorder(active ? DuotoneDesign.appleRose.opacity(0.75) : Color.white.opacity(0.1), lineWidth: 1)
                                            )
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // 3. Real-time Particle & Bloom Studio Sliders
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("光影与粒子控制台")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(DuotoneDesign.champagne)
                            Spacer()
                            Button("重置默认") {
                                particleDensity = 1.05
                                bloomIntensity = 1.15
                                motionSpeed = 1.0
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.6))
                        }

                        studioSlider(title: "粒子密度", value: $particleDensity, range: 0.45...1.75)
                        studioSlider(title: "光影辉光", value: $bloomIntensity, range: 0.5...1.7)
                        studioSlider(title: "星河流速", value: $motionSpeed, range: 0.35...1.9)
                    }
                    .padding(16)
                    .liquidGlassCard(cornerRadius: 20)

                    // 4. MineRadio Immersive Switches
                    VStack(spacing: 12) {
                        Toggle(isOn: $spatial3DLyrics) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("3D 空间透视歌词舞台")
                                    .font(.system(size: 14, weight: .semibold))
                                Text("歌词沿景深曲面立体推进与柔光聚焦")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                        }
                        .tint(DuotoneDesign.appleRose)

                        Divider().overlay(Color.white.opacity(0.1))

                        Toggle(isOn: $immersiveMode) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("纯净沉浸观演模式")
                                    .font(.system(size: 14, weight: .semibold))
                                Text("隐藏多余按钮与底栏，轻点屏幕随时唤回")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                        }
                        .tint(DuotoneDesign.appleRose)
                    }
                    .padding(16)
                    .liquidGlassCard(cornerRadius: 20)
                }
                .padding(20)
            }
            .background(DuotoneDesign.obsidian.ignoresSafeArea())
            .navigationTitle("视觉控制台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(DuotoneDesign.champagne)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func studioSlider(title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                Text(String(format: "%.0f%%", (value.wrappedValue - range.lowerBound) / (range.upperBound - range.lowerBound) * 100))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(DuotoneDesign.champagne)
            }
            Slider(value: value, in: range)
                .tint(DuotoneDesign.appleRose)
        }
    }
}
