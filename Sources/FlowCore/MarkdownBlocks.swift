import Foundation

/// A block of slide prose. SwiftUI's `Text` renders inline markup only, so
/// block structure — paragraphs, lists, headings, code — has to be parsed out
/// and laid out as separate views. Without this a slide body with three
/// paragraphs runs together into one wall of text.
public enum MarkdownBlock: Sendable, Hashable, Identifiable {
    case paragraph(String)
    case bullets([String])
    case numbered([String])
    case heading(level: Int, text: String)
    case code(language: String, text: String)
    case quote(String)

    public var id: String {
        switch self {
        case .paragraph(let text): return "p:\(text)"
        case .bullets(let items): return "u:\(items.joined(separator: "|"))"
        case .numbered(let items): return "o:\(items.joined(separator: "|"))"
        case .heading(let level, let text): return "h\(level):\(text)"
        case .code(let language, let text): return "c:\(language):\(text)"
        case .quote(let text): return "q:\(text)"
        }
    }

    /// The text a narrator should speak for this block.
    public var spokenText: String? {
        switch self {
        case .paragraph(let text), .quote(let text): return text
        case .heading(_, let text): return text
        case .bullets(let items), .numbered(let items): return items.joined(separator: ". ")
        case .code: return nil   // code read aloud is noise
        }
    }
}

public enum MarkdownParser {

    /// Splits Markdown into blocks. Deliberately small: it handles what a slide
    /// body actually contains, and treats anything it does not recognise as
    /// ordinary paragraph text rather than dropping it.
    public static func blocks(from markdown: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var bullets: [String] = []
        var numbered: [String] = []
        var codeLines: [String] = []
        var codeLanguage = ""
        var inCode = false

        func flushParagraph() {
            let text = paragraph.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { blocks.append(.paragraph(text)) }
            paragraph.removeAll()
        }
        func flushBullets() {
            if !bullets.isEmpty { blocks.append(.bullets(bullets)) }
            bullets.removeAll()
        }
        func flushNumbered() {
            if !numbered.isEmpty { blocks.append(.numbered(numbered)) }
            numbered.removeAll()
        }
        func flushAll() {
            flushParagraph()
            flushBullets()
            flushNumbered()
        }

        for rawLine in markdown.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            // Fenced code runs verbatim until the closing fence.
            if line.hasPrefix("```") {
                if inCode {
                    blocks.append(.code(language: codeLanguage, text: codeLines.joined(separator: "\n")))
                    codeLines.removeAll()
                    codeLanguage = ""
                    inCode = false
                } else {
                    flushAll()
                    codeLanguage = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    inCode = true
                }
                continue
            }
            if inCode {
                codeLines.append(rawLine)
                continue
            }

            // A blank line ends whatever block was open.
            if line.isEmpty {
                flushAll()
                continue
            }

            if let heading = headingLevel(of: line) {
                flushAll()
                blocks.append(.heading(
                    level: heading,
                    text: String(line.dropFirst(heading)).trimmingCharacters(in: .whitespaces)
                ))
                continue
            }

            if line.hasPrefix("> ") || line == ">" {
                flushAll()
                blocks.append(.quote(String(line.dropFirst(1)).trimmingCharacters(in: .whitespaces)))
                continue
            }

            if let item = bulletItem(of: line) {
                flushParagraph()
                flushNumbered()
                bullets.append(item)
                continue
            }

            if let item = numberedItem(of: line) {
                flushParagraph()
                flushBullets()
                numbered.append(item)
                continue
            }

            // A plain line continues the current paragraph, or a list item that
            // wrapped onto the next line.
            flushBullets()
            flushNumbered()
            paragraph.append(line)
        }

        if inCode, !codeLines.isEmpty {
            // An unterminated fence still shows its content rather than vanishing.
            blocks.append(.code(language: codeLanguage, text: codeLines.joined(separator: "\n")))
        }
        flushAll()
        return blocks
    }

    static func headingLevel(of line: String) -> Int? {
        var count = 0
        for character in line {
            if character == "#" { count += 1 } else { break }
        }
        guard count > 0, count <= 6 else { return nil }
        // "#hashtag" is not a heading; a heading needs a space after the hashes.
        guard line.dropFirst(count).first == " " else { return nil }
        return count
    }

    static func bulletItem(of line: String) -> String? {
        for marker in ["- ", "* ", "+ ", "• "] where line.hasPrefix(marker) {
            return String(line.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    static func numberedItem(of line: String) -> String? {
        let digits = line.prefix { $0.isNumber }
        guard !digits.isEmpty, digits.count <= 3 else { return nil }
        let rest = line.dropFirst(digits.count)
        guard rest.hasPrefix(". ") || rest.hasPrefix(") ") else { return nil }
        return String(rest.dropFirst(2)).trimmingCharacters(in: .whitespaces)
    }
}
