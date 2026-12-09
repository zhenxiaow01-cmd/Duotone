import DuotoneShaders
import SwiftUI
import UIKit

/// Authentic MineRadio `#fx-panel` Visual Console (Smoked Obsidian + Arctic Cyan accents).
struct VisualStudioSheet: View {
    @Binding var stageMode: VisualStageMode
    @Binding var shaderPreset: ShaderStagePreset
    @Binding var particleDensity: Double
    @Binding var bloomIntensity: Double
    @Binding var motionSpeed: Double
    @Binding var spatial3DLyrics: Bool
    @Binding var immersiveMode: Bool
    var onOpenEqualizer: () -> Void = {}
    var onOpenDeskWidget: () -> Void = {}

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    // 1. Primary Stage Mode
                    VStack(alignment: .leading, spacing: 10) {
                        Text("舞台模式")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(DuotoneDesign.muted)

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
                                            .font(.system(size: 16, weight: .semibold))
                                        Text(mode.rawValue)
                                            .font(.system(size: 12, weight: .semibold))
                                    }
                                    .foregroundStyle(active ? DuotoneDesign.obsidian : DuotoneDesign.ink)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(active ? DuotoneDesign.cyanAccent : Color.white.opacity(0.06))
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // 2. MineRadio 4 3D Particle Formations
                    VStack(alignment: .leading, spacing: 10) {
                        Text("3D 封面粒子形态（14,400 GPU 点云）")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(DuotoneDesign.muted)

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(ShaderStagePreset.allCases) { preset in
                                let active = shaderPreset == preset
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    shaderPreset = preset
                                    if stageMode != .particleStage {
                                        stageMode = .particleStage
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: preset.iconName)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(active ? DuotoneDesign.cyanAccent : DuotoneDesign.muted)
                                        Text(preset.title)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(DuotoneDesign.ink)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(active ? DuotoneDesign.cyanAccent.opacity(0.14) : Color.white.opacity(0.05))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                    .strokeBorder(active ? DuotoneDesign.cyanAccent.opacity(0.6) : Color.white.opacity(0.09), lineWidth: 0.9)
                                            )
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // 3. Real-time Particle Console Sliders
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("FX 粒子参数")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(DuotoneDesign.muted)
                            Spacer()
                            Button("重置") {
                                particleDensity = 1.0
                                bloomIntensity = 1.05
                                motionSpeed = 1.0
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DuotoneDesign.cyanAccent)
                        }

                        studioSlider(title: "粒子粒径", value: $particleDensity, range: 0.6...1.6)
                        studioSlider(title: "光学辉光", value: $bloomIntensity, range: 0.5...1.6)
                        studioSlider(title: "镜头律动", value: $motionSpeed, range: 0.35...1.8)
                    }
                    .padding(16)
                    .liquidGlassCard(cornerRadius: 18)

                    // 4. Spatial Lyrics & Immersive Mode
                    VStack(spacing: 12) {
                        Toggle(isOn: $spatial3DLyrics) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("3D 空间透视歌词")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(DuotoneDesign.ink)
                                Text("歌词沿三维景深缓缓浮现")
                                    .font(.system(size: 11))
                                    .foregroundStyle(DuotoneDesign.muted)
                            }
                        }
                        .tint(DuotoneDesign.cyanAccent)

                        Divider().overlay(Color.white.opacity(0.08))

                        Toggle(isOn: $immersiveMode) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("纯净沉浸观演")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(DuotoneDesign.ink)
                                Text("隐藏搜索与控制条，专注 3D 粒子现场")
                                    .font(.system(size: 11))
                                    .foregroundStyle(DuotoneDesign.muted)
                            }
                        }
                        .tint(DuotoneDesign.cyanAccent)
                    }
                    .padding(16)
                    .liquidGlassCard(cornerRadius: 18)
                    // 5. Audiophile 10-Band EQ & Duo Desk Clock Widget Shortcuts
                    HStack(spacing: 10) {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                onOpenEqualizer()
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "slider.vertical.3")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(DuotoneDesign.cyanAccent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("10 段参量 EQ")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(DuotoneDesign.ink)
                                    Text("实时 FFT · 声场调音")
                                        .font(.system(size: 10))
                                        .foregroundStyle(DuotoneDesign.muted)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(13)
                            .liquidGlassCard(cornerRadius: 16)
                        }
                        .buttonStyle(.plain)

                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                onOpenDeskWidget()
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "clock.badge.checkmark")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(DuotoneDesign.champagne)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("黑胶时钟摆件")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(DuotoneDesign.ink)
                                    Text("Duo 桌面实时歌词")
                                        .font(.system(size: 10))
                                        .foregroundStyle(DuotoneDesign.muted)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(13)
                            .liquidGlassCard(cornerRadius: 16)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .background(DuotoneDesign.obsidian.ignoresSafeArea())
            .navigationTitle("FX 视觉控制台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(DuotoneDesign.cyanAccent)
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
                    .foregroundStyle(DuotoneDesign.ink)
                Spacer()
                Text(String(format: "%.0f%%", (value.wrappedValue - range.lowerBound) / (range.upperBound - range.lowerBound) * 100))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(DuotoneDesign.cyanAccent)
            }
            Slider(value: value, in: range)
                .tint(DuotoneDesign.cyanAccent)
        }
    }
}
