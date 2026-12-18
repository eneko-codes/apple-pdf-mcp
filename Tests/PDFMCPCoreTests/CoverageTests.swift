import AppKit
import Foundation
import PDFKit
import Synchronization
import Testing

@testable import PDFMCPCore

private final class HeldResolver: PathResolver {
    private let real = SystemPathResolver()
    private let isHeld = Mutex(false)
    private let released = DispatchSemaphore(value: 0)

    func hold() { isHeld.withLock { $0 = true } }

    func release() {
        isHeld.withLock { $0 = false }
        released.signal()
    }

    func canonicalise(_ path: String) throws -> CanonicalPath {
        if isHeld.withLock({ $0 }) { released.wait() }
        return try real.canonicalise(path)
    }

    func probe(_ path: String) -> FolderState { real.probe(path) }
    func itemExists(_ path: String) -> Bool { real.itemExists(path) }
}

@Suite("Coverage")
struct CoverageTests {

    @Test("A call that outlives the time limit is abandoned, and the error says whether anything may have changed")
    func timeLimit() async throws {
        let workspace = try Workspace()
        let source = workspace.path("absent.pdf")
        func abandoned(_ call: ToolCall) async -> ToolOutput {
            let resolver = HeldResolver()
            let impatient = PDFTools(resolver: resolver, timeout: .milliseconds(1))
            resolver.hold()
            defer { resolver.release() }
            return await impatient.handle(call)
        }
        let reader = await abandoned(
            ToolCall(name: "pdf_find_string", arguments: ["path": .string(source), "query": "needle"]))
        #expect(reader.isError)
        #expect(reader.text.contains("did not finish within 0 seconds"))
        #expect(reader.text.contains("nothing was changed"))
        let writer = await abandoned(
            ToolCall(
                name: "pdf_write",
                arguments: ["path": .string(source), "outputURL": .string(workspace.path("copy.pdf"))]))
        #expect(writer.isError)
        #expect(writer.text.contains("The change may still have been made"))
    }

    @Test("Removing a password keeps the pages, their annotations, the outline and the attributes")
    func removePasswordKeepsTheDocument() async throws {
        let workspace = try Workspace()
        let source = workspace.path("annotated.pdf")
        try AnnotatedFixture.document().data.write(to: URL(fileURLWithPath: source))
        let described = workspace.path("described.pdf")
        _ = try await workspace.succeed(
            "pdf_set_document_attributes",
            ["path": .string(source), "outputURL": .string(described), "attributes": ["title": "Kept title", "author": "ACME Ltd"]])
        let outlined = workspace.path("outlined.pdf")
        _ = try await workspace.succeed(
            "pdf_insert_outline",
            ["path": .string(described), "outputURL": .string(outlined),
             "items": [["parent": [], "label": "Kept entry", "destination": ["pageIndex": 1, "point": ["x": 0, "y": 700]]]]])
        let locked = workspace.path("locked.pdf")
        _ = try await workspace.succeed(
            "pdf_write", ["path": .string(outlined), "outputURL": .string(locked), "ownerPassword": "o", "userPassword": "u"])
        let plain = workspace.path("plain.pdf")
        _ = try await workspace.succeed(
            "pdf_remove_password", ["path": .string(locked), "password": "u", "outputURL": .string(plain)])
        let document = try workspace.document(plain)
        #expect(!document.isEncrypted)
        #expect(document.pageCount == 2)
        #expect(document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == "Kept title")
        #expect(document.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String == "ACME Ltd")
        #expect(document.outlineRoot?.child(at: 0)?.label == "Kept entry")
        let target = try #require(document.outlineRoot?.child(at: 0)?.destination?.page)
        #expect(document.index(for: target) == 1)
        #expect((0..<2).flatMap { document.page(at: $0)?.annotations ?? [] }.count == 10)
        #expect(document.page(at: 0)?.string?.contains("Annotated page") == true)
    }

    @Test("The write options PDFKit ignores are not offered")
    func ignoredOptions() async throws {
        let workspace = try Workspace()
        let source = workspace.makeTextPDF("one.pdf", pages: [["a"]])
        for option in ["saveImagesAsJPEG", "optimizeImagesForScreen"] {
            let refusal = try await workspace.fail(
                "pdf_write", ["path": .string(source), "outputURL": .string(workspace.path("x.pdf")), .init(stringLiteral: option): true])
            #expect(refusal.contains("Not an argument: '\(option)'"))
        }
    }

    @Test("Every kind of outline action is written, listed and read back")
    func outlineActions() async throws {
        let workspace = try Workspace()
        let source = workspace.makeTextPDF("three.pdf", pages: [["a"], ["b"], ["c"]])
        let output = workspace.path("actions.pdf")
        _ = try await workspace.succeed(
            "pdf_insert_outline",
            ["path": .string(source), "outputURL": .string(output),
             "items": [
                ["parent": [], "label": "goto", "action": ["type": "GoTo", "destination": ["pageIndex": 2, "point": ["x": 5, "y": 6]]]],
                ["parent": [], "label": "url", "action": ["type": "URL", "URL": "https://example.com/x"]],
                ["parent": [], "label": "named", "action": ["type": "Named", "name": "nextPage"]],
                ["parent": [], "label": "reset", "action": ["type": "ResetForm", "fields": ["a", "b"], "fieldsIncludedAreCleared": true]],
             ]])
        let listed = try await workspace.json("pdf_list_outline", ["path": .string(output)])
        let actions = listed["entries"]?.list.map { $0["action"] } ?? []
        #expect(actions.count == 4)
        #expect(actions[0]?["type"]?.stringValue == "GoTo")
        #expect(actions[0]?["destination"]?["pageIndex"]?.intValue == 2)
        #expect(actions[1]?["URL"]?.stringValue == "https://example.com/x")
        #expect(actions[2]?["name"]?.stringValue == "nextPage")
        #expect(actions[3]?["type"]?.stringValue == "ResetForm")
        #expect(actions[3]?["fields"]?.list.compactMap(\.stringValue) == ["a", "b"])
        let remote = try await workspace.fail(
            "pdf_insert_outline",
            ["path": .string(source), "outputURL": .string(workspace.path("remote.pdf")),
             "items": [["parent": [], "label": "x", "action": ["type": "RemoteGoTo", "pageIndex": 3, "point": ["x": 1, "y": 2], "URL": "file:///Users/user/other.pdf"]]]])
        #expect(remote.contains("Not an argument in items[0].action"))
        let remoteLink = try await workspace.fail(
            "pdf_add_annotation",
            ["path": .string(source), "outputURL": .string(workspace.path("remote-link.pdf")),
             "annotations": [["pageIndex": 0, "type": "Link", "bounds": ["x": 1, "y": 1, "width": 9, "height": 9],
                              "properties": ["action": ["type": "RemoteGoTo", "URL": "file:///Users/user/other.pdf"]]]]])
        #expect(remoteLink.contains("one of GoTo, URL, Named, ResetForm was expected"))
        let both = try await workspace.fail(
            "pdf_insert_outline",
            ["path": .string(source), "outputURL": .string(workspace.path("both.pdf")),
             "items": [["parent": [], "label": "x", "action": ["type": "Named", "name": "nextPage"],
                        "destination": ["pageIndex": 0, "point": ["x": 0, "y": 0]]]]])
        #expect(both.contains("not both"))
    }
}
