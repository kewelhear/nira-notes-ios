import Darwin
import Foundation
import Network
import Observation
import UIKit

/// Snapshot of the currently open document & page shown in the iPad editor.
struct BridgeDocumentStatus: Sendable, Equatable {
    var hasActiveDocument: Bool = false
    var documentTitle: String = "Nira Notes"
    var pageNumber: Int = 1
    var totalPages: Int = 1
}

/// Thread-safe box so `GET /status` on the network queue can read the active document
/// without hopping to `@MainActor` or triggering SwiftUI redraws during writing/scrolling.
private final class BridgeStatusBox: @unchecked Sendable {
    private let lock = NSLock()
    private var status = BridgeDocumentStatus()
    private var receivedCount: Int = 0

    func update(_ newStatus: BridgeDocumentStatus) {
        lock.lock()
        status = newStatus
        lock.unlock()
    }

    func setReceivedCount(_ count: Int) {
        lock.lock()
        receivedCount = count
        lock.unlock()
    }

    func snapshot() -> (status: BridgeDocumentStatus, receivedCount: Int) {
        lock.lock()
        let current = (status, receivedCount)
        lock.unlock()
        return current
    }
}

/// Lightweight, zero-dependency local HTTP/1.1 server built directly on Apple's `Network`
/// framework (`NWListener` / `NWConnection`) for instant PC-to-iPad screenshot & image transfer.
@MainActor
@Observable
final class LocalBridgeServer {
    static let shared = LocalBridgeServer()

    private(set) var isRunning: Bool = false
    private(set) var isStarting: Bool = false
    private(set) var port: UInt16 = 8080
    private(set) var wifiIPAddress: String?
    private(set) var errorMessage: String?
    private(set) var receivedImageCount: Int = 0
    private(set) var lastReceivedAt: Date?

    /// Invoked on the MainActor whenever the PC companion uploads a valid image.
    /// Returns `true` if inserted into an active editor page, `false` if no document is open.
    @ObservationIgnored
    var onImageReceived: ((UIImage) -> Bool)?

    @ObservationIgnored
    private let statusBox: BridgeStatusBox

    @ObservationIgnored
    private let engine: BridgeNetworkEngine

    @ObservationIgnored
    private var sessionToken: UUID = UUID()

    var serverURLString: String? {
        guard isRunning, let ip = wifiIPAddress else { return nil }
        return "http://\(ip):\(port)"
    }

    private init() {
        let box = BridgeStatusBox()
        self.statusBox = box
        self.engine = BridgeNetworkEngine(statusBox: box)
        self.wifiIPAddress = Self.detectWiFiIPv4Address()
    }

    // MARK: - Active Document Sync (Non-Observing)

    func updateActiveDocument(title: String, pageNumber: Int, totalPages: Int) {
        statusBox.update(
            BridgeDocumentStatus(
                hasActiveDocument: true,
                documentTitle: title,
                pageNumber: max(pageNumber, 1),
                totalPages: max(totalPages, 1)
            )
        )
    }

    func clearActiveDocument() {
        statusBox.update(BridgeDocumentStatus())
    }

    func currentDocumentStatus() -> BridgeDocumentStatus {
        statusBox.snapshot().status
    }

    // MARK: - Lifecycle

    func toggle() {
        if isRunning || isStarting {
            stop()
        } else {
            start()
        }
    }

    func start() {
        guard !isRunning && !isStarting else { return }

        errorMessage = nil
        let detectedIP = Self.detectWiFiIPv4Address()
        wifiIPAddress = detectedIP

        guard detectedIP != nil else {
            errorMessage = "Yerel Wi-Fi adresi bulunamadı. Lütfen iPad'inizin Wi-Fi ağına bağlı olduğundan emin olun."
            return
        }

        isStarting = true
        let token = UUID()
        sessionToken = token

        engine.start(
            token: token,
            onReady: { [weak self] boundPort in
                Task { @MainActor [weak self] in
                    guard let self, self.sessionToken == token else { return }
                    self.port = boundPort
                    self.wifiIPAddress = Self.detectWiFiIPv4Address() ?? self.wifiIPAddress
                    self.isStarting = false
                    self.isRunning = true
                    self.errorMessage = nil
                }
            },
            onFailed: { [weak self] message in
                Task { @MainActor [weak self] in
                    guard let self, self.sessionToken == token else { return }
                    self.isStarting = false
                    self.isRunning = false
                    self.errorMessage = message
                }
            },
            onImageDecoded: { [weak self] image, pixelWidth, pixelHeight, respond in
                Task { @MainActor [weak self] in
                    guard let self else {
                        respond(BridgeHTTPResponse.json(statusCode: 503, statusText: "Service Unavailable", json: "{\"ok\":false}"))
                        return
                    }

                    guard let handler = self.onImageReceived, handler(image) else {
                        respond(
                            BridgeHTTPResponse.json(
                                statusCode: 409,
                                statusText: "Conflict",
                                json: "{\"ok\":false,\"error\":\"iPad'de açık bir not veya PDF sayfası yok. Lütfen Nira Notes içinde bir sayfa açın.\"}"
                            )
                        )
                        return
                    }

                    self.receivedImageCount += 1
                    self.lastReceivedAt = Date()
                    self.statusBox.setReceivedCount(self.receivedImageCount)

                    let responseJSON = """
                    {"ok":true,"width":\(pixelWidth),"height":\(pixelHeight),"receivedCount":\(self.receivedImageCount)}
                    """
                    respond(BridgeHTTPResponse.json(statusCode: 200, statusText: "OK", json: responseJSON))
                }
            }
        )
    }

    func stop() {
        sessionToken = UUID()
        isRunning = false
        isStarting = false
        errorMessage = nil
        engine.stop()
    }

    func refreshNetworkAddress() {
        wifiIPAddress = Self.detectWiFiIPv4Address()
    }

    // MARK: - Local Wi-Fi IPv4 Detection (getifaddrs)

    nonisolated static func detectWiFiIPv4Address() -> String? {
        var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPointer) == 0, let firstAddr = ifaddrPointer else {
            return nil
        }
        defer { freeifaddrs(ifaddrPointer) }

        var preferredEn0: String?
        var fallbackLAN: String?

        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let addr = cursor {
            defer { cursor = addr.pointee.ifa_next }

            let flags = Int32(addr.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            guard isUp, isRunning, !isLoopback, let sa = addr.pointee.ifa_addr else { continue }
            guard sa.pointee.sa_family == UInt8(AF_INET) else { continue }

            let interfaceName = String(cString: addr.pointee.ifa_name)
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                sa,
                socklen_t(sa.pointee.sa_len),
                &hostname,
                socklen_t(hostname.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard result == 0 else { continue }

            let ip = String(cString: hostname)
            // Ignore loopback & APIPA link-local addresses
            if ip.hasPrefix("127.") || ip.hasPrefix("169.254.") {
                continue
            }

            if interfaceName == "en0" {
                preferredEn0 = ip
                break
            }

            // Accept USB-C Ethernet / secondary Wi-Fi / hotspot bridge interfaces as fallback (skip cellular pdp_ip*)
            if !interfaceName.hasPrefix("pdp_ip"), fallbackLAN == nil {
                fallbackLAN = ip
            }
        }

        return preferredEn0 ?? fallbackLAN
    }
}

// MARK: - Dedicated Serial-Queue Network Engine (Non-Actor)

private final class BridgeNetworkEngine: @unchecked Sendable {
    private let serverQueue = DispatchQueue(label: "com.kewelhear.niranotes.localbridge", qos: .userInitiated)
    private let statusBox: BridgeStatusBox
    private let candidatePorts: [UInt16] = Array(8080...8090)

    private var listener: NWListener?
    private var activeConnections: [ObjectIdentifier: BridgeHTTPConnection] = [:]
    private var activeToken: UUID?
    private var listenerDidBecomeReady: Bool = false

    private var onReadyCallback: (@Sendable (UInt16) -> Void)?
    private var onFailedCallback: (@Sendable (String) -> Void)?
    private var onImageDecodedCallback: (@Sendable (UIImage, Int, Int, @escaping @Sendable (BridgeHTTPResponse) -> Void) -> Void)?

    init(statusBox: BridgeStatusBox) {
        self.statusBox = statusBox
    }

    func start(
        token: UUID,
        onReady: @escaping @Sendable (UInt16) -> Void,
        onFailed: @escaping @Sendable (String) -> Void,
        onImageDecoded: @escaping @Sendable (UIImage, Int, Int, @escaping @Sendable (BridgeHTTPResponse) -> Void) -> Void
    ) {
        serverQueue.async { [weak self] in
            guard let self else { return }
            self.teardownLocked()
            self.activeToken = token
            self.onReadyCallback = onReady
            self.onFailedCallback = onFailed
            self.onImageDecodedCallback = onImageDecoded
            self.tryStartListenerLocked(portIndex: 0, token: token)
        }
    }

    func stop() {
        serverQueue.async { [weak self] in
            self?.teardownLocked()
        }
    }

    private func teardownLocked() {
        activeToken = nil
        listenerDidBecomeReady = false
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil

        let connections = Array(activeConnections.values)
        activeConnections.removeAll()
        for conn in connections {
            conn.cancel()
        }
    }

    private func tryStartListenerLocked(portIndex: Int, token: UUID) {
        guard activeToken == token else { return }

        guard portIndex < candidatePorts.count else {
            let callback = onFailedCallback
            teardownLocked()
            callback?("8080–8090 arasındaki tüm portlar kullanımda. Lütfen tekrar deneyin.")
            return
        }

        let candidatePort = candidatePorts[portIndex]
        guard let nwPort = NWEndpoint.Port(rawValue: candidatePort) else {
            tryStartListenerLocked(portIndex: portIndex + 1, token: token)
            return
        }

        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.includePeerToPeer = false

        let newListener: NWListener
        do {
            newListener = try NWListener(using: parameters, on: nwPort)
        } catch {
            tryStartListenerLocked(portIndex: portIndex + 1, token: token)
            return
        }

        listenerDidBecomeReady = false

        newListener.stateUpdateHandler = { [weak self, weak newListener] state in
            guard let self, self.activeToken == token else { return }
            switch state {
            case .ready:
                self.listenerDidBecomeReady = true
                let actualPort = newListener?.port?.rawValue ?? candidatePort
                self.onReadyCallback?(actualPort)

            case .failed(let error):
                newListener?.stateUpdateHandler = nil
                newListener?.newConnectionHandler = nil
                newListener?.cancel()

                if !self.listenerDidBecomeReady {
                    // Automatically probe the next port in 8080...8090
                    self.tryStartListenerLocked(portIndex: portIndex + 1, token: token)
                } else {
                    let callback = self.onFailedCallback
                    self.teardownLocked()
                    callback?("Yerel sunucu durduruldu: \(error.localizedDescription)")
                }

            case .cancelled:
                break

            default:
                break
            }
        }

        newListener.newConnectionHandler = { [weak self] nwConnection in
            guard let self, self.activeToken == token else {
                nwConnection.cancel()
                return
            }
            self.acceptConnectionLocked(nwConnection)
        }

        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = newListener
        newListener.start(queue: serverQueue)
    }

    private func acceptConnectionLocked(_ nwConnection: NWConnection) {
        let handler = BridgeHTTPConnection(
            connection: nwConnection,
            queue: serverQueue,
            requestHandler: { [weak self] request, respond in
                guard let self else {
                    respond(BridgeHTTPResponse.json(statusCode: 503, statusText: "Service Unavailable", json: "{\"ok\":false}"))
                    return
                }
                self.routeRequestLocked(request, respond: respond)
            },
            onClose: { [weak self] connID in
                self?.activeConnections.removeValue(forKey: connID)
            }
        )
        activeConnections[handler.id] = handler
        handler.start()
    }

    private func routeRequestLocked(
        _ request: BridgeHTTPRequest,
        respond: @escaping @Sendable (BridgeHTTPResponse) -> Void
    ) {
        let cleanPath = request.path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? request.path

        if request.method == "OPTIONS" {
            respond(BridgeHTTPResponse.corsPreflight())
            return
        }

        switch (request.method, cleanPath) {
        case ("GET", "/"), ("GET", "/index.html"):
            respond(BridgeHTTPResponse.html(Self.companionWebPageHTML))

        case ("GET", "/status"):
            let snapshot = statusBox.snapshot()
            let payload: [String: Any] = [
                "connected": true,
                "hasActiveDocument": snapshot.status.hasActiveDocument,
                "documentTitle": snapshot.status.documentTitle,
                "pageNumber": snapshot.status.pageNumber,
                "totalPages": snapshot.status.totalPages,
                "receivedCount": snapshot.receivedCount
            ]
            if let data = try? JSONSerialization.data(withJSONObject: payload),
               let jsonString = String(data: data, encoding: .utf8) {
                respond(BridgeHTTPResponse.json(statusCode: 200, statusText: "OK", json: jsonString))
            } else {
                respond(BridgeHTTPResponse.json(statusCode: 200, statusText: "OK", json: "{\"connected\":true}"))
            }

        case ("POST", "/upload-image"):
            handleImageUploadLocked(request: request, respond: respond)

        default:
            respond(
                BridgeHTTPResponse.json(
                    statusCode: 404,
                    statusText: "Not Found",
                    json: "{\"ok\":false,\"error\":\"İstenen uç nokta bulunamadı.\"}"
                )
            )
        }
    }

    private func handleImageUploadLocked(
        request: BridgeHTTPRequest,
        respond: @escaping @Sendable (BridgeHTTPResponse) -> Void
    ) {
        guard !request.body.isEmpty else {
            respond(
                BridgeHTTPResponse.json(
                    statusCode: 400,
                    statusText: "Bad Request",
                    json: "{\"ok\":false,\"error\":\"Boş görsel verisi alındı.\"}"
                )
            )
            return
        }

        let contentType = request.headers["content-type"] ?? ""
        let imageData: Data
        if contentType.lowercased().contains("multipart/form-data"),
           let extracted = Self.extractMultipartImageData(from: request.body, contentType: contentType) {
            imageData = extracted
        } else {
            imageData = request.body
        }

        guard let decodedImage = UIImage(data: imageData),
              decodedImage.size.width > 0,
              decodedImage.size.height > 0 else {
            respond(
                BridgeHTTPResponse.json(
                    statusCode: 415,
                    statusText: "Unsupported Media Type",
                    json: "{\"ok\":false,\"error\":\"Geçerli bir PNG, JPEG veya HEIC görseli çözümlenemedi.\"}"
                )
            )
            return
        }

        let pixelWidth = Int((decodedImage.size.width * decodedImage.scale).rounded())
        let pixelHeight = Int((decodedImage.size.height * decodedImage.scale).rounded())

        guard let callback = onImageDecodedCallback else {
            respond(BridgeHTTPResponse.json(statusCode: 503, statusText: "Service Unavailable", json: "{\"ok\":false}"))
            return
        }
        callback(decodedImage, pixelWidth, pixelHeight, respond)
    }

    private static func extractMultipartImageData(from body: Data, contentType: String) -> Data? {
        guard let boundaryRange = contentType.range(of: "boundary=", options: .caseInsensitive) else {
            return nil
        }
        var boundary = String(contentType[boundaryRange.upperBound...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let semi = boundary.firstIndex(of: ";") {
            boundary = String(boundary[..<semi])
        }
        boundary = boundary.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        guard !boundary.isEmpty else { return nil }

        let delimiter = Data("--\(boundary)".utf8)
        let headerSeparator = Data("\r\n\r\n".utf8)
        let crlf = Data("\r\n".utf8)

        var searchStart = body.startIndex
        while let partStart = body.range(of: delimiter, in: searchStart..<body.endIndex) {
            let afterDelimiter = partStart.upperBound
            guard afterDelimiter < body.endIndex else { break }

            if body.count - afterDelimiter >= 2,
               body[afterDelimiter] == UInt8(ascii: "-"),
               body[afterDelimiter + 1] == UInt8(ascii: "-") {
                break
            }

            guard let headerEnd = body.range(of: headerSeparator, in: afterDelimiter..<body.endIndex) else {
                break
            }
            let partHeaderData = body[afterDelimiter..<headerEnd.lowerBound]
            let partHeaders = String(data: partHeaderData, encoding: .utf8) ?? ""

            let contentStart = headerEnd.upperBound
            let nextBoundary = body.range(of: delimiter, in: contentStart..<body.endIndex)
            var contentEnd = nextBoundary?.lowerBound ?? body.endIndex

            if contentEnd >= contentStart + 2,
               body[(contentEnd - 2)..<contentEnd] == crlf {
                contentEnd -= 2
            }

            if partHeaders.localizedCaseInsensitiveContains("filename=") ||
                partHeaders.localizedCaseInsensitiveContains("image/") {
                let candidate = Data(body[contentStart..<contentEnd])
                if !candidate.isEmpty {
                    return candidate
                }
            }

            guard let nextBoundary else { break }
            searchStart = nextBoundary.lowerBound
        }

        return nil
    }

    // MARK: - Embedded Single-File PC Companion Web UI

    private static let companionWebPageHTML: String = #"""
    <!DOCTYPE html>
    <html lang="tr">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1.0" />
      <title>Nira Notes • Wi-Fi Köprüsü</title>
      <style>
        :root {
          --bg-0: #060e1f;
          --bg-1: #0c1a36;
          --surface: rgba(18, 33, 64, 0.72);
          --surface-strong: rgba(24, 43, 82, 0.88);
          --border: rgba(148, 189, 255, 0.18);
          --border-active: rgba(96, 165, 250, 0.75);
          --text: #f4f7fc;
          --muted: #9eb1d4;
          --accent: #3b82f6;
          --accent-glow: rgba(59, 130, 246, 0.35);
          --success: #10b981;
          --danger: #ef4444;
        }
        * { box-sizing: border-box; }
        body {
          margin: 0;
          min-height: 100vh;
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "Segoe UI", Roboto, sans-serif;
          color: var(--text);
          background:
            radial-gradient(900px 540px at 15% -10%, rgba(59, 130, 246, 0.24), transparent 65%),
            radial-gradient(760px 520px at 90% 10%, rgba(16, 185, 129, 0.14), transparent 60%),
            linear-gradient(160deg, var(--bg-0) 0%, var(--bg-1) 100%);
          display: flex;
          flex-direction: column;
          align-items: center;
          padding: 28px 18px 40px;
        }
        .shell {
          width: 100%;
          max-width: 740px;
          display: flex;
          flex-direction: column;
          gap: 18px;
        }
        .topbar {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 14px;
          flex-wrap: wrap;
          padding: 16px 20px;
          background: var(--surface);
          border: 1px solid var(--border);
          border-radius: 20px;
          backdrop-filter: blur(18px);
          -webkit-backdrop-filter: blur(18px);
          box-shadow: 0 12px 34px rgba(0, 0, 0, 0.28);
        }
        .brand {
          display: flex;
          align-items: center;
          gap: 12px;
        }
        .logo {
          width: 42px;
          height: 42px;
          border-radius: 12px;
          background: linear-gradient(145deg, #1b3b73, #0b1933);
          border: 1px solid rgba(180, 212, 255, 0.28);
          display: grid;
          place-items: center;
          font-weight: 800;
          font-size: 20px;
          letter-spacing: -0.02em;
          color: #f8fafc;
          box-shadow: inset 0 1px 1px rgba(255,255,255,0.28), 0 6px 16px rgba(0,0,0,0.3);
        }
        .brand h1 {
          margin: 0;
          font-size: 17px;
          font-weight: 700;
          letter-spacing: -0.01em;
        }
        .brand p {
          margin: 2px 0 0;
          font-size: 12.5px;
          color: var(--muted);
        }
        .status-pill {
          display: inline-flex;
          align-items: center;
          gap: 9px;
          padding: 8px 14px;
          border-radius: 999px;
          background: rgba(16, 185, 129, 0.14);
          border: 1px solid rgba(16, 185, 129, 0.36);
          font-size: 13px;
          font-weight: 600;
          color: #d1fae5;
          max-width: 100%;
        }
        .status-pill.offline {
          background: rgba(239, 68, 68, 0.14);
          border-color: rgba(239, 68, 68, 0.36);
          color: #fecaca;
        }
        .status-pill.idle {
          background: rgba(245, 158, 11, 0.15);
          border-color: rgba(245, 158, 11, 0.38);
          color: #fde68a;
        }
        .dot {
          width: 9px;
          height: 9px;
          border-radius: 50%;
          background: var(--success);
          box-shadow: 0 0 10px var(--success);
          flex-shrink: 0;
        }
        .status-pill.offline .dot { background: var(--danger); box-shadow: 0 0 10px var(--danger); }
        .status-pill.idle .dot { background: #f59e0b; box-shadow: 0 0 10px #f59e0b; }
        .doc-label {
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
          max-width: 310px;
        }
        .dropzone {
          position: relative;
          padding: 52px 28px;
          border-radius: 26px;
          background: var(--surface);
          border: 2px dashed var(--border);
          backdrop-filter: blur(18px);
          -webkit-backdrop-filter: blur(18px);
          text-align: center;
          transition: border-color 0.18s ease, background 0.18s ease, transform 0.18s ease, box-shadow 0.18s ease;
          cursor: pointer;
          box-shadow: 0 18px 46px rgba(0, 0, 0, 0.3);
        }
        .dropzone:hover,
        .dropzone.dragover {
          border-color: var(--border-active);
          background: var(--surface-strong);
          box-shadow: 0 22px 54px rgba(0, 0, 0, 0.36), 0 0 0 4px var(--accent-glow);
          transform: translateY(-1px);
        }
        .drop-icon {
          width: 68px;
          height: 68px;
          margin: 0 auto 18px;
          border-radius: 20px;
          background: linear-gradient(145deg, rgba(59, 130, 246, 0.25), rgba(59, 130, 246, 0.08));
          border: 1px solid rgba(96, 165, 250, 0.35);
          display: grid;
          place-items: center;
          color: #93c5fd;
        }
        .dropzone h2 {
          margin: 0 0 10px;
          font-size: 22px;
          font-weight: 700;
          letter-spacing: -0.02em;
        }
        .dropzone p {
          margin: 0 auto 24px;
          max-width: 470px;
          font-size: 14.5px;
          line-height: 1.55;
          color: var(--muted);
        }
        kbd {
          display: inline-block;
          padding: 2px 7px;
          border-radius: 6px;
          font-size: 12.5px;
          font-weight: 700;
          font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
          color: #e2ecff;
          background: rgba(255, 255, 255, 0.12);
          border: 1px solid rgba(255, 255, 255, 0.22);
          box-shadow: inset 0 -1px 0 rgba(0, 0, 0, 0.35);
        }
        .actions {
          display: flex;
          justify-content: center;
          gap: 12px;
          flex-wrap: wrap;
        }
        .btn {
          appearance: none;
          border: none;
          border-radius: 12px;
          padding: 12px 20px;
          font-size: 14.5px;
          font-weight: 600;
          cursor: pointer;
          color: #fff;
          background: linear-gradient(180deg, #3b82f6, #2563eb);
          box-shadow: 0 8px 20px rgba(37, 99, 235, 0.38);
          transition: transform 0.12s ease, filter 0.15s ease;
        }
        .btn:hover { filter: brightness(1.08); }
        .btn:active { transform: scale(0.98); }
        .toast {
          display: none;
          align-items: center;
          justify-content: center;
          gap: 10px;
          padding: 13px 18px;
          border-radius: 14px;
          font-size: 14.5px;
          font-weight: 600;
          animation: pop 0.18s ease-out;
        }
        .toast.visible { display: flex; }
        .toast.success {
          background: rgba(16, 185, 129, 0.18);
          border: 1px solid rgba(16, 185, 129, 0.48);
          color: #a7f3d0;
        }
        .toast.error {
          background: rgba(239, 68, 68, 0.18);
          border: 1px solid rgba(239, 68, 68, 0.48);
          color: #fecaca;
        }
        .toast.sending {
          background: rgba(59, 130, 246, 0.18);
          border: 1px solid rgba(96, 165, 250, 0.45);
          color: #bfdbfe;
        }
        @keyframes pop {
          from { opacity: 0; transform: translateY(-4px); }
          to { opacity: 1; transform: translateY(0); }
        }
        .history {
          display: none;
          flex-direction: column;
          gap: 10px;
          padding: 16px 18px;
          border-radius: 20px;
          background: var(--surface);
          border: 1px solid var(--border);
        }
        .history.has-items { display: flex; }
        .history-title {
          font-size: 13px;
          font-weight: 700;
          text-transform: uppercase;
          letter-spacing: 0.05em;
          color: var(--muted);
        }
        .history-grid {
          display: grid;
          grid-template-columns: repeat(auto-fill, minmax(120px, 1fr));
          gap: 10px;
        }
        .thumb-card {
          background: rgba(8, 16, 33, 0.65);
          border: 1px solid var(--border);
          border-radius: 12px;
          overflow: hidden;
        }
        .thumb-card img {
          display: block;
          width: 100%;
          height: 82px;
          object-fit: cover;
          background: #0a1428;
        }
        .thumb-meta {
          padding: 6px 8px;
          font-size: 11.5px;
          color: #a7f3d0;
          display: flex;
          justify-content: space-between;
          align-items: center;
        }
        .tips {
          text-align: center;
          font-size: 12.5px;
          color: var(--muted);
          opacity: 0.85;
        }
      </style>
    </head>
    <body>
      <div class="shell">
        <header class="topbar">
          <div class="brand">
            <div class="logo">N</div>
            <div>
              <h1>Nira Notes</h1>
              <p>Yerel Wi-Fi Köprüsü • Anlık Görsel Aktarımı</p>
            </div>
          </div>
          <div id="statusPill" class="status-pill">
            <span class="dot"></span>
            <span id="docLabel" class="doc-label">iPad'e bağlanılıyor...</span>
          </div>
        </header>

        <div id="toast" class="toast" role="status" aria-live="polite"></div>

        <section id="dropzone" class="dropzone" tabindex="0">
          <div class="drop-icon">
            <svg width="32" height="32" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <rect x="3" y="3" width="18" height="18" rx="3"></rect>
              <circle cx="8.5" cy="8.5" r="1.5"></circle>
              <path d="M21 15l-5-5L5 21"></path>
            </svg>
          </div>
          <h2>Görsel Yapıştır (<kbd>Ctrl + V</kbd>) veya Sürükle-Bırak</h2>
          <p>
            Bilgisayarda ekran görüntüsü alın (<kbd>Win + Shift + S</kbd> veya <kbd>Cmd + Shift + 4</kbd>) ve bu sekmedeyken doğrudan <kbd>Ctrl + V</kbd> yapın. Görsel anında iPad'deki aktif sayfaya eklenir.
          </p>
          <div class="actions">
            <button id="pickBtn" class="btn" type="button">Dosyadan Görsel Seç</button>
          </div>
          <input id="fileInput" type="file" accept="image/*" multiple hidden />
        </section>

        <section id="historySection" class="history">
          <div class="history-title">Bu Oturumda Gönderilen Görseller</div>
          <div id="historyGrid" class="history-grid"></div>
        </section>

        <div class="tips">
          Tüm aktarım yalnızca yerel Wi-Fi ağınız üzerinden doğrudan iPad'e yapılır; buluta gönderilmez.
        </div>
      </div>

      <script>
        const statusPill = document.getElementById('statusPill');
        const docLabel = document.getElementById('docLabel');
        const dropzone = document.getElementById('dropzone');
        const pickBtn = document.getElementById('pickBtn');
        const fileInput = document.getElementById('fileInput');
        const toast = document.getElementById('toast');
        const historySection = document.getElementById('historySection');
        const historyGrid = document.getElementById('historyGrid');
        let toastTimer = null;

        function showToast(kind, text, autoHideMs) {
          if (toastTimer) clearTimeout(toastTimer);
          toast.className = 'toast visible ' + kind;
          toast.textContent = text;
          if (autoHideMs) {
            toastTimer = setTimeout(() => {
              toast.classList.remove('visible');
            }, autoHideMs);
          }
        }

        async function refreshStatus() {
          try {
            const res = await fetch('/status', { cache: 'no-store' });
            if (!res.ok) throw new Error('HTTP ' + res.status);
            const data = await res.json();
            if (data.hasActiveDocument) {
              statusPill.className = 'status-pill';
              docLabel.textContent = data.documentTitle + ' • Sayfa ' + data.pageNumber + ' / ' + data.totalPages;
            } else {
              statusPill.className = 'status-pill idle';
              docLabel.textContent = 'Bağlı • iPad\'de bir defter veya PDF açın';
            }
          } catch (_) {
            statusPill.className = 'status-pill offline';
            docLabel.textContent = 'Bağlantı bekleniyor (iPad köprüsü kapalı)';
          }
        }

        function addHistoryThumb(blob) {
          const url = URL.createObjectURL(blob);
          const now = new Date();
          const timeStr = now.toLocaleTimeString('tr-TR', { hour: '2-digit', minute: '2-digit', second: '2-digit' });
          const card = document.createElement('div');
          card.className = 'thumb-card';
          card.innerHTML = '<img alt="Gönderilen görsel" /><div class="thumb-meta"><span>Gönderildi ✓</span><span>' + timeStr + '</span></div>';
          card.querySelector('img').src = url;
          historyGrid.prepend(card);
          historySection.classList.add('has-items');
          while (historyGrid.children.length > 12) {
            historyGrid.removeChild(historyGrid.lastChild);
          }
        }

        async function uploadImageBlob(blob) {
          const sizeKB = Math.max(1, Math.round(blob.size / 1024));
          showToast('sending', 'iPad\'e gönderiliyor (' + sizeKB + ' KB)...');
          try {
            const res = await fetch('/upload-image', {
              method: 'POST',
              headers: { 'Content-Type': blob.type || 'image/png' },
              body: blob
            });
            const data = await res.json().catch(() => ({}));
            if (!res.ok || !data.ok) {
              throw new Error(data.error || ('Sunucu hatası (' + res.status + ')'));
            }
            addHistoryThumb(blob);
            showToast('success', 'iPad\'e gönderildi ✓', 3200);
            refreshStatus();
          } catch (err) {
            showToast('error', 'Gönderilemedi: ' + (err.message || 'Bağlantı hatası'), 5000);
          }
        }

        async function handleFiles(fileList) {
          const files = Array.from(fileList || []).filter(f => f && (!f.type || f.type.startsWith('image/')));
          if (!files.length) {
            showToast('error', 'Lütfen geçerli bir görsel (PNG, JPEG, WebP) seçin veya yapıştırın.', 3500);
            return;
          }
          for (const file of files) {
            await uploadImageBlob(file);
          }
        }

        // Global Ctrl+V / Cmd+V clipboard paste listener
        window.addEventListener('paste', async (event) => {
          const items = event.clipboardData && event.clipboardData.items ? Array.from(event.clipboardData.items) : [];
          const imageBlobs = [];
          for (const item of items) {
            if (item.kind === 'file' && item.type.startsWith('image/')) {
              const file = item.getAsFile();
              if (file) imageBlobs.push(file);
            }
          }
          if (!imageBlobs.length && event.clipboardData && event.clipboardData.files && event.clipboardData.files.length) {
            for (const f of Array.from(event.clipboardData.files)) {
              if (f.type.startsWith('image/')) imageBlobs.push(f);
            }
          }
          if (imageBlobs.length > 0) {
            event.preventDefault();
            for (const blob of imageBlobs) {
              await uploadImageBlob(blob);
            }
          } else {
            showToast('error', 'Panoda görsel bulunamadı. Önce bir ekran görüntüsü kopyalayın.', 3200);
          }
        });

        pickBtn.addEventListener('click', (e) => {
          e.stopPropagation();
          fileInput.click();
        });

        dropzone.addEventListener('click', () => fileInput.click());

        fileInput.addEventListener('change', () => {
          if (fileInput.files && fileInput.files.length > 0) {
            handleFiles(fileInput.files);
            fileInput.value = '';
          }
        });

        ['dragenter', 'dragover'].forEach(evt => {
          dropzone.addEventListener(evt, (e) => {
            e.preventDefault();
            dropzone.classList.add('dragover');
          });
        });

        ['dragleave', 'drop'].forEach(evt => {
          dropzone.addEventListener(evt, (e) => {
            e.preventDefault();
            dropzone.classList.remove('dragover');
          });
        });

        dropzone.addEventListener('drop', (e) => {
          if (e.dataTransfer && e.dataTransfer.files) {
            handleFiles(e.dataTransfer.files);
          }
        });

        refreshStatus();
        setInterval(refreshStatus, 2500);
      </script>
    </body>
    </html>
    """#
}

// MARK: - HTTP Request / Response Primitives

private struct BridgeHTTPRequest: Sendable {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data
}

private struct BridgeHTTPResponse: Sendable {
    let statusCode: Int
    let statusText: String
    let contentType: String
    let body: Data
    let extraHeaders: [(String, String)]

    static func html(_ html: String) -> BridgeHTTPResponse {
        BridgeHTTPResponse(
            statusCode: 200,
            statusText: "OK",
            contentType: "text/html; charset=utf-8",
            body: Data(html.utf8),
            extraHeaders: [("Cache-Control", "no-store")]
        )
    }

    static func json(statusCode: Int, statusText: String, json: String) -> BridgeHTTPResponse {
        BridgeHTTPResponse(
            statusCode: statusCode,
            statusText: statusText,
            contentType: "application/json; charset=utf-8",
            body: Data(json.utf8),
            extraHeaders: [
                ("Cache-Control", "no-store"),
                ("Access-Control-Allow-Origin", "*")
            ]
        )
    }

    static func corsPreflight() -> BridgeHTTPResponse {
        BridgeHTTPResponse(
            statusCode: 204,
            statusText: "No Content",
            contentType: "text/plain; charset=utf-8",
            body: Data(),
            extraHeaders: [
                ("Access-Control-Allow-Origin", "*"),
                ("Access-Control-Allow-Methods", "GET, POST, OPTIONS"),
                ("Access-Control-Allow-Headers", "Content-Type, X-Filename"),
                ("Access-Control-Max-Age", "600")
            ]
        )
    }

    func serialized() -> Data {
        var lines = [
            "HTTP/1.1 \(statusCode) \(statusText)",
            "Content-Type: \(contentType)",
            "Content-Length: \(body.count)",
            "Connection: close"
        ]
        for (k, v) in extraHeaders {
            lines.append("\(k): \(v)")
        }
        let headerString = lines.joined(separator: "\r\n") + "\r\n\r\n"
        var payload = Data(headerString.utf8)
        payload.append(body)
        return payload
    }
}

// MARK: - Full-Body-Buffered Per-Connection HTTP/1.1 Reader

private final class BridgeHTTPConnection: @unchecked Sendable {
    let id: ObjectIdentifier
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let requestHandler: (BridgeHTTPRequest, @escaping @Sendable (BridgeHTTPResponse) -> Void) -> Void
    private let onClose: (ObjectIdentifier) -> Void

    private var buffer = Data()
    private var parsedMethod: String?
    private var parsedPath: String?
    private var parsedHeaders: [String: String] = [:]
    private var expectedBodyLength: Int = 0
    private var bodyStartIndex: Int?
    private var didFinish = false
    private var timeoutWorkItem: DispatchWorkItem?

    private static let headerSeparator = Data("\r\n\r\n".utf8)
    private static let maxHeaderBytes = 32 * 1024
    private static let maxBodyBytes = 25 * 1024 * 1024 // 25 MB safety cap

    init(
        connection: NWConnection,
        queue: DispatchQueue,
        requestHandler: @escaping (BridgeHTTPRequest, @escaping @Sendable (BridgeHTTPResponse) -> Void) -> Void,
        onClose: @escaping (ObjectIdentifier) -> Void
    ) {
        self.connection = connection
        self.queue = queue
        self.requestHandler = requestHandler
        self.onClose = onClose
        self.id = ObjectIdentifier(connection)
    }

    func start() {
        scheduleTimeout()
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.receiveNextChunk()
            case .failed, .cancelled:
                self.finishAndClose()
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    func cancel() {
        queue.async { [weak self] in
            self?.finishAndClose()
        }
    }

    private func scheduleTimeout() {
        timeoutWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.finishAndClose()
        }
        timeoutWorkItem = item
        queue.asyncAfter(deadline: .now() + 30, execute: item)
    }

    private func receiveNextChunk() {
        guard !didFinish else { return }

        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self, !self.didFinish else { return }

            if let data, !data.isEmpty {
                self.buffer.append(data)
                self.scheduleTimeout()
            }

            // Phase 1: Parse HTTP request line & headers once `\r\n\r\n` arrives
            if self.bodyStartIndex == nil {
                if let sepRange = self.buffer.range(of: Self.headerSeparator) {
                    let headerData = self.buffer[self.buffer.startIndex..<sepRange.lowerBound]
                    guard let parsed = Self.parseRequestHeader(headerData) else {
                        self.sendResponse(
                            BridgeHTTPResponse.json(
                                statusCode: 400,
                                statusText: "Bad Request",
                                json: "{\"ok\":false,\"error\":\"Geçersiz HTTP isteği.\"}"
                            )
                        )
                        return
                    }

                    self.parsedMethod = parsed.method
                    self.parsedPath = parsed.path
                    self.parsedHeaders = parsed.headers
                    self.bodyStartIndex = sepRange.upperBound

                    if let rawLen = parsed.headers["content-length"] {
                        guard let len = Int(rawLen.trimmingCharacters(in: .whitespaces)), len >= 0 else {
                            self.sendResponse(
                                BridgeHTTPResponse.json(
                                    statusCode: 400,
                                    statusText: "Bad Request",
                                    json: "{\"ok\":false,\"error\":\"Geçersiz Content-Length başlığı.\"}"
                                )
                            )
                            return
                        }
                        if len > Self.maxBodyBytes {
                            self.sendResponse(
                                BridgeHTTPResponse.json(
                                    statusCode: 413,
                                    statusText: "Payload Too Large",
                                    json: "{\"ok\":false,\"error\":\"Görsel boyutu 25 MB sınırını aşıyor.\"}"
                                )
                            )
                            return
                        }
                        self.expectedBodyLength = len
                    } else {
                        self.expectedBodyLength = 0
                    }

                    // Support clients sending `Expect: 100-continue` before transmitting large image payloads
                    if let expect = parsed.headers["expect"],
                       expect.lowercased().contains("100-continue") {
                        self.connection.send(
                            content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8),
                            completion: .idempotent
                        )
                    }
                } else {
                    if self.buffer.count > Self.maxHeaderBytes {
                        self.sendResponse(
                            BridgeHTTPResponse.json(
                                statusCode: 431,
                                statusText: "Request Header Fields Too Large",
                                json: "{\"ok\":false,\"error\":\"HTTP başlığı çok büyük.\"}"
                            )
                        )
                        return
                    }
                    if isComplete || error != nil {
                        self.finishAndClose()
                        return
                    }
                    self.receiveNextChunk()
                    return
                }
            }

            // Phase 2: Accumulate TCP chunks until ALL `Content-Length` body bytes have arrived
            if let bodyStart = self.bodyStartIndex {
                let receivedBodyBytes = self.buffer.count - bodyStart
                if receivedBodyBytes >= self.expectedBodyLength {
                    let bodyEnd = bodyStart + self.expectedBodyLength
                    let bodyData = Data(self.buffer[bodyStart..<bodyEnd])
                    let req = BridgeHTTPRequest(
                        method: self.parsedMethod ?? "GET",
                        path: self.parsedPath ?? "/",
                        headers: self.parsedHeaders,
                        body: bodyData
                    )
                    // Release raw receive buffer before invoking handler
                    self.buffer.removeAll(keepingCapacity: false)
                    self.requestHandler(req) { [weak self] response in
                        self?.queue.async {
                            self?.sendResponse(response)
                        }
                    }
                    return
                }
            }

            if isComplete || error != nil {
                self.sendResponse(
                    BridgeHTTPResponse.json(
                        statusCode: 400,
                        statusText: "Bad Request",
                        json: "{\"ok\":false,\"error\":\"Görsel aktarımı tamamlanmadan bağlantı kesildi.\"}"
                    )
                )
                return
            }

            self.receiveNextChunk()
        }
    }

    private func sendResponse(_ response: BridgeHTTPResponse) {
        guard !didFinish else { return }
        didFinish = true
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil

        let wireData = response.serialized()
        connection.send(content: wireData, completion: .contentProcessed { [weak self] _ in
            guard let self else { return }
            self.connection.stateUpdateHandler = nil
            self.connection.cancel()
            self.onClose(self.id)
        })
    }

    private func finishAndClose() {
        guard !didFinish else { return }
        didFinish = true
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        connection.stateUpdateHandler = nil
        connection.cancel()
        onClose(id)
    }

    private static func parseRequestHeader(
        _ data: Data
    ) -> (method: String, path: String, headers: [String: String])? {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return nil
        }
        let lines = text.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }

        let method = String(parts[0]).uppercased()
        let path = String(parts[1])

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colonIndex = line.firstIndex(of: ":") else { continue }
            let key = line[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
            if !key.isEmpty {
                headers[key] = value
            }
        }

        return (method, path, headers)
    }
}
