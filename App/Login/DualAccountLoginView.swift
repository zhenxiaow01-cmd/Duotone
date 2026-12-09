import CoreImage.CIFilterBuiltins
import DuotoneCore
import SwiftUI
import UIKit

/// Refined dual-account sign-in hub supporting Apple Music Web Bridge and NetEase QR / LAN / Cookie sign-in.
struct DualAccountLoginView: View {
    @ObservedObject var libraryVM: LibraryViewModel
    @ObservedObject var appleBridge = AppleMusicWebBridge.shared
    @StateObject private var lanServer = LanLoginServer()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var showAppleWebSheet = false
    @State private var qrKey: String = ""
    @State private var qrImage: UIImage?
    @State private var qrStatusText: String = "点击生成网易云扫码二维码"
    @State private var pollTask: Task<Void, Never>?
    @State private var cookieInput: String = ""
    @State private var showCookieField: Bool = false
    @State private var savedPhotoToast: String?

    private let ciContext = CIContext()

    var body: some View {
        NavigationStack {
            ZStack {
                DuotoneDesign.obsidian.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 20) {
                        headerBanner
                        appleMusicCard
                        neteaseCard
                    }
                    .padding(20)
                }
            }
            .navigationTitle("双账号互联")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        stopPollingAndServer()
                        dismiss()
                    }
                    .foregroundStyle(DuotoneDesign.champagne)
                }
            }
            .sheet(isPresented: $showAppleWebSheet, onDismiss: {
                appleBridge.refreshAuthStatus()
                Task { await libraryVM.syncAppleMusicLibrary() }
            }) {
                appleWebLoginSheet
            }
            .onDisappear {
                stopPollingAndServer()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active && !qrKey.isEmpty && libraryVM.neteaseProfile == nil {
                    Task { await checkQROnce() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var headerBanner: some View {
        HStack(spacing: 14) {
            Image(systemName: "link.circle.fill")
                .font(.system(size: 30))
                .foregroundStyle(
                    LinearGradient(
                        colors: [DuotoneDesign.cyanAccent, DuotoneDesign.champagne],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            VStack(alignment: .leading, spacing: 4) {
                Text("登录两家账号，歌单无缝合一")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                Text("所有账号凭证均加密存储在你的 iPhone 本机 Keychain，退出即清空痕迹。")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassCard(cornerRadius: 20)
    }

    // MARK: - Apple Music Card

    private var appleMusicCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Apple Music", systemImage: "music.note")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Text(appleBridge.isSignedIn ? "已连接" : "未登录")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(appleBridge.isSignedIn ? .green : .white.opacity(0.5))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.08), in: Capsule())
            }

            Text(appleBridge.statusMessage)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.62))

            HStack(spacing: 12) {
                Button {
                    showAppleWebSheet = true
                } label: {
                    Label(appleBridge.isSignedIn ? "管理网页会话" : "登录 Apple Music", systemImage: "person.badge.key.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(DuotoneDesign.obsidian)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(DuotoneDesign.cyanAccent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                if appleBridge.isSignedIn {
                    Button(role: .destructive) {
                        appleBridge.signOut()
                        libraryVM.clearPlatformData(.appleMusic)
                    } label: {
                        Text("退出")
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
        }
        .padding(18)
        .liquidGlassCard(cornerRadius: 22, tint: DuotoneDesign.cyanAccent)
    }

    // MARK: - NetEase Cloud Music Card

    private var neteaseCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("网易云音乐", systemImage: "cloud.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                if let profile = libraryVM.neteaseProfile {
                    Text(profile.nickname)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.08), in: Capsule())
                } else {
                    Text("未登录")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }

            if libraryVM.neteaseProfile != nil {
                HStack {
                    Text("已同步 \(libraryVM.neteasePlaylists.count) 个歌单 · 支持官方逐字歌词与高音质")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.65))
                    Spacer()
                    Button(role: .destructive) {
                        Task {
                            await NetEaseClient.shared.logout()
                            libraryVM.clearPlatformData(.netease)
                        }
                    } label: {
                        Text("退出账号")
                            .font(.system(size: 13, weight: .semibold))
                    }
                }
            } else {
                // QR Code Stage
                VStack(spacing: 12) {
                    if let qrImage {
                        Image(uiImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 176, height: 176)
                            .padding(10)
                            .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    Text(qrStatusText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DuotoneDesign.champagne)

                    if let savedPhotoToast {
                        Text(savedPhotoToast)
                            .font(.system(size: 12))
                            .foregroundStyle(.green)
                    }

                    HStack(spacing: 10) {
                        Button {
                            startNetEaseQRLogin()
                        } label: {
                            Label(qrImage == nil ? "生成登录二维码" : "刷新二维码", systemImage: "qrcode")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(DuotoneDesign.neteaseVermilion.gradient, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }

                        if let qrImage {
                            Button {
                                UIImageWriteToSavedPhotosAlbum(qrImage, nil, nil, nil)
                                savedPhotoToast = "已保存到相册，请打开网易云 App 扫一扫 → 相册"
                            } label: {
                                Label("存图扫码", systemImage: "square.and.arrow.down")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)
                                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            }
                        }
                    }

                    // YinDuo-style LAN PC Browser QR Login
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            if lanServer.isRunning {
                                lanServer.stop()
                            } else {
                                if qrImage == nil { startNetEaseQRLogin() }
                                lanServer.start()
                            }
                        } label: {
                            HStack {
                                Image(systemName: "desktopcomputer")
                                Text(lanServer.isRunning ? "关闭电脑浏览器扫码页" : "开启局域网电脑扫码（推荐，免切 App）")
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                Image(systemName: lanServer.isRunning ? "checkmark.circle.fill" : "chevron.right")
                            }
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(12)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                        }

                        if let urlStr = lanServer.accessURLString {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(urlStr)
                                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(DuotoneDesign.champagne)
                                    Spacer()
                                    Button("复制") {
                                        UIPasteboard.general.string = urlStr
                                    }
                                    .font(.system(size: 12, weight: .semibold))
                                }
                                Text("请确保电脑与手机连接同一 Wi-Fi，并在系统弹窗中允许「本地网络」权限；页面停留期间将保持亮屏。")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
                        }
                        if let srvErr = lanServer.serverError {
                            Text(srvErr)
                                .font(.system(size: 11))
                                .foregroundStyle(.orange)
                        }
                        if let syncErr = libraryVM.neteaseSyncError {
                            Text("同步提示：\(syncErr)")
                                .font(.system(size: 11))
                                .foregroundStyle(.orange)
                        }
                    }

                    // Advanced Cookie Import Toggle
                    DisclosureGroup("高级：粘贴 MUSIC_U Cookie 登录", isExpanded: $showCookieField) {
                        VStack(spacing: 10) {
                            TextField("粘贴 MUSIC_U=...", text: $cookieInput)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12, design: .monospaced))
                                .padding(10)
                                .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
                            Button("验证并导入 Cookie") {
                                Task {
                                    await NetEaseClient.shared.setCookie(cookieInput)
                                    await libraryVM.syncNetEaseLibrary()
                                }
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .padding(.top, 8)
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.65))
                }
            }
        }
        .padding(18)
        .liquidGlassCard(cornerRadius: 22, tint: DuotoneDesign.neteaseVermilion)
    }

    private var appleWebLoginSheet: some View {
        NavigationStack {
            AppleMusicInteractiveWebView(bridge: appleBridge)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("登录 Apple Music")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("刷新") { appleBridge.loadAppleMusic() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("已完成登录") {
                            appleBridge.refreshAuthStatus()
                            showAppleWebSheet = false
                        }
                        .fontWeight(.semibold)
                    }
                }
        }
    }

    // MARK: - QR Polling (Background-Resilient)

    private func startNetEaseQRLogin() {
        pollTask?.cancel()
        savedPhotoToast = nil
        lanServer.isAuthorized = false
        qrStatusText = "正在向网易云申请二维码..."

        pollTask = Task {
            do {
                let (key, url) = try await NetEaseClient.shared.createQRKey()
                self.qrKey = key
                let img = makeQRCodeImage(from: url)
                self.qrImage = img
                self.lanServer.updateQR(image: img)
                self.qrStatusText = "请使用网易云音乐 App 扫码"
                self.lanServer.statusLabel = self.qrStatusText

                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2.0))
                    if Task.isCancelled { return }
                    let finished = await checkQROnce()
                    if finished { return }
                }
            } catch {
                self.qrStatusText = "申请二维码失败：\(error.localizedDescription)"
            }
        }
    }

    /// Polls QR status once; resilient to transient network drops when user switches to NetEase App to scan.
    /// Returns `true` when polling should terminate (authorized or expired).
    @discardableResult
    private func checkQROnce() async -> Bool {
        guard !qrKey.isEmpty else { return false }
        do {
            let status = try await NetEaseClient.shared.pollQRStatus(key: qrKey)
            switch status {
            case .waitingForScan:
                self.qrStatusText = "等待扫码中..."
            case .waitingConfirm(let nick, _):
                self.qrStatusText = "已扫码（\(nick ?? "用户")），请在网易云点确认"
            case .authorized(let cookie):
                self.lanServer.isAuthorized = true
                if cookie.contains("MUSIC_U=") {
                    self.qrStatusText = "授权成功，正在同步曲库..."
                    self.lanServer.statusLabel = "登录成功！"
                    await libraryVM.syncNetEaseLibrary()
                    if libraryVM.neteaseProfile != nil {
                        self.qrKey = ""
                        self.lanServer.stop()
                        return true
                    } else {
                        self.qrStatusText = "已获取凭证，同步资料失败：\(libraryVM.neteaseSyncError ?? "请重试")"
                        return true
                    }
                } else {
                    self.qrStatusText = "网易云已授权，但未返回 Cookie，请刷新二维码重试"
                    return true
                }
            case .expired:
                self.qrStatusText = "二维码已过期，请点击刷新"
                self.lanServer.statusLabel = "二维码已过期"
                return true
            case .unknown(_, let msg):
                self.qrStatusText = msg.isEmpty ? "等待状态更新..." : msg
            }
            self.lanServer.statusLabel = self.qrStatusText
        } catch {
            // Keep polling alive across app-switch background network pauses
            self.qrStatusText = "正在重新检查授权状态..."
        }
        return false
    }

    private func stopPollingAndServer() {
        pollTask?.cancel()
        pollTask = nil
        lanServer.stop()
    }

    private func makeQRCodeImage(from string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.setValue(Data(string.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = ciContext.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
