import Foundation

/// Rewrites code names as words a voice can say.
///
/// A narration line is written about code, so it is full of names no speech
/// model was trained on. `PlanWatcher.swift` comes out letter by letter, and a
/// path is worse. This turns each name into the words a person would say when
/// they read the same line aloud.
///
/// It runs before the Markdown strip in `SpeechText`, so every engine speaks
/// the same words.
public enum SpokenNames {

    /// Names a voice already says correctly, so the CamelCase rule leaves them
    /// whole.
    public static let acronyms: Set<String> = [
        "MCP", "JSON", "UUID", "URL", "API", "TTS", "ID", "GID", "SQL",
    ]

    /// Parts a voice must spell out. "groupId" ends in "Id", not a word.
    ///
    /// Keep this table small. Every entry here also rewrites the same word
    /// inside a name that only looks like it, so a wrong entry over corrects.
    public static let spelled: [String: String] = [
        "id": "I D", "api": "A P I", "ui": "U I", "gid": "G I D",
    ]

    /// "PlanWatcher.swift" becomes "the Plan Watcher class".
    public static func expand(_ text: String) -> String {
        var out = text
        // A path first: only its last part is worth speaking.
        out = rewrite(#"[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+"#, in: out) { path in
            String(path.split(separator: "/").last ?? "")
        }
        out = rewrite(#"\b[A-Za-z][A-Za-z0-9]*\.swift\b"#, in: out) { name in
            "the \(words(String(name.dropLast(6)))) class"
        }
        out = rewrite(#"\b[a-z][a-z0-9]*\.json\b"#, in: out) { name in
            "the \(name.dropLast(5)) file"
        }
        // A member chain: api.getSets. This runs after the file rules, so it
        // never eats PlanWatcher.swift or plan.json. Every part needs two
        // letters at least, so an abbreviation such as e.g. stays whole.
        out = rewrite(#"\b[a-z][A-Za-z0-9]+(?:\.[A-Za-z][A-Za-z0-9]+)+\b"#, in: out) { dotted($0) }
        // CamelCase, with or without a leading acronym: MCPServer, PlanStore.
        out = rewrite(#"\b[A-Z][A-Za-z0-9]*[a-z][A-Za-z0-9]*\b"#, in: out) { words($0) }
        // Lower camel case: groupId, getSets. The CamelCase rule above needs a
        // leading capital, so these reach the voice unsplit without this.
        out = rewrite(#"\b[a-z][a-z0-9]*[A-Z][A-Za-z0-9]*\b"#, in: out) { words($0) }
        out = out.replacingOccurrences(of: "flow-mcp", with: "flow M C P")
        // A tool name: present_plan becomes present plan.
        return out.replacingOccurrences(of: "_", with: " ")
    }

    /// "api.getSets" becomes "A P I dot get Sets".
    public static func dotted(_ chain: String) -> String {
        chain.split(separator: ".")
            .map { words(String($0)) }
            .joined(separator: " dot ")
    }

    /// "groupId" becomes "group I D". Runs at the end of `words`.
    public static func spell(_ parts: [String]) -> [String] {
        parts.map { spelled[$0.lowercased()] ?? $0 }
    }

    /// "PlanStore" becomes "Plan Store". An acronym stays whole.
    public static func words(_ name: String) -> String {
        guard !acronyms.contains(name) else { return name }
        var parts: [String] = []
        var current = ""
        for character in name {
            if character.isUppercase {
                // A capital after a capital continues an acronym. A capital
                // after anything else opens a new word.
                if let last = current.last, last.isUppercase {
                    current.append(character)
                } else {
                    if !current.isEmpty { parts.append(current) }
                    current = String(character)
                }
            } else {
                // A small letter after an acronym closes it, and the last
                // capital belongs to this word: MCPServer is MCP, then Server.
                if current.count > 1, current.allSatisfy({ $0.isUppercase }) {
                    let carried = current.removeLast()
                    parts.append(current)
                    current = String(carried)
                }
                current.append(character)
            }
        }
        if !current.isEmpty { parts.append(current) }
        return spell(parts).joined(separator: " ")
    }

    /// Replaces every match of `pattern`, and lets the caller rewrite the text
    /// the match covers.
    private static func rewrite(
        _ pattern: String,
        in text: String,
        with change: (String) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let whole = NSRange(text.startIndex..<text.endIndex, in: text)
        var out = ""
        var read = text.startIndex
        for match in regex.matches(in: text, range: whole) {
            guard let range = Range(match.range, in: text) else { continue }
            out += text[read..<range.lowerBound]
            out += change(String(text[range]))
            read = range.upperBound
        }
        out += text[read...]
        return out
    }
}
