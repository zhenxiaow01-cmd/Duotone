import Darwin
import Foundation
import Network
import UIKit

/// Reliable local Wi-Fi HTTP server (inspired by YinDuo's LanLoginPage) so a PC browser can display
/// the NetEase QR code directly (embedded inline as Base64 PNG — zero external internet dependencies!).
@MainActor
final class LanLoginServer: ObservableObject {
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var accessURLString: String?
    @Published private(set) var serverError: String?
    @Published var qrImageBase64: String = ""
    @Published var statusLabel: String = "等待生成二维码..."
    @Published var isAuthorized: Bool = false

    private var listener: NWListener?
    private let networkQueue = DispatchQueue(label: "com.duotone.lanlogin.server")
    private let connectionBox = ConnectionBox()

    func start() {
        guard !isRunning else { return }
        serverError = nil

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.acceptLocalOnly = false

        // Prefer a friendly fixed port (8866), falling back to an ephemeral OS-assigned port if busy
        let listener: NWListener
        if let fixed = try? NWListener(using: params, on: NWEndpoint.Port(integerLiteral: 8866)) {
            listener = fixed
        } else if let auto = try? NWListener(using: params) {
            listener = auto
        } else {
            serverError = "局域网服务启动失败，请在系统设置中允许「本地网络」权限"
            return
        }

        listener.service = NWListener.Service(name: "DuotoneLogin", type: "_duotone-login._tcp")
        listener.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                switch state {
                case .ready:
                    self.isRunning = true
                    self.serverError = nil
                    UIApplication.shared.isIdleTimerDisabled = true
                    let port = listener.port?.rawValue ?? 8866
                    if let ip = Self.localWiFiIPAddress() {
                        self.accessURLString = "http://\(ip):\(port)"
                    } else {
                        self.accessURLString = nil
                        self.serverError = "未检测到 Wi-Fi 局域网 IP，请确保手机已连接 Wi-Fi"
                    }
                case .failed(let error):
                    self.isRunning = false
                    self.accessURLString = nil
                    self.serverError = "局域网监听失败：\(error.localizedDescription)"
                    UIApplication.shared.isIdleTimerDisabled = false
                case .cancelled:
                    self.isRunning = false
                    self.accessURLString = nil
                    UIApplication.shared.isIdleTimerDisabled = false
                default:
                    break
                }
            }
        }

        let box = self.connectionBox
        let netQueue = self.networkQueue
        listener.newConnectionHandler = { [weak self] connection in
            let connId = ObjectIdentifier(connection)
            box.insert(connection, for: connId)

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    Self.receiveRequest(connection: connection, connId: connId, box: box, owner: self)
                case .failed, .cancelled:
                    box.remove(connId)
                default:
                    break
                }
            }
            connection.start(queue: netQueue)
        }

        listener.start(queue: networkQueue)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
        connectionBox.cancelAll()
        isRunning = false
        accessURLString = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func updateQR(image: UIImage?) {
        guard let image, let png = image.pngData() else {
            qrImageBase64 = ""
            return
        }
        qrImageBase64 = png.base64EncodedString()
    }

    nonisolated private static func receiveRequest(
        connection: NWConnection,
        connId: ObjectIdentifier,
        box: ConnectionBox,
        owner: LanLoginServer?
    ) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
            let reqText = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let firstLine = reqText.components(separatedBy: "\r\n").first ?? ""
            let isStatusAPI = firstLine.contains("GET /status")

            Task { @MainActor in
                let qrB64 = owner?.qrImageBase64 ?? ""
                let status = owner?.statusLabel ?? "等待扫码..."
                let authed = owner?.isAuthorized ?? false

                let contentType: String
                let bodyData: Data

                if isStatusAPI {
                    contentType = "application/json; charset=utf-8"
                    let payload: [String: Any] = [
                        "qrBase64": qrB64,
                        "status": status,
                        "authorized": authed
                    ]
                    bodyData = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
                } else {
                    contentType = "text/html; charset=utf-8"
                    let html = Self.buildHTML(qrBase64: qrB64, status: status)
                    bodyData = Data(html.utf8)
                }

                let header = [
                    "HTTP/1.1 200 OK",
                    "Content-Type: \(contentType)",
                    "Content-Length: \(bodyData.count)",
                    "Cache-Control: no-store, no-cache, must-revalidate",
                    "Connection: close",
                    "",
                    ""
                ].joined(separator: "\r\n")

                var response = Data(header.utf8)
                response.append(bodyData)

                connection.send(content: response, completion: .contentProcessed { _ in
                    connection.cancel()
                    box.remove(connId)
                })
            }
        }
    }

    private static func buildHTML(qrBase64: String, status: String) -> String {
        let imgSrc = qrBase64.isEmpty ? "" : "data:image/png;base64,\(qrBase64)"
        return """
        <!doctype html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width,initial-scale=1" />
          <title>双韵 Duotone · 局域网扫码登录</title>
          <style>
            body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;
                 background:radial-gradient(circle at top,#261018,#08080c 68%);color:#fff;
                 font-family:-apple-system,BlinkMacSystemFont,"SF Pro Display","PingFang SC",sans-serif;}
            .card{background:rgba(255,255,255,0.06);border:1px solid rgba(255,255,255,0.16);
                  backdrop-filter:blur(24px);border-radius:28px;padding:34px 38px;text-align:center;
                  max-width:380px;width:88vw;box-shadow:0 28px 60px rgba(0,0,0,0.55);}
            h1{font-size:22px;margin:0 0 8px;letter-spacing:0.5px;}
            p{font-size:13px;color:rgba(255,255,255,0.65);margin:0 0 22px;line-height:1.55;}
            .qr{background:#fff;padding:14px;border-radius:18px;display:inline-flex;align-items:center;
                justify-content:center;width:216px;height:216px;margin-bottom:18px;}
            .qr img{width:216px;height:216px;image-rendering:pixelated;}
            .status{display:inline-block;padding:7px 16px;border-radius:999px;font-size:13px;
                    background:rgba(250,45,72,0.18);color:#ffb3bc;border:1px solid rgba(250,45,72,0.38);}
            .ok{background:rgba(52,199,89,0.2);color:#7ef29a;border-color:rgba(52,199,89,0.45);}
          </style>
        </head>
        <body>
          <div class="card">
            <h1>双韵 Duotone</h1>
            <p>使用手机端「网易云音乐」App 扫描下方二维码。<br/>离线内嵌生成，账号凭证仅存在你的 iPhone 本机。</p>
            <div class="qr">
              <img id="qrImg" alt="NetEase QR" src="\(imgSrc)" />
            </div><br/>
            <div id="statusBadge" class="status">\(status)</div>
          </div>
          <script>
            async function poll() {
              try {
                const res = await fetch('/status', { cache: 'no-store' });
                const data = await res.json();
                if (data.qrBase64) {
                  document.getElementById('qrImg').src = 'data:image/png;base64,' + data.qrBase64;
                }
                const badge = document.getElementById('statusBadge');
                badge.textContent = data.status || '等待扫码...';
                if (data.authorized) {
                  badge.classList.add('ok');
                  return;
                }
              } catch (e) {}
              setTimeout(poll, 2000);
            }
            setTimeout(poll, 2000);
          </script>
        </body>
        </html>
        """
    }

    /// Finds the active private LAN IPv4 address (prefers Wi-Fi `en0`, skips `127.*` and `169.254.*`).
    private static func localWiFiIPAddress() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var preferred: String?
        var fallback: String?

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            let flags = Int32(interface.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_RUNNING) != 0, (flags & IFF_LOOPBACK) == 0 else {
                continue
            }
            guard let addr = interface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else {
                continue
            }
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let ok = getnameinfo(
                addr,
                socklen_t(addr.pointee.sa_len),
                &hostname,
                socklen_t(hostname.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard ok == 0 else { continue }
            let ip = String(cString: hostname)
            if ip.hasPrefix("127.") || ip.hasPrefix("169.254.") { continue }

            let name = String(cString: interface.ifa_name)
            if name == "en0" {
                preferred = ip
                break
            } else if name.hasPrefix("en") || name.hasPrefix("bridge") {
                fallback = ip
            }
        }
        return preferred ?? fallback
    }
}

/// Thread-safe holder retaining active incoming NWConnections until HTTP response transmission completes.
private final class ConnectionBox: @unchecked Sendable {
    private let lock = NSLock()
    private var connections: [ObjectIdentifier: NWConnection] = [:]

    func insert(_ conn: NWConnection, for id: ObjectIdentifier) {
        lock.lock()
        connections[id] = conn
        lock.unlock()
    }

    func remove(_ id: ObjectIdentifier) {
        lock.lock()
        connections.removeValue(forKey: id)
        lock.unlock()
    }

    func cancelAll() {
        lock.lock()
        let all = Array(connections.values)
        connections.removeAll()
        lock.unlock()
        for conn in all { conn.cancel() }
    }
}
