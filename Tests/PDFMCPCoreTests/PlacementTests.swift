import Foundation
import PDFKit
import Testing

@testable import PDFMCPCore

private struct RacingResolver: PathResolver {
    let real = SystemPathResolver()
    let planted: String
    let content: Data

    func canonicalise(_ path: String) throws -> CanonicalPath { try real.canonicalise(path) }
    func probe(_ path: String) -> FolderState { real.probe(path) }

    func itemExists(_ path: String) -> Bool {
        let existed = real.itemExists(path)
        if path == planted || path == (try? real.canonicalise(planted).path) {
            try? content.write(to: URL(fileURLWithPath: path))
        }
        return existed
    }
}

@Suite("Placement")
struct PlacementTests {

    private func leftovers(in workspace: Workspace) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: workspace.root.path)
            .filter { $0.hasPrefix(".apple-pdf-mcp-") }
    }

    private func racing(_ workspace: Workspace, planting name: String, _ content: Data) -> PDFTools {
        return PDFTools(
            resolver: RacingResolver(planted: workspace.path(name), content: content))
    }

    @Test("A file that appears at outputURL after the check is never replaced, and the call says it exists")
    func fileAppearingAfterTheCheck() async throws {
        let workspace = try Workspace()
        let source = workspace.makeTextPDF("source.pdf", pages: [["one"], ["two"]])
        let planted = Data("not a pdf, somebody else's file".utf8)
        let tools = racing(workspace, planting: "result.pdf", planted)
        let output = await tools.handle(
            ToolCall(
                name: "pdf_update_page",
                arguments: [
                    "path": .string(source), "outputURL": .string(workspace.path("result.pdf")),
                    "updates": [["pageIndex": 0, "rotation": 90]],
                ]))
        #expect(output.isError)
        #expect(output.text.contains("already exists"))
        #expect(try Data(contentsOf: URL(fileURLWithPath: workspace.path("result.pdf"))) == planted)
        #expect(try leftovers(in: workspace).isEmpty)
    }

    @Test("A failed check never touches a file that is at outputURL, and leaves nothing behind")
    func failedCheckLeavesOtherFilesAlone() async throws {
        let workspace = try Workspace()
        let source = workspace.makeTextPDF("source.pdf", pages: [["one"]])
        let secured = workspace.path("secured.pdf")
        _ = try await workspace.succeed(
            "pdf_write",
            ["path": .string(source), "outputURL": .string(secured), "ownerPassword": "owner",
             "accessPermissions": []])
        let planted = Data("another file".utf8)
        let tools = racing(workspace, planting: "edited.pdf", planted)
        let output = await tools.handle(
            ToolCall(
                name: "pdf_update_page",
                arguments: [
                    "path": .string(secured), "password": "owner",
                    "outputURL": .string(workspace.path("edited.pdf")),
                    "updates": [["pageIndex": 0, "rotation": 180]],
                ]))
        #expect(output.isError)
        #expect(try Data(contentsOf: URL(fileURLWithPath: workspace.path("edited.pdf"))) == planted)
        #expect(try leftovers(in: workspace).isEmpty)

        let refused = try await workspace.fail(
            "pdf_update_page",
            ["path": .string(secured), "password": "owner",
             "outputURL": .string(workspace.path("never.pdf")), "updates": [["pageIndex": 0, "rotation": 180]]])
        #expect(refused.contains("did not keep the change"))
        #expect(!FileManager.default.fileExists(atPath: workspace.path("never.pdf")))
        #expect(try leftovers(in: workspace).isEmpty)
    }

    @Test("A successful write leaves only the file asked for, and a missing folder is refused")
    func successLeavesOneFile() async throws {
        let workspace = try Workspace()
        let source = workspace.makeTextPDF("source.pdf", pages: [["one"]])
        let before = try FileManager.default.contentsOfDirectory(atPath: workspace.root.path)
        _ = try await workspace.succeed(
            "pdf_write", ["path": .string(source), "outputURL": .string(workspace.path("copy.pdf"))])
        let after = try FileManager.default.contentsOfDirectory(atPath: workspace.root.path)
        #expect(Set(after).subtracting(before) == ["copy.pdf"])
        let attributes = try FileManager.default.attributesOfItem(atPath: workspace.path("copy.pdf"))
        #expect(attributes[.size] as? Int ?? 0 > 0)
        let missing = try await workspace.fail(
            "pdf_write",
            ["path": .string(source), "outputURL": .string(workspace.path("no-such-folder/copy.pdf"))])
        #expect(missing.contains("does not exist"))
    }

    @Test("Moving a file into place refuses an existing name and leaves its bytes alone")
    func moveRefusesExisting() throws {
        let workspace = try Workspace()
        let staged = URL(fileURLWithPath: workspace.path("staged"))
        let taken = URL(fileURLWithPath: workspace.path("taken"))
        try Data("new".utf8).write(to: staged)
        try Data("old".utf8).write(to: taken)
        #expect(throws: ToolError.outputExists(path: taken.path)) {
            try Staging.moveWithoutReplacing(staged, to: taken)
        }
        #expect(try String(contentsOf: taken, encoding: .utf8) == "old")
        #expect(FileManager.default.fileExists(atPath: staged.path))
        let free = URL(fileURLWithPath: workspace.path("free"))
        try Staging.moveWithoutReplacing(staged, to: free)
        #expect(try String(contentsOf: free, encoding: .utf8) == "new")
        #expect(!FileManager.default.fileExists(atPath: staged.path))
    }

    @Test("A numbered name skips every taken name without touching it")
    func numberedNames() throws {
        let workspace = try Workspace()
        for name in ["page.png", "page 2.png", "page 3.png"] {
            try Data(name.utf8).write(to: URL(fileURLWithPath: workspace.path(name)))
        }
        let placed = try Engine.placeNewFile(in: workspace.root.path, stem: "page", pathExtension: "png") {
            try Data("fresh".utf8).write(to: $0)
        }
        #expect(placed == workspace.path("page 4.png"))
        for name in ["page.png", "page 2.png", "page 3.png"] {
            #expect(try String(contentsOfFile: workspace.path(name), encoding: .utf8) == name)
        }
        #expect(try leftovers(in: workspace).isEmpty)
    }

    @Test("A failure while producing the file leaves nothing in the folder")
    func failureWhileProducing() throws {
        let workspace = try Workspace()
        struct Boom: Error {}
        #expect(throws: Boom.self) {
            try Staging.place(at: workspace.path("never.pdf")) { _ in throw Boom() }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: workspace.root.path).isEmpty)
    }
}
