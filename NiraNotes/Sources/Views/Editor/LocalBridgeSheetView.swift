import SwiftUI
import UIKit

/// Sheet/Popover UI for controlling the local Wi-Fi PC Companion server from inside the editor.
struct LocalBridgeSheetView: View {
    @Bindable var bridgeServer: LocalBridgeServer
    let activeTargetLabel: String?
    let onDismiss: () -> Void

    @State private var didCopyURL: Bool = false

    private var bridgeToggleBinding: Binding<Bool> {
        Binding(
            get: { bridgeServer.isRunning || bridgeServer.isStarting },
            set: { shouldEnable in
                if shouldEnable {
                    bridgeServer.start()
                } else {
                    bridgeServer.stop()
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    statusAndToggleCard

                    if let urlString = bridgeServer.serverURLString {
                        connectionURLCard(urlString: urlString)
                    }

                    if let errorMessage = bridgeServer.errorMessage {
                        errorCard(message: errorMessage)
                    }

                    instructionsCard
                }
                .padding(20)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("PC ile Bağlan (Wi-Fi)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tamam") {
                        onDismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                bridgeServer.refreshNetworkAddress()
            }
        }
    }

    // MARK: - Status & Main Toggle Card

    private var statusAndToggleCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            bridgeServer.isRunning
                                ? Color.green.opacity(0.16)
                                : Color.accentColor.opacity(0.14)
                        )
                        .frame(width: 48, height: 48)

                    Image(systemName: bridgeServer.isRunning ? "wifi" : "wifi.slash")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(bridgeServer.isRunning ? Color.green : Color.accentColor)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Yerel Wi-Fi Köprüsü")
                        .font(.headline)

                    HStack(spacing: 6) {
                        if bridgeServer.isStarting {
                            ProgressView()
                                .controlSize(.mini)
                            Text("Başlatılıyor...")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        } else if bridgeServer.isRunning {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 8, height: 8)
                            Text("Aktif • Aynı Wi-Fi'deki PC'den bağlanın")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.green)
                        } else {
                            Circle()
                                .fill(Color.secondary.opacity(0.5))
                                .frame(width: 8, height: 8)
                            Text("Kapalı • Başlatmak için anahtarı açın")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer(minLength: 8)

                Toggle("", isOn: bridgeToggleBinding)
                    .labelsHidden()
                    .tint(.green)
            }

            if let targetLabel = activeTargetLabel, !targetLabel.isEmpty {
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: "doc.viewfinder")
                        .font(.subheadline)
                        .foregroundStyle(Color.accentColor)
                    Text("Hedef Sayfa:")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(targetLabel)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - Active URL & Copy Card

    private func connectionURLCard(urlString: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Bilgisayar Tarayıcısı Adresi", systemImage: "laptopcomputer")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Port \(bridgeServer.port)")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.green.opacity(0.14)))
                    .foregroundStyle(Color.green)
            }

            HStack {
                Spacer(minLength: 0)
                Text(urlString)
                    .font(.title3.monospaced().weight(.bold))
                    .foregroundStyle(Color.primary)
                    .textSelection(.enabled)
                    .multilineTextAlignment(.center)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(uiColor: .tertiarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.green.opacity(0.35), lineWidth: 1)
            )

            Button {
                UIPasteboard.general.string = urlString
                withAnimation(.easeInOut(duration: 0.18)) {
                    didCopyURL = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        didCopyURL = false
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: didCopyURL ? "checkmark.circle.fill" : "doc.on.doc")
                    Text(didCopyURL ? "Adres Kopyalandı ✓" : "Adresi Kopyala")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(didCopyURL ? .green : .accentColor)

            if bridgeServer.receivedImageCount > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "photo.badge.checkmark")
                        .foregroundStyle(.green)
                    Text("Bu oturumda alınan görsel: \(bridgeServer.receivedImageCount)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.top, 2)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - Error Card

    private func errorCard(message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.body)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
            }

            Button {
                bridgeServer.refreshNetworkAddress()
                bridgeServer.start()
            } label: {
                Label("Ağı Yenile ve Tekrar Dene", systemImage: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        )
    }

    // MARK: - Instructions Card

    private var instructionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nasıl Kullanılır?")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            stepRow(
                number: "1",
                text: "Bilgisayarınız ve iPad'inizin aynı Wi-Fi ağına bağlı olduğundan emin olun."
            )
            stepRow(
                number: "2",
                text: "Köprüyü açın ve verilen http:// adresini bilgisayar tarayıcısında açın."
            )
            stepRow(
                number: "3",
                text: "PC'de ekran görüntüsü alın (Win+Shift+S veya Cmd+Shift+4) ve web sayfasında Ctrl+V yapın — görsel anında açık sayfaya eklenir."
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    private func stepRow(number: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.accentColor))

            Text(text)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
