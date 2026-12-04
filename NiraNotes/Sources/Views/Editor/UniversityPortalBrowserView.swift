import Observation
import SwiftUI
import UIKit
import WebKit

@MainActor
@Observable
final class PortalWebController {
    var canGoBack: Bool = false
    var canGoForward: Bool = false
    var isLoading: Bool = false
    var estimatedProgress: Double = 0
    var currentURLString: String = ""
    var pageTitle: String = "Üniversite Portalı"
    var downloadedPDFURL: URL?
    var downloadedPDFName: String?
    var statusMessage: String?

    @ObservationIgnored fileprivate weak var webView: WKWebView?

    func navigate(to rawInput: String) {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let targetURL: URL?
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            targetURL = URL(string: trimmed)
        } else if trimmed.contains(".") && !trimmed.contains(" ") {
            targetURL = URL(string: "https://" + trimmed)
        } else {
            let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
            targetURL = URL(string: "https://www.google.com/search?q=\(encoded)")
        }

        if let url = targetURL {
            webView?.load(URLRequest(url: url))
        }
    }

    func goBack() {
        webView?.goBack()
    }

    func goForward() {
        webView?.goForward()
    }

    func reloadOrStop() {
        guard let webView else { return }
        if webView.isLoading {
            webView.stopLoading()
        } else {
            webView.reload()
        }
    }
}

/// Persistent `WKWebView` with Safari User-Agent, persistent login sessions (`WKWebsiteDataStore.default()`),
/// and automatic `.pdf` download capture via `WKDownloadDelegate`.
private struct PortalWebRepresentable: UIViewRepresentable {
    let initialURLString: String
    let controller: PortalWebController

    private static let safariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = Self.safariUserAgent
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator

        controller.webView = webView
        context.coordinator.observe(webView)

        if let url = URL(string: initialURLString) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        controller.webView = uiView
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
        let controller: PortalWebController
        private var observations: [NSKeyValueObservation] = []
        private var activeDownloadDestinations: [ObjectIdentifier: URL] = [:]

        init(controller: PortalWebController) {
            self.controller = controller
            super.init()
        }

        func observe(_ webView: WKWebView) {
            observations = [
                webView.observe(\.canGoBack, options: [.new]) { [weak self] _, change in
                    let v = change.newValue ?? false
                    Task { @MainActor in
                        if let c = self?.controller, c.canGoBack != v { c.canGoBack = v }
                    }
                },
                webView.observe(\.canGoForward, options: [.new]) { [weak self] _, change in
                    let v = change.newValue ?? false
                    Task { @MainActor in
                        if let c = self?.controller, c.canGoForward != v { c.canGoForward = v }
                    }
                },
                webView.observe(\.isLoading, options: [.new]) { [weak self] _, change in
                    let v = change.newValue ?? false
                    Task { @MainActor in
                        if let c = self?.controller, c.isLoading != v { c.isLoading = v }
                    }
                },
                webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, change in
                    let v = change.newValue ?? 0
                    Task { @MainActor in
                        if let c = self?.controller, abs(c.estimatedProgress - v) > 0.01 {
                            c.estimatedProgress = v
                        }
                    }
                },
                webView.observe(\.url, options: [.new]) { [weak self] _, change in
                    if let urlString = change.newValue??.absoluteString {
                        Task { @MainActor in
                            if let c = self?.controller, c.currentURLString != urlString {
                                c.currentURLString = urlString
                            }
                        }
                    }
                },
                webView.observe(\.title, options: [.new]) { [weak self] _, change in
                    if let title = change.newValue??.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                        Task { @MainActor in
                            if let c = self?.controller, c.pageTitle != title {
                                c.pageTitle = title
                            }
                        }
                    }
                }
            ]
        }

        // Open target="_blank" links seamlessly inside the same tab
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }

        // Intercept PDF downloads automatically so students can save lecture PDFs straight into Nira Notes
        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
        ) {
            let mime = navigationResponse.response.mimeType?.lowercased() ?? ""
            let isPDF = mime == "application/pdf"
                || (navigationResponse.response.url?.pathExtension.lowercased() == "pdf")

            if isPDF || !navigationResponse.canShowMIMEType {
                decisionHandler(.download)
            } else {
                decisionHandler(.allow)
            }
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
            controller.statusMessage = "PDF indiriliyor..."
        }

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            download.delegate = self
            controller.statusMessage = "PDF indiriliyor..."
        }

        // MARK: - WKDownloadDelegate

        nonisolated func download(
            _ download: WKDownload,
            decideDestinationUsing response: URLResponse,
            suggestedFilename: String,
            completionHandler: @escaping (URL?) -> Void
        ) {
            let downloadsDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("NiraPortalDownloads", isDirectory: true)
            try? FileManager.default.createDirectory(at: downloadsDir, withIntermediateDirectories: true)

            var cleanName = suggestedFilename.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleanName.isEmpty {
                cleanName = "Ders_Notu.pdf"
            }
            if !cleanName.lowercased().hasSuffix(".pdf") {
                cleanName += ".pdf"
            }

            let destination = downloadsDir.appendingPathComponent("\(UUID().uuidString)_\(cleanName)")
            Task { @MainActor in
                self.activeDownloadDestinations[ObjectIdentifier(download)] = destination
            }
            completionHandler(destination)
        }

        nonisolated func downloadDidFinish(_ download: WKDownload) {
            let key = ObjectIdentifier(download)
            Task { @MainActor in
                if let url = self.activeDownloadDestinations.removeValue(forKey: key) {
                    let displayName = url.lastPathComponent
                        .components(separatedBy: "_")
                        .dropFirst()
                        .joined(separator: "_")
                    self.controller.downloadedPDFURL = url
                    self.controller.downloadedPDFName = displayName.isEmpty ? "Ders_Notu.pdf" : displayName
                    self.controller.statusMessage = nil
                }
            }
        }

        nonisolated func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            let key = ObjectIdentifier(download)
            Task { @MainActor in
                self.activeDownloadDestinations.removeValue(forKey: key)
                self.controller.statusMessage = "İndirme hatası: \(error.localizedDescription)"
            }
        }
    }
}

/// Embedded Mini University Portal Browser panel allowing students to browse their university LMS/OBS,
/// keep persistent login sessions, save custom portal bookmarks, and import downloaded PDFs straight into Nira Notes.
struct UniversityPortalBrowserView: View {
    @Bindable var appSettings: AppSettingsStore
    @Bindable var store: LibraryStore
    let onImportedPDF: (NoteDocument) -> Void
    let onClose: () -> Void

    @State private var controller = PortalWebController()
    @State private var addressText: String = ""
    @State private var showAddBookmarkAlert: Bool = false
    @State private var newBookmarkTitle: String = ""
    @State private var newBookmarkURL: String = ""
    @State private var isImportingDownload: Bool = false
    @State private var importSuccessBanner: String?

    private var initialURLString: String {
        appSettings.portalBookmarks.first?.urlString ?? "https://scholar.google.com"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Header
            HStack(spacing: 10) {
                Image(systemName: "graduationcap.fill")
                    .foregroundStyle(Color.accentColor)
                Text("Mini Tarayıcı • Üniversite Portalı")
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)

                Spacer()

                Button {
                    newBookmarkTitle = controller.pageTitle
                    newBookmarkURL = controller.currentURLString.isEmpty ? addressText : controller.currentURLString
                    showAddBookmarkAlert = true
                } label: {
                    Image(systemName: "star.badge.plus")
                        .font(.body)
                }
                .buttonStyle(.plain)
                .help("Özel Portal Yer İmi Ekle")

                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.bar)

            Divider()

            // Navigation & Address Bar
            HStack(spacing: 8) {
                Button {
                    controller.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!controller.canGoBack)

                Button {
                    controller.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!controller.canGoForward)

                Button {
                    controller.reloadOrStop()
                } label: {
                    Image(systemName: controller.isLoading ? "xmark" : "arrow.clockwise")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                TextField("Portal URL veya arama...", text: $addressText)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .font(.subheadline)
                    .onSubmit {
                        controller.navigate(to: addressText)
                    }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(uiColor: .secondarySystemGroupedBackground))

            // Quick Bookmarks Strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(appSettings.portalBookmarks) { bookmark in
                        Button {
                            addressText = bookmark.urlString
                            controller.navigate(to: bookmark.urlString)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: bookmark.systemImage)
                                    .font(.caption2)
                                Text(bookmark.title)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule()
                                    .fill(Color(uiColor: .tertiarySystemFill))
                            )
                            .foregroundStyle(Color.primary)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                appSettings.removePortalBookmark(id: bookmark.id)
                            } label: {
                                Label("Yer İmini Sil", systemImage: "trash")
                            }
                        }
                    }

                    Button {
                        newBookmarkTitle = ""
                        newBookmarkURL = "https://"
                        showAddBookmarkAlert = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                            Text("Portal Ekle")
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(Color.accentColor.opacity(0.14))
                        )
                        .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground))

            if controller.isLoading {
                ProgressView(value: max(controller.estimatedProgress, 0.08))
                    .progressViewStyle(.linear)
                    .tint(Color.accentColor)
            } else {
                Divider()
            }

            // Downloaded PDF Import Banner
            if let pdfURL = controller.downloadedPDFURL {
                HStack(spacing: 10) {
                    Image(systemName: "doc.richtext.fill")
                        .foregroundStyle(Color.red)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("PDF İndirildi")
                            .font(.caption.weight(.bold))
                        Text(controller.downloadedPDFName ?? pdfURL.lastPathComponent)
                            .font(.caption2)
                            .foregroundStyle(Color.secondary)
                            .lineLimit(1)
                    }
                    Spacer()

                    if isImportingDownload {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button("Kütüphaneye Aktar") {
                            importDownloadedPDF(from: pdfURL)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }

                    Button {
                        controller.downloadedPDFURL = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.accentColor.opacity(0.10))
                Divider()
            } else if let status = controller.statusMessage ?? importSuccessBanner {
                HStack(spacing: 8) {
                    Image(systemName: importSuccessBanner != nil ? "checkmark.circle.fill" : "arrow.down.circle")
                        .foregroundStyle(importSuccessBanner != nil ? Color.green : Color.accentColor)
                    Text(status)
                        .font(.caption.weight(.medium))
                        .lineLimit(2)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(uiColor: .tertiarySystemBackground))
                Divider()
            }

            // Live Persistent WKWebView
            PortalWebRepresentable(
                initialURLString: initialURLString,
                controller: controller
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(uiColor: .systemBackground))
        .overlay(alignment: .leading) {
            Divider()
        }
        .shadow(color: Color.black.opacity(0.18), radius: 16, x: -4, y: 0)
        .onChange(of: controller.currentURLString) { _, newURL in
            if !newURL.isEmpty {
                addressText = newURL
            }
        }
        .onAppear {
            if addressText.isEmpty {
                addressText = initialURLString
            }
        }
        .alert("Özel Portal Yer İmi Ekle", isPresented: $showAddBookmarkAlert) {
            TextField("Başlık (Örn: İTÜ Ninova / OBS)", text: $newBookmarkTitle)
            TextField("URL (https://...)", text: $newBookmarkURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Kaydet") {
                appSettings.addPortalBookmark(title: newBookmarkTitle, urlString: newBookmarkURL)
            }
            Button("Vazgeç", role: .cancel) {}
        }
    }

    private func importDownloadedPDF(from url: URL) {
        isImportingDownload = true
        Task {
            do {
                let imported = try await store.importPDFAsync(from: url, into: nil)
                isImportingDownload = false
                controller.downloadedPDFURL = nil
                importSuccessBanner = "\"\(imported.title)\" Nira Notes kütüphanesine aktarıldı."
                onImportedPDF(imported)
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                    importSuccessBanner = nil
                }
            } catch {
                isImportingDownload = false
                controller.statusMessage = "PDF aktarılamadı: \(error.localizedDescription)"
            }
        }
    }
}
