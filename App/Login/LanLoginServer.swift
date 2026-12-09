import Darwin
import Foundation
import Network

/// Lightweight LAN HTTP server (inspired by YinDuo's LanLoginPage) so the user can open a URL
/// on their Windows PC browser and scan the NetEase Cloud Music QR code directly with their phone.
@MainActor
final class LanLoginServer: ObservableObject {
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var accessURLString: String?
    @Published var currentQRURL: String = ""
    @Published var statusLabel: String = "等待扫码..."

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.duotone.lanlogin")

    func start() {
        guard !isRunning else { return }
        do {
            let params = NWParameters.tcp
            let listener = try NWListener(using: params)
            listener.service = NWListener.Service(name: "DuotoneLogin", type: "_duotone-login._tcp")
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        if let port = listener.port?.rawValue, let ip = Self.localWiFiIPAddress() {
                            self.accessURLString = "http://\(ip):\(port)"
                        } else if let port = listener.port?.rawValue {
                            self.accessURLString = "http://localhost:\(port)"
                        }
                    case .failed, .cancelled:
                        self.isRunning = false
                        self.accessURLString = nil
                    default:
                        break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection: connection)
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            self.isRunning = false
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        accessURLString = nil
    }

    nonisolated private func handle(connection: NWConnection) {
        let localQueue = DispatchQueue(label: "com.duotone.lanlogin.conn")
        connection.start(queue: localQueue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] _, _, _, _ in
            Task { @MainActor in
                let qr = self?.currentQRURL ?? ""
                let status = self?.statusLabel ?? ""
                let html = Self.buildHTML(qrURL: qr, status: status)
                let bodyData = Data(html.utf8)
                let header = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
                var response = Data(header.utf8)
                response.append(bodyData)
                connection.send(content: response, completion: .contentProcessed { _ in
                    connection.cancel()
                })
            }
        }
    }

    private static func buildHTML(qrURL: String, status: String) -> String {
        let escapedQR = qrURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return """
        <!doctype html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width,initial-scale=1" />
          <meta http-equiv="refresh" content="4" />
          <title>双韵 Duotone · 局域网扫码登录</title>
          <style>
            body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;
                 background:radial-gradient(circle at top,#221018,#08080c 68%);color:#fff;
                 font-family:-apple-system,BlinkMacSystemFont,"SF Pro Display",sans-serif;}
            .card{background:rgba(255,255,255,0.06);border:1px solid rgba(255,255,255,0.16);
                  backdrop-filter:blur(24px);border-radius:28px;padding:36px 40px;text-align:center;
                  max-width:380px;box-shadow:0 28px 60px rgba(0,0,0,0.55);}
            h1{font-size:22px;margin:0 0 8px;letter-spacing:0.5px;}
            p{font-size:13px;color:rgba(255,255,255,0.65);margin:0 0 24px;line-height:1.5;}
            .qr{background:#fff;padding:14px;border-radius:18px;display:inline-block;margin-bottom:18px;}
            .status{display:inline-block;padding:6px 14px;border-radius:999px;font-size:12px;
                    background:rgba(250,45,72,0.18);color:#ff9aa6;border:1px solid rgba(250,45,72,0.35);}
          </style>
        </head>
        <body>
          <div class="card">
            <h1>双韵 Duotone</h1>
            <p>使用手机端「网易云音乐」App 扫描下方二维码。<br/>账号凭证仅保存在你的 iPhone 本机 Keychain 中。</p>
            <div class="qr">
              <img width="216" height="216" alt="NetEase QR"
                   src="https://api.qrserver.com/v1/create-qr-code/?size=220x220&data=\(escapedQR)" />
            </div><br/>
            <div class="status">\(status)</div>
          </div>
        </body>
        </html>
        """
    }

    private static func localWiFiIPAddress() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "en1" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(
                        interface.ifa_addr,
                        socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    address = String(cString: hostname)
                    break
                }
            }
        }
        return address
    }
}
