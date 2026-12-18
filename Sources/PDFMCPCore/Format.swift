import CoreGraphics
import Foundation

public enum Format {

    public static func json(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8)
        else { return "null" }
        return text
    }

    static func text(_ text: String?) -> Value { text.map(Value.string) ?? .null }

    static func number(_ number: CGFloat) -> Value {
        let value = Double(number)
        return value.isFinite ? .double(value) : .null
    }

    static func rect(_ rect: CGRect) -> Value {
        [
            "x": number(rect.origin.x), "y": number(rect.origin.y), "width": number(rect.size.width),
            "height": number(rect.size.height),
        ]
    }

    static func point(_ point: CGPoint) -> Value {
        ["x": number(point.x), "y": number(point.y)]
    }

    static func date(_ date: Date?) -> Value {
        guard let date else { return .null }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return .string(formatter.string(from: date))
    }

    static func oneLine(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    struct Clipper {
        var extraNotices: [String] = []
        private var longest: [String: Int] = [:]
        private var order: [String] = []
        private var widths: [String: Int] = [:]
        private var readers: [String: String] = [:]
        private var capped: [String: (count: Int, total: Int)] = [:]
        private var cappedReaders: [String: String] = [:]
        private var cappedOrder: [String] = []

        mutating func clip(
            _ value: String, field: String, width: Int, readWith tool: String? = nil
        ) -> String {
            guard value.count > width else { return value }
            if longest[field] == nil { order.append(field) }
            longest[field] = Swift.max(longest[field] ?? 0, value.count)
            widths[field] = width
            if let tool { readers[field] = tool }
            return String(value.prefix(width)) + "…"
        }

        mutating func discard(field: String) {
            longest[field] = nil
            widths[field] = nil
            readers[field] = nil
            order.removeAll { $0 == field }
        }

        mutating func cap<Item>(
            _ items: [Item], field: String, count: Int, readWith tool: String? = nil
        ) -> [Item] {
            guard items.count > count else { return items }
            if capped[field] == nil { cappedOrder.append(field) }
            if let tool { cappedReaders[field] = tool }
            capped[field] = (count, Swift.max(capped[field]?.total ?? 0, items.count))
            return Array(items.prefix(count))
        }

        var cutNotices: [String] {
            order.map { field in
                if let tool = readers[field] {
                    return Notice.clipped(field: field, width: widths[field] ?? 0, tool: tool)
                }
                return "\(field): "
                    + Notice.cutForGood(limit: widths[field] ?? 0, total: longest[field] ?? 0)
            }
                + cappedOrder.map { field in
                    let entry = capped[field]!
                    let rest = cappedReaders[field].map { "read them all with \($0)." } ?? "the rest cannot be read again."
                    return "\(field): Cut at \(entry.count) of \(entry.total) entries; \(rest)"
                } + extraNotices
        }
    }

    static func listing(
        header: [String: Value] = [:], rowsKey: String, total: Int, offset: Int, limit: Int,
        things: String, notices: [String], emptyNote: String? = nil,
        rows: (_ offset: Int, _ count: Int, _ clipper: inout Clipper) -> [Value]
    ) -> String {
        ToolStandard.fitting(limit) { size in
            var clipper = Clipper()
            let page = rows(offset, size, &clipper)
            let position = Notice.page(offset: offset, count: page.count, total: total, things: things)
            var fields = header
            fields["total"] = .int(total)
            fields[rowsKey] = .array(page)
            let empty = total == 0 ? emptyNote : nil
            return ToolStandard.withNotices(
                notices + [position, empty].compactMap { $0 } + clipper.cutNotices,
                json(.object(fields)))
        }
    }

    static func receipt(_ fields: [String: Value], notices: [String] = []) -> String {
        ToolStandard.withNotices(notices, json(.object(fields)))
    }

    public static func status(binaryPath: String, folders: [ReachableFolder] = Folders.reachable()) -> String {
        var text = "PDF scope: this server \(Folders.summary(folders)), fixed by the App Sandbox, and nothing else.\n\n"
        text += block([
            ("binary", binaryPath),
            ("process", "pid \(ProcessInfo.processInfo.processIdentifier)"),
        ])
        text += "\n\nFolders:\n"
        text += folders.map { folder in
            let privacy = folder.isProtectedByPrivacy ? "macOS asks for permission on first use" : "macOS asks for no permission"
            return "  \(folder.path) — \(folder.access), \(privacy)"
        }.joined(separator: "\n")
        text += """


            Nothing was opened to produce this text, so it shows no permission dialog and cannot say whether \
            macOS lets this server into a folder. A tool that opens a PDF reports a refusal with the folder \
            named; then open System Settings → Privacy & Security → Files & Folders → apple-pdf-mcp and turn \
            the folder on (add the server with + first if it is not listed). It takes effect at once. Before \
            macOS 27.3 that list cannot be edited, and the only way is Full Disk Access, which is the whole disk.
            """
        return text
    }

    private static func block(_ rows: [(String, String)]) -> String {
        let width = rows.map(\.0.count).max() ?? 0
        return rows.map { label, value in
            "  \(label.padding(toLength: width, withPad: " ", startingAt: 0)) \(value)"
        }.joined(separator: "\n")
    }
}
