import DuotoneCore
import SwiftUI
import UIKit
import WebKit

/// Abstraction allowing seamless upgrade to native MusicKit if a paid Apple Developer account is used later.
@MainActor
protocol AppleMusicEngineProtocol: AnyObject {
    var isReady: Bool { get }
    var isSignedIn: Bool { get }
    func play(songId: String)
    func pause()
    func resume()
    func seek(to seconds: TimeInterval)
    func setVolume(_ volume: Float)
}

/// Weak trampoline preventing retain cycles between WKUserContentController and AppleMusicWebBridge.
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

/// Manages a persistent WKWebView loaded with `https://music.apple.com` to bridge Apple Music
/// authentication (Passkey / 2FA), token capture, and MusicKit JS playback without paid MusicKit entitlements.
@MainActor
final class AppleMusicWebBridge: NSObject, ObservableObject, AppleMusicEngineProtocol, WKScriptMessageHandler, WKNavigationDelegate {
    static let shared = AppleMusicWebBridge()

    @Published private(set) var isReady: Bool = false
    @Published private(set) var isSignedIn: Bool = false
    @Published private(set) var statusMessage: String = "正在初始化 Apple Music 桥接..."

    var onTimeUpdate: ((TimeInterval, TimeInterval) -> Void)?
    var onPlaybackStateChanged: ((Bool) -> Void)?
    var onTrackEnded: (() -> Void)?
    var onError: ((String) -> Void)?
    var onCredentialsCaptured: ((String, String, String) -> Void)?

    let webView: WKWebView
    weak var hiddenHostView: UIView?
    private var pendingSongId: String?
    private var lastRequestedSongId: String?

    private override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = false
        config.mediaTypesRequiringUserActionForPlayback = []

        let userScript = WKUserScript(
            source: Self.bridgeJavaScript,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(userScript)

        self.webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 680), configuration: config)
        self.webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        self.webView.isOpaque = false
        self.webView.backgroundColor = .black

        super.init()

        let weakHandler = WeakScriptMessageHandler(target: self)
        config.userContentController.add(weakHandler, name: "duotoneBridge")
        self.webView.navigationDelegate = self

        Task {
            self.isSignedIn = await AppleMusicAPIClient.shared.isAuthenticated
        }
        loadAppleMusic()
    }

    func loadAppleMusic() {
        guard let url = URL(string: "https://music.apple.com/") else { return }
        webView.load(URLRequest(url: url))
    }

    func play(songId: String) {
        lastRequestedSongId = songId
        guard isReady else {
            pendingSongId = songId
            statusMessage = "正在唤醒 Apple Music 播放引擎..."
            return
        }
        pendingSongId = nil
        let escaped = songId.replacingOccurrences(of: "'", with: "")
        eval("window.__duotoneBridge && window.__duotoneBridge.playSong('\(escaped)')")
    }

    func reattachToHiddenHost() {
        guard let host = hiddenHostView, webView.superview !== host else { return }
        webView.removeFromSuperview()
        webView.frame = host.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(webView)
    }

    func pause() {
        eval("window.__duotoneBridge && window.__duotoneBridge.pause()")
    }

    func resume() {
        eval("window.__duotoneBridge && window.__duotoneBridge.resume()")
    }

    func seek(to seconds: TimeInterval) {
        eval("window.__duotoneBridge && window.__duotoneBridge.seek(\(seconds))")
    }

    func setVolume(_ volume: Float) {
        let clamped = max(0, min(1, volume))
        eval("window.__duotoneBridge && window.__duotoneBridge.setVolume(\(clamped))")
    }

    func refreshAuthStatus() {
        eval("window.__duotoneBridge && window.__duotoneBridge.pollAuth()")
    }

    func signOut() {
        eval("window.__duotoneBridge && window.__duotoneBridge.signOut()")
        WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: Date(timeIntervalSince1970: 0)
        ) { [weak self] in
            Task { @MainActor in
                self?.isSignedIn = false
                self?.statusMessage = "已退出 Apple Music"
                await AppleMusicAPIClient.shared.logout()
                self?.loadAppleMusic()
            }
        }
    }

    private func eval(_ js: String) {
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        statusMessage = "已连接 Apple Music 网页端"
        eval("window.__duotoneBridge && window.__duotoneBridge.bootstrap()")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isReady = false
        statusMessage = "Web 播放引擎已自动恢复..."
        loadAppleMusic()
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "duotoneBridge",
              let body = message.body as? [String: Any],
              let event = body["event"] as? String else { return }

        switch event {
        case "ready":
            isReady = true
            statusMessage = "Apple Music 播放引擎就绪"
            if let queued = pendingSongId {
                pendingSongId = nil
                play(songId: queued)
            }
        case "auth":
            let devToken = body["developerToken"] as? String ?? ""
            let userToken = body["musicUserToken"] as? String ?? ""
            let storefront = body["storefront"] as? String ?? "cn"
            if !devToken.isEmpty && !userToken.isEmpty {
                isSignedIn = true
                statusMessage = "Apple Music 已登录（\(storefront.uppercased())）"
                Task {
                    await AppleMusicAPIClient.shared.updateCredentials(
                        developerToken: devToken,
                        musicUserToken: userToken,
                        storefront: storefront
                    )
                }
                onCredentialsCaptured?(devToken, userToken, storefront)
            }
        case "time":
            let current = body["currentTime"] as? Double ?? 0
            let duration = body["duration"] as? Double ?? 0
            onTimeUpdate?(current, duration)
        case "state":
            let playing = body["isPlaying"] as? Bool ?? false
            onPlaybackStateChanged?(playing)
        case "ended":
            onTrackEnded?()
        case "error":
            let msg = body["message"] as? String ?? "播放受限"
            statusMessage = "Apple Music: \(msg)"
            onError?(msg)
        default:
            break
        }
    }

    // MARK: - Injected MusicKit JS Bridge

    private static let bridgeJavaScript = """
    (function() {
      if (window.__duotoneBridgeInstalled) return;
      window.__duotoneBridgeInstalled = true;

      function post(payload) {
        try {
          window.webkit.messageHandlers.duotoneBridge.postMessage(payload);
        } catch (e) {}
      }

      if (navigator.audioSession) {
        try { navigator.audioSession.type = 'playback'; } catch (e) {}
      }

      let bound = false;

      function getMK() {
        try {
          if (window.MusicKit && typeof window.MusicKit.getInstance === 'function') {
            return window.MusicKit.getInstance();
          }
        } catch (e) {}
        return null;
      }

      function readCookie(name) {
        const match = document.cookie.match(new RegExp('(?:^|; )' + name + '=([^;]*)'));
        return match ? decodeURIComponent(match[1]) : '';
      }

      function pollAuth() {
        const mk = getMK();
        if (!mk) return;
        const devToken = mk.developerToken || (mk.api && mk.api.developerToken) || '';
        const userToken = mk.musicUserToken || readCookie('media-user-token') || '';
        const storefront = mk.storefrontId || 'cn';
        if (devToken && userToken) {
          post({ event: 'auth', developerToken: devToken, musicUserToken: userToken, storefront: storefront });
        }
      }

      function bindEvents() {
        const mk = getMK();
        if (!mk || bound) return;
        bound = true;
        post({ event: 'ready' });
        pollAuth();

        const Events = window.MusicKit.Events || {};
        if (Events.playbackTimeDidChange) {
          mk.addEventListener(Events.playbackTimeDidChange, function(e) {
            post({
              event: 'time',
              currentTime: e.currentPlaybackTime || mk.currentPlaybackTime || 0,
              duration: e.currentPlaybackDuration || mk.currentPlaybackDuration || 0
            });
          });
        }
        if (Events.playbackStateDidChange) {
          mk.addEventListener(Events.playbackStateDidChange, function() {
            const playing = mk.isPlaying === true || mk.playbackState === 2;
            post({ event: 'state', isPlaying: playing });
            if (mk.playbackState === 10) {
              post({ event: 'ended' });
            }
          });
        }
        if (Events.authorizationStatusDidChange) {
          mk.addEventListener(Events.authorizationStatusDidChange, pollAuth);
        }
      }

      window.__duotoneBridge = {
        bootstrap: function() {
          bindEvents();
          pollAuth();
        },
        pollAuth: pollAuth,
        playSong: async function(songId) {
          try {
            const mk = getMK();
            if (!mk) { post({ event: 'error', message: 'MusicKit 尚未就绪' }); return; }
            const isLib = String(songId).startsWith('i.');
            let queued = false;
            try {
              await mk.setQueue(isLib ? { librarySong: songId, startPlaying: true } : { song: songId, startPlaying: true });
              queued = true;
            } catch (firstErr) {
              // Retry alternate queue descriptor (catalog vs library song ID)
              await mk.setQueue(isLib ? { song: songId, startPlaying: true } : { librarySong: songId, startPlaying: true });
              queued = true;
            }
            if (queued && !mk.isPlaying && typeof mk.play === 'function') {
              await mk.play();
            }
            post({ event: 'state', isPlaying: true });
          } catch (err) {
            post({ event: 'error', message: String(err && err.message || err) });
          }
        },
        pause: function() {
          const mk = getMK();
          if (mk) { try { mk.pause(); } catch (e) {} }
        },
        resume: function() {
          const mk = getMK();
          if (mk) { try { mk.play(); } catch (e) {} }
        },
        seek: function(seconds) {
          const mk = getMK();
          if (mk && typeof mk.seekToTime === 'function') {
            try { mk.seekToTime(seconds); } catch (e) {}
          }
        },
        setVolume: function(v) {
          const mk = getMK();
          if (mk) { try { mk.volume = v; } catch (e) {} }
        },
        signOut: function() {
          const mk = getMK();
          if (mk && typeof mk.unauthorize === 'function') {
            try { mk.unauthorize(); } catch (e) {}
          }
        }
      };

      const initTimer = setInterval(function() {
        bindEvents();
        pollAuth();
        if (bound) {
          clearInterval(initTimer);
        }
      }, 1500);

      // Sub-second playback clock heartbeat so Apple Music synced lyrics track accurately
      setInterval(function() {
        const mk = getMK();
        if (mk && (mk.isPlaying === true || mk.playbackState === 2)) {
          post({
            event: 'time',
            currentTime: mk.currentPlaybackTime || 0,
            duration: mk.currentPlaybackDuration || 0
          });
        }
      }, 400);
    })();
    """
}

/// Invisible 1x1 host attached to the root view so WebKit keeps the Apple Music audio pipeline alive.
struct AppleMusicHiddenHostView: UIViewRepresentable {
    let bridge: AppleMusicWebBridge

    func makeUIView(context: Context) -> UIView {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        container.backgroundColor = .clear
        container.isUserInteractionEnabled = false
        attachIfNeeded(to: container)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        attachIfNeeded(to: uiView)
    }

    private func attachIfNeeded(to container: UIView) {
        bridge.hiddenHostView = container
        // Only dock into hidden container when not currently displayed in the interactive login sheet
        if bridge.webView.superview == nil {
            bridge.webView.frame = container.bounds
            bridge.webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.addSubview(bridge.webView)
        }
    }
}

/// Interactive visible WebView container used inside the Apple Music login sheet.
struct AppleMusicInteractiveWebView: UIViewRepresentable {
    let bridge: AppleMusicWebBridge

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        bridge.webView.removeFromSuperview()
        bridge.webView.frame = container.bounds
        bridge.webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(bridge.webView)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if bridge.webView.superview !== uiView {
            bridge.webView.removeFromSuperview()
            bridge.webView.frame = uiView.bounds
            bridge.webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            uiView.addSubview(bridge.webView)
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        AppleMusicWebBridge.shared.webView.removeFromSuperview()
        AppleMusicWebBridge.shared.reattachToHiddenHost()
    }
}
