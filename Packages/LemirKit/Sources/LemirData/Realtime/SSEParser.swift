import Foundation

struct SSEMessage: Equatable {
    var event: String
    var data: String
}

/// Incremental parser for `text/event-stream`; chunks may split lines anywhere.
struct SSEParser {
    private var line: [UInt8] = []
    private var event = ""
    private var data: [String] = []
    private var lastWasCarriageReturn = false

    mutating func consume(_ chunk: Data) -> [SSEMessage] {
        var messages: [SSEMessage] = []
        for byte in chunk {
            switch byte {
            case UInt8(ascii: "\r"):
                endLine(into: &messages)
                lastWasCarriageReturn = true
                continue
            case UInt8(ascii: "\n"):
                // The second half of CRLF has already ended the line.
                if !lastWasCarriageReturn { endLine(into: &messages) }
            default:
                line.append(byte)
            }
            lastWasCarriageReturn = false
        }
        return messages
    }

    private mutating func endLine(into messages: inout [SSEMessage]) {
        defer { line.removeAll(keepingCapacity: true) }
        if line.isEmpty {
            if !data.isEmpty {
                messages.append(SSEMessage(event: event.isEmpty ? "message" : event, data: data.joined(separator: "\n")))
            }
            event = ""
            data = []
            return
        }
        // A leading colon marks a comment.
        if line.first == UInt8(ascii: ":") { return }
        let text = String(decoding: line, as: UTF8.self)
        let colon = text.firstIndex(of: ":")
        let field = colon.map { String(text[..<$0]) } ?? text
        var value = colon.map { String(text[text.index(after: $0)...]) } ?? ""
        if value.hasPrefix(" ") { value.removeFirst() }
        switch field {
        case "event": event = value
        case "data": data.append(value)
        default: break
        }
    }
}
