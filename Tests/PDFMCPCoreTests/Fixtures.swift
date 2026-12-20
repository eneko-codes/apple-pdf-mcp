import AppKit
import CoreText
import Foundation
import PDFKit
import Testing

@testable import PDFMCPCore

final class Workspace {
    let root: URL
    let tools: PDFTools

    init(
        renderTimeout: Duration = ToolCatalog.renderTimeout,
        log: (@Sendable (String) -> Void)? = nil
    ) throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("apple-pdf-mcp-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        root = base
        tools = PDFTools(renderTimeout: renderTimeout, log: log)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func path(_ name: String) -> String { root.appendingPathComponent(name).path }

    @discardableResult
    func makeTextPDF(_ name: String, pages: [[String]]) -> String {
        let url = root.appendingPathComponent(name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(url as CFURL, mediaBox: &box, nil)!
        for lines in pages {
            context.beginPDFPage(nil)
            var y: CGFloat = 700
            for line in lines {
                let attributed = NSAttributedString(
                    string: line, attributes: [.font: NSFont(name: "Helvetica", size: 14)!])
                context.textPosition = CGPoint(x: 72, y: y)
                CTLineDraw(CTLineCreateWithAttributedString(attributed), context)
                y -= 24
            }
            context.endPDFPage()
        }
        context.closePDF()
        return url.path
    }

    @discardableResult
    func makeImage(_ name: String, width: Int = 120, height: Int = 80) -> String {
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        let data = bitmap.representation(using: .png, properties: [:])!
        let url = root.appendingPathComponent(name)
        try! data.write(to: url)
        return url.path
    }

    private static let removing: Set<String> = [
        ToolCatalog.removeOutlineName, ToolCatalog.removeAnnotationName, ToolCatalog.removePagesName,
        ToolCatalog.removePasswordName,
    ]

    func call(_ name: String, _ arguments: [String: Value]) async -> ToolOutput {
        var given = arguments
        if Self.removing.contains(name), given["expected_name"] == nil, let path = given["path"]?.stringValue {
            given["expected_name"] = .string(URL(fileURLWithPath: path).lastPathComponent)
        }
        return await tools.handle(ToolCall(name: name, arguments: given))
    }

    func succeed(_ name: String, _ arguments: [String: Value]) async throws -> String {
        let output = await call(name, arguments)
        try #require(!output.isError, "\(name) failed: \(output.text)")
        return output.text
    }

    func fail(_ name: String, _ arguments: [String: Value]) async throws -> String {
        let output = await call(name, arguments)
        try #require(output.isError, "\(name) was expected to fail: \(output.text)")
        return output.text
    }

    func json(_ name: String, _ arguments: [String: Value]) async throws -> [String: Value] {
        let text = try await succeed(name, arguments)
        return try Self.parse(text)
    }

    static func parse(_ text: String) throws -> [String: Value] {
        let start = try #require(text.firstIndex(of: "{"))
        let value = try JSONDecoder().decode(Value.self, from: Data(text[start...].utf8))
        return try #require(value.objectValue)
    }

    func document(_ path: String, password: String? = nil) throws -> PDFDocument {
        let document = try #require(PDFDocument(url: URL(fileURLWithPath: path)))
        if document.isLocked, let password { _ = document.unlock(withPassword: password) }
        return document
    }
}

extension Value {
    subscript(key: String) -> Value? { objectValue?[key] }
    var list: [Value] { arrayValue ?? [] }
}
