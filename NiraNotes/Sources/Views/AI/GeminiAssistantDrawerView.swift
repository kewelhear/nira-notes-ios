import SwiftUI
import UIKit

enum GeminiDrawerTab: String, CaseIterable, Identifiable {
    case web = "Gemini Web"
    case api = "API Asistanı"

    var id: String { rawValue }
}

struct GeminiAssistantDrawerView: View {
    @Bindable var aiSettings: AISettingsStore
    let activePaneContext: EditorPaneContext?
    let onOpenSettings: () -> Void
    let onClose: () -> Void

    @State private var selectedTab: GeminiDrawerTab = .web

    @State private var messages: [AIChatMessage] = []
    @State private var inputText: String = ""
    @State private var includeCurrentPage: Bool = true
    @State private var isGenerating: Bool = false
    @State private var errorMessage: String?
    @State private var copiedMessageID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            // Two-tab segmented switcher: "Gemini Web" (default) vs "API Asistanı"
            Picker("Gemini Modu", selection: $selectedTab) {
                ForEach(GeminiDrawerTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)

            Divider()

            // Keep GeminiWebPaneView alive in ZStack so switching tabs preserves the web login & conversation
            ZStack {
                GeminiWebPaneView(activePaneContext: activePaneContext)
                    .opacity(selectedTab == .web ? 1 : 0)
                    .allowsHitTesting(selectedTab == .web)

                if selectedTab == .api {
                    apiAssistantContent
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(uiColor: .systemBackground))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Color(uiColor: .separator).opacity(0.5))
                .frame(width: 1)
        }
        .shadow(color: .black.opacity(0.14), radius: 14, x: -4, y: 0)
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.headline)
                .foregroundStyle(Color.accentColor)

            VStack(alignment: .leading, spacing: 1) {
                Text("Gemini AI")
                    .font(.subheadline.weight(.bold))
                Text(selectedTab == .web ? "gemini.google.com" : aiSettings.effectiveModelName)
                    .font(.caption2.monospaced())
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if selectedTab == .api && !messages.isEmpty {
                Button {
                    messages.removeAll()
                    errorMessage = nil
                } label: {
                    Image(systemName: "trash")
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                }
                .buttonStyle(.plain)
                .help("Sohbeti Temizle")
            }

            Button {
                onOpenSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
            .buttonStyle(.plain)
            .help("Gemini AI Ayarları")

            Button {
                onClose()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Color.secondary)
            }
            .buttonStyle(.plain)
            .help("AI Panelini Kapat")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: - API Assistant Tab

    @ViewBuilder
    private var apiAssistantContent: some View {
        VStack(spacing: 0) {
            if !aiSettings.hasAPIKey {
                missingAPIKeyView
            } else {
                contextAndQuickActionsBar

                Divider()

                chatScrollArea

                if let errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.red)
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(Color.red)
                            .lineLimit(3)
                        Spacer()
                        Button {
                            self.errorMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.red.opacity(0.08))
                }

                Divider()

                composerBar
            }
        }
    }

    // MARK: - Page Context Toggle + Quick Actions

    private var contextAndQuickActionsBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Toggle(isOn: $includeCurrentPage) {
                    HStack(spacing: 6) {
                        Image(systemName: includeCurrentPage ? "eye.fill" : "eye.slash")
                            .font(.caption)
                            .foregroundStyle(includeCurrentPage ? Color.accentColor : Color.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Mevcut Sayfayı Gönder")
                                .font(.caption.weight(.semibold))
                            if let context = activePaneContext {
                                Text(context.pageLabel)
                                    .font(.caption2)
                                    .foregroundStyle(Color.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AIQuickAction.allCases) { action in
                        Button {
                            triggerQuickAction(action)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: action.systemImage)
                                    .font(.caption)
                                Text(action.shortTitle)
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(Color.accentColor.opacity(0.12))
                            )
                            .foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.plain)
                        .disabled(isGenerating || activePaneContext == nil)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
    }

    // MARK: - Chat History

    private var chatScrollArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if messages.isEmpty {
                    emptyWelcomeCards
                } else {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(messages) { message in
                            messageBubble(for: message)
                                .id(message.id)
                        }

                        if isGenerating {
                            HStack(spacing: 10) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Gemini sayfayı inceliyor...")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(Color.secondary)
                            }
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
                            )
                            .id("loadingIndicator")
                        }
                    }
                    .padding(14)
                }
            }
            .onChange(of: messages.count) { _, _ in
                if let lastID = messages.last?.id {
                    withAnimation {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
            .onChange(of: isGenerating) { _, generating in
                if generating {
                    withAnimation {
                        proxy.scrollTo("loadingIndicator", anchor: .bottom)
                    }
                }
            }
        }
    }

    private var emptyWelcomeCards: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Label("API Çalışma Asistanı Hazır", systemImage: "sparkles")
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)
                Text("Mevcut PDF sayfanızı veya el yazısı defter sayfanızı tek dokunuşla Gemini API'ye gönderip özetletebilir, OCR yapabilir ya da soruları adım adım çözdürebilirsiniz.")
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            )

            VStack(spacing: 8) {
                ForEach(AIQuickAction.allCases) { action in
                    Button {
                        triggerQuickAction(action)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: action.systemImage)
                                .font(.body)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 26)
                            Text(action.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Color.primary)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color(uiColor: .secondarySystemGroupedBackground))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isGenerating || activePaneContext == nil)
                }
            }
        }
        .padding(14)
    }

    @ViewBuilder
    private func messageBubble(for message: AIChatMessage) -> some View {
        if message.role == .user {
            VStack(alignment: .trailing, spacing: 6) {
                if let image = message.attachedImage {
                    HStack(spacing: 8) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 36, height: 46)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(.white.opacity(0.4), lineWidth: 1)
                            )
                        if let label = message.attachedPageLabel {
                            Text(label)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Color.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                Text(message.text)
                    .font(.subheadline)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.accentColor)
                    )
                    .foregroundStyle(Color.white)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Text("Gemini")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.secondary)
                    Spacer()

                    Button {
                        UIPasteboard.general.string = message.text
                        copiedMessageID = message.id
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                            if copiedMessageID == message.id {
                                copiedMessageID = nil
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: copiedMessageID == message.id ? "checkmark" : "doc.on.doc")
                            Text(copiedMessageID == message.id ? "Kopyalandı" : "Kopyala")
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(copiedMessageID == message.id ? Color.green : Color.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
                    }
                    .buttonStyle(.plain)
                }

                MarkdownMessageView(markdown: message.text)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            )
        }
    }

    // MARK: - Composer Bar

    private var composerBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Sayfa hakkında soru sorun...", text: $inputText, axis: .vertical)
                .lineLimit(1...4)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemGroupedBackground))
                )

            Button {
                sendCurrentInput()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(canSend ? Color.accentColor : Color.secondary.opacity(0.4))
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
        }
        .padding(12)
        .background(.bar)
    }

    private var canSend: Bool {
        !isGenerating && !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Missing API Key State

    private var missingAPIKeyView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "key.fill")
                .font(.system(size: 40))
                .foregroundStyle(Color.orange)
            Text("Gemini API Anahtarı Gerekli")
                .font(.headline)
            Text("API Asistanı sekmesini kullanmak için Ayarlar ekranından API anahtarınızı girebilirsiniz. API anahtarı olmadan doğrudan \"Gemini Web\" sekmesinden Google hesabınızla devam edebilirsiniz.")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)

            HStack(spacing: 10) {
                Button {
                    selectedTab = .web
                } label: {
                    Text("Gemini Web'e Geç")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.bordered)

                Button {
                    onOpenSettings()
                } label: {
                    Label("AI Ayarlarını Aç", systemImage: "gearshape.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
            }
            Spacer()
        }
        .padding(20)
    }

    // MARK: - Sending Logic

    private func triggerQuickAction(_ action: AIQuickAction) {
        sendPrompt(displayText: action.title, actualPrompt: action.prompt, forceAttachPage: true)
    }

    private func sendCurrentInput() {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        inputText = ""
        sendPrompt(displayText: trimmed, actualPrompt: trimmed, forceAttachPage: includeCurrentPage)
    }

    private func sendPrompt(displayText: String, actualPrompt: String, forceAttachPage: Bool) {
        guard !isGenerating else { return }
        let apiKey = aiSettings.loadAPIKey()
        guard !apiKey.isEmpty else {
            onOpenSettings()
            return
        }

        errorMessage = nil
        isGenerating = true
        let model = aiSettings.effectiveModelName
        let priorHistory = messages

        Task {
            var pageImage: UIImage?
            var pageLabel: String?

            if forceAttachPage, let context = activePaneContext {
                pageLabel = context.pageLabel
                pageImage = await context.renderFullPage()
            }

            let userMessage = AIChatMessage(
                role: .user,
                text: displayText,
                attachedImage: pageImage,
                attachedPageLabel: pageLabel
            )
            messages.append(userMessage)

            do {
                let responseText = try await GeminiClient.sendChat(
                    history: priorHistory,
                    userPrompt: actualPrompt,
                    attachedImage: pageImage,
                    apiKey: apiKey,
                    model: model
                )
                messages.append(AIChatMessage(role: .model, text: responseText))
                isGenerating = false
            } catch {
                errorMessage = error.localizedDescription
                isGenerating = false
            }
        }
    }
}
