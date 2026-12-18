import Foundation
import PDFKit
import Testing

@testable import PDFMCPCore

@Suite("Document attributes")
struct AttributesTests {

    @Test("A PDF with no information dictionary gets its attributes, which PDFKit would drop when writing it itself")
    func sourceWithoutInformation() async throws {
        let workspace = try Workspace()
        let source = workspace.path("bare.pdf")
        try AnnotatedFixture.document().data.write(to: URL(fileURLWithPath: source))
        #expect(try workspace.document(source).documentAttributes?[PDFDocumentAttribute.titleAttribute] == nil)
        let output = workspace.path("titled.pdf")
        _ = try await workspace.succeed(
            "pdf_set_document_attributes",
            ["path": .string(source), "outputURL": .string(output),
             "attributes": ["title": "A title", "keywords": ["one", "two"]]])
        let written = try await workspace.json("pdf_get_document", ["path": .string(output)])
        #expect(written["documentAttributes"]?["title"]?.stringValue == "A title")
        #expect(written["documentAttributes"]?["keywords"]?.list.compactMap(\.stringValue) == ["one", "two"])
        #expect(written["pageCount"]?.intValue == 2)
        let annotations = try await workspace.json("pdf_list_annotations", ["path": .string(output), "limit": 25])
        #expect(annotations["total"]?.intValue == 10)
    }
}
