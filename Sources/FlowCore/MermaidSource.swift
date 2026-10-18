import Foundation

/// Reads the parts of a Mermaid source the presenter has to know about.
///
/// The rendered SVG gives a node an id, but it gives a sequence diagram message
/// nothing at all. Mermaid draws the messages in source order, so the source is
/// the only place to learn which two actors each message joins.
public enum MermaidSource {

    /// One arrow of a sequence diagram, from one actor to another.
    public struct Message: Sendable, Hashable {
        public let from: String
        public let to: String

        public init(from: String, to: String) {
            self.from = from
            self.to = to
        }
    }

    /// True when the source draws a flowchart. A plan should prefer a sequence
    /// diagram, because most of what a plan explains has an order.
    public static func isFlowchart(_ source: String) -> Bool {
        guard let first = firstKeyword(in: source) else { return false }
        return first == "flowchart" || first == "graph"
    }

    /// True when the source draws a sequence diagram.
    public static func isSequence(_ source: String) -> Bool {
        firstKeyword(in: source) == "sequencediagram"
    }

    /// The messages of a sequence diagram, in the order Mermaid draws them.
    ///
    /// A line that opens a block or declares an actor carries no arrow, so the
    /// pattern skips it. Every arrow Mermaid understands is a run of one or two
    /// dashes, then an arrow head, then the target.
    public static func messages(in source: String) -> [Message] {
        guard isSequence(source) else { return [] }
        return lines(of: source).compactMap(message(in:))
    }

    private static let messagePattern = try? NSRegularExpression(
        pattern: #"^([A-Za-z0-9_]+)\s*[-=]{1,2}[->x)]{0,2}\s*[+-]?\s*([A-Za-z0-9_]+)\s*:"#
    )

    /// The message one trimmed line draws, or nil when it draws none.
    private static func message(in line: String) -> Message? {
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = messagePattern?.firstMatch(in: line, range: range),
              let from = Range(match.range(at: 1), in: line),
              let to = Range(match.range(at: 2), in: line) else { return nil }
        return Message(from: String(line[from]), to: String(line[to]))
    }

    /// The trimmed lines of a source, without blanks and comments.
    private static func lines(of source: String) -> [String] {
        source.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("%%") }
    }

    /// The actor ids of a sequence diagram, in the order they first appear.
    ///
    /// A `participant` or `actor` line declares one. Mermaid also creates an
    /// actor the first time a message names it, so the messages count too.
    public static func participants(in source: String) -> [String] {
        guard isSequence(source) else { return [] }
        let pattern = #"^(?:create\s+)?(?:participant|actor)\s+([A-Za-z0-9_]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        var found: [String] = []
        func add(_ id: String) {
            if !found.contains(id) { found.append(id) }
        }
        for line in lines(of: source) {
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            if let match = regex.firstMatch(in: line, range: range),
               let id = Range(match.range(at: 1), in: line) {
                add(String(line[id]))
            } else if let message = message(in: line) {
                add(message.from)
                add(message.to)
            }
        }
        return found
    }

    /// What the after diagram adds to the diagram before it.
    public struct DiagramChange: Sendable, Hashable {
        public let addedNodes: Set<String>
        /// Positions in the after diagram, the way `messages(in:)` counts them.
        public let addedMessages: Set<Int>

        public var isEmpty: Bool { addedNodes.isEmpty && addedMessages.isEmpty }
    }

    /// Compares two sequence diagrams by actor id and by the two ends of each
    /// message. A message with a new label on an old pair of ends reads as
    /// unchanged.
    public static func change(from before: String, to after: String) -> DiagramChange {
        let oldNodes = Set(participants(in: before))
        let oldMessages = Set(messages(in: before))
        let added = messages(in: after).enumerated()
            .filter { !oldMessages.contains($0.element) }
            .map(\.offset)
        return DiagramChange(
            addedNodes: Set(participants(in: after)).subtracting(oldNodes),
            addedMessages: Set(added)
        )
    }

    /// The first word of the source, lowercased. That word names the kind of
    /// diagram.
    private static func firstKeyword(in source: String) -> String? {
        for rawLine in source.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("%%") else { continue }
            let word = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).first ?? ""
            return word.lowercased()
        }
        return nil
    }
}
