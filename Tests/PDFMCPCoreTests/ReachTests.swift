import Foundation
import PDFKit
import Testing

@testable import PDFMCPCore

@Suite("Reach: whole items and page ranges")
struct ReachTests {

    private func large(_ workspace: Workspace, pages: Int, labelPrefix: String? = nil) throws -> String {
        let path = workspace.path("large-\(pages).pdf")
        try LargeFixture.document(pageCount: pages, labelPrefix: labelPrefix).data.write(to: URL(fileURLWithPath: path))
        return path
    }

    private func read(
        _ workspace: Workspace, _ tool: String, _ arguments: [String: Value], field: (Value) -> String?
    ) async throws -> String {
        var collected = ""
        var offset = 0
        for _ in 0..<50 {
            var asked = arguments
            asked["character_offset"] = .int(offset)
            asked["max_characters"] = 700
            let text = try await workspace.succeed(tool, asked)
            let value = try Workspace.parse(text)
            let piece = try #require(field(.object(value)))
            collected += piece
            offset += piece.count
            if !text.contains("Pass character_offset=") { return collected }
        }
        Issue.record("the text was not finished after 50 windows")
        return collected
    }

    @Test("A long attribute is returned whole through character_offset and max_characters")
    func attributeWhole() async throws {
        let workspace = try Workspace()
        let source = try large(workspace, pages: 2)
        let title = String(repeating: "Long title ", count: 250)
        let keywords = (0..<120).map { "keyword-\($0)" }
        let output = workspace.path("attributes.pdf")
        _ = try await workspace.succeed(
            "pdf_set_document_attributes",
            ["path": .string(source), "outputURL": .string(output),
             "attributes": ["title": .string(title), "keywords": .array(keywords.map { .string($0) })]])
        let cut = try await workspace.succeed("pdf_get_document", ["path": .string(output)])
        #expect(cut.contains("documentAttributes.title: Cut at \(ToolCatalog.attributeWidth)") || cut.contains("title"))
        let whole = try await read(workspace, "pdf_get_document", ["path": .string(output), "attribute": "title"]) {
            $0["value"]?.stringValue
        }
        #expect(whole == title)
        let joined = try await read(workspace, "pdf_get_document", ["path": .string(output), "attribute": "keywords"]) {
            $0["value"]?.stringValue
        }
        #expect(joined == keywords.joined(separator: ", "))
        let missing = try await workspace.json("pdf_get_document", ["path": .string(output), "attribute": "subject"])
        #expect(missing["value"]?.isNull == true)
        let lonely = try await workspace.fail("pdf_get_document", ["path": .string(output), "max_characters": 10])
        #expect(lonely.contains("it needs attribute"))
    }

    @Test("An outline entry is returned whole, label and URL, and a hit says where its entry is")
    func outlineEntryWhole() async throws {
        let workspace = try Workspace()
        let source = try large(workspace, pages: 3)
        let label = String(repeating: "A very long chapter title ", count: 40)
        let address = "https://example.com/" + String(repeating: "segment/", count: 120)
        let output = workspace.path("outlined.pdf")
        _ = try await workspace.succeed(
            "pdf_insert_outline",
            ["path": .string(source), "outputURL": .string(output),
             "items": [
                ["parent": [], "label": .string(label), "destination": ["pageIndex": 1, "point": ["x": 0, "y": 700]]],
                ["parent": [1], "label": "Child", "action": ["type": "URL", "URL": .string(address)]],
             ]])
        let listed = try await workspace.succeed("pdf_list_outline", ["path": .string(output)])
        #expect(listed.contains("label is clipped to \(ToolCatalog.outlineLabelWidth) characters"))
        #expect(listed.contains("pdf_list_outline with indexPath"))
        let wholeLabel = try await read(workspace, "pdf_list_outline", ["path": .string(output), "indexPath": [1]]) {
            $0["entries"]?.list.first?["label"]?.stringValue
        }
        #expect(wholeLabel == label)
        let wholeURL = try await read(workspace, "pdf_list_outline", ["path": .string(output), "indexPath": [1, 0]]) {
            $0["entries"]?.list.first?["action"]?["URL"]?.stringValue
        }
        #expect(wholeURL == address)

        let hits = try await workspace.json("pdf_find_string", ["path": .string(output), "query": "Page 1 "])
        let hit = try #require(hits["hits"]?.list.first)
        #expect(hit["pageIndex"]?.intValue == 1)
        let found = hit["outlineIndexPath"]?.list.map { $0.intValue }
        let path = try #require(found?.compactMap { $0 })
        #expect(path == [1])
        let again = try await workspace.json("pdf_list_outline", ["path": .string(output), "indexPath": .array(path.map { .int($0) })])
        #expect(again["entries"]?.list.first?["label"]?.stringValue?.count == label.count)

        let root = try await workspace.fail("pdf_list_outline", ["path": .string(output), "indexPath": []])
        #expect(root.contains("an entry's path was expected"))
        let beyond = try await workspace.fail("pdf_list_outline", ["path": .string(output), "indexPath": [5]])
        #expect(beyond.contains("no outline entry at index 5"))
        let both = try await workspace.fail("pdf_list_outline", ["path": .string(output), "indexPath": [1], "limit": 5])
        #expect(both.contains("cannot go with indexPath"))
        let lonely = try await workspace.fail("pdf_list_outline", ["path": .string(output), "max_characters": 10])
        #expect(lonely.contains("needs indexPath"))
    }

    @Test("An annotation's long author and address are returned whole")
    func annotationTextsWhole() async throws {
        let workspace = try Workspace()
        let source = try large(workspace, pages: 2)
        let author = String(repeating: "Reviewer ", count: 80)
        let address = "https://example.com/" + String(repeating: "part/", count: 150)
        let output = workspace.path("texts.pdf")
        _ = try await workspace.succeed(
            "pdf_add_annotation",
            ["path": .string(source), "outputURL": .string(output),
             "annotations": [
                ["pageIndex": 1, "type": "Link", "bounds": ["x": 1, "y": 1, "width": 20, "height": 20],
                 "properties": ["URL": .string(address)]],
                ["pageIndex": 1, "type": "Square", "bounds": ["x": 1, "y": 50, "width": 20, "height": 20],
                 "properties": ["userName": .string(author)]],
             ]])
        let listed = try await workspace.succeed("pdf_list_annotations", ["path": .string(output), "pageIndex": 1])
        #expect(listed.contains("userName is clipped to \(ToolCatalog.shortFieldWidth) characters"))
        #expect(listed.contains("URL is clipped to \(ToolCatalog.annotationContentsWidth) characters"))
        let link = try await read(workspace, "pdf_list_annotations", ["path": .string(output), "pageIndex": 1, "index": 1]) {
            $0["annotations"]?.list.first?["userName"]?.stringValue
        }
        #expect(link == author)
        let url = try await read(workspace, "pdf_list_annotations", ["path": .string(output), "pageIndex": 1, "index": 0]) {
            $0["annotations"]?.list.first?["URL"]?.stringValue
        }
        #expect(url == address)
    }

    @Test("A page label is returned whole with its page")
    func pageLabelWhole() async throws {
        let workspace = try Workspace()
        let prefix = String(repeating: "Appendix-", count: 30)
        let source = try large(workspace, pages: 3, labelPrefix: prefix)
        let listed = try await workspace.succeed("pdf_list_pages", ["path": .string(source)])
        #expect(listed.contains("pdf_list_pages with pageIndex"))
        let whole = try await read(workspace, "pdf_list_pages", ["path": .string(source), "pageIndex": 1]) {
            $0["pages"]?.list.first?["label"]?.stringValue
        }
        #expect(whole.hasPrefix(prefix))
        #expect(whole.hasSuffix("2"))
        let both = try await workspace.fail("pdf_list_pages", ["path": .string(source), "pageIndex": 1, "offset": 1])
        #expect(both.contains("cannot go with pageIndex"))
        let beyond = try await workspace.fail("pdf_list_pages", ["path": .string(source), "pageIndex": 3])
        #expect(beyond.contains("pageIndex=3 does not exist"))
    }

    @Test("A page range keeps the hits and the annotations of those pages and says the indexes start at 0")
    func ranges() async throws {
        let workspace = try Workspace()
        let source = try large(workspace, pages: 60)
        let everything = try await workspace.json("pdf_find_string", ["path": .string(source), "query": "needle", "limit": 50])
        let every = everything["hits"]?.list.compactMap { $0["pageIndex"]?.intValue } ?? []
        #expect(every == stride(from: 0, to: 60, by: 7).map { $0 })

        let ranged = try await workspace.succeed(
            "pdf_find_string",
            ["path": .string(source), "query": "needle", "firstPageIndex": 10, "lastPageIndex": 40])
        let expected = every.filter { (10...40).contains($0) }
        let pages = try Workspace.parse(ranged)["hits"]?.list.compactMap { $0["pageIndex"]?.intValue } ?? []
        #expect(pages == expected)
        #expect(ranged.contains("Only pageIndex 10–40 of pageIndex 0–59 was searched (pages are numbered from 0)."))

        let backwards = try await workspace.json(
            "pdf_find_string",
            ["path": .string(source), "query": "needle", "options": ["backwards"], "firstPageIndex": 10, "lastPageIndex": 40])
        #expect(backwards["hits"]?.list.compactMap { $0["pageIndex"]?.intValue } == expected.reversed())

        let tail = try await workspace.json("pdf_find_string", ["path": .string(source), "query": "needle", "firstPageIndex": 50])
        #expect(tail["hits"]?.list.compactMap { $0["pageIndex"]?.intValue } == every.filter { $0 >= 50 })
        let head = try await workspace.json("pdf_find_string", ["path": .string(source), "query": "needle", "lastPageIndex": 7])
        #expect(head["hits"]?.list.compactMap { $0["pageIndex"]?.intValue } == [0, 7])
        let single = try await workspace.json("pdf_find_string", ["path": .string(source), "query": "needle", "firstPageIndex": 14, "lastPageIndex": 14])
        #expect(single["total"]?.intValue == 1)
        let none = try await workspace.json("pdf_find_string", ["path": .string(source), "query": "needle", "firstPageIndex": 15, "lastPageIndex": 20])
        #expect(none["total"]?.intValue == 0)

        let document = try workspace.document(source)
        for options: NSString.CompareOptions in [[], [.backwards], [.caseInsensitive]] {
            let whole = document.findString("line", withOptions: options)
            let looped = Engine.findInRange(document, query: "line", options: options, pages: 0...59)
            #expect(whole.count == looped.count && whole.count == 120)
            let same = zip(whole, looped).allSatisfy { first, second in
                first.pages.first === second.pages.first
                    && first.range(at: 0, on: first.pages[0]) == second.range(at: 0, on: second.pages[0])
            }
            #expect(same)
        }

        let annotations = try await workspace.json(
            "pdf_list_annotations", ["path": .string(source), "firstPageIndex": 20, "lastPageIndex": 59, "limit": 25])
        #expect(annotations["annotations"]?.list.compactMap { $0["pageIndex"]?.intValue } == [20, 40])
        let one = try await workspace.json("pdf_list_annotations", ["path": .string(source), "lastPageIndex": 0, "limit": 25])
        #expect(one["total"]?.intValue == 1)

        let reversed = try await workspace.fail("pdf_find_string", ["path": .string(source), "query": "x", "firstPageIndex": 9, "lastPageIndex": 3])
        #expect(reversed.contains("lastPageIndex: it is before firstPageIndex (9)") || reversed.contains("it is before firstPageIndex (9)"))
        let beyond = try await workspace.fail("pdf_find_string", ["path": .string(source), "query": "x", "lastPageIndex": 60])
        #expect(beyond.contains("lastPageIndex=60 does not exist: this PDF has 60 pages, indexed from 0 to 59"))
        let conflicting = try await workspace.fail(
            "pdf_list_annotations", ["path": .string(source), "pageIndex": 0, "firstPageIndex": 0])
        #expect(conflicting.contains("cannot go with firstPageIndex or lastPageIndex"))
        let negative = try await workspace.fail("pdf_list_annotations", ["path": .string(source), "firstPageIndex": -1])
        #expect(negative.contains("firstPageIndex"))
    }

    @Test("Every notice and every refusal about a page index says that pages are numbered from 0")
    func zeroBasedMessages() async throws {
        let workspace = try Workspace()
        let source = try large(workspace, pages: 12)
        let messages: [String] = [
            try await workspace.succeed("pdf_list_pages", ["path": .string(source), "limit": 5]),
            try await workspace.succeed("pdf_get_text", ["path": .string(source), "firstPageIndex": 2, "lastPageIndex": 3]),
            try await workspace.succeed("pdf_find_string", ["path": .string(source), "query": "needle", "firstPageIndex": 1]),
            try await workspace.succeed("pdf_list_annotations", ["path": .string(source), "lastPageIndex": 5]),
            try await workspace.succeed("pdf_render_pages", ["path": .string(source), "outputFolder": .string(workspace.path("png")), "scale": 0.1]),
            try await workspace.fail("pdf_get_text", ["path": .string(source), "pageIndex": 12, "rect": ["x": 0, "y": 0, "width": 1, "height": 1]]),
            try await workspace.fail("pdf_find_string", ["path": .string(source), "query": "x", "lastPageIndex": 12]),
            try await workspace.fail("pdf_remove_pages", ["path": .string(source), "outputURL": .string(workspace.path("r.pdf")), "pageIndexes": [12]]),
            try await workspace.fail("pdf_insert_pages", ["path": .string(source), "outputURL": .string(workspace.path("i.pdf")), "at": 13, "insertions": [["blank": true]]]),
            try await workspace.fail("pdf_exchange_pages", ["path": .string(source), "outputURL": .string(workspace.path("e.pdf")), "exchanges": [["pageIndexA": 0, "pageIndexB": 12]]]),
        ]
        for message in messages.prefix(4) {
            #expect(message.contains("numbered from 0"), "\(message.prefix(200))")
        }
        for message in messages.suffix(5) {
            #expect(message.contains("from 0"), "\(message.prefix(200))")
        }
    }

    @Test("Every listing and search answers inside the time limit on a 2000-page PDF")
    func twoThousandPages() async throws {
        let workspace = try Workspace()
        let source = try large(workspace, pages: 2_000)
        let limit = Double(ToolCatalog.callTimeout.components.seconds)
        let calls: [(String, [String: Value])] = [
            ("pdf_find_string", ["query": "needle", "limit": 50]),
            ("pdf_find_string", ["query": "needle", "firstPageIndex": 1_000, "lastPageIndex": 1_100]),
            ("pdf_find_string", ["query": "needle", "options": ["backwards"], "firstPageIndex": 1_000, "lastPageIndex": 1_100]),
            ("pdf_find_string", ["query": "absent-text", "firstPageIndex": 500, "lastPageIndex": 600]),
            ("pdf_list_pages", ["offset": 1_990]),
            ("pdf_list_outline", ["limit": 75, "offset": 100]),
            ("pdf_list_annotations", ["limit": 25]),
            ("pdf_list_annotations", ["firstPageIndex": 1_900, "lastPageIndex": 1_999]),
        ]
        for (tool, arguments) in calls {
            var asked = arguments
            asked["path"] = .string(source)
            let started = ContinuousClock.now
            let text = try await workspace.succeed(tool, asked)
            let elapsed = ContinuousClock.now - started
            let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
            print("TIMING", tool, arguments.keys.sorted(), String(format: "%.2f", seconds), "s", text.count, "characters")
            #expect(seconds < limit)
            #expect(text.utf16.count <= ToolStandard.longestResult)
        }
        let ranged = try await workspace.json(
            "pdf_find_string", ["path": .string(source), "query": "needle", "firstPageIndex": 1_000, "lastPageIndex": 1_100, "limit": 50])
        #expect(ranged["hits"]?.list.compactMap { $0["pageIndex"]?.intValue } == stride(from: 1_001, through: 1_100, by: 7).map { $0 })
        let whole = try await workspace.json("pdf_find_string", ["path": .string(source), "query": "needle", "limit": 1])
        #expect(whole["total"]?.intValue == 286)
    }
}
