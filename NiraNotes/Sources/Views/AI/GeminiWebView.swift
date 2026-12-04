import Observation
import SwiftUI
import UIKit
import WebKit

@MainActor
@Observable
final class GeminiWebController {
    var canGoBack: Bool = false
    var canGoForward: Bool = false
    var isLoading: Bool = false
    var estimatedProgress: Double = 0
    var currentURLString: String = "https://gemini.google.com"

    @ObservationIgnored fileprivate weak var webView: WKWebView?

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

    func loadHome() {
        guard let url = URL(string: "https://gemini.google.com") else { return }
        webView?.load(URLRequest(url: url))
    }
}

/// Persistent `WKWebView` embedding `https://gemini.google.com` with iPadOS Safari User-Agent
/// (preventing Google `403 disallowed_useragent` errors) and default cookie/session storage.
struct GeminiWebRepresentable: UIViewRepresentable {
    let controller: GeminiWebController

    // Standard iPadOS Desktop Safari User-Agent accepted by Google Sign-In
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

        if let url = URL(string: "https://gemini.google.com") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        controller.webView = uiView
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let controller: GeminiWebController
        private var observations: [NSKeyValueObservation] = []

        init(controller: GeminiWebController) {
            self.controller = controller
            super.init()
        }

        func observe(_ webView: WKWebView) {
            observations = [
                webView.observe(\.canGoBack, options: [.new]) { [weak self] _, change in
                    let value = change.newValue ?? false
                    Task { @MainActor in
                        if let controller = self?.controller, controller.canGoBack != value {
                            controller.canGoBack = value
                        }
                    }
                },
                webView.observe(\.canGoForward, options: [.new]) { [weak self] _, change in
                    let value = change.newValue ?? false
                    Task { @MainActor in
                        if let controller = self?.controller, controller.canGoForward != value {
                            controller.canGoForward = value
                        }
                    }
                },
                webView.observe(\.isLoading, options: [.new]) { [weak self] _, change in
                    let value = change.newValue ?? false
                    Task { @MainActor in
                        if let controller = self?.controller, controller.isLoading != value {
                            controller.isLoading = value
                        }
                    }
                },
                webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, change in
                    let value = change.newValue ?? 0
                    Task { @MainActor in
                        if let controller = self?.controller, abs(controller.estimatedProgress - value) > 0.01 {
                            controller.estimatedProgress = value
                        }
                    }
                },
                webView.observe(\.url, options: [.new]) { [weak self] _, change in
                    if let urlString = change.newValue??.absoluteString {
                        Task { @MainActor in
                            if let controller = self?.controller, controller.currentURLString != urlString {
                                controller.currentURLString = urlString
                            }
                        }
                    }
                }
            ]
        }

        // Load popup/OAuth/target="_blank" links seamlessly inside the same WKWebView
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
    }
}

/// Complete Gemini Web tab view with Back / Forward / Reload navigation and one-tap "Sayfayı Kopyala" clipboard image copy.
struct GeminiWebPaneView: View {
    let activePaneContext: EditorPaneContext?

    @State private var webController = GeminiWebController()
    @State private var isCopyingPage: Bool = false
    @State private var didCopyPage: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            // Web navigation + "Sayfayı Kopyala" toolbar
            HStack(spacing: 6) {
                Button {
                    webController.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 28, height: 28)
                }
                .disabled(!webController.canGoBack)
                .help("Geri")

                Button {
                    webController.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 28, height: 28)
                }
                .disabled(!webController.canGoForward)
                .help("İleri")

                Button {
                    webController.reloadOrStop()
                } label: {
                    Image(systemName: webController.isLoading ? "xmark" : "arrow.clockwise")
                        .frame(width: 28, height: 28)
                }
                .help(webController.isLoading ? "Durdur" : "Yenile")

                Spacer(minLength: 4)

                Button {
                    copyActivePageImage()
                } label: {
                    HStack(spacing: 5) {
                        if isCopyingPage {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: didCopyPage ? "checkmark.circle.fill" : "doc.on.clipboard")
                        }
                        Text(didCopyPage ? "Kopyalandı!" : "Sayfayı Kopyala")
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(didCopyPage ? Color.green : Color.accentColor)
                    )
                    .foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)
                .disabled(isCopyingPage || activePaneContext == nil)
                .help("Aktif sayfayı (PDF + çizimler) görsel olarak panoya kopyala")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(uiColor: .secondarySystemGroupedBackground))

            if webController.isLoading {
                ProgressView(value: webController.estimatedProgress)
                    .progressViewStyle(.linear)
                    .tint(Color.accentColor)
            } else {
                Divider()
            }

            if didCopyPage {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(Color.green)
                    Text("Sayfa görseli panoya kopyalandı — Gemini mesaj kutusuna yapıştırabilirsiniz.")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.primary)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.green.opacity(0.12))
                .transition(.opacity)
            }

            GeminiWebRepresentable(controller: webController)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func copyActivePageImage() {
        guard !isCopyingPage, let context = activePaneContext else { return }
        isCopyingPage = true

        Task {
            if let image = await context.renderFullPage() {
                UIPasteboard.general.image = image
                isCopyingPage = false
                withAnimation(.easeInOut(duration: 0.18)) {
                    didCopyPage = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        didCopyPage = false
                    }
                }
            } else {
                isCopyingPage = false
            }
        }
    }
}
