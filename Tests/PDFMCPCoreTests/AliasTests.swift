import Foundation
import Testing

@testable import PDFMCPCore

@Suite("Finder aliases through the tools")
struct AliasTests {

    private func alias(_ name: String, of original: String, in workspace: Workspace) throws -> String {
        let data = try URL(fileURLWithPath: original).bookmarkData(options: .suitableForBookmarkFile)
        try URL.writeBookmarkData(data, to: URL(fileURLWithPath: workspace.path(name)))
        return workspace.path(name)
    }

    @Test("A PDF given as an alias is read, and the result says which original")
    func followsAnAlias() async throws {
        let workspace = try Workspace()
        let original = workspace.makeTextPDF("original.pdf", pages: [["invented words"]])
        let shortcut = try alias("shortcut.pdf", of: original, in: workspace)
        let text = try await workspace.succeed(ToolCatalog.getTextName, ["path": .string(shortcut)])
        #expect(text.contains("invented words"))
        #expect(text.contains("is a Finder alias of"))
        #expect(text.contains("original.pdf"))
    }

    @Test("An alias whose original is gone fails with the alias's sentence")
    func goneOriginal() async throws {
        let workspace = try Workspace()
        let original = workspace.makeTextPDF("original.pdf", pages: [["invented words"]])
        let shortcut = try alias("shortcut.pdf", of: original, in: workspace)
        try FileManager.default.removeItem(atPath: original)
        let text = try await workspace.fail(ToolCatalog.getTextName, ["path": .string(shortcut)])
        #expect(text.contains("is a Finder alias whose original cannot be found"))
        #expect(!text.contains("original.pdf"))
    }

    @Test("An original the server cannot read is never named")
    func unreadableOriginal() async throws {
        let workspace = try Workspace()
        let original = workspace.makeTextPDF("original.pdf", pages: [["invented words"]])
        let shortcut = try alias("shortcut.pdf", of: original, in: workspace)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: original)
        let text = try await workspace.fail(ToolCatalog.getTextName, ["path": .string(shortcut)])
        #expect(text.contains("this server cannot read"))
        #expect(!text.contains("original.pdf"))
    }

    @Test("Nothing is written through an alias that stands at the output name")
    func outputAlias() async throws {
        let workspace = try Workspace()
        let original = workspace.makeTextPDF("original.pdf", pages: [["invented words"]])
        let source = workspace.makeTextPDF("source.pdf", pages: [["other words"]])
        let shortcut = try alias("shortcut.pdf", of: original, in: workspace)
        let before = try Data(contentsOf: URL(fileURLWithPath: original))
        let text = try await workspace.fail(
            ToolCatalog.writeName, ["path": .string(source), "outputURL": .string(shortcut)])
        #expect(text.contains("already exists"))
        #expect(try Data(contentsOf: URL(fileURLWithPath: original)) == before)
    }

    @Test("A folder alias receives the new file in its original")
    func outputFolderAlias() async throws {
        let workspace = try Workspace()
        let folder = workspace.path("folder")
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
        let shortcut = try alias("folder shortcut", of: folder, in: workspace)
        let source = workspace.makeTextPDF("source.pdf", pages: [["invented words"]])
        let text = try await workspace.succeed(
            ToolCatalog.writeName, ["path": .string(source), "outputURL": .string(shortcut + "/written.pdf")])
        #expect(text.contains("is a Finder alias of"))
        #expect(FileManager.default.fileExists(atPath: folder + "/written.pdf"))
    }
}
