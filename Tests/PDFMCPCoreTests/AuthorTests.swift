import Foundation
import PDFKit
import Testing

@testable import PDFMCPCore

@Suite("Annotation authors")
struct AuthorTests {

    private let accountName = NSFullUserName()

    private func fixture() throws -> (Workspace, String, String) {
        try #require(!accountName.isEmpty, "this account has no full name, so there is nothing to look for")
        let workspace = try Workspace()
        let source = workspace.path("annotated.pdf")
        try AnnotatedFixture.document().data.write(to: URL(fileURLWithPath: source))
        let other = workspace.path("other.pdf")
        try AnnotatedFixture.document().data.write(to: URL(fileURLWithPath: other))
        return (workspace, source, other)
    }

    private func holdsName(in text: String, file: String?) throws -> Bool {
        if PDFBytes.encodings(of: accountName).contains(where: { text.utf8.starts(with: $0) || Data(text.utf8).range(of: $0) != nil }) {
            return true
        }
        guard let file else { return false }
        let document = try #require(PDFDocument(url: URL(fileURLWithPath: file)))
        if document.isLocked { return false }
        for index in 0..<document.pageCount {
            for annotation in document.page(at: index)?.annotations ?? []
            where annotation.userName == accountName { return true }
        }
        return PDFBytes.holds(accountName, in: try Data(contentsOf: URL(fileURLWithPath: file)))
    }

    @Test("The sources hold no author, so any name found in an output came from PDFKit")
    func sourcesAreClean() throws {
        let (workspace, source, _) = try fixture()
        let bytes = try Data(contentsOf: URL(fileURLWithPath: source))
        let present = PDFBytes.holds(accountName, in: bytes)
        #expect(!present)
        let document = try workspace.document(source)
        let annotated = (0..<document.pageCount).flatMap { document.page(at: $0)?.annotations ?? [] }
        #expect(annotated.count == 10)
        #expect(annotated.allSatisfy { $0.userName == nil })
    }

    @Test("No tool that adds, copies or rewrites annotations writes the account's name, or says it")
    func noToolWritesTheName() async throws {
        let (workspace, source, other) = try fixture()
        let box: Value = ["x": 72, "y": 500, "width": 100, "height": 20]
        let types = ["Text", "Link", "FreeText", "Line", "Square", "Circle", "Highlight", "Underline", "StrikeOut", "Ink", "Stamp", "Popup"]
        var added: [Value] = types.map { ["pageIndex": 0, "type": .string($0), "bounds": box] }
        added.append(["pageIndex": 0, "type": "Text", "bounds": box, "properties": ["contents": "with contents", "iconType": "note"]])
        added.append(["pageIndex": 1, "type": "Highlight", "bounds": box, "properties": ["color": "#FFFF00"]])
        added.append(["pageIndex": 1, "type": "Widget", "bounds": box, "properties": ["widgetFieldType": "text", "fieldName": "x", "widgetStringValue": "y"]])
        let calls: [(String, [String: Value])] = [
            ("pdf_add_annotation", ["annotations": .array(added)]),
            ("pdf_add_annotation", ["annotations": [["pageIndex": 0, "type": "Square", "bounds": box, "properties": ["userName": .null]]]]),
            ("pdf_update_annotation", ["updates": [["pageIndex": 0, "index": 0, "properties": ["contents": "changed", "color": "#00FF00"]], ["pageIndex": 0, "index": 2, "properties": ["contents": "other"]]]]),
            ("pdf_remove_annotation", ["annotations": [["pageIndex": 0, "index": 1]]]),
            ("pdf_insert_pages", ["insertions": [["path": .string(other)], ["blank": true]]]),
            ("pdf_insert_pages", ["at": 0, "insertions": [["path": .string(other), "pageIndexes": [1, 0]]]]),
            ("pdf_remove_pages", ["pageIndexes": [1]]),
            ("pdf_exchange_pages", ["exchanges": [["pageIndexA": 0, "pageIndexB": 1]]]),
            ("pdf_update_page", ["updates": [["pageIndex": 0, "rotation": 90]]]),
            ("pdf_set_document_attributes", ["attributes": ["title": "A title"]]),
            ("pdf_write", [:]),
            ("pdf_write", ["burnInAnnotations": true]),
            ("pdf_write", ["ownerPassword": "owner", "accessPermissions": ["allowsCommenting"]]),
            ("pdf_insert_outline", ["items": [["parent": [], "label": "Top", "destination": ["pageIndex": 0, "point": ["x": 0, "y": 700]]]]]),
            ("pdf_redact_pages", ["redactions": [["pageIndex": 0, "rects": [["x": 0, "y": 0, "width": 50, "height": 50]]]]]),
            ("pdf_remove_pages", ["pageIndexes": [0]]),
        ]
        for (position, call) in calls.enumerated() {
            var arguments = call.1
            let output = workspace.path("out-\(position).pdf")
            arguments["path"] = .string(source)
            arguments["outputURL"] = .string(output)
            let text = try await workspace.succeed(call.0, arguments)
            let leaked = try holdsName(in: text, file: output)
            #expect(!leaked, "\(call.0) (call \(position)) holds the account's name")
        }
    }

    @Test("A document written by one tool and then copied or listed by others still holds no name")
    func chainsStayClean() async throws {
        let (workspace, source, _) = try fixture()
        let added = workspace.path("added.pdf")
        _ = try await workspace.succeed(
            "pdf_add_annotation",
            ["path": .string(source), "outputURL": .string(added),
             "annotations": [["pageIndex": 0, "type": "FreeText", "bounds": ["x": 10, "y": 10, "width": 50, "height": 20], "properties": ["contents": "x"]]]])
        let copied = workspace.path("copied.pdf")
        _ = try await workspace.succeed(
            "pdf_insert_pages", ["path": .string(source), "outputURL": .string(copied), "insertions": [["path": .string(added)]]])
        let listed = try await workspace.succeed("pdf_list_annotations", ["path": .string(copied), "limit": 25])
        let leaked = try holdsName(in: listed, file: copied)
        #expect(!leaked)
        let named = try await workspace.succeed(
            "pdf_add_annotation",
            ["path": .string(source), "outputURL": .string(workspace.path("named.pdf")),
             "annotations": [["pageIndex": 0, "type": "Square", "bounds": ["x": 10, "y": 10, "width": 50, "height": 20], "properties": ["userName": "Reviewer"]]]])
        #expect(!named.isEmpty)
        let reviewer = try await workspace.succeed(
            "pdf_list_annotations", ["path": .string(workspace.path("named.pdf")), "type": "Square", "limit": 25])
        #expect(reviewer.contains("\"userName\":\"Reviewer\""))
    }
}
