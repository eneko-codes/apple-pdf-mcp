import AppKit
import Foundation
import PDFKit

extension Engine {

    static func getDocument(_ path: ScopedPath, password: String?) throws -> (
        fields: [String: Value], clipper: Format.Clipper
    ) {
        let document = try open(path, password: password)
        var clipper = Format.Clipper()
        var fields: [String: Value] = [
            "path": .string(path.path),
            "majorVersion": .int(document.majorVersion), "minorVersion": .int(document.minorVersion),
            "isEncrypted": .bool(document.isEncrypted), "isLocked": .bool(document.isLocked),
            "permissionsStatus": .string(permissionsStatus(document)),
            "pageCount": .int(document.pageCount),
        ]
        guard !document.isLocked else {
            fields["accessPermissions"] = .null
            return (fields, clipper)
        }
        let granted = document.accessPermissions
        var grantedNames: [Value] = []
        for entry in Names.accessPermissions where granted.rawValue & entry.flag.rawValue != 0 {
            grantedNames.append(.string(entry.name))
        }
        fields["accessPermissions"] = .array(grantedNames)
        fields["allowsPrinting"] = .bool(document.allowsPrinting)
        fields["allowsCopying"] = .bool(document.allowsCopying)
        fields["allowsDocumentChanges"] = .bool(document.allowsDocumentChanges)
        fields["allowsDocumentAssembly"] = .bool(document.allowsDocumentAssembly)
        fields["allowsContentAccessibility"] = .bool(document.allowsContentAccessibility)
        fields["allowsCommenting"] = .bool(document.allowsCommenting)
        fields["allowsFormFieldEntry"] = .bool(document.allowsFormFieldEntry)
        fields["outlineChildren"] = .int(document.outlineRoot?.numberOfChildren ?? 0)

        let attributes = document.documentAttributes ?? [:]
        var described: [String: Value] = [:]
        for (name, key) in Names.documentAttributes {
            guard let value = attributes[key.rawValue] else { continue }
            if let date = value as? Date {
                described[name] = Format.date(date)
            } else if let list = value as? [String] {
                described[name] = .array(
                    clipper.cap(
                        list, field: "documentAttributes.\(name)", count: ToolCatalog.listedEntries / 5,
                        readWith: "pdf_get_document with attribute").map {
                        .string(
                            clipper.clip($0, field: "documentAttributes.\(name)",
                                width: ToolCatalog.attributeWidth, readWith: "pdf_get_document with attribute"))
                    })
            } else if let text = value as? String {
                described[name] = .string(
                    clipper.clip(
                        text, field: "documentAttributes.\(name)", width: ToolCatalog.attributeWidth,
                        readWith: "pdf_get_document with attribute"))
            }
        }
        fields["documentAttributes"] = .object(described)
        return (fields, clipper)
    }

    static func permissionsStatus(_ document: PDFDocument) -> String {
        switch document.permissionsStatus {
        case .none: return "none"
        case .user: return "user"
        case .owner: return "owner"
        @unknown default: return "unknown"
        }
    }

    static func pageRow(
        _ document: PDFDocument, index: Int, clipper: inout Format.Clipper,
        labelWindow: (offset: Int, size: Int)? = nil
    ) -> Value {
        guard let page = document.page(at: index) else { return .null }
        var label: String?
        if let text = page.label, let labelWindow {
            let part = ToolStandard.window(
                of: text, characterOffset: labelWindow.offset, maxCharacters: labelWindow.size,
                label: "label")
            if let notice = part.notice { clipper.extraNotices.append(notice) }
            label = part.text
        } else {
            label = page.label.map {
                clipper.clip($0, field: "label", width: ToolCatalog.shortFieldWidth,
                    readWith: "pdf_list_pages with pageIndex")
            }
        }
        var fields: [String: Value] = [
            "pageIndex": .int(index),
            "label": Format.text(label),
            "rotation": .int(page.rotation), "numberOfCharacters": .int(page.numberOfCharacters),
            "annotationCount": .int(page.annotations.count),
        ]
        for (name, box) in Names.displayBoxes {
            fields[name] = Format.rect(page.bounds(for: box))
        }
        return .object(fields)
    }

    struct TextRead {
        var text: String
        var complete: Bool
    }

    static func text(
        _ document: PDFDocument, firstPageIndex: Int, lastPageIndex: Int, characterLimit: Int
    ) -> TextRead {
        var parts: [String] = []
        var characters = 0
        var complete = true
        for index in firstPageIndex...lastPageIndex {
            guard characters < characterLimit else {
                complete = false
                break
            }
            guard let page = document.page(at: index) else { continue }
            let body = page.string ?? ""
            let part = "── pageIndex \(index) ──\n" + body
            parts.append(part)
            characters += part.count + 2
        }
        return TextRead(text: parts.joined(separator: "\n\n"), complete: complete)
    }

    enum Selector {
        case rect(CGRect)
        case range(NSRange)
        case word(CGPoint)
        case line(CGPoint)
        case between(CGPoint, CGPoint)
    }

    static func selection(_ page: PDFPage, _ selector: Selector) throws -> PDFSelection? {
        switch selector {
        case .rect(let rect): return page.selection(for: rect)
        case .range(let range):
            guard range.location >= 0, range.length >= 0,
                range.location <= page.numberOfCharacters,
                range.length <= page.numberOfCharacters - range.location
            else {
                throw ToolError.badArgument(
                    name: "range",
                    reason:
                        "location + length must not pass the page's \(page.numberOfCharacters) characters"
                )
            }
            return page.selection(for: range)
        case .word(let point): return page.selectionForWord(at: point)
        case .line(let point): return page.selectionForLine(at: point)
        case .between(let start, let end): return page.selection(from: start, to: end)
        }
    }

    static func selectionLines(_ selection: PDFSelection, on page: PDFPage) -> [Value] {
        let lines = selection.selectionsByLine()
        return lines.map { line in
            [
                "string": Format.text(line.string),
                "bounds": Format.rect(line.bounds(for: page)),
            ]
        }
    }

    static func pageRange(_ arguments: Arguments, in document: PDFDocument) throws
        -> ClosedRange<Int>?
    {
        let first = try arguments.optionalIdentifier("firstPageIndex", in: ToolCatalog.pageIndexRange)
        let last = try arguments.optionalIdentifier("lastPageIndex", in: ToolCatalog.pageIndexRange)
        guard first != nil || last != nil, document.pageCount > 0 else { return nil }
        let lower = first ?? 0
        let upper = last ?? document.pageCount - 1
        _ = try Engine.page(document, lower, argument: "firstPageIndex")
        _ = try Engine.page(document, upper, argument: "lastPageIndex")
        guard lower <= upper else {
            throw ToolError.badArgument(
                name: "lastPageIndex", reason: "it is before firstPageIndex (\(lower))")
        }
        return lower...upper
    }

    static func pagesShown(_ range: ClosedRange<Int>) -> String {
        range.lowerBound == range.upperBound
            ? "pageIndex \(range.lowerBound)" : "pageIndex \(range.lowerBound)–\(range.upperBound)"
    }

    static func rangeNotice(_ range: ClosedRange<Int>?, in document: PDFDocument, verb: String)
        -> String?
    {
        guard let range, range != 0...(document.pageCount - 1) else { return nil }
        return "Only \(pagesShown(range)) of pageIndex 0–\(document.pageCount - 1) \(verb) (pages are numbered from 0)."
    }

    static func find(
        _ document: PDFDocument, query: String, options: NSString.CompareOptions,
        pages: ClosedRange<Int>?
    ) -> [PDFSelection] {
        guard let pages, pages != 0...(document.pageCount - 1) else {
            return document.findString(query, withOptions: options)
        }
        return findInRange(document, query: query, options: options, pages: pages)
    }

    static func findInRange(
        _ document: PDFDocument, query: String, options: NSString.CompareOptions,
        pages: ClosedRange<Int>
    ) -> [PDFSelection] {
        let backwards = options.contains(.backwards)
        var start: PDFSelection?
        if backwards {
            for index in (pages.upperBound + 1)..<Swift.max(document.pageCount, pages.upperBound + 1) {
                if let page = document.page(at: index), page.numberOfCharacters > 0 {
                    start = page.selection(for: NSRange(location: 0, length: 1))
                    break
                }
            }
        } else {
            for index in stride(from: pages.lowerBound - 1, through: 0, by: -1) {
                if let page = document.page(at: index), page.numberOfCharacters > 0 {
                    start = page.selection(for: NSRange(location: page.numberOfCharacters - 1, length: 1))
                    break
                }
            }
        }
        var hits: [PDFSelection] = []
        var previous: (page: Int, location: Int)?
        var from = start
        while let hit = document.findString(query, fromSelection: from, withOptions: options),
            let page = hit.pages.first
        {
            let index = document.index(for: page)
            let location = hit.range(at: 0, on: page).location
            if let previous, previous == (index, location) { break }
            previous = (index, location)
            if backwards ? index < pages.lowerBound : index > pages.upperBound { break }
            if pages.contains(index) { hits.append(hit) }
            from = hit
        }
        return hits
    }

    static func attributeText(_ document: PDFDocument, _ name: String) -> String? {
        guard let key = Names.documentAttributes.first(where: { $0.name == name })?.key,
            let value = document.documentAttributes?[key.rawValue]
        else { return nil }
        if let date = value as? Date {
            return Format.date(date).stringValue
        }
        if let list = value as? [String] { return list.joined(separator: ", ") }
        return value as? String
    }

    static func outlineIndexPath(of node: PDFOutline) -> [Int] {
        var path: [Int] = []
        var current = node
        while let parent = current.parent {
            path.insert(current.index, at: 0)
            current = parent
        }
        return path
    }

    static func hitRow(
        _ document: PDFDocument, _ selection: PDFSelection, clipper: inout Format.Clipper
    ) -> Value {
        guard let page = selection.pages.first else { return .null }
        let range = selection.range(at: 0, on: page)
        var fields: [String: Value] = [
            "pageIndex": .int(document.index(for: page)),
            "range": ["location": .int(range.location), "length": .int(range.length)],
            "string": Format.text(selection.string),
            "bounds": Format.rect(selection.bounds(for: page)),
            "lines": .array(
                selection.selectionsByLine().map { Format.rect($0.bounds(for: page)) }),
        ]
        let item = document.outlineItem(for: selection)
        fields["outlineLabel"] = Format.text(
            item?.label.map {
                clipper.clip(
                    Format.oneLine($0), field: "outlineLabel", width: ToolCatalog.outlineLabelWidth,
                    readWith: "pdf_list_outline with the outlineIndexPath of the hit")
            })
        fields["outlineIndexPath"] = item.map { .array(outlineIndexPath(of: $0).map(Value.int)) } ?? .null
        return .object(fields)
    }
}
