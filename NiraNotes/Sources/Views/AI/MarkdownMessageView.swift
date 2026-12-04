import SwiftUI

/// Renders Gemini Markdown responses cleanly (headings, bullet/numbered lists, fenced code blocks, and inline formatting).
struct MarkdownMessageView: View {
    let markdown: String

    private enum MarkdownBlock: Identifiable {
        case heading(id: Int, level: Int, text: String)
        case bullet(id: Int, text: String)
        case numbered(id: Int, number: String, text: String)
        case codeBlock(id: Int, code: String)
        case paragraph(id: Int, text: String)

        var id: Int {
            switch self {
            case .heading(let id, _, _),
                 .bullet(let id, _),
                 .numbered(let id, _, _),
                 .codeBlock(let id, _),
                 .paragraph(let id, _):
                return id
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(parseBlocks(from: markdown)) { block in
                switch block {
                case .heading(_, let level, let text):
                    inlineMarkdownText(text)
                        .font(level <= 1 ? .headline : (level == 2 ? .subheadline.weight(.bold) : .subheadline.weight(.semibold)))
                        .padding(.top, 4)

                case .bullet(_, let text):
                    HStack(alignment: .top, spacing: 7) {
                        Text("•")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Color.accentColor)
                        inlineMarkdownText(text)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                case .numbered(_, let number, let text):
                    HStack(alignment: .top, spacing: 7) {
                        Text("\(number).")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                        inlineMarkdownText(text)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                case .codeBlock(_, let code):
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(code)
                            .font(.system(.caption, design: .monospaced))
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(uiColor: .tertiarySystemFill))
                    )

                case .paragraph(_, let text):
                    inlineMarkdownText(text)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .textSelection(.enabled)
    }

    private func inlineMarkdownText(_ raw: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attributed = try? AttributedString(markdown: raw, options: options) {
            return Text(attributed)
        }
        return Text(raw)
    }

    private func parseBlocks(from text: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var nextID = 0
        var inCodeBlock = false
        var codeLines: [String] = []
        var paragraphLines: [String] = []

        func flushParagraph() {
            guard !paragraphLines.isEmpty else { return }
            let joined = paragraphLines.joined(separator: "\n")
            blocks.append(.paragraph(id: nextID, text: joined))
            nextID += 1
            paragraphLines.removeAll()
        }

        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                if inCodeBlock {
                    blocks.append(.codeBlock(id: nextID, code: codeLines.joined(separator: "\n")))
                    nextID += 1
                    codeLines.removeAll()
                    inCodeBlock = false
                } else {
                    flushParagraph()
                    inCodeBlock = true
                }
                continue
            }

            if inCodeBlock {
                codeLines.append(line)
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                continue
            }

            if trimmed.hasPrefix("### ") {
                flushParagraph()
                blocks.append(.heading(id: nextID, level: 3, text: String(trimmed.dropFirst(4))))
                nextID += 1
                continue
            }
            if trimmed.hasPrefix("## ") {
                flushParagraph()
                blocks.append(.heading(id: nextID, level: 2, text: String(trimmed.dropFirst(3))))
                nextID += 1
                continue
            }
            if trimmed.hasPrefix("# ") {
                flushParagraph()
                blocks.append(.heading(id: nextID, level: 1, text: String(trimmed.dropFirst(2))))
                nextID += 1
                continue
            }

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                flushParagraph()
                blocks.append(.bullet(id: nextID, text: String(trimmed.dropFirst(2))))
                nextID += 1
                continue
            }

            if let dotIndex = trimmed.firstIndex(of: "."),
               dotIndex != trimmed.startIndex {
                let prefix = trimmed[..<dotIndex]
                let afterDot = trimmed.index(after: dotIndex)
                if prefix.allSatisfy(\.isNumber),
                   afterDot < trimmed.endIndex,
                   trimmed[afterDot] == " " {
                    flushParagraph()
                    let body = String(trimmed[trimmed.index(after: afterDot)...])
                    blocks.append(.numbered(id: nextID, number: String(prefix), text: body))
                    nextID += 1
                    continue
                }
            }

            paragraphLines.append(line)
        }

        if inCodeBlock && !codeLines.isEmpty {
            blocks.append(.codeBlock(id: nextID, code: codeLines.joined(separator: "\n")))
            nextID += 1
        }
        flushParagraph()

        return blocks
    }
}
