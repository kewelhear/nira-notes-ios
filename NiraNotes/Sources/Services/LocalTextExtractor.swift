import Foundation
import NaturalLanguage
import PDFKit
import UIKit
import Vision

struct RecognizedTextBlock: Identifiable, Hashable, Sendable {
    let id: UUID
    let text: String
    /// Normalized rect in top-left origin [0...1] matching SwiftUI / UIKit page coordinates.
    let normalizedRect: CGRect

    init(id: UUID = UUID(), text: String, normalizedRect: CGRect) {
        self.id = id
        self.text = text
        self.normalizedRect = normalizedRect
    }
}

struct PositionedPageText: Sendable {
    let blocks: [RecognizedTextBlock]
    let detectedLanguageCode: String?
}

/// On-device text extraction engine using `PDFPage.string` and Apple `Vision` (`VNRecognizeTextRequest`).
/// Works completely offline without any API key or network call.
enum LocalTextExtractor {
    /// Extracts positioned text blocks (with top-left normalized bounding boxes) from a PDF page for in-place overlay translation.
    @MainActor
    static func extractPositionedBlocksForPDF(
        document: NoteDocument,
        pageIndex: Int,
        store: LibraryStore
    ) async -> PositionedPageText? {
        guard let pageImage = await PageSnapshotRenderer.renderPDFPage(
            document: document,
            pageIndex: pageIndex,
            store: store,
            scale: 2.0
        ) else {
            return nil
        }
        let result = await extractPositionedBlocks(from: pageImage)
        return result.blocks.isEmpty ? nil : result
    }

    /// Extracts positioned text blocks (with top-left normalized bounding boxes) from a Notebook page for in-place overlay translation.
    @MainActor
    static func extractPositionedBlocksForNotebook(
        document: NoteDocument,
        pageID: UUID,
        store: LibraryStore
    ) async -> PositionedPageText? {
        guard let pageImage = await PageSnapshotRenderer.renderNotebookPage(
            document: document,
            pageID: pageID,
            store: store,
            scale: 2.0
        ) else {
            return nil
        }
        let result = await extractPositionedBlocks(from: pageImage)
        return result.blocks.isEmpty ? nil : result
    }

    /// Runs `VNRecognizeTextRequest` off the Main Thread and returns positioned text blocks in top-left [0...1] coordinates.
    static func extractPositionedBlocks(from image: UIImage) async -> PositionedPageText {
        guard let cgImage = image.cgImage else {
            return PositionedPageText(blocks: [], detectedLanguageCode: nil)
        }

        return await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                return PositionedPageText(blocks: [], detectedLanguageCode: nil)
            }

            guard let observations = request.results, !observations.isEmpty else {
                return PositionedPageText(blocks: [], detectedLanguageCode: nil)
            }

            struct RawLine {
                let text: String
                let topLeftRect: CGRect
            }

            // Convert Vision's bottom-left normalized rect to UIKit/SwiftUI top-left normalized rect
            let rawLines: [RawLine] = observations.compactMap { obs in
                guard let top = obs.topCandidates(1).first else { return nil }
                let trimmed = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                let vb = obs.boundingBox
                let tlRect = CGRect(
                    x: max(0, min(vb.minX, 1)),
                    y: max(0, min(1.0 - vb.maxY, 1)),
                    width: max(0.01, min(vb.width, 1.0 - vb.minX)),
                    height: max(0.01, min(vb.height, 1.0))
                )
                return RawLine(text: trimmed, topLeftRect: tlRect)
            }
            .sorted { lhs, rhs in
                let avgH = (lhs.topLeftRect.height + rhs.topLeftRect.height) * 0.5
                if abs(lhs.topLeftRect.midY - rhs.topLeftRect.midY) < max(avgH * 0.45, 0.008) {
                    return lhs.topLeftRect.minX < rhs.topLeftRect.minX
                }
                return lhs.topLeftRect.minY < rhs.topLeftRect.minY
            }

            // Group tightly stacked lines in the same column into clean paragraph blocks for natural translations
            var blocks: [RecognizedTextBlock] = []
            var bufferTexts: [String] = []
            var bufferRect: CGRect?

            for line in rawLines {
                if let currentRect = bufferRect {
                    let verticalGap = line.topLeftRect.minY - currentRect.maxY
                    let similarColumn = abs(line.topLeftRect.minX - currentRect.minX) < 0.14
                        || line.topLeftRect.intersects(currentRect.insetBy(dx: -0.04, dy: -line.topLeftRect.height * 1.1))
                    let closeVertically = verticalGap >= -line.topLeftRect.height * 0.4
                        && verticalGap <= max(line.topLeftRect.height * 0.95, 0.018)

                    if similarColumn && closeVertically && bufferTexts.count < 6 {
                        bufferTexts.append(line.text)
                        bufferRect = currentRect.union(line.topLeftRect)
                        continue
                    } else {
                        blocks.append(
                            RecognizedTextBlock(
                                text: joinWrappedLines(bufferTexts),
                                normalizedRect: currentRect
                            )
                        )
                        bufferTexts = []
                        bufferRect = nil
                    }
                }

                bufferTexts = [line.text]
                bufferRect = line.topLeftRect
            }

            if let currentRect = bufferRect, !bufferTexts.isEmpty {
                blocks.append(
                    RecognizedTextBlock(
                        text: joinWrappedLines(bufferTexts),
                        normalizedRect: currentRect
                    )
                )
            }

            let combined = blocks.map(\.text).joined(separator: "\n")
            let detected = detectDominantLanguageCode(in: combined)
            return PositionedPageText(blocks: blocks, detectedLanguageCode: detected)
        }.value
    }
    /// Extracts paragraph-structured text from a PDF page via `PDFPage.string`, automatically falling back
    /// to Apple Vision OCR when the page is scanned/image-based or handwritten.
    @MainActor
    static func extractFromPDFPage(
        document: NoteDocument,
        pageIndex: Int,
        store: LibraryStore
    ) async -> ExtractedPageText? {
        guard let pdfURL = store.pdfURL(for: document) else { return nil }

        let pdfParagraphs: [String] = await Task.detached(priority: .userInitiated) {
            guard let pdfDoc = PDFDocument(url: pdfURL),
                  pageIndex >= 0,
                  pageIndex < pdfDoc.pageCount,
                  let page = pdfDoc.page(at: pageIndex),
                  let rawText = page.string else {
                return []
            }
            return normalizeParagraphs(from: rawText)
        }.value

        let nonWhitespaceLength = pdfParagraphs.joined().filter { !$0.isWhitespace }.count
        if nonWhitespaceLength >= 20 {
            let detected = detectDominantLanguageCode(in: pdfParagraphs.joined(separator: "\n"))
            return ExtractedPageText(
                paragraphs: pdfParagraphs,
                source: .pdfText,
                detectedLanguageCode: detected
            )
        }

        // Fallback to Vision OCR on rendered page (covers scanned PDFs and handwritten notes)
        guard let pageImage = await PageSnapshotRenderer.renderPDFPage(
            document: document,
            pageIndex: pageIndex,
            store: store,
            scale: 2.0
        ) else {
            return nil
        }

        let ocrParagraphs = await recognizeParagraphs(in: pageImage)
        guard !ocrParagraphs.isEmpty else { return nil }
        let detected = detectDominantLanguageCode(in: ocrParagraphs.joined(separator: "\n"))
        return ExtractedPageText(
            paragraphs: ocrParagraphs,
            source: .visionOCR,
            detectedLanguageCode: detected
        )
    }

    /// Extracts handwritten or drawn text from a Notebook page using on-device Apple Vision OCR.
    @MainActor
    static func extractFromNotebookPage(
        document: NoteDocument,
        pageID: UUID,
        store: LibraryStore
    ) async -> ExtractedPageText? {
        guard let pageImage = await PageSnapshotRenderer.renderNotebookPage(
            document: document,
            pageID: pageID,
            store: store,
            scale: 2.0
        ) else {
            return nil
        }

        let ocrParagraphs = await recognizeParagraphs(in: pageImage)
        guard !ocrParagraphs.isEmpty else { return nil }
        let detected = detectDominantLanguageCode(in: ocrParagraphs.joined(separator: "\n"))
        return ExtractedPageText(
            paragraphs: ocrParagraphs,
            source: .visionOCR,
            detectedLanguageCode: detected
        )
    }

    /// Recognizes text inside a cropped region `UIImage` on-device using `VNRecognizeTextRequest`.
    static func recognizeText(in image: UIImage) async -> String {
        let paragraphs = await recognizeParagraphs(in: image)
        return paragraphs.joined(separator: "\n\n")
    }

    /// Runs `VNRecognizeTextRequest` and groups recognized lines into clean paragraphs in top-to-bottom reading order.
    static func recognizeParagraphs(in image: UIImage) async -> [String] {
        guard let cgImage = image.cgImage else { return [] }

        return await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                return []
            }

            guard let observations = request.results, !observations.isEmpty else {
                return []
            }

            // Vision boundingBox has bottom-left origin; sort top-to-bottom (higher maxY first), then left-to-right
            struct LineBox {
                let text: String
                let box: CGRect
            }

            let lines: [LineBox] = observations.compactMap { obs in
                guard let candidate = obs.topCandidates(1).first else { return nil }
                let trimmed = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                return LineBox(text: trimmed, box: obs.boundingBox)
            }
            .sorted { lhs, rhs in
                let yDiff = abs(lhs.box.midY - rhs.box.midY)
                let avgHeight = (lhs.box.height + rhs.box.height) * 0.5
                if yDiff < max(avgHeight * 0.45, 0.008) {
                    return lhs.box.minX < rhs.box.minX
                }
                return lhs.box.midY > rhs.box.midY
            }

            var paragraphs: [String] = []
            var currentLines: [String] = []
            var previousBox: CGRect?

            for line in lines {
                if let prev = previousBox {
                    let verticalGap = prev.minY - line.box.maxY
                    let threshold = max(prev.height, line.box.height) * 0.85
                    if verticalGap > threshold {
                        if !currentLines.isEmpty {
                            paragraphs.append(joinWrappedLines(currentLines))
                            currentLines.removeAll()
                        }
                    }
                }
                currentLines.append(line.text)
                previousBox = line.box
            }

            if !currentLines.isEmpty {
                paragraphs.append(joinWrappedLines(currentLines))
            }

            return paragraphs
        }.value
    }

    // MARK: - Paragraph Reconstruction & Language Detection

    private static func normalizeParagraphs(from rawText: String) -> [String] {
        let normalized = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let rawBlocks = normalized.components(separatedBy: "\n\n")
        var paragraphs: [String] = []

        for block in rawBlocks {
            let lines = block
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            guard !lines.isEmpty else { continue }
            paragraphs.append(joinWrappedLines(lines))
        }

        // If the PDF uses single newlines everywhere, split long single-newline blocks gently
        if paragraphs.count == 1, let single = paragraphs.first, single.count > 900 {
            let singleLines = normalized
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if singleLines.count > 4 {
                var grouped: [String] = []
                var buffer: [String] = []
                for line in singleLines {
                    buffer.append(line)
                    if line.hasSuffix(".") || line.hasSuffix("?") || line.hasSuffix("!") || buffer.count >= 5 {
                        grouped.append(joinWrappedLines(buffer))
                        buffer.removeAll()
                    }
                }
                if !buffer.isEmpty {
                    grouped.append(joinWrappedLines(buffer))
                }
                return grouped
            }
        }

        return paragraphs
    }

    private static func joinWrappedLines(_ lines: [String]) -> String {
        var result = ""
        for line in lines {
            if result.isEmpty {
                result = line
            } else if result.hasSuffix("-") && !result.hasSuffix(" -") {
                result.removeLast()
                result += line
            } else {
                result += " " + line
            }
        }
        return result
    }

    private static func detectDominantLanguageCode(in text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(1200)))
        guard let dominant = recognizer.dominantLanguage,
              dominant != .undetermined else {
            return nil
        }
        return dominant.rawValue
    }
}
