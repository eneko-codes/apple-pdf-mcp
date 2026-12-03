import Foundation
import Testing

@testable import PDFMCPCore

/// Checks on the advertised surface itself. None of these open a file.
@Suite("Catalogue")
struct CatalogueTests {

    @Test("Every tool has a unique name, title and description")
    func catalogueIsWellFormed() {
        let tools = ToolCatalog.all()
        let names = tools.map(\.name)
        #expect(names.count == Set(names).count)
        for tool in tools {
            #expect(tool.description?.isEmpty == false, "\(tool.name) has no description")
            #expect(tool.title?.isEmpty == false, "\(tool.name) has no title")
        }
    }

    /// Claude Desktop's schema sanitiser drops a property whose `type` is a union such as
    /// `["string", "null"]` and hands the model a bare `{}` in its place. The fault is
    /// invisible until a caller happens to use that field, so the whole catalogue is
    /// walked here rather than trusted to review.
    @Test("No property declares a union type")
    func noUnionTypesInSchemas() {
        for tool in ToolCatalog.all() {
            guard case .object(let schema) = tool.inputSchema,
                case .object(let properties)? = schema["properties"]
            else { continue }
            for (property, definition) in properties {
                guard case .object(let fields) = definition else { continue }
                if case .array = fields["type"] {
                    Issue.record("\(tool.name).\(property) declares a union type")
                }
            }
        }
    }

    /// A tool writes exactly when it takes an `output_path`: that is the one place a file
    /// is created. The timeout error and the client's permission switches go by
    /// `readOnlyHint`, so the hint must agree with the schema.
    @Test("Read tools and mutating tools are annotated by what their schema can do")
    func toolsAreAnnotatedByWhatTheyActuallyDo() {
        let writers = ToolCatalog.all().filter {
            ToolCatalog.argumentNames(of: $0.name).contains("output_path")
        }
        #expect(!writers.isEmpty)
        for tool in ToolCatalog.all() {
            let expectedReadOnly = !ToolCatalog.argumentNames(of: tool.name).contains("output_path")
            #expect(
                tool.annotations.readOnlyHint == expectedReadOnly,
                "\(tool.name) should have readOnlyHint == \(expectedReadOnly)")
            if !expectedReadOnly {
                #expect(
                    tool.annotations.destructiveHint == true,
                    "\(tool.name) mutates a file and should declare destructiveHint")
            }
        }
    }

    /// A client may fill in a schema `default` for an argument the caller left out. For
    /// `first_page`/`last_page` that would be indistinguishable from someone deliberately
    /// asking for the whole document, and erase the one signal `outline_query`'s "page 1
    /// unless a range was actually given" depends on. A `default` is fine for a field like
    /// `include_outline`, where a filled-in default and a true omission mean the same.
    @Test("first_page and last_page declare no default")
    func pageRangeHasNoDefault() {
        guard case .object(let schema) = ToolCatalog.read.inputSchema,
            case .object(let properties)? = schema["properties"]
        else {
            Issue.record("pdf_read has no object schema to inspect")
            return
        }
        for name in ["first_page", "last_page"] {
            guard case .object(let fields)? = properties[name] else {
                Issue.record("pdf_read is missing a '\(name)' property")
                continue
            }
            #expect(fields["default"] == nil, "'\(name)' must not declare a default")
        }
    }

    /// The same sixteen tools are written out in four places: the name constants, `all()`,
    /// the switch in `Dispatch.swift`, and `extension/manifest.json`. Nothing makes them
    /// agree, and each way of disagreeing fails silently in its own way. These two tests
    /// are what makes them agree.

    /// A tool listed in the catalogue but missing a `case` in `Dispatch.run` advertises
    /// itself, gets a permission switch, and then refuses every call as an unknown tool.
    /// The switch's `default` swallows it, so nothing else catches this.
    @Test("Every advertised tool is actually reachable through dispatch")
    func everyToolDispatches() async {
        var configuration = Configuration()
        configuration.readRoots = ["/"]
        configuration.writeRoots = ["/"]
        let tools = PDFTools(store: RecordingStore(), configuration: configuration)

        for tool in ToolCatalog.all() {
            // Deliberately called with no arguments: a routed tool rejects those on their
            // merits ("missing required argument 'path'"), while an unrouted one cannot
            // get that far. Only the second failure is the one under test.
            let result = await tools.handle(.init(name: tool.name, arguments: [:]))
            guard case .text(let message)? = result.content.first else {
                Issue.record("\(tool.name) returned no text at all")
                continue
            }
            #expect(
                !message.contains("is not a tool of this server"),
                "\(tool.name) is in the catalogue but has no case in Dispatch.run")
        }
    }

    /// Claude Desktop builds the per-tool permission switches from `manifest.json` alone,
    /// before this server has ever run. A tool missing from it ships with no switch; a
    /// tool listed there but absent from the catalogue shows a switch that governs
    /// nothing. Neither shows up at build time.
    @Test("manifest.json lists exactly the tools the catalogue advertises")
    func manifestMatchesCatalogue() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // PDFMCPCoreTests
            .deletingLastPathComponent()  // Tests
            .deletingLastPathComponent()  // repository root
        let data = try Data(contentsOf: root.appending(path: "extension/manifest.json"))

        guard let manifest = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let entries = manifest["tools"] as? [[String: Any]]
        else {
            Issue.record("manifest.json has no 'tools' array")
            return
        }

        #expect(
            entries.compactMap { $0["name"] as? String } == ToolCatalog.all().map(\.name),
            "manifest.json and the catalogue must list the same tools in the same order")

        for entry in entries {
            let name = entry["name"] as? String ?? "(unnamed)"
            let description = entry["description"] as? String ?? ""
            #expect(!description.isEmpty, "\(name) has no description in manifest.json")
        }
    }

    /// The server is built from the system's own frameworks and nothing else. A dependency
    /// is a decision for the owner, so adding one has to break this test first.
    @Test("The package declares no third-party dependency")
    func noDependencies() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let package = try String(contentsOf: root.appendingPathComponent("Package.swift"), encoding: .utf8)
        #expect(!package.contains(".package("), "Package.swift declares a dependency")
        #expect(!package.contains(".product("))
    }
}
