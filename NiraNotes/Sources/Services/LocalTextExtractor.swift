import Foundation
import NaturalLanguage
import PDFKit
import UIKit
import Vision

struct RecognizedTextBlock: Identifiable, Hashable, Sendable {
    let id: UUID
    let text: String
    /// Normalized rect in top-left origin [0...1] within the exact visual page bounds.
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

/// On-device text extraction engine using `PDFSelection.bounds(for:)` (exact PDF coordinates)
/// and Apple `Vision` (`VNRecognizeTextRequest`) fallback for scanned PDFs and handwritten notebooks.
/// Includes mathematical formula, equation, unit, and chart-label filtering so formulas stay untouched.
enum LocalTextExtractor {
    // MARK: - In-Place Positioned Block Extraction

    /// Extracts positioned prose blocks from a PDF page for in-place overlay translation.
    /// Uses native `PDFPage` + `PDFSelection.selectionsByLine()` + `bounds(for: page)` first for
    /// exact coordinate alignment, falling back to Apple Vision OCR only on scanned/textless pages.
    @MainActor
    static func extractPositionedBlocksForPDF(
        document: NoteDocument,
        pageIndex: Int,
        store: LibraryStore
    ) async -> PositionedPageText? {
        guard let pdfURL = store.pdfURL(for: document) else { return nil }

        let nativeResult: PositionedPageText = await Task.detached(priority: .userInitiated) {
            extractNativePDFPositionedBlocks(pdfURL: pdfURL, pageIndex: pageIndex)
        }.value

        if !nativeResult.blocks.isEmpty {
            return nativeResult
        }

        // Scanned / image-only PDF fallback: run Vision OCR on the rendered page
        guard let pageImage = await PageSnapshotRenderer.renderPDFPage(
            document: document,
            pageIndex: pageIndex,
            store: store,
            scale: 2.0
        ) else {
            return nil
        }
        let ocrResult = await extractPositionedBlocks(from: pageImage)
        return ocrResult.blocks.isEmpty ? nil : ocrResult
    }

    /// Extracts positioned text blocks from a Notebook page using on-device Apple Vision OCR.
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

    // MARK: - Native PDFSelection Line Bounds Extraction

    private struct RawPositionedLine {
        let text: String
        let topLeftRect: CGRect
    }

    nonisolated private static func extractNativePDFPositionedBlocks(
        pdfURL: URL,
        pageIndex: Int
    ) -> PositionedPageText {
        guard let pdfDoc = PDFDocument(url: pdfURL),
              pageIndex >= 0,
              pageIndex < pdfDoc.pageCount,
              let page = pdfDoc.page(at: pageIndex) else {
            return PositionedPageText(blocks: [], detectedLanguageCode: nil)
        }

        let cropBox = page.bounds(for: .cropBox)
        guard cropBox.width > 10, cropBox.height > 10 else {
            return PositionedPageText(blocks: [], detectedLanguageCode: nil)
        }

        guard let fullSelection = page.selection(for: cropBox) else {
            return PositionedPageText(blocks: [], detectedLanguageCode: nil)
        }

        let lineSelections = fullSelection.selectionsByLine()
        guard !lineSelections.isEmpty else {
            return PositionedPageText(blocks: [], detectedLanguageCode: nil)
        }

        let rotation = ((page.rotation % 360) + 360) % 360
        var rawLines: [RawPositionedLine] = []
        rawLines.reserveCapacity(lineSelections.count)

        for lineSel in lineSelections {
            guard let rawText = lineSel.string else { continue }
            let trimmed = rawText
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            let pdfBounds = lineSel.bounds(for: page)
            guard pdfBounds.width > 2, pdfBounds.height > 2 else { continue }

            let normRect = normalizePDFRect(pdfBounds, in: cropBox, rotation: rotation)
            guard normRect.width > 0.015, normRect.height > 0.005 else { continue }

            // Skip formulas, equations, axis values, and small diagram labels before grouping
            if shouldSkipFormulaOrDiagramLabel(trimmed, normalizedRect: normRect) {
                continue
            }

            rawLines.append(RawPositionedLine(text: trimmed, topLeftRect: normRect))
        }

        return groupLinesIntoBlocks(rawLines)
    }

    /// Maps a `PDFPage` cropBox-relative rect (bottom-left origin) into normalized top-left [0...1] coordinates,
    /// accurately handling rotated PDF pages (0°, 90°, 180°, 270°).
    nonisolated private static func normalizePDFRect(
        _ rect: CGRect,
        in cropBox: CGRect,
        rotation: Int
    ) -> CGRect {
        let nx = (rect.minX - cropBox.minX) / cropBox.width
        let nyBottom = (rect.minY - cropBox.minY) / cropBox.height
        let nw = rect.width / cropBox.width
        let nh = rect.height / cropBox.height

        let rawTopLeft: CGRect
        switch rotation {
        case 90:
            rawTopLeft = CGRect(x: nyBottom, y: nx, width: nh, height: nw)
        case 180:
            rawTopLeft = CGRect(x: 1.0 - nx - nw, y: nyBottom, width: nw, height: nh)
        case 270:
            rawTopLeft = CGRect(x: 1.0 - nyBottom - nh, y: 1.0 - nx - nw, width: nh, height: nw)
        default:
            rawTopLeft = CGRect(x: nx, y: 1.0 - nyBottom - nh, width: nw, height: nh)
        }

        let clampedX = max(0, min(rawTopLeft.minX, 0.99))
        let clampedY = max(0, min(rawTopLeft.minY, 0.99))
        let clampedW = max(0.005, min(rawTopLeft.width, 1.0 - clampedX))
        let clampedH = max(0.005, min(rawTopLeft.height, 1.0 - clampedY))
        return CGRect(x: clampedX, y: clampedY, width: clampedW, height: clampedH)
    }

    // MARK: - Vision OCR Positioned Extraction (Scanned PDFs & Handwritten Notes)

    /// Runs `VNRecognizeTextRequest` off the Main Thread and returns positioned prose blocks in top-left [0...1] coordinates.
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

            let rawLines: [RawPositionedLine] = observations.compactMap { obs in
                guard let top = obs.topCandidates(1).first else { return nil }
                let trimmed = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                let vb = obs.boundingBox
                // Flip Vision bottom-left origin Y to top-left origin: y = 1.0 - minY - height
                let tlX = max(0, min(vb.minX, 0.99))
                let tlY = max(0, min(1.0 - vb.minY - vb.height, 0.99))
                let tlRect = CGRect(
                    x: tlX,
                    y: tlY,
                    width: max(0.01, min(vb.width, 1.0 - tlX)),
                    height: max(0.008, min(vb.height, 1.0 - tlY))
                )
                if shouldSkipFormulaOrDiagramLabel(trimmed, normalizedRect: tlRect) {
                    return nil
                }
                return RawPositionedLine(text: trimmed, topLeftRect: tlRect)
            }

            return groupLinesIntoBlocks(rawLines)
        }.value
    }

    // MARK: - Formula, Equation & Chart-Label Protection Filter

    nonisolated private static let mathSymbolsSet = CharacterSet(
        charactersIn: "=≈≠≤≥<>∫∑∏√∞∂∇±×÷→←↔⇒⇔∈∉⊂⊃∪∩^_|{}[]\\/~`αβγδεζηθικλμνξπρστυφχψωΓΔΘΛΞΠΣΦΨΩ°µ"
    )

    nonisolated private static let unitOrVariablePatterns: Set<String> = [
        "m/s", "m/s2", "km/h", "kg", "mg", "cm", "mm", "nm", "hz", "khz", "mhz", "ghz",
        "mol", "mol/l", "ph", "pa", "kpa", "mpa", "atm", "bar", "ev", "mev", "gev",
        "vmax", "vmin", "fnet", "sin", "cos", "tan", "cot", "sec", "csc", "log", "ln", "exp", "lim", "dx", "dy", "dt"
    ]

    /// Returns `true` when a text snippet is likely a mathematical formula, equation, numeric table cell,
    /// unit, or tiny figure/diagram label that must stay untouched during in-place translation.
    nonisolated private static func shouldSkipFormulaOrDiagramLabel(
        _ rawText: String,
        normalizedRect: CGRect
    ) -> Bool {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3 else { return true }

        // Pure numbers, page numbers, or punctuation
        let scalars = trimmed.unicodeScalars
        let totalNonSpace = scalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count
        guard totalNonSpace >= 3 else { return true }

        let letterCount = scalars.filter { CharacterSet.letters.contains($0) }.count
        let digitCount = scalars.filter { CharacterSet.decimalDigits.contains($0) }.count
        let mathCount = scalars.filter { mathSymbolsSet.contains($0) }.count

        let letterRatio = Double(letterCount) / Double(totalNonSpace)
        let mathAndDigitRatio = Double(mathCount + digitCount) / Double(totalNonSpace)

        // Require predominantly natural-language letters
        if letterRatio < 0.56 {
            return true
        }

        // High density of math operators/digits indicates an equation or numeric expression
        if mathCount >= 2 && letterRatio < 0.80 {
            return true
        }
        if mathCount >= 1 && trimmed.count < 28 {
            return true
        }
        if mathAndDigitRatio > 0.28 {
            return true
        }

        // Known physics/math tokens or short isolated diagram labels (e.g. "Vmax", "m/s", "Fig. 2")
        let lower = trimmed.lowercased()
        if unitOrVariablePatterns.contains(lower) {
            return true
        }

        // Extract meaningful natural-language words (3+ consecutive letters)
        let words = trimmed
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { !$0.isEmpty }
        let realWords = words.filter { $0.count >= 3 }

        // Tiny narrow boxes inside charts/diagrams with only 1 short word -> skip to protect figures
        if normalizedRect.width < 0.14 && realWords.count <= 1 && trimmed.count <= 10 {
            return true
        }

        // Must have at least one real 4+ letter word or two 3+ letter words
        if realWords.isEmpty {
            return true
        }
        if realWords.count == 1 && (realWords.first?.count ?? 0) < 4 {
            return true
        }

        // Detect equation-like variable-operator spacing such as "F = m a" or "E = mc"
        if trimmed.contains(" = ") || trimmed.contains(" + ") || trimmed.contains(" - ") || trimmed.contains(" / ") {
            if realWords.count < 3 {
                return true
            }
        }

        return false
    }

    // MARK: - Strict Column-Safe Line Grouping

    nonisolated private static func groupLinesIntoBlocks(_ rawLines: [RawPositionedLine]) -> PositionedPageText {
        guard !rawLines.isEmpty else {
            return PositionedPageText(blocks: [], detectedLanguageCode: nil)
        }

        // Sort top-to-bottom, then left-to-right for same visual row
        let sorted = rawLines.sorted { lhs, rhs in
            let avgH = (lhs.topLeftRect.height + rhs.topLeftRect.height) * 0.5
            if abs(lhs.topLeftRect.midY - rhs.topLeftRect.midY) < max(avgH * 0.42, 0.006) {
                return lhs.topLeftRect.minX < rhs.topLeftRect.minX
            }
            return lhs.topLeftRect.minY < rhs.topLeftRect.minY
        }

        var blocks: [RecognizedTextBlock] = []
        var bufferTexts: [String] = []
        var bufferRect: CGRect?
        var lastLineRect: CGRect?

        for line in sorted {
            if let currentBlockRect = bufferRect, let prevLine = lastLineRect {
                let verticalGap = line.topLeftRect.minY - prevLine.maxY
                let lineHeight = max(prevLine.height, line.topLeftRect.height)

                // Strict column alignment so multi-column PDFs and side-by-side figures NEVER merge
                let leftAligned = abs(line.topLeftRect.minX - currentBlockRect.minX) < 0.06
                let horizontalOverlap = min(line.topLeftRect.maxX, currentBlockRect.maxX)
                    - max(line.topLeftRect.minX, currentBlockRect.minX)
                let minWidth = max(min(line.topLeftRect.width, currentBlockRect.width), 0.01)
                let strongOverlap = (horizontalOverlap / minWidth) > 0.55
                let similarHeight = abs(line.topLeftRect.height - prevLine.height) < lineHeight * 0.45
                let tightlyStacked = verticalGap >= -lineHeight * 0.25 && verticalGap <= max(lineHeight * 0.72, 0.014)

                if leftAligned && strongOverlap && similarHeight && tightlyStacked && bufferTexts.count < 5 {
                    bufferTexts.append(line.text)
                    bufferRect = currentBlockRect.union(line.topLeftRect)
                    lastLineRect = line.topLeftRect
                    continue
                } else {
                    let mergedText = joinWrappedLines(bufferTexts)
                    if !shouldSkipFormulaOrDiagramLabel(mergedText, normalizedRect: currentBlockRect) {
                        blocks.append(
                            RecognizedTextBlock(text: mergedText, normalizedRect: currentBlockRect)
                        )
                    }
                    bufferTexts = []
                    bufferRect = nil
                    lastLineRect = nil
                }
            }

            bufferTexts = [line.text]
            bufferRect = line.topLeftRect
            lastLineRect = line.topLeftRect
        }

        if let currentBlockRect = bufferRect, !bufferTexts.isEmpty {
            let mergedText = joinWrappedLines(bufferTexts)
            if !shouldSkipFormulaOrDiagramLabel(mergedText, normalizedRect: currentBlockRect) {
                blocks.append(
                    RecognizedTextBlock(text: mergedText, normalizedRect: currentBlockRect)
                )
            }
        }

        let combined = blocks.map(\.text).joined(separator: "\n")
        let detected = detectDominantLanguageCode(in: combined)
        return PositionedPageText(blocks: blocks, detectedLanguageCode: detected)
    }

    // MARK: - Full-Page Paragraph Extraction (AI / Region OCR)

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

    static func recognizeText(in image: UIImage) async -> String {
        let paragraphs = await recognizeParagraphs(in: image)
        return paragraphs.joined(separator: "\n\n")
    }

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

    nonisolated private static func normalizeParagraphs(from rawText: String) -> [String] {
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

    nonisolated private static func joinWrappedLines(_ lines: [String]) -> String {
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

    nonisolated private static func detectDominantLanguageCode(in text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(1200)))
        guard let dominant = recognizer.dominantLanguage,
              dominant != .undetermined else {
            return nil
        }
        return dominant.rawValue
    }
}
