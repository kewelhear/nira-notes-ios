import Foundation
import UIKit

enum GeminiClientError: LocalizedError {
    case missingAPIKey
    case invalidEndpoint
    case imageEncodingFailed
    case httpError(statusCode: Int, message: String)
    case emptyResponse
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Gemini API anahtarı bulunamadı. Lütfen Ayarlar ekranından anahtarınızı girin."
        case .invalidEndpoint:
            return "Geçersiz Gemini model adı veya uç nokta."
        case .imageEncodingFailed:
            return "Sayfa görüntüsü JPEG olarak hazırlanamadı."
        case .httpError(let statusCode, let message):
            if statusCode == 400 || statusCode == 401 || statusCode == 403 {
                return "API kimlik doğrulama veya istek hatası (\(statusCode)): \(message)"
            } else if statusCode == 404 {
                return "Model bulunamadı (\(statusCode)): \(message)"
            } else if statusCode == 429 {
                return "İstek limiti aşıldı (\(statusCode)). Lütfen biraz bekleyip tekrar deneyin."
            }
            return "Gemini sunucu hatası (\(statusCode)): \(message)"
        case .emptyResponse:
            return "Gemini boş bir yanıt döndürdü."
        case .networkError(let details):
            return "Ağ bağlantısı hatası: \(details)"
        }
    }
}

enum GeminiClient {
    // MARK: - REST Request / Response Codable Models

    private struct GenerateContentRequest: Encodable {
        let systemInstruction: ContentPayload?
        let contents: [ContentPayload]
        let generationConfig: GenerationConfig?
    }

    private struct ContentPayload: Encodable {
        let role: String?
        let parts: [PartPayload]
    }

    private struct PartPayload: Encodable {
        let text: String?
        let inlineData: InlineDataPayload?
    }

    private struct InlineDataPayload: Encodable {
        let mimeType: String
        let data: String
    }

    private struct GenerationConfig: Encodable {
        let temperature: Double?
        let maxOutputTokens: Int?
    }

    private struct APIErrorPayload: Decodable {
        let code: Int?
        let message: String?
        let status: String?
    }

    private struct GenerateContentResponse: Decodable {
        struct Candidate: Decodable {
            struct Content: Decodable {
                struct Part: Decodable {
                    let text: String?
                }
                let parts: [Part]?
            }
            let content: Content?
            let finishReason: String?
        }

        let candidates: [Candidate]?
        let error: APIErrorPayload?
    }

    private struct ModelsListResponse: Decodable {
        struct RawModel: Decodable {
            let name: String
            let version: String?
            let displayName: String?
            let description: String?
            let supportedGenerationMethods: [String]?
        }

        let models: [RawModel]?
        let error: APIErrorPayload?
    }

    // MARK: - Dynamic Model Discovery

    /// Fetches available Gemini models from `/v1beta/models`, filtering for `gemini` models supporting `generateContent`,
    /// stripped of the `models/` prefix and sorted with newest versions first.
    static func fetchAvailableModels(apiKey: String) async throws -> [GeminiModelInfo] {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiClientError.missingAPIKey
        }

        var components = URLComponents(string: "https://generativelanguage.googleapis.com/v1beta/models")
        components?.queryItems = [
            URLQueryItem(name: "key", value: trimmedKey),
            URLQueryItem(name: "pageSize", value: "200")
        ]

        guard let url = components?.url else {
            throw GeminiClientError.invalidEndpoint
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "GET"
        urlRequest.timeoutInterval = 30

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: urlRequest)
        } catch {
            throw GeminiClientError.networkError(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw GeminiClientError.networkError("Geçersiz sunucu yanıtı.")
        }

        let decoded = try? JSONDecoder().decode(ModelsListResponse.self, from: data)

        guard (200...299).contains(httpResponse.statusCode) else {
            let serverMessage = decoded?.error?.message
                ?? String(data: data, encoding: .utf8)
                ?? HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
            throw GeminiClientError.httpError(statusCode: httpResponse.statusCode, message: serverMessage)
        }

        let rawModels = decoded?.models ?? []
        var seenIDs = Set<String>()
        var filtered: [GeminiModelInfo] = []

        for raw in rawModels {
            let methods = raw.supportedGenerationMethods ?? []
            guard methods.contains("generateContent") else { continue }

            let cleanID = raw.name.hasPrefix("models/")
                ? String(raw.name.dropFirst("models/".count))
                : raw.name
            guard cleanID.localizedCaseInsensitiveContains("gemini") else { continue }
            guard seenIDs.insert(cleanID).inserted else { continue }

            let display = raw.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalDisplayName = (display?.isEmpty == false) ? display! : cleanID

            filtered.append(
                GeminiModelInfo(
                    id: cleanID,
                    displayName: finalDisplayName,
                    version: raw.version,
                    description: raw.description
                )
            )
        }

        return filtered.sorted(by: isNewerModel)
    }

    // MARK: - Public Generation API

    static func testConnection(apiKey: String, model: String) async throws -> String {
        let requestBody = GenerateContentRequest(
            systemInstruction: nil,
            contents: [
                ContentPayload(
                    role: "user",
                    parts: [
                        PartPayload(
                            text: "Bağlantı testi: yalnızca 'Bağlantı başarılı' yaz.",
                            inlineData: nil
                        )
                    ]
                )
            ],
            generationConfig: GenerationConfig(temperature: 0.0, maxOutputTokens: 32)
        )
        return try await execute(requestBody: requestBody, apiKey: apiKey, model: model)
    }

    static func sendChat(
        history: [AIChatMessage],
        userPrompt: String,
        attachedImage: UIImage?,
        apiKey: String,
        model: String
    ) async throws -> String {
        let systemPrompt = """
        Sen Nira Notes içinde çalışan, iPad üzerinde ders çalışan ve not alan kullanıcılara yardımcı olan uzman bir akademik yapay zeka asistanısın.
        Kullanıcı PDF sayfaları veya el yazısı defter sayfalarının görsellerini paylaşabilir.
        Yanıtlarını okunaklı Markdown formatında (başlıklar, maddeler, kalın vurgular) ve aksi belirtilmedikçe Türkçe ver.
        """

        var contents: [ContentPayload] = []

        for msg in history.suffix(10) {
            let role = msg.role == .user ? "user" : "model"
            contents.append(
                ContentPayload(
                    role: role,
                    parts: [PartPayload(text: msg.text, inlineData: nil)]
                )
            )
        }

        var currentParts: [PartPayload] = []
        if let image = attachedImage {
            guard let jpegBase64 = encodeImageAsBase64JPEG(image, maxDimension: 2048, quality: 0.84) else {
                throw GeminiClientError.imageEncodingFailed
            }
            currentParts.append(
                PartPayload(
                    text: nil,
                    inlineData: InlineDataPayload(mimeType: "image/jpeg", data: jpegBase64)
                )
            )
        }
        currentParts.append(PartPayload(text: userPrompt, inlineData: nil))

        contents.append(ContentPayload(role: "user", parts: currentParts))

        let requestBody = GenerateContentRequest(
            systemInstruction: ContentPayload(
                role: nil,
                parts: [PartPayload(text: systemPrompt, inlineData: nil)]
            ),
            contents: contents,
            generationConfig: GenerationConfig(temperature: 0.4, maxOutputTokens: 4096)
        )

        return try await execute(requestBody: requestBody, apiKey: apiKey, model: model)
    }

    static func translateImage(
        _ image: UIImage,
        targetLanguage: TranslationLanguage,
        isFullPage: Bool,
        apiKey: String,
        model: String
    ) async throws -> String {
        guard let jpegBase64 = encodeImageAsBase64JPEG(image, maxDimension: 2200, quality: 0.86) else {
            throw GeminiClientError.imageEncodingFailed
        }

        let scopeText = isFullPage
            ? "Bu tam sayfadaki tüm metin ve el yazısı notları"
            : "Bu seçili görsel bölgesindeki metni"

        let prompt = """
        \(scopeText) anlam bütünlüğünü, akademik ve teknik terminolojiyi koruyarak doğrudan \(targetLanguage.promptLanguageName) diline çevir.
        Kurallar:
        - Matematiksel formülleri, sembolleri, değişkenleri ve teknik terimleri bozmadan koru; gerekirse kritik teknik terimin orijinalini parantez içinde bırak.
        - Gereksiz giriş veya açıklama cümlesi ekleme; yalnızca temiz, akıcı ve okunaklı Markdown formatında çeviriyi ver.
        - Görselde okunabilir metin yoksa bunu tek cümleyle belirt.
        """

        let requestBody = GenerateContentRequest(
            systemInstruction: ContentPayload(
                role: nil,
                parts: [
                    PartPayload(
                        text: "Sen akademik, bilimsel ve teknik belgelerde uzman, hatasız bir çevirmensin.",
                        inlineData: nil
                    )
                ]
            ),
            contents: [
                ContentPayload(
                    role: "user",
                    parts: [
                        PartPayload(
                            text: nil,
                            inlineData: InlineDataPayload(mimeType: "image/jpeg", data: jpegBase64)
                        ),
                        PartPayload(text: prompt, inlineData: nil)
                    ]
                )
            ],
            generationConfig: GenerationConfig(temperature: 0.2, maxOutputTokens: 4096)
        )

        return try await execute(requestBody: requestBody, apiKey: apiKey, model: model)
    }

    // MARK: - Networking Core

    private static func execute(
        requestBody: GenerateContentRequest,
        apiKey: String,
        model: String
    ) async throws -> String {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiClientError.missingAPIKey
        }

        let rawModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = rawModel.hasPrefix("models/")
            ? String(rawModel.dropFirst("models/".count))
            : rawModel

        guard !cleanModel.isEmpty,
              let encodedModel = cleanModel.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(encodedModel):generateContent") else {
            throw GeminiClientError.invalidEndpoint
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 90
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(trimmedKey, forHTTPHeaderField: "x-goog-api-key")
        urlRequest.httpBody = try JSONEncoder().encode(requestBody)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: urlRequest)
        } catch {
            throw GeminiClientError.networkError(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw GeminiClientError.networkError("Geçersiz sunucu yanıtı.")
        }

        let decoded = try? JSONDecoder().decode(GenerateContentResponse.self, from: data)

        guard (200...299).contains(httpResponse.statusCode) else {
            let serverMessage = decoded?.error?.message
                ?? String(data: data, encoding: .utf8)
                ?? HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
            throw GeminiClientError.httpError(statusCode: httpResponse.statusCode, message: serverMessage)
        }

        let combinedText = decoded?.candidates?
            .first?
            .content?
            .parts?
            .compactMap(\.text)
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let text = combinedText, !text.isEmpty else {
            throw GeminiClientError.emptyResponse
        }

        return text
    }

    // MARK: - Model Sorting (Newest Versions First)

    private static func isNewerModel(_ lhs: GeminiModelInfo, _ rhs: GeminiModelInfo) -> Bool {
        let lhsRank = modelSortRank(lhs.id)
        let rhsRank = modelSortRank(rhs.id)

        if lhsRank.major != rhsRank.major { return lhsRank.major > rhsRank.major }
        if lhsRank.minor != rhsRank.minor { return lhsRank.minor > rhsRank.minor }
        if lhsRank.isLatestAlias != rhsRank.isLatestAlias { return lhsRank.isLatestAlias && !rhsRank.isLatestAlias }
        if lhsRank.stabilityTier != rhsRank.stabilityTier { return lhsRank.stabilityTier > rhsRank.stabilityTier }
        if lhsRank.familyTier != rhsRank.familyTier { return lhsRank.familyTier > rhsRank.familyTier }
        return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
    }

    private struct ModelSortRank {
        let major: Int
        let minor: Int
        let isLatestAlias: Bool
        let stabilityTier: Int
        let familyTier: Int
    }

    private static func modelSortRank(_ id: String) -> ModelSortRank {
        let lower = id.lowercased()
        let isLatest = lower.hasSuffix("-latest") || lower == "gemini-flash-latest" || lower == "gemini-pro-latest"

        // Extract version number like "2.5", "2.0", "3.0", "1.5" from tokens
        var major = 0
        var minor = 0
        let tokens = lower.split(separator: "-")
        for token in tokens {
            let parts = token.split(separator: ".")
            if parts.count == 2, let m = Int(parts[0]), let n = Int(parts[1]) {
                major = m
                minor = n
                break
            } else if parts.count == 1, let m = Int(parts[0]), m >= 1 && m <= 20 {
                major = m
                minor = 0
                break
            }
        }

        // Keep floating "-latest" aliases (e.g. gemini-flash-latest) right at the top
        if major == 0 && isLatest {
            major = 999
        }

        let stabilityTier: Int
        if lower.contains("exp") || lower.contains("preview") || lower.contains("thinking") {
            stabilityTier = 1
        } else {
            stabilityTier = 2
        }

        let familyTier: Int
        if lower.contains("flash") && !lower.contains("lite") {
            familyTier = 3
        } else if lower.contains("pro") {
            familyTier = 2
        } else {
            familyTier = 1
        }

        return ModelSortRank(
            major: major,
            minor: minor,
            isLatestAlias: isLatest,
            stabilityTier: stabilityTier,
            familyTier: familyTier
        )
    }

    // MARK: - Image Preparation

    private static func encodeImageAsBase64JPEG(
        _ image: UIImage,
        maxDimension: CGFloat,
        quality: CGFloat
    ) -> String? {
        let prepared = resizeIfNeeded(image, maxDimension: maxDimension)
        guard let data = prepared.jpegData(compressionQuality: quality) else {
            return nil
        }
        return data.base64EncodedString()
    }

    private static func resizeIfNeeded(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        let longest = max(pixelWidth, pixelHeight)
        guard longest > maxDimension, longest > 0 else {
            return image
        }

        let ratio = maxDimension / longest
        let targetSize = CGSize(
            width: max(1, (pixelWidth * ratio).rounded()),
            height: max(1, (pixelHeight * ratio).rounded())
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: targetSize))
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}
