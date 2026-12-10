import DuotoneCore
import DuotoneShaders
import SwiftUI

/// Settings hub covering Dual-Platform Accounts, AI API Key / Provider configuration,
/// Visual Stage defaults, Audio Crossfade, and Cache Management.
struct SettingsView: View {
    @ObservedObject var libraryVM: LibraryViewModel
    @ObservedObject var player = UnifiedPlayerController.shared
    @ObservedObject var liveActivity = LiveActivityLyricManager.shared
    @ObservedObject var pipLyrics = PiPLyricsController.shared
    @Binding var stageMode: VisualStageMode
    @Binding var shaderPreset: ShaderStagePreset
    @Binding var showLoginSheet: Bool
    var onOpenEqualizer: () -> Void = {}
    var onOpenDeskWidget: () -> Void = {}

    @State private var apiKeyInput: String = KeychainStore.shared.get(.aiApiKey) ?? ""
    @State private var selectedPreset: AIProviderPreset = .gemini
    @State private var baseURLInput: String = ""
    @State private var modelInput: String = ""
    @State private var testStatus: String?
    @State private var isTestingAI: Bool = false
    @State private var cacheSizeLabel: String = "计算中..."

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("双平台音乐账号") {
                    Button {
                        showLoginSheet = true
                    } label: {
                        HStack {
                            Label("管理 Apple Music & 网易云账号", systemImage: "person.2.fill")
                                .foregroundStyle(.white)
                            Spacer()
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(libraryVM.appleMusicConnected ? Color.green : Color.gray.opacity(0.4))
                                    .frame(width: 8, height: 8)
                                Circle()
                                    .fill(libraryVM.neteaseProfile != nil ? Color.green : Color.gray.opacity(0.4))
                                    .frame(width: 8, height: 8)
                            }
                        }
                    }
                }

                Section {
                    Picker("AI 服务商", selection: $selectedPreset) {
                        ForEach(AIProviderPreset.allCases) { preset in
                            Text(preset.rawValue).tag(preset)
                        }
                    }
                    .onChange(of: selectedPreset) { _, newPreset in
                        baseURLInput = newPreset.defaultBaseURL
                        modelInput = newPreset.defaultModel
                        saveAIConfig()
                    }

                    Text(selectedPreset.hintText)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    SecureField("填入 API Key（加密存本机 Keychain）", text: $apiKeyInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: apiKeyInput) { _, newValue in
                            KeychainStore.shared.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), for: .aiApiKey)
                        }

                    TextField("接口地址 (Chat Completions URL)", text: $baseURLInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 13, design: .monospaced))
                        .onChange(of: baseURLInput) { _, _ in saveAIConfig() }

                    TextField("模型名称 (如 gemini-2.5-flash)", text: $modelInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 13, design: .monospaced))
                        .onChange(of: modelInput) { _, _ in saveAIConfig() }

                    Button {
                        testAIConnection()
                    } label: {
                        HStack {
                            if isTestingAI { ProgressView().scaleEffect(0.8).tint(DuotoneDesign.cyanAccent) }
                            Text(isTestingAI ? "正在测试连接..." : "测试 AI 接口连通性")
                                .foregroundStyle(DuotoneDesign.cyanAccent)
                            Spacer()
                            if let testStatus {
                                Text(testStatus)
                                    .font(.caption)
                                    .foregroundStyle(testStatus.contains("成功") ? DuotoneDesign.cyanAccent : .orange)
                                    .lineLimit(1)
                            }
                        }
                    }
                } header: {
                    Text("AI 歌单导演配置")
                }

                Section("高级视觉舞台") {
                    Picker("默认视觉风格", selection: $stageMode) {
                        ForEach(VisualStageMode.allCases) { mode in
                            Label(mode.rawValue, systemImage: mode.iconName).tag(mode)
                        }
                    }

                    Picker("Metal 背景着色器", selection: $shaderPreset) {
                        ForEach(ShaderStagePreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }

                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            onOpenDeskWidget()
                        }
                    } label: {
                        HStack {
                            Label("桌面黑胶时钟 & 实时歌词摆件", systemImage: "clock.badge.checkmark")
                                .foregroundStyle(DuotoneDesign.ink)
                            Spacer()
                            Text("开启")
                                .font(.caption.bold())
                                .foregroundStyle(DuotoneDesign.champagne)
                        }
                    }
                }

                Section("Hi-Fi 无损音质与播放") {
                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            onOpenEqualizer()
                        }
                    } label: {
                        HStack {
                            Label("发烧级 10 段参量 EQ & 声场", systemImage: "slider.vertical.3")
                                .foregroundStyle(DuotoneDesign.ink)
                            Spacer()
                            Text(player.eqSettings.isEnabled ? player.eqSettings.preset.rawValue : "直通")
                                .font(.caption.bold())
                                .foregroundStyle(player.eqSettings.isEnabled ? DuotoneDesign.cyanAccent : .secondary)
                        }
                    }

                    Toggle(isOn: Binding(
                        get: { player.lockScreenLiveLyrics },
                        set: { newVal in
                            player.lockScreenLiveLyrics = newVal
                            player.updateNowPlayingInfo()
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("锁屏 / 灵动岛实时歌词")
                            Text(liveActivity.statusSummary)
                                .font(.caption)
                                .foregroundStyle(liveActivity.isActive ? DuotoneDesign.cyanAccent : .secondary)
                        }
                    }
                    .tint(DuotoneDesign.cyanAccent)

                    Button {
                        pipLyrics.toggleFloatingLyrics()
                    } label: {
                        HStack {
                            Label("桌面悬浮歌词（画中画常驻）", systemImage: pipLyrics.isActive ? "pip.exit" : "pip.enter")
                                .foregroundStyle(DuotoneDesign.ink)
                            Spacer()
                            Text(pipLyrics.isActive ? "悬浮中" : "立即开启")
                                .font(.caption.bold())
                                .foregroundStyle(DuotoneDesign.cyanAccent)
                        }
                    }

                    Toggle(isOn: $pipLyrics.autoStartOnBackground) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("退回桌面自动弹出悬浮歌词")
                            Text("开启后切回主屏或微信自动悬浮实时滚动歌词，无需长按灵动岛")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(DuotoneDesign.cyanAccent)
                    Picker("最高音质档位（自动向下兼容）", selection: $player.preferredNetEaseQuality) {
                        Text("超清母带 Master (24bit/192kHz)").tag("jymaster")
                        Text("Hi-Res 无损 (24bit/96kHz)").tag("hires")
                        Text("SQ 无损 FLAC").tag("lossless")
                        Text("极高音质 320k").tag("exhigh")
                        Text("标准音质").tag("standard")
                    }

                    Toggle(isOn: $player.preferLosslessCrossSource) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("跨平台无损音质优先")
                            Text("播 Apple Music 歌曲时若网易云有真无损 FLAC/Hi-Res，自动优先硬解无损流")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Picker("网易云切歌淡入淡出", selection: $player.crossfadeSeconds) {
                        Text("关闭").tag(0.0)
                        Text("2 秒平滑").tag(2.0)
                        Text("4 秒丝滑").tag(4.0)
                        Text("8 秒 DJ 过渡").tag(8.0)
                    }

                    HStack {
                        Text("本地秒开音频缓存")
                        Spacer()
                        Text(cacheSizeLabel)
                            .foregroundStyle(.secondary)
                    }

                    Button(role: .destructive) {
                        player.neteaseEngine.clearCache()
                        refreshCacheSize()
                    } label: {
                        Text("清空本地音频缓存")
                    }
                }

                Section("关于双韵 Duotone") {
                    LabeledContent("版本", value: "5.2.0 (画中画桌面悬浮歌词 × 高级黑胶唱片套时钟)")
                    LabeledContent("免责声明", value: "个人学习自用，凭证仅存本机")
                }
            }
            .tint(DuotoneDesign.cyanAccent)
            .scrollContentBackground(.hidden)
            .background(DuotoneDesign.obsidian)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(DuotoneDesign.champagne)
                }
            }
            .onAppear {
                selectedPreset = libraryVM.aiConfig.preset
                baseURLInput = libraryVM.aiConfig.baseURL
                modelInput = libraryVM.aiConfig.model
                refreshCacheSize()
            }
        }
        .preferredColorScheme(.dark)
    }

    private func saveAIConfig() {
        let cfg = AIConfiguration(
            preset: selectedPreset,
            baseURL: baseURLInput.trimmingCharacters(in: .whitespacesAndNewlines),
            model: modelInput.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        libraryVM.updateAIConfig(cfg)
    }

    private func testAIConnection() {
        saveAIConfig()
        isTestingAI = true
        testStatus = nil
        let key = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        KeychainStore.shared.set(key, for: .aiApiKey)

        Task {
            do {
                let reply = try await AICuratorService.shared.testConnection(config: libraryVM.aiConfig, apiKey: key)
                self.testStatus = "连接成功 (\(reply.prefix(12)))"
            } catch {
                self.testStatus = error.localizedDescription
            }
            self.isTestingAI = false
        }
    }

    private func refreshCacheSize() {
        let bytes = player.neteaseEngine.cacheSizeBytes()
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        cacheSizeLabel = formatter.string(fromByteCount: bytes)
    }
}
