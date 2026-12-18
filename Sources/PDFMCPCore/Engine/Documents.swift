import AppKit
import Foundation
import PDFKit

enum Engine {

    static func open(_ path: ScopedPath, password: String?) throws -> PDFDocument {
        try openFile(path.path, password: password)
    }

    static func openFile(_ filePath: String, password: String?) throws -> PDFDocument {
        let url = URL(fileURLWithPath: filePath)
        guard let document = PDFDocument(url: url) else {
            guard FileManager.default.fileExists(atPath: filePath) else {
                throw ToolError.notFound(path: filePath)
            }
            do {
                try FileHandle(forReadingFrom: url).close()
            } catch where SystemPathResolver.refusal(of: error, path: filePath, writing: false) != nil {
                throw SystemPathResolver.refusal(of: error, path: filePath, writing: false)!
            } catch {
                throw ToolError.notAPDF(path: filePath)
            }
            throw ToolError.notAPDF(path: filePath)
        }
        if document.isLocked, let password { _ = document.unlock(withPassword: password) }
        return document
    }

    static func openUnlocked(_ path: ScopedPath, password: String?) throws -> PDFDocument {
        let document = try open(path, password: password)
        guard !document.isLocked else { throw ToolError.pdfEncrypted(path: path.path) }
        return document
    }

    static func page(_ document: PDFDocument, _ index: Int, argument: String = "pageIndex") throws
        -> PDFPage
    {
        guard index >= 0, index < document.pageCount, let page = document.page(at: index) else {
            throw ToolError.pageOutOfDocument(
                argument: argument, page: index, pageCount: document.pageCount)
        }
        return page
    }

    static func write(
        _ document: PDFDocument, to output: WriteScopedPath,
        options: [PDFDocumentWriteOption: Any] = [:], password: String? = nil,
        expectedPageCount: Int? = nil, expectEncrypted: Bool? = nil,
        verify: ((PDFDocument) -> String?)? = nil
    ) throws {
        try Staging.place(at: output.path) { staged in
            guard document.write(to: staged, withOptions: options.isEmpty ? nil : options),
                let reloaded = PDFDocument(url: staged)
            else {
                throw ToolError.storeFailure(
                    "PDFKit could not write a readable PDF to \(ToolStandard.echo(output.path))")
            }
            if reloaded.isLocked, let password { _ = reloaded.unlock(withPassword: password) }
            if let expectEncrypted, reloaded.isEncrypted != expectEncrypted {
                throw ToolError.storeFailure(
                    "the file for \(ToolStandard.echo(output.path)) is "
                        + "\(reloaded.isEncrypted ? "" : "not ")encrypted, which is not what was asked")
            }
            if let expectedPageCount, !reloaded.isLocked, reloaded.pageCount != expectedPageCount {
                throw ToolError.storeFailure(
                    "the file for \(ToolStandard.echo(output.path)) has \(reloaded.pageCount) "
                        + "pages, expected \(expectedPageCount)")
            }
            if let verify, !reloaded.isLocked, let problem = verify(reloaded) {
                throw ToolError.storeFailure(
                    "PDFKit did not keep the change in \(ToolStandard.echo(output.path)): \(problem)")
            }
        }
    }

    static func receipt(
        _ output: WriteScopedPath, pageCount: Int, _ extra: [String: Value] = [:]
    ) -> [String: Value] {
        var fields: [String: Value] = [
            "outputURL": .string(output.path), "pageCount": .int(pageCount),
        ]
        fields.merge(extra) { _, new in new }
        return fields
    }

    static func rebuilt(_ document: PDFDocument) -> PDFDocument {
        let plain = PDFDocument()
        for index in 0..<document.pageCount {
            if let page = document.page(at: index) { plain.insert(page, at: plain.pageCount) }
        }
        plain.documentAttributes = document.documentAttributes
        plain.outlineRoot = document.outlineRoot
        return plain
    }
}
