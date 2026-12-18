import Foundation
import PDFKit
import Testing

@testable import PDFMCPCore

@Suite("Passwords")
struct PasswordTests {

    private let password = "Zq9-pass-WORD-31337"
    private let wrong = "Wr0ng-pass-WORD-27182"

    private final class Lines: @unchecked Sendable {
        private let lock = NSLock()
        private var held: [String] = []

        func add(_ line: String) {
            lock.lock()
            held.append(line)
            lock.unlock()
        }

        var text: String {
            lock.lock()
            defer { lock.unlock() }
            return held.joined()
        }
    }

    @Test("A password reaches no result, no error and no log line, whichever tool takes it and however the call fails")
    func neverEchoed() async throws {
        let lines = Lines()
        let workspace = try Workspace(log: { lines.add($0) })
        let plain = workspace.makeTextPDF("plain.pdf", pages: [["one"], ["two"], ["three"]])
        let secured = workspace.path("secured.pdf")
        _ = try await workspace.succeed(
            "pdf_write",
            ["path": .string(plain), "outputURL": .string(secured), "ownerPassword": .string(password),
             "userPassword": .string(password)])
        var counter = 0
        func output() -> Value {
            counter += 1
            return .string(workspace.path("out-\(counter).pdf"))
        }
        let box: Value = ["x": 10, "y": 10, "width": 50, "height": 20]
        var outputs: [(String, [String: Value])] = []
        for secret in [password, wrong] {
            let key: Value = .string(secret)
            outputs += [
                ("pdf_get_document", ["path": .string(secured), "password": key]),
                ("pdf_list_pages", ["path": .string(secured), "password": key]),
                ("pdf_get_text", ["path": .string(secured), "password": key]),
                ("pdf_find_string", ["path": .string(secured), "password": key, "query": "one"]),
                ("pdf_list_outline", ["path": .string(secured), "password": key]),
                ("pdf_list_annotations", ["path": .string(secured), "password": key]),
                ("pdf_render_pages", ["path": .string(secured), "password": key, "outputFolder": .string(workspace.path("png-\(secret.count)")), "scale": 0.2]),
                ("pdf_add_annotation", ["path": .string(secured), "password": key, "outputURL": output(), "annotations": [["pageIndex": 0, "type": "Square", "bounds": box]]]),
                ("pdf_update_annotation", ["path": .string(secured), "password": key, "outputURL": output(), "updates": [["pageIndex": 0, "index": 0, "properties": ["contents": "x"]]]]),
                ("pdf_remove_annotation", ["path": .string(secured), "password": key, "outputURL": output(), "annotations": [["pageIndex": 0, "index": 0]]]),
                ("pdf_insert_pages", ["path": .string(secured), "password": key, "outputURL": output(), "insertions": [["blank": true]]]),
                ("pdf_insert_pages", ["path": .string(plain), "outputURL": output(), "insertions": [["path": .string(secured), "password": key]]]),
                ("pdf_insert_images", ["path": .string(secured), "password": key, "outputURL": output(), "images": [["path": .string(workspace.makeImage("i-\(secret.count).png"))]]]),
                ("pdf_remove_pages", ["path": .string(secured), "password": key, "outputURL": output(), "pageIndexes": [0]]),
                ("pdf_exchange_pages", ["path": .string(secured), "password": key, "outputURL": output(), "exchanges": [["pageIndexA": 0, "pageIndexB": 1]]]),
                ("pdf_update_page", ["path": .string(secured), "password": key, "outputURL": output(), "updates": [["pageIndex": 0, "rotation": 90]]]),
                ("pdf_set_document_attributes", ["path": .string(secured), "password": key, "outputURL": output(), "attributes": ["title": "t"]]),
                ("pdf_write", ["path": .string(secured), "password": key, "outputURL": output()]),
                ("pdf_write", ["path": .string(plain), "outputURL": output(), "ownerPassword": key, "userPassword": key, "accessPermissions": ["nonsense"]]),
                ("pdf_write", ["path": .string(plain), "outputURL": output(), "userPassword": key]),
                ("pdf_write", ["path": .string(plain), "outputURL": output(), "ownerPassword": key]),
                ("pdf_insert_outline", ["path": .string(secured), "password": key, "outputURL": output(), "items": [["parent": [], "label": "x"]]]),
                ("pdf_update_outline", ["path": .string(secured), "password": key, "outputURL": output(), "items": [["indexPath": [0], "label": "x"]]]),
                ("pdf_remove_outline", ["path": .string(secured), "password": key, "outputURL": output(), "indexPaths": [[0]]]),
                ("pdf_redact_pages", ["path": .string(secured), "password": key, "outputURL": output(), "redactions": [["pageIndex": 0, "rects": [["x": 0, "y": 0, "width": 5, "height": 5]]]]]),
                ("pdf_remove_password", ["path": .string(secured), "password": key, "outputURL": output()]),
                ("pdf_get_document", ["path": .string(secured), "password": key, "unknown": key]),
                ("pdf_list_pages", ["path": .string(secured), "password": key, "limit": key]),
                ("pdf_write", ["path": .string(secured), "password": 12345, "outputURL": output()]),
                ("pdf_get_text", ["path": .string(plain), "password": key, "pageIndex": 99]),
                ("pdf_find_string", ["path": .string(plain), "password": key, "query": "x", "firstPageIndex": 9]),
                ("pdf_remove_password", ["path": .string("/etc/hosts"), "password": key, "outputURL": output()]),
                ("pdf_remove_password", ["path": .string(secured), "password": key, "outputURL": .string(secured)]),
            ]
        }
        var texts: [String] = []
        for (tool, arguments) in outputs {
            texts.append(await workspace.call(tool, arguments).text)
        }
        let log = lines.text
        #expect(texts.count == outputs.count)
        #expect(texts.contains { $0.contains("password-protected") })
        #expect(log.contains("failed error="))
        let inResult = texts.contains { $0.contains(password) || $0.contains(wrong) }
        #expect(!inResult)
        let inLog = log.contains(password) || log.contains(wrong)
        #expect(!inLog)
    }

    @Test("No source puts a password into text")
    func noSourceFormatsAPassword() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let interpolated = try Regex(#"\\\((?:[A-Za-z]+\.)*(?:password|owner|user|ownerPassword|userPassword)\b"#)
        let described = try Regex(#"String\(describing: *(?:password|owner|user)"#)
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var seen = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            seen += 1
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(text.firstMatch(of: interpolated) == nil, "\(file.lastPathComponent) interpolates a password")
            #expect(text.firstMatch(of: described) == nil, "\(file.lastPathComponent) describes a password")
            #expect(!text.contains("print("), "\(file.lastPathComponent) writes to standard output")
        }
        #expect(seen > 10)
    }
}
