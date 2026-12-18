import Foundation
import Testing

@testable import PDFMCPCore

@Suite("Safety")
struct SafetyTests {

    private func fixture() throws -> (Workspace, String) {
        let workspace = try Workspace()
        return (workspace, workspace.makeTextPDF("source.pdf", pages: [["one"], ["two"]]))
    }

    @Test("A tool never writes over its source or over any file that exists")
    func neverOverwrites() async throws {
        let (workspace, path) = try fixture()
        let before = try Data(contentsOf: URL(fileURLWithPath: path))
        let over = try await workspace.fail(
            "pdf_update_page",
            ["path": .string(path), "outputURL": .string(path), "updates": [["pageIndex": 0, "rotation": 90]]])
        #expect(over.contains("is a PDF this call reads"))
        let other = workspace.makeTextPDF("other.pdf", pages: [["x"]])
        let taken = try await workspace.fail(
            "pdf_write", ["path": .string(path), "outputURL": .string(other)])
        #expect(taken.contains("already exists"))
        let sameSpelledOtherWay = try await workspace.fail(
            "pdf_write",
            ["path": .string(path), "outputURL": .string(workspace.path("./sub/../SOURCE.pdf"))])
        #expect(sameSpelledOtherWay.contains("is a PDF this call reads"))
        #expect(try Data(contentsOf: URL(fileURLWithPath: path)) == before)
    }

    @Test("A render never replaces an existing PNG, and an other source of pages is not an output")
    func renderNeverReplaces() async throws {
        let (workspace, path) = try fixture()
        let folder = workspace.path("pngs")
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let taken = "\(folder)/source 0.png"
        try Data("keep".utf8).write(to: URL(fileURLWithPath: taken))
        let receipt = try await workspace.json(
            "pdf_render_pages",
            ["path": .string(path), "outputFolder": .string(folder), "pageIndexes": [0], "scale": 0.5])
        #expect(try String(contentsOfFile: taken, encoding: .utf8) == "keep")
        #expect(receipt["files"]?.list.first?["path"]?.stringValue == "\(folder)/source 0 2.png")
        let escaping = try await workspace.fail(
            "pdf_render_pages",
            ["path": .string(path), "outputFolder": .string(folder), "namePrefix": "../x"])
        #expect(escaping.contains("namePrefix"))
    }

    @Test("Unknown arguments and bad types are refused")
    func refusals() async throws {
        let (workspace, path) = try fixture()
        let unknown = try await workspace.fail(
            "pdf_list_pages", ["path": .string(path), "first_page": 1])
        #expect(unknown.contains("Not an argument: 'first_page'"))
        let nested = try await workspace.fail(
            "pdf_add_annotation",
            ["path": .string(path), "outputURL": .string(workspace.path("n.pdf")),
             "annotations": [["pageIndex": 0, "type": "Square", "bounds": ["x": 0, "y": 0, "width": 5, "height": 5], "properties": ["startPoint": ["x": 0, "y": 0]]]]])
        #expect(nested.contains("Not an argument in annotations[0].properties: 'startPoint'"))
        let wrongType = try await workspace.fail(
            "pdf_list_pages", ["path": .string(path), "limit": "ten"])
        #expect(wrongType.contains("a whole number was expected"))
        let page = try await workspace.fail(
            "pdf_remove_annotation",
            ["path": .string(path), "outputURL": .string(workspace.path("r.pdf")), "annotations": [["pageIndex": 7, "index": 0]]])
        #expect(page.contains("pageIndex=7 does not exist"))
        let index = try await workspace.fail(
            "pdf_remove_annotation",
            ["path": .string(path), "outputURL": .string(workspace.path("r.pdf")), "annotations": [["pageIndex": 0, "index": 3]]])
        #expect(index.contains("annotation 3 does not exist"))
        let bad = try await workspace.fail("pdf_get_text", ["path": .string(workspace.path("missing.pdf"))])
        #expect(bad.contains("Nothing exists"))
        #expect(!FileManager.default.fileExists(atPath: workspace.path("r.pdf")))
        #expect(!FileManager.default.fileExists(atPath: workspace.path("n.pdf")))
    }
}
