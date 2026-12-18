import AppKit
import Foundation
import PDFKit

extension Engine {

    struct OutlineEntry {
        let indexPath: [Int]
        let node: PDFOutline
    }

    static func descendants(of node: PDFOutline) -> Int {
        (0..<node.numberOfChildren).reduce(0) { total, index in
            total + 1 + (node.child(at: index).map(descendants(of:)) ?? 0)
        }
    }

    static func flatten(_ root: PDFOutline?) -> (entries: [OutlineEntry], tooDeep: Int) {
        guard let root else { return ([], 0) }
        var entries: [OutlineEntry] = []
        var tooDeep = 0
        func walk(_ node: PDFOutline, path: [Int]) {
            guard path.count < ToolCatalog.maximumOutlineDepth else {
                tooDeep += descendants(of: node)
                return
            }
            for index in 0..<node.numberOfChildren {
                guard let child = node.child(at: index) else { continue }
                let childPath = path + [index]
                entries.append(OutlineEntry(indexPath: childPath, node: child))
                walk(child, path: childPath)
            }
        }
        walk(root, path: [])
        return (entries, tooDeep)
    }

    static func outlineRow(
        _ entry: OutlineEntry, in document: PDFDocument, clipper: inout Format.Clipper
    ) -> Value {
        let label = entry.node.label.map {
            clipper.clip(
                Format.oneLine($0), field: "label", width: ToolCatalog.outlineLabelWidth,
                readWith: "pdf_list_outline with indexPath")
        }
        return [
            "indexPath": .array(entry.indexPath.map(Value.int)),
            "label": Format.text(label), "isOpen": .bool(entry.node.isOpen),
            "numberOfChildren": .int(entry.node.numberOfChildren),
            "destination": destinationValue(entry.node.destination, in: document),
            "action": actionValue(entry.node.action, in: document, clipper: &clipper),
        ]
    }

    struct Edit {
        let node: PDFOutline
        let destination: Bool
        let action: Bool

        init(_ node: PDFOutline, setting reader: Arguments) {
            self.node = node
            destination = reader.has("destination")
            action = reader.has("action")
        }
    }

    static func outlineSignature(_ node: PDFOutline, in document: PDFDocument, for edit: Edit)
        -> String
    {
        var scratch = Format.Clipper()
        var fields: [String: Value] = ["label": Format.text(node.label)]
        if edit.destination { fields["destination"] = destinationValue(node.destination, in: document) }
        if edit.action { fields["action"] = actionValue(node.action, in: document, clipper: &scratch) }
        return Format.json(.object(fields))
    }

    static func wholeOutlineRow(
        _ entry: OutlineEntry, in document: PDFDocument, window: (offset: Int, size: Int),
        clipper: inout Format.Clipper
    ) -> Value {
        guard case .object(var fields) = outlineRow(entry, in: document, clipper: &clipper) else {
            return .null
        }
        func windowed(_ text: String, field: String) -> Value {
            let part = ToolStandard.window(
                of: text, characterOffset: window.offset, maxCharacters: window.size, label: field)
            if let notice = part.notice { clipper.extraNotices.append(notice) }
            return .string(part.text)
        }
        clipper.discard(field: "label")
        clipper.discard(field: "action.URL")
        fields["label"] = entry.node.label.map { windowed($0, field: "label") } ?? .null
        if case .object(var action)? = fields["action"] {
            switch entry.node.action {
            case let link as PDFActionURL:
                action["URL"] = link.url.map { windowed($0.absoluteString, field: "action.URL") } ?? .null
            case let remote as PDFActionRemoteGoTo:
                action["URL"] = (remote.value(forKey: "URL") as? URL)
                    .map { windowed($0.absoluteString, field: "action.URL") } ?? .null
            default: break
            }
            fields["action"] = .object(action)
        }
        return .object(fields)
    }

    static func node(at indexPath: [Int], in root: PDFOutline, argument: String) throws -> PDFOutline {
        var node = root
        for (depth, index) in indexPath.enumerated() {
            guard index >= 0, index < node.numberOfChildren, let child = node.child(at: index) else {
                throw ToolError.badArgument(
                    name: argument,
                    reason:
                        "no outline entry at index \(index) (position \(depth) of the path; "
                        + "that level has \(node.numberOfChildren) entries)")
            }
            node = child
        }
        return node
    }

    static func indexPath(_ reader: Arguments, _ name: String) throws -> [Int] {
        try reader.wholeNumbers(
            name, in: ToolCatalog.annotationIndexRange, maximum: ToolCatalog.maximumOutlineDepth) ?? []
    }

    static func configure(
        _ node: PDFOutline, from reader: Arguments, in document: PDFDocument, isNew: Bool
    ) throws {
        if let label = try reader.verbatimString("label") { node.label = label }
        if isNew, !reader.has("label") { throw ToolError.missingArgument("\(reader.contextName).label") }
        if let isOpen = try reader.bool("isOpen") { node.isOpen = isOpen }
        let destinationReader = try reader.object("destination")
        let actionReader = try reader.object("action")
        if destinationReader != nil, actionReader != nil {
            throw ToolError.badArgument(
                name: "destination", reason: "give a destination or an action, not both")
        }
        if let destinationReader {
            node.destination = try destination(from: destinationReader, in: document)
        }
        if let actionReader { node.action = try action(from: actionReader, in: document) }
    }

    static func ensureOutlineRoot(_ document: PDFDocument) -> PDFOutline {
        if let root = document.outlineRoot { return root }
        let root = PDFOutline()
        document.outlineRoot = root
        return root
    }
}
