import Foundation
import Testing

@testable import PDFMCPCore

@Suite("What the repository's files grant and say, and how a call names its documents")
struct FolderTests {

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private func property(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: Self.root.appending(path: path))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    @Test("The entitlements hold the sandbox, the folders the person chooses and the log folder")
    func entitlements() throws {
        let entitlements = try property("Resources/entitlements.plist")
        #expect(
            Set(entitlements.keys) == [
                "com.apple.security.app-sandbox",
                "com.apple.security.files.user-selected.read-write",
                "com.apple.security.files.bookmarks.app-scope",
                "com.apple.security.temporary-exception.files.home-relative-path.read-write",
            ])
        #expect(
            entitlements["com.apple.security.temporary-exception.files.home-relative-path.read-write"] as? [String]
                == ["/Library/Logs/codes.eneko.mcp/"])
    }

    @Test("The manifest has no folder setting and passes the program no arguments")
    func manifestHasNoFolderSettings() throws {
        let data = try Data(contentsOf: Self.root.appending(path: "extension/manifest.json"))
        let manifest = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(manifest["user_config"] == nil)
        let server = try #require(manifest["server"] as? [String: Any])
        let configuration = try #require(server["mcp_config"] as? [String: Any])
        #expect(configuration["args"] == nil)
    }

    @Test("Nothing in the code, scripts or texts names a folder list or a root")
    func noRoots() throws {
        let enumerator = FileManager.default.enumerator(at: Self.root.appending(path: "Sources"), includingPropertiesForKeys: nil)
        let code = (enumerator?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
        let texts = ["README.md", "CLAUDE.md", "extension/manifest.json", "scripts/pack.sh"].map { Self.root.appending(path: $0) }
        for file in code + texts {
            let text = try String(contentsOf: file, encoding: .utf8)
            for word in ["read_roots", "write_roots", "readRoots", "writeRoots", "--read-roots", "Folders Claude may"] {
                #expect(!text.contains(word), "\(file.lastPathComponent): \(word)")
            }
        }
    }

    @Test("A call names the documents in its path arguments by file name and path, and never its password")
    func objectsOfACall() {
        let arguments: [String: Value] = [
            "path": "/Users/user/Documents/invoice.pdf", "outputURL": "~/Downloads/invoice-edited.pdf",
            "password": "secret-word", "ownerPassword": "owner-word",
            "insertions": [["path": "/Users/user/Documents/other.pdf", "password": "other-word"], ["blank": true]],
        ]
        let objects = PDFTools.documents(in: arguments)
        #expect(
            objects.map(\.name).sorted() == ["invoice-edited.pdf", "invoice.pdf", "other.pdf"])
        #expect(objects.contains(TouchedObject(name: "invoice.pdf", identifier: "/Users/user/Documents/invoice.pdf")))
        #expect(objects.contains(TouchedObject(name: "invoice-edited.pdf", identifier: UserHome.path + "/Downloads/invoice-edited.pdf")))
        let everything = objects.map { "\($0.name) \($0.identifier ?? "")" }.joined()
        for word in ["secret-word", "owner-word", "other-word"] { #expect(!everything.contains(word)) }
    }

    @Test("A result and a failure both name the document")
    func resultsNameTheirDocument() async throws {
        let workspace = try Workspace()
        let path = workspace.makeTextPDF("invented.pdf", pages: [["one"]])
        let done = await workspace.tools.handle(ToolCall(name: "pdf_get_document", arguments: ["path": .string(path)]))
        #expect(!done.isError)
        #expect(done.objects == [TouchedObject(name: "invented.pdf", identifier: URL(fileURLWithPath: path).standardizedFileURL.path)])
        let failed = await workspace.tools.handle(ToolCall(name: "pdf_get_document", arguments: ["path": .string(workspace.path("absent.pdf"))]))
        #expect(failed.isError)
        #expect(failed.objects.map(\.name) == ["absent.pdf"])
        #expect(failed.failure == "ToolError.notFound")
    }

    @Test("A refusal by the sandbox is told from one by the file's own mode")
    func refusalKinds() {
        let sandbox = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError, userInfo: [
            NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM)),
        ])
        let mode = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError, userInfo: [
            NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES)),
        ])
        #expect(SystemPathResolver.refusal(of: sandbox, path: "/p", writing: true) == .macOSRefused(path: "/p", writing: true))
        #expect(SystemPathResolver.refusal(of: mode, path: "/p", writing: true) == .filePermissionRefused(path: "/p", writing: true))
        #expect(SystemPathResolver.refusal(of: NSError(domain: NSCocoaErrorDomain, code: NSFileNoSuchFileError), path: "/p", writing: false) == nil)
    }

    @Test("Status names the folders, opens nothing and takes no argument")
    func status() async throws {
        let workspace = try Workspace()
        let text = try await workspace.succeed("pdf_status", [:])
        #expect(text.contains("No folder is chosen yet"))
        #expect(text.contains("pdf_choose_folder"))
        let chosen = Format.status(binaryPath: "/b", folders: ChosenFolders(paths: ["/Users/user/Work"], canWrite: true))
        #expect(chosen.contains("can read and write the folders the person chose: /Users/user/Work."))
        let refused = await workspace.tools.handle(ToolCall(name: "pdf_status", arguments: ["limit": 5]))
        #expect(refused.isError)
    }

    @Test("A render into a folder the account cannot write says so, and a folder that cannot be created is not a PDFKit error")
    func renderIntoFolderWithoutWritePermission() async throws {
        let workspace = try Workspace()
        let path = workspace.makeTextPDF("invented.pdf", pages: [["one"]])
        let locked = workspace.path("locked")
        try FileManager.default.createDirectory(atPath: locked, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked) }
        let text = try await workspace.fail(
            "pdf_render_pages", ["path": .string(path), "outputFolder": .string(locked + "/pages")])
        #expect(text.contains("own permissions do not let this account create a file in its folder"))
        #expect(!text.contains("PDFKit returned an error"))
    }
}
