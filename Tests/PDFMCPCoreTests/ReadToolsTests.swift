import Foundation
import Testing

@testable import PDFMCPCore

@Suite("Reading tools")
struct ReadToolsTests {

    private func fixture() throws -> (Workspace, String) {
        let workspace = try Workspace()
        let path = workspace.makeTextPDF(
            "report.pdf",
            pages: [
                ["Hello world résumé", "Secret SSN 123-45-6789 here", "line three"],
                ["Second page text"], ["Third page"],
            ])
        return (workspace, path)
    }

    @Test("pdf_get_document reports the document and a locked one without refusing")
    func getDocument() async throws {
        let (workspace, path) = try fixture()
        let info = try await workspace.json("pdf_get_document", ["path": .string(path)])
        #expect(info["pageCount"]?.intValue == 3)
        #expect(info["isLocked"]?.boolValue == false)
        #expect(info["permissionsStatus"]?.stringValue == "owner")
        #expect(info["allowsCopying"]?.boolValue == true)

        let locked = workspace.path("locked.pdf")
        _ = try await workspace.succeed(
            "pdf_write",
            [
                "path": .string(path), "outputURL": .string(locked), "ownerPassword": "owner-secret",
                "userPassword": "user-secret", "accessPermissions": ["allowsCommenting"],
            ])
        let withoutPassword = try await workspace.json("pdf_get_document", ["path": .string(locked)])
        #expect(withoutPassword["isLocked"]?.boolValue == true)
        #expect(withoutPassword["isEncrypted"]?.boolValue == true)
        let unlocked = try await workspace.json(
            "pdf_get_document", ["path": .string(locked), "password": "user-secret"])
        #expect(unlocked["isLocked"]?.boolValue == false)
        #expect(unlocked["allowsCopying"]?.boolValue == false)
        #expect(unlocked["accessPermissions"]?.list.contains("allowsCommenting") == true)
    }

    @Test("pdf_list_pages pages its rows and announces the rest")
    func listPages() async throws {
        let (workspace, path) = try fixture()
        let text = try await workspace.succeed(
            "pdf_list_pages", ["path": .string(path), "limit": 2])
        #expect(text.hasPrefix("Showing 1–2 of 3 pages. Pass offset=2 for the next page."))
        let first = try Workspace.parse(text)
        #expect(first["pages"]?.list.count == 2)
        #expect(first["pages"]?.list[0]["mediaBox"]?["width"]?.intValue == 612)
        let second = try await workspace.succeed(
            "pdf_list_pages", ["path": .string(path), "limit": 2, "offset": 2])
        #expect(second.contains("Showing 3–3 of 3 pages. That is all."))
        #expect(try Workspace.parse(second)["pages"]?.list[0]["pageIndex"]?.intValue == 2)
    }

    @Test("pdf_get_text reads pages in a window and selects by rect, range and point")
    func getText() async throws {
        let (workspace, path) = try fixture()
        let whole = try await workspace.succeed("pdf_get_text", ["path": .string(path)])
        #expect(whole.contains("── pageIndex 0 ──"))
        #expect(whole.contains("Second page text"))

        let window = try await workspace.succeed(
            "pdf_get_text", ["path": .string(path), "max_characters": 20])
        #expect(window.contains("Pass character_offset="))

        let onePage = try await workspace.succeed(
            "pdf_get_text", ["path": .string(path), "firstPageIndex": 1, "lastPageIndex": 1])
        #expect(onePage.contains("Showing pageIndex 1 of pageIndex 0–2 (pages are numbered from 0)."))
        #expect(!onePage.contains("Hello"))

        let ranged = try await workspace.json(
            "pdf_get_text",
            ["path": .string(path), "pageIndex": 0, "range": ["location": 0, "length": 5]])
        #expect(ranged["string"]?.stringValue == "Hello")

        let rect = try await workspace.json(
            "pdf_get_text",
            [
                "path": .string(path), "pageIndex": 0, "byLine": true,
                "rect": ["x": 0, "y": 600, "width": 612, "height": 120],
            ])
        #expect(rect["string"]?.stringValue?.contains("Hello") == true)
        #expect(rect["lines"]?.list.isEmpty == false)

        let word = try await workspace.json(
            "pdf_get_text",
            [
                "path": .string(path), "pageIndex": 0, "granularity": "word",
                "point": ["x": 75, "y": 703],
            ])
        #expect(word["string"]?.stringValue?.contains("Hello") == true)
    }

    @Test("pdf_get_text refuses what could raise inside PDFKit")
    func getTextRefusals() async throws {
        let (workspace, path) = try fixture()
        let outside = try await workspace.fail(
            "pdf_get_text", ["path": .string(path), "pageIndex": 9, "range": ["location": 0, "length": 1]])
        #expect(outside.contains("pageIndex=9 does not exist"))
        let range = try await workspace.fail(
            "pdf_get_text",
            ["path": .string(path), "pageIndex": 0, "range": ["location": 0, "length": 100_000]])
        #expect(range.contains("must not pass the page's"))
        let both = try await workspace.fail(
            "pdf_get_text",
            [
                "path": .string(path), "pageIndex": 0, "range": ["location": 0, "length": 1],
                "rect": ["x": 0, "y": 0, "width": 1, "height": 1],
            ])
        #expect(both.contains("exactly one"))
        let last = try await workspace.fail(
            "pdf_get_text", ["path": .string(path), "lastPageIndex": 7])
        #expect(last.contains("lastPageIndex=7 does not exist"))
    }

    @Test("pdf_find_string honours the PDFKit options and returns the line bounds")
    func findString() async throws {
        let (workspace, path) = try fixture()
        let exact = try await workspace.json(
            "pdf_find_string", ["path": .string(path), "query": "resume"])
        #expect(exact["total"]?.intValue == 0)
        let folded = try await workspace.json(
            "pdf_find_string",
            ["path": .string(path), "query": "resume", "options": ["caseInsensitive", "diacriticInsensitive"]])
        #expect(folded["total"]?.intValue == 1)
        let hit = try #require(folded["hits"]?.list.first)
        #expect(hit["pageIndex"]?.intValue == 0)
        #expect(hit["lines"]?.list.count == 1)
        #expect(hit["range"]?["length"]?.intValue != nil)

        let paged = try await workspace.succeed(
            "pdf_find_string",
            ["path": .string(path), "query": "page", "options": ["caseInsensitive"], "limit": 1])
        #expect(paged.hasPrefix("Showing 1–1 of 2 hits. Pass offset=1 for the next page."))
        let empty = try await workspace.succeed(
            "pdf_find_string", ["path": .string(path), "query": "absent"])
        #expect(empty.contains("does not prove the text is absent") && empty.contains("pdf_render_pages"))
        let bad = try await workspace.fail(
            "pdf_find_string", ["path": .string(path), "query": "a", "options": ["numeric"]])
        #expect(bad.contains("is not one of"))
    }
}
