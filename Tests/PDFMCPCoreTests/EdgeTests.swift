import Foundation
import PDFKit
import Testing

@testable import PDFMCPCore

@Suite("Edges")
struct EdgeTests {

    private func fixture(pages: Int = 3) throws -> (Workspace, String) {
        let workspace = try Workspace()
        let path = workspace.makeTextPDF(
            "report.pdf", pages: (0..<pages).map { ["Page \($0) has some words to find"] })
        return (workspace, path)
    }

    private func annotated(_ workspace: Workspace, _ path: String, count: Int, contents: String = "note") async throws -> String {
        let output = workspace.path("annotated-\(count).pdf")
        let items: [Value] = (0..<count).map {
            ["pageIndex": 0, "type": "Square", "bounds": ["x": .int($0), "y": 1, "width": 5, "height": 5],
             "properties": ["contents": .string(contents)]]
        }
        _ = try await workspace.succeed(
            "pdf_add_annotation",
            ["path": .string(path), "outputURL": .string(output), "annotations": .array(items)])
        return output
    }

    @Test("A quantity outside its range is moved and said so; an identifier is refused one past its bound")
    func quantities() async throws {
        let (workspace, path) = try fixture()
        let low = try await workspace.succeed("pdf_list_pages", ["path": .string(path), "limit": 0])
        #expect(low.contains("limit=0 is outside 1–30; 1 was used."))
        let high = try await workspace.succeed("pdf_list_pages", ["path": .string(path), "limit": 31])
        #expect(high.contains("limit=31 is outside 1–30; 30 was used."))
        let past = try await workspace.succeed("pdf_list_pages", ["path": .string(path), "offset": 50])
        #expect(past.contains("Showing 0 of 3 pages: offset=50 is past the end. That is all."))
        let characters = try await workspace.succeed(
            "pdf_get_text", ["path": .string(path), "max_characters": 16_001, "character_offset": -1])
        #expect(characters.contains("max_characters=16001 is outside 1–16000; 16000 was used."))
        #expect(characters.contains("character_offset=-1 is outside 0–10000000; 0 was used."))

        let page = try await workspace.fail(
            "pdf_list_annotations", ["path": .string(path), "pageIndex": 100_000])
        #expect(page.contains("a whole number from 0 to 99999 was expected"))
        let index = try await workspace.fail(
            "pdf_list_annotations", ["path": .string(path), "pageIndex": 0, "index": 100_001])
        #expect(index.contains("a whole number from 0 to 100000 was expected"))
        let many = try await workspace.fail(
            "pdf_remove_annotation",
            ["path": .string(path), "outputURL": .string(workspace.path("m.pdf")),
             "annotations": .array((0...ToolCatalog.maximumItems).map { _ in ["pageIndex": 0, "index": 0] })])
        #expect(many.contains("it has 201 entries; at most 200 are accepted"))
    }

    @Test("Pages of a result continue where the last ended")
    func secondPages() async throws {
        let (workspace, path) = try fixture(pages: 4)
        let first = try await workspace.succeed(
            "pdf_get_text", ["path": .string(path), "max_characters": 60])
        #expect(first.contains("Pass character_offset=60 for the rest."))
        let second = try await workspace.succeed(
            "pdf_get_text", ["path": .string(path), "max_characters": 60, "character_offset": 60])
        let whole = try await workspace.succeed("pdf_get_text", ["path": .string(path), "max_characters": 16_000])
        let body = { (text: String) in String(text[text.range(of: "\n\n")!.upperBound...]) }
        #expect(whole.contains(body(first)))
        #expect(second.contains("Text: characters 61–120 of at least"))

        let pagesText = try await workspace.succeed(
            "pdf_get_text", ["path": .string(path), "firstPageIndex": 0, "lastPageIndex": 1])
        #expect(pagesText.contains("Showing pageIndex 0–1 of pageIndex 0–3 (pages are numbered from 0). Pass firstPageIndex=2 for the next pages."))
        let tail = try await workspace.succeed(
            "pdf_get_text", ["path": .string(path), "firstPageIndex": 2])
        #expect(tail.contains("Showing pageIndex 2–3 of pageIndex 0–3 (pages are numbered from 0). That is all."))

        let hits = try await workspace.succeed(
            "pdf_find_string",
            ["path": .string(path), "query": "words", "limit": 3, "options": ["literal"]])
        #expect(hits.hasPrefix("Showing 1–3 of 4 hits. Pass offset=3 for the next page."))
        let rest = try await workspace.succeed(
            "pdf_find_string", ["path": .string(path), "query": "words", "limit": 3, "offset": 3])
        #expect(rest.contains("Showing 4–4 of 4 hits. That is all."))

        let output = try await annotated(workspace, path, count: 5)
        let firstRows = try await workspace.succeed(
            "pdf_list_annotations", ["path": .string(output), "limit": 2])
        #expect(firstRows.hasPrefix("Showing 1–2 of 5 annotations. Pass offset=2 for the next page."))
        let lastRows = try await workspace.json(
            "pdf_list_annotations", ["path": .string(output), "limit": 2, "offset": 2])
        #expect(lastRows["annotations"]?.list.first?["index"]?.intValue == 2)
        #expect(lastRows["annotations"]?.list.first?["bounds"]?["x"]?.intValue == 2)
    }

    @Test("Text with nothing in it says what that does not prove, and range overflow is refused")
    func emptyAndOverflow() async throws {
        let workspace = try Workspace()
        let image = workspace.makeImage("scan.png")
        let scan = workspace.path("scan.pdf")
        _ = try await workspace.succeed(
            "pdf_insert_images", ["outputURL": .string(scan), "images": [["path": .string(image)]]])
        let text = try await workspace.succeed("pdf_get_text", ["path": .string(scan)])
        #expect(text.contains("No text layer: pageIndex 0 holds no text PDFKit can read"))
        #expect(text.contains("pdf_render_pages"))
        #expect(text.contains("recognises text in images, from another server"))
        let overflow = try await workspace.fail(
            "pdf_get_text",
            ["path": .string(scan), "pageIndex": 0, "range": ["location": .int(Int.max), "length": 1]])
        #expect(overflow.contains("must not pass the page's"))
        let ignored = try await workspace.fail(
            "pdf_get_text", ["path": .string(scan), "limit": 5])
        #expect(ignored.contains("it needs pageIndex"))
        let alone = try await workspace.fail(
            "pdf_list_annotations", ["path": .string(scan), "max_characters": 5])
        #expect(alone.contains("it needs pageIndex and index together"))
    }

    @Test("Long fields are cut at a stated width and the result says so")
    func clipping() async throws {
        let (workspace, path) = try fixture()
        let title = String(repeating: "t", count: ToolCatalog.attributeWidth + 50)
        let attributes = workspace.path("long-title.pdf")
        _ = try await workspace.succeed(
            "pdf_set_document_attributes",
            ["path": .string(path), "outputURL": .string(attributes), "attributes": ["title": .string(title)]])
        let info = try await workspace.succeed("pdf_get_document", ["path": .string(attributes)])
        #expect(info.contains("documentAttributes.title is clipped to \(ToolCatalog.attributeWidth) characters in each row. Read one in full with pdf_get_document with attribute."))

        let label = String(repeating: "l", count: ToolCatalog.outlineLabelWidth + 5)
        let outlined = workspace.path("long-label.pdf")
        _ = try await workspace.succeed(
            "pdf_insert_outline",
            ["path": .string(path), "outputURL": .string(outlined),
             "items": [["parent": [], "label": .string(label)]]])
        let listed = try await workspace.succeed("pdf_list_outline", ["path": .string(outlined)])
        #expect(listed.contains("label is clipped to \(ToolCatalog.outlineLabelWidth) characters in each row. Read one in full with pdf_list_outline with indexPath."))

        let widgetValue = String(repeating: "v", count: 500)
        let widget = workspace.path("widget.pdf")
        _ = try await workspace.succeed(
            "pdf_add_annotation",
            ["path": .string(path), "outputURL": .string(widget),
             "annotations": [["pageIndex": 0, "type": "Widget", "bounds": ["x": 1, "y": 1, "width": 50, "height": 20],
                              "properties": ["widgetFieldType": "text", "fieldName": "f", "widgetStringValue": .string(widgetValue)]]]])
        let row = try await workspace.succeed("pdf_list_annotations", ["path": .string(widget)])
        #expect(row.contains("widgetStringValue is clipped to \(ToolCatalog.fieldValueWidth) characters in each row."))
        let whole = try await workspace.json(
            "pdf_list_annotations", ["path": .string(widget), "pageIndex": 0, "index": 0, "max_characters": 1000])
        #expect(whole["annotations"]?.list.first?["widgetStringValue"]?.stringValue == widgetValue)
    }

    @Test("Attributes PDFKit rewrites on its own are set and cleared as asked")
    func rewrittenAttributes() async throws {
        let (workspace, path) = try fixture()
        let output = workspace.path("producer.pdf")
        _ = try await workspace.succeed(
            "pdf_set_document_attributes",
            ["path": .string(path), "outputURL": .string(output),
             "attributes": ["producer": "Invented producer", "modificationDate": "2001-09-09T01:46:40Z"]])
        let info = try await workspace.json("pdf_get_document", ["path": .string(output)])
        #expect(info["documentAttributes"]?["producer"]?.stringValue == "Invented producer")
        #expect(info["documentAttributes"]?["modificationDate"]?.stringValue == "2001-09-09T01:46:40Z")
        let cleared = workspace.path("producer-cleared.pdf")
        _ = try await workspace.succeed(
            "pdf_set_document_attributes",
            ["path": .string(output), "outputURL": .string(cleared),
             "attributes": ["producer": nil, "modificationDate": nil]])
        let after = try await workspace.json("pdf_get_document", ["path": .string(cleared)])
        #expect(after["documentAttributes"]?["producer"] == nil)
        #expect(after["documentAttributes"]?["modificationDate"] == nil)
    }

    @Test("Arguments that do nothing are refused instead of ignored")
    func refusedInstead() async throws {
        let (workspace, path) = try fixture()
        let output = try await annotated(workspace, path, count: 1)
        let color = try await workspace.fail(
            "pdf_update_annotation",
            ["path": .string(output), "outputURL": .string(workspace.path("c.pdf")),
             "updates": [["pageIndex": 0, "index": 0, "properties": ["color": nil]]]])
        #expect(color.contains("null cannot clear it"))
        let empty = try await workspace.fail(
            "pdf_insert_pages",
            ["path": .string(path), "outputURL": .string(workspace.path("e.pdf")),
             "insertions": [["path": .string(path), "pageIndexes": []]]])
        #expect(empty.contains("omit it to insert every page"))
        let width = try await workspace.fail(
            "pdf_insert_pages",
            ["path": .string(path), "outputURL": .string(workspace.path("w.pdf")),
             "insertions": [["path": .string(path), "width": 10, "height": 10]]])
        #expect(width.contains("it goes with blank=true"))
    }

    @Test("A whitespace password unlocks and a huge page is refused before it is drawn")
    func passwordsAndPixels() async throws {
        let (workspace, path) = try fixture()
        let secured = workspace.path("spaces.pdf")
        _ = try await workspace.succeed(
            "pdf_write", ["path": .string(path), "outputURL": .string(secured), "ownerPassword": " secret "])
        let plain = workspace.path("spaces-plain.pdf")
        _ = try await workspace.succeed(
            "pdf_remove_password",
            ["path": .string(secured), "password": " secret ", "outputURL": .string(plain)])
        #expect(try workspace.document(plain).isEncrypted == false)

        let large = workspace.path("large.pdf")
        _ = try await workspace.succeed(
            "pdf_insert_pages",
            ["path": .string(path), "outputURL": .string(large), "insertions": [["blank": true, "width": 2000, "height": 2000]]])
        let redact = try await workspace.fail(
            "pdf_redact_pages",
            ["path": .string(large), "outputURL": .string(workspace.path("big.pdf")), "scale": 8,
             "redactions": [["pageIndex": 3, "rects": [["x": 0, "y": 0, "width": 1, "height": 1]]]]])
        #expect(redact.contains("pixels on a side"))
    }

    @Test("A deeper outline than the walk is said so, a long render list is capped with the next call, and the timeout error says what to check")
    func limits() async throws {
        let (workspace, path) = try fixture()
        var items: [Value] = []
        for depth in 0...ToolCatalog.maximumOutlineDepth {
            items.append(["parent": .array(Array(repeating: 0, count: depth).map(Value.int)), "label": "level \(depth)"])
        }
        let deep = workspace.path("deep.pdf")
        _ = try await workspace.succeed(
            "pdf_insert_outline", ["path": .string(path), "outputURL": .string(deep), "items": .array(items)])
        let listed = try await workspace.succeed("pdf_list_outline", ["path": .string(deep), "limit": 75])
        #expect(listed.contains("outline entries nested deeper than \(ToolCatalog.maximumOutlineDepth) levels are not listed and cannot be reached by this server."))

        let many = workspace.makeTextPDF(
            "many.pdf", pages: Array(repeating: ["x"], count: ToolCatalog.maximumRenderedPages + 1))
        let rendered = try await workspace.succeed(
            "pdf_render_pages", ["path": .string(many), "outputFolder": .string(workspace.path("all")), "scale": 0.1])
        #expect(rendered.contains("Rendering the first 100 of 101 pages. Pass pageIndexes starting at 100 for the rest (pages are numbered from 0)."))

        let status = try await workspace.succeed("pdf_status", [:])
        #expect(status.contains("create new files only in ~/Downloads"))
        let timedOut = ToolError.timedOut(seconds: 60, writes: true).message
        #expect(timedOut.contains("did not finish within 60 seconds"))
        #expect(timedOut.contains("outputFolder for pdf_render_pages"))
        #expect(ToolError.timedOut(seconds: 60, writes: false).message.contains("nothing was changed"))
    }

    @Test("An edit the document's permissions deny is reported, not returned as done")
    func deniedEdits() async throws {
        let (workspace, path) = try fixture()
        let output = try await annotated(workspace, path, count: 1)
        let secured = workspace.path("denied.pdf")
        _ = try await workspace.succeed(
            "pdf_write",
            ["path": .string(output), "outputURL": .string(secured), "ownerPassword": "owner",
             "userPassword": "user", "accessPermissions": []])
        let update = try await workspace.fail(
            "pdf_update_annotation",
            ["path": .string(secured), "password": "user", "outputURL": .string(workspace.path("u.pdf")),
             "updates": [["pageIndex": 0, "index": 0, "properties": ["contents": "changed"]]]])
        #expect(update.contains("did not keep the change"))
        let exchange = try await workspace.fail(
            "pdf_exchange_pages",
            ["path": .string(secured), "password": "user", "outputURL": .string(workspace.path("x.pdf")),
             "exchanges": [["pageIndexA": 0, "pageIndexB": 2]]])
        #expect(exchange.contains("did not keep the change"))
        #expect(!FileManager.default.fileExists(atPath: workspace.path("u.pdf")))
    }

    @Test("Capped lists, windowed single annotations, keyword lists and index lists keep to their stated bounds")
    func structuredBounds() async throws {
        let (workspace, path) = try fixture()
        let quads: [Value] = (0..<404).map { ["x": .int($0), "y": 1] }
        let capped = workspace.path("quads.pdf")
        _ = try await workspace.succeed(
            "pdf_add_annotation",
            ["path": .string(path), "outputURL": .string(capped),
             "annotations": [["pageIndex": 0, "type": "Highlight", "bounds": ["x": 0, "y": 0, "width": 500, "height": 5],
                              "properties": ["quadrilateralPoints": .array(quads)]]]])
        let row = try await workspace.succeed("pdf_list_annotations", ["path": .string(capped)])
        #expect(row.contains("quadrilateralPoints: Cut at 100 of 404 entries; the rest cannot be read again."))
        let withKeys = try await workspace.succeed(
            "pdf_list_annotations", ["path": .string(capped), "keys": ["/QuadPoints", "/Rect"]])
        #expect(withKeys.contains("keyValues: Cut at 100 of "))
        #expect(withKeys.contains("\"/Rect\""))
        let choices: [Value] = (0..<100).map { _ in .string(String(repeating: "c", count: 100)) }
        let choiceList = workspace.path("choices.pdf")
        _ = try await workspace.succeed(
            "pdf_add_annotation",
            ["path": .string(path), "outputURL": .string(choiceList),
             "annotations": [["pageIndex": 0, "type": "Widget", "bounds": ["x": 1, "y": 1, "width": 50, "height": 20],
                              "properties": ["widgetFieldType": "choice", "fieldName": "pick", "choices": .array(choices)]]]])
        let large = try await workspace.succeed(
            "pdf_list_annotations", ["path": .string(choiceList), "keys": ["/Opt"]])
        #expect(large.contains("/Opt of pageIndex 0 index 0 is larger than \(ToolCatalog.keyValuesWidth) characters and is not shown."))
        let single = try await workspace.succeed(
            "pdf_list_annotations",
            ["path": .string(capped), "pageIndex": 0, "index": 0, "keys": ["/Rect"], "max_characters": 16_000])
        #expect(single.utf16.count <= ToolStandard.longestResult)
        let tooManyKeys = try await workspace.fail(
            "pdf_list_annotations",
            ["path": .string(capped), "keys": .array((0..<11).map { .string("/K\($0)") })])
        #expect(tooManyKeys.contains("it has 11 entries; at most 10 are accepted"))

        let keywords: [Value] = (0..<60).map { _ in .string(String(repeating: "k", count: 1_500)) }
        let withKeywords = workspace.path("keywords.pdf")
        _ = try await workspace.succeed(
            "pdf_set_document_attributes",
            ["path": .string(path), "outputURL": .string(withKeywords), "attributes": ["keywords": .array(keywords)]])
        let info = try await workspace.succeed("pdf_get_document", ["path": .string(withKeywords)])
        #expect(info.utf16.count <= ToolStandard.longestResult)
        #expect(!info.contains("Narrow the call"))
        #expect(info.contains("documentAttributes.keywords: Cut at 20 of 60 entries"))

        let options = try await workspace.fail(
            "pdf_find_string", ["path": .string(path), "query": "a", "options": .array(Array(repeating: "literal", count: 5))])
        #expect(options.contains("it has 5 entries; at most 4 are accepted"))
        let permissions = try await workspace.fail(
            "pdf_write",
            ["path": .string(path), "outputURL": .string(workspace.path("p.pdf")), "ownerPassword": "o",
             "accessPermissions": .array(Array(repeating: "allowsCommenting", count: 9))])
        #expect(permissions.contains("it has 9 entries; at most 8 are accepted"))
        let withOutline = workspace.path("one-entry.pdf")
        _ = try await workspace.succeed(
            "pdf_insert_outline",
            ["path": .string(path), "outputURL": .string(withOutline), "items": [["parent": [], "label": "a"]]])
        let deepPath = try await workspace.fail(
            "pdf_remove_outline",
            ["path": .string(withOutline), "outputURL": .string(workspace.path("q.pdf")),
             "indexPaths": [.array(Array(repeating: 0, count: 33))]])
        #expect(deepPath.contains("it has 33 entries; at most 32 are accepted"))
        let removed = try await workspace.json(
            "pdf_remove_pages", ["path": .string(path), "outputURL": .string(workspace.path("r.pdf")), "pageIndexes": [0, 1]])
        #expect(removed["removedCount"]?.intValue == 2)
        let tooLong = try await workspace.fail(
            "pdf_render_pages",
            ["path": .string(path), "outputFolder": .string(workspace.path("o")), "namePrefix": .string(String(repeating: "n", count: 101))])
        #expect(tooLong.contains("at most 100 are accepted"))
    }

    @Test("A second page of the outline continues where the first ended")
    func secondPagesOfOutlineAndStatus() async throws {
        let (workspace, path) = try fixture()
        let items: [Value] = (0..<5).map { ["parent": [], "label": .string("entry \($0)")] }
        let outlined = workspace.path("five.pdf")
        _ = try await workspace.succeed(
            "pdf_insert_outline", ["path": .string(path), "outputURL": .string(outlined), "items": .array(items)])
        let first = try await workspace.succeed("pdf_list_outline", ["path": .string(outlined), "limit": 2])
        #expect(first.hasPrefix("Showing 1–2 of 5 outline entries. Pass offset=2 for the next page."))
        let last = try await workspace.succeed(
            "pdf_list_outline", ["path": .string(outlined), "limit": 2, "offset": 4])
        #expect(last.contains("Showing 5–5 of 5 outline entries. That is all."))
        #expect(last.contains("entry 4"))

        let selection = try await workspace.succeed(
            "pdf_get_text",
            ["path": .string(path), "pageIndex": 0, "rect": ["x": 0, "y": 600, "width": 612, "height": 200],
             "byLine": true, "max_characters": 5])
        #expect(selection.contains("Selection: characters 1–5"))
    }
}
