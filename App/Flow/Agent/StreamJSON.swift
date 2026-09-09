import Foundation

/// The wire format of `claude --print --input-format stream-json
/// --output-format stream-json --verbose`.
///
/// Every field here was observed from a live run, not guessed. Unknown message
/// types decode as `.other` rather than failing, so a future Claude Code
/// release cannot break the bridge.
enum StreamJSON {

    // MARK: Input

    /// One line written to the process's stdin.
    struct UserMessage: Encodable {
        let type = "user"
        let message: Message

        struct Message: Encodable {
            let role = "user"
            let content: [Block]
        }

        struct Block: Encodable {
            let type = "text"
            let text: String
        }

        init(_ text: String) {
            message = Message(content: [Block(text: text)])
        }

        func encoded() throws -> Data {
            var data = try JSONEncoder().encode(self)
            data.append(0x0A)  // newline-delimited
            return data
        }
    }

    // MARK: Output

    /// One line read from the process's stdout.
    enum Event {
        /// The session is up. Carries the id needed to resume it later.
        case ready(sessionID: String, mcpServers: [MCPServer])
        /// Assistant text.
        case text(String)
        /// Claude started using a tool. Drives the "reading comments…" line.
        case toolUse(name: String)
        /// The turn finished.
        case finished(Result)
        /// Anything else, kept so the UI can show it in a debug view.
        case other(type: String)

        struct Result {
            let isError: Bool
            let text: String
            let costUSD: Double?
            let durationMS: Int?
            let permissionDenials: [String]
        }

        struct MCPServer {
            let name: String
            let status: String
            var isConnected: Bool { status == "connected" }
        }
    }

    /// Decodes one line. Returns `nil` for blank lines and unparsable output,
    /// which stdout can carry when a tool logs to the wrong stream.
    static func decode(line: String) -> Event? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.hasPrefix("{") else { return nil }
        guard let data = trimmed.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = root["type"] as? String else { return nil }

        switch type {
        case "system":
            guard root["subtype"] as? String == "init" else { return .other(type: "system") }
            let servers = (root["mcp_servers"] as? [[String: Any]] ?? []).map {
                Event.MCPServer(
                    name: $0["name"] as? String ?? "?",
                    status: $0["status"] as? String ?? "?"
                )
            }
            return .ready(sessionID: root["session_id"] as? String ?? "", mcpServers: servers)

        case "assistant":
            guard let message = root["message"] as? [String: Any],
                  let content = message["content"] as? [[String: Any]] else {
                return .other(type: "assistant")
            }
            // One assistant line can carry both text and a tool call.
            for block in content where block["type"] as? String == "tool_use" {
                return .toolUse(name: block["name"] as? String ?? "a tool")
            }
            let text = content
                .filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }
                .joined()
            return text.isEmpty ? .other(type: "assistant") : .text(text)

        case "result":
            let denials = (root["permission_denials"] as? [[String: Any]] ?? [])
                .compactMap { $0["tool_name"] as? String }
            return .finished(Event.Result(
                isError: root["is_error"] as? Bool ?? false,
                text: root["result"] as? String ?? "",
                costUSD: root["total_cost_usd"] as? Double,
                durationMS: root["duration_ms"] as? Int,
                permissionDenials: denials
            ))

        default:
            return .other(type: type)
        }
    }
}

/// Splits a byte stream into newline-delimited lines. A single read can hand
/// back half a line, so the remainder is held until the newline arrives.
struct LineBuffer {
    private var partial = Data()

    mutating func lines(from data: Data) -> [String] {
        partial.append(data)
        var out: [String] = []
        while let index = partial.firstIndex(of: 0x0A) {
            let lineData = partial[partial.startIndex..<index]
            partial = partial[partial.index(after: index)...]
            out.append(String(decoding: lineData, as: UTF8.self))
        }
        return out
    }
}
