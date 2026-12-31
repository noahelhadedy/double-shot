import Foundation

/// Tells a Claude Code session that is thinking from one waiting for its user. A long think uses little
/// CPU and writes nothing, but the session log gives it away: its last message is still the user's, or a
/// tool's result, with no answer after it, or the answer so far stops half way. Looks at the end of the file only, and keeps nothing but the time.
enum PendingTurn {
    /// Longer lines (a pasted screenshot) are found by reading further back, up to this much.
    private static let longestTail: UInt64 = 16 << 20

    /// When the message Claude hasn't answered yet was written, nil when it isn't Claude's turn.
    static func since(logAt path: String) -> Date? {
        guard let file = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? file.close() }
        guard let size = try? file.seekToEnd() else { return nil }
        var tail: UInt64 = 256 << 10
        while true {
            let start = size > tail ? size - tail : 0
            guard (try? file.seek(toOffset: start)) != nil, let data = try? file.readToEnd() else { return nil }
            var lines = data.split(separator: UInt8(ascii: "\n"))
            // Cut in the middle, unless it's the whole file
            if start > 0, !lines.isEmpty { lines.removeFirst() }
            for line in lines.reversed() {
                guard let entry = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                      let type = entry["type"] as? String, type == "user" || type == "assistant" else { continue }
                return type == "user" ? unanswered(entry) : unfinished(entry)
            }
            guard start > 0, tail < longestTail else { return nil }
            tail *= 8
        }
    }

    private static func unanswered(_ entry: [String: Any]) -> Date? {
        let content = (entry["message"] as? [String: Any])?["content"]
        let blocks = content as? [[String: Any]] ?? []
        let texts = (content as? String).map { [$0] } ?? blocks.compactMap { $0["text"] as? String }
        // Esc, and commands Claude Code runs by itself (/clear, !ls), end with a user line nobody will answer
        let isOver = texts.contains { text in
            ["[Request interrupted by user", "<command-", "<local-command", "<bash-", "Caveat:"].contains(where: text.hasPrefix)
        }
        return isOver ? nil : date(of: entry)
    }

    /// Claude Code writes an answer down piece by piece. Thinking is never the last piece, and neither is
    /// text in an answer that ends in a tool call. The tool call itself may be waiting for permission.
    private static func unfinished(_ entry: [String: Any]) -> Date? {
        let message = entry["message"] as? [String: Any]
        let last = (message?["content"] as? [[String: Any]])?.last?["type"] as? String
        let goesOn = last == "thinking" || last == "redacted_thinking"
            || (last == "text" && message?["stop_reason"] as? String == "tool_use")
        return goesOn ? date(of: entry) : nil
    }

    private static func date(of entry: [String: Any]) -> Date? {
        guard let written = entry["timestamp"] as? String else { return nil }
        return try? Date(written, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true))
    }
}
