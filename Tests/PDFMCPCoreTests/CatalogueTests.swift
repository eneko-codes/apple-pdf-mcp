import Foundation
import PDFKit
import Testing

@testable import PDFMCPCore

@Suite("Catalogue")
struct CatalogueTests {

    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private func manifest() throws -> [String: Any] {
        let data = try Data(contentsOf: Self.repositoryRoot.appending(path: "extension/manifest.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("Names are unique, prefixed, and each tool states its kind of effect")
    func names() {
        let tools = ToolCatalog.all()
        #expect(Set(tools.map(\.name)).count == tools.count)
        #expect(tools.allSatisfy { $0.name.hasPrefix("pdf_") })
        for tool in tools where tool.annotations.readOnlyHint == true {
            #expect(!tool.name.contains("insert") && !tool.name.contains("remove_"))
            #expect(tool.annotations.destructiveHint == false)
        }
        for tool in tools where tool.annotations.readOnlyHint != true {
            #expect(tool.annotations.destructiveHint == false, "\(tool.name) never changes or deletes what exists")
            #expect(tool.effect == .create, "\(tool.name) creates a new file")
        }
        for tool in tools where tool.annotations.readOnlyHint == true {
            #expect(tool.effect == .read)
        }
    }

    @Test("No schema property declares a union type, and every required name exists")
    func schemas() throws {
        for tool in ToolCatalog.all() {
            let schema = try #require(tool.inputSchema.objectValue)
            let properties = try #require(schema["properties"]?.objectValue)
            for (name, property) in properties {
                #expect(property["type"]?.stringValue != nil, "\(tool.name).\(name)")
            }
            let required = schema["required"]?.arrayValue?.compactMap(\.stringValue) ?? []
            #expect(required.allSatisfy { properties[$0] != nil }, "\(tool.name)")
            #expect(schema["additionalProperties"]?.boolValue == false)
        }
    }

    @Test("Instructions and every description are within the limit and written in the standard's parts")
    func lengths() {
        #expect(
            ToolStandard.overlongTexts(
                instructions: PDFMCPServer.instructions, catalog: ToolCatalog.all()) == [])
        for tool in ToolCatalog.all() {
            let description = tool.description ?? ""
            #expect(!description.isEmpty, "\(tool.name)")
            #expect(!description.contains("\\("), "\(tool.name)")
        }
    }

    @Test("Every tool that takes or returns a page index says that pages are numbered from 0")
    func zeroBased() throws {
        let encoder = JSONEncoder()
        for tool in ToolCatalog.all() {
            let schema = String(decoding: try encoder.encode(tool.inputSchema), as: UTF8.self)
            let mentions = schema.contains("pageIndex") || (tool.description ?? "").contains("pageIndex")
            guard mentions else { continue }
            #expect(
                (tool.description ?? "").contains(ToolCatalog.zeroBasedNote), "\(tool.name)")
        }
        #expect(PDFMCPServer.instructions.contains("Pages are numbered from 0"))
        for tool in ToolCatalog.all() {
            let schema = try #require(tool.inputSchema.objectValue)
            let properties = try #require(schema["properties"]?.objectValue)
            for (name, property) in properties where name.lowercased().contains("pageindex") {
                let text = String(decoding: try encoder.encode(property), as: UTF8.self)
                #expect(!text.lowercased().contains("one-based") && !text.contains("first_page"), "\(tool.name).\(name)")
            }
        }
    }

    @Test("The manifest lists exactly the tools the server offers, and the version agrees everywhere")
    func manifestAgrees() throws {
        let listed = try #require(try manifest()["tools"] as? [[String: Any]])
        #expect(listed.compactMap { $0["name"] as? String } == ToolCatalog.all().map(\.name))
        #expect(try manifest()["version"] as? String == PDFMCPServer.version)
        let plistData = try Data(contentsOf: Self.repositoryRoot.appending(path: "Resources/Info.plist"))
        let plist = try #require(
            try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any])
        #expect(plist["CFBundleShortVersionString"] as? String == PDFMCPServer.version)
        #expect(plist["CFBundleIdentifier"] as? String == "codes.eneko.apple-pdf-mcp")
    }

    @Test("The manifest states the sizes the server enforces")
    func manifestSizes() throws {
        let description = try #require(try manifest()["long_description"] as? String)
        #expect(description.contains("longer than \(ToolCatalog.callTimeout.components.seconds) seconds"))
        #expect(description.contains("\(ToolCatalog.maximumRenderedPages) pages"))
    }

    @Test("The server answers server/discover and tools/list over the protocol")
    func protocolSurface() async throws {
        let workspace = try Workspace()
        let handler = PDFMCPServer.handler(tools: workspace.tools, log: { _ in })
        let initialised = try #require(
            await handler.respond(to: #"{"jsonrpc":"2.0","id":1,"method":"server/discover","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}"#))
        #expect(initialised.contains("apple-pdf-mcp"))
        #expect(initialised.contains(PDFMCPServer.version))
        let listed = try #require(
            await handler.respond(to: #"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}"#))
        for tool in ToolCatalog.all() { #expect(listed.contains("\"\(tool.name)\"")) }
    }

    @Test("A full page of the widest ordinary rows fits the longest result, and a default call is about one usual page")
    func bounds() async throws {
        let workspace = try Workspace()
        let long = String(repeating: "w", count: 400)
        let path = workspace.makeTextPDF(
            "wide.pdf", pages: Array(repeating: [String(repeating: "term ", count: 8)], count: 120))
        let document = try workspace.document(path)
        for index in 0..<document.pageCount {
            let page = try #require(document.page(at: index))
            for position in 0..<2 {
                let widget = PDFAnnotation(
                    bounds: CGRect(x: 10, y: 10 + 30 * position, width: 100, height: 20),
                    forType: .widget, withProperties: nil)
                widget.widgetFieldType = .text
                widget.fieldName = String(repeating: "f", count: 100)
                widget.widgetStringValue = long
                page.addAnnotation(widget)
                let note = PDFAnnotation(
                    bounds: CGRect(x: 10, y: 100 + 30 * position, width: 20, height: 20),
                    forType: .freeText, withProperties: nil)
                note.contents = long
                page.addAnnotation(note)
            }
        }
        let wide = workspace.path("wide-annotated.pdf")
        document.write(toFile: wide)
        let outlined = workspace.path("wide-outlined.pdf")
        _ = try await workspace.succeed(
            "pdf_insert_outline",
            [
                "path": .string(wide), "outputURL": .string(outlined),
                "items": .array((0..<ToolCatalog.maximumItems).map { _ in
                    ["parent": [], "label": .string(long), "destination": ["pageIndex": 0, "point": ["x": 1, "y": 1]]]
                }),
            ])

        func check(
            _ name: String, _ arguments: [String: Value], maximum: Int, rows: String?,
            default defaultCall: [String: Value]
        ) async throws {
            let full = try await workspace.succeed(name, arguments)
            #expect(full.utf16.count <= ToolStandard.longestResult, "\(name) at its maximum")
            #expect(!full.contains("Narrow the call"), "\(name) at its maximum")
            if let rows {
                let held = try Workspace.parse(full)[rows]?.list.count
                #expect(held == maximum, "\(name) holds \(held ?? -1) of \(maximum) rows at its maximum")
            }
            let usual = try await workspace.succeed(name, defaultCall)
            #expect(usual.utf16.count <= 14_000, "\(name) by default: \(usual.utf16.count)")
        }
        try await check(
            "pdf_list_annotations",
            ["path": .string(outlined), "limit": .int(ToolCatalog.annotationLimitRange.upperBound), "keys": ["/Rect", "/Subtype"]],
            maximum: ToolCatalog.annotationLimitRange.upperBound, rows: "annotations", default: ["path": .string(outlined)])
        try await check(
            "pdf_list_pages",
            ["path": .string(outlined), "limit": .int(ToolCatalog.pageLimitRange.upperBound)],
            maximum: ToolCatalog.pageLimitRange.upperBound, rows: "pages", default: ["path": .string(outlined)])
        try await check(
            "pdf_list_outline",
            ["path": .string(outlined), "limit": .int(ToolCatalog.outlineLimitRange.upperBound)],
            maximum: ToolCatalog.outlineLimitRange.upperBound, rows: "entries", default: ["path": .string(outlined)])
        try await check(
            "pdf_find_string",
            ["path": .string(outlined), "query": "term", "limit": .int(ToolCatalog.hitLimitRange.upperBound)],
            maximum: ToolCatalog.hitLimitRange.upperBound, rows: "hits", default: ["path": .string(outlined), "query": "term"])
        try await check(
            "pdf_get_text",
            ["path": .string(outlined), "max_characters": .int(ToolCatalog.maxCharactersRange.upperBound)],
            maximum: ToolCatalog.maxCharactersRange.upperBound, rows: nil, default: ["path": .string(outlined)])
    }
}
