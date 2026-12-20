import AppKit
import Foundation
import PDFKit
import Testing

@testable import PDFMCPCore

@Suite("Writing tools")
struct WriteToolsTests {

    private func fixture() throws -> (Workspace, String) {
        let workspace = try Workspace()
        let path = workspace.makeTextPDF(
            "report.pdf",
            pages: [
                ["Hello world", "Secret SSN 123-45-6789 here", "line three"],
                ["Second page text"], ["Third page"],
            ])
        return (workspace, path)
    }

    private func sha(_ path: String) throws -> Data { try Data(contentsOf: URL(fileURLWithPath: path)) }

    @Test("Annotations of every type can be added, listed, updated and removed")
    func annotationsRoundTrip() async throws {
        let (workspace, path) = try fixture()
        let original = try sha(path)
        let output = workspace.path("annotated.pdf")
        let box: Value = ["x": 72, "y": 600, "width": 100, "height": 20]
        let types = [
            "Text", "Link", "FreeText", "Line", "Square", "Circle", "Highlight", "Underline",
            "StrikeOut", "Ink", "Stamp", "Popup",
        ]
        var annotations: [Value] = types.map { ["pageIndex": 0, "type": .string($0), "bounds": box] }
        annotations[0] = [
            "pageIndex": 0, "type": "Text", "bounds": box,
            "properties": ["contents": "note text", "iconType": "note", "color": "#FF0000"],
        ]
        annotations[1] = [
            "pageIndex": 0, "type": "Link", "bounds": box,
            "properties": ["URL": "https://example.com/page"],
        ]
        annotations[2] = [
            "pageIndex": 0, "type": "FreeText", "bounds": box,
            "properties": ["contents": "free", "font": ["name": "Helvetica", "size": 12], "alignment": "center"],
        ]
        annotations[3] = [
            "pageIndex": 0, "type": "Line", "bounds": box,
            "properties": ["startPoint": ["x": 0, "y": 0], "endPoint": ["x": 100, "y": 20], "endLineStyle": "closedArrow"],
        ]
        annotations[9] = [
            "pageIndex": 0, "type": "Ink", "bounds": box,
            "properties": ["paths": [[["x": 0, "y": 0], ["x": 50, "y": 10]]]],
        ]
        annotations[10] = [
            "pageIndex": 0, "type": "Stamp", "bounds": box, "properties": ["stampName": "Approved"],
        ]
        annotations.append([
            "pageIndex": 1, "type": "Widget", "bounds": box,
            "properties": ["widgetFieldType": "text", "fieldName": "name", "widgetStringValue": "Bob"],
        ])
        annotations.append([
            "pageIndex": 1, "type": "Widget", "bounds": ["x": 72, "y": 500, "width": 20, "height": 20],
            "properties": [
                "widgetFieldType": "button", "widgetControlType": "checkBoxControl", "fieldName": "agree",
                "buttonWidgetState": "onState",
            ],
        ])
        let receipt = try await workspace.json(
            "pdf_add_annotation",
            ["path": .string(path), "outputURL": .string(output), "annotations": .array(annotations)])
        #expect(receipt["pageCount"]?.intValue == 3)
        #expect(receipt["added"]?.list.count == 14)
        #expect(try sha(path) == original)

        let listed = try await workspace.json(
            "pdf_list_annotations", ["path": .string(output), "limit": 50])
        let rows = try #require(listed["annotations"]?.list)
        let seen = Set(rows.compactMap { $0["type"]?.stringValue })
        #expect(seen == Set(types + ["Widget"]))
        #expect(rows.filter { $0["type"]?.stringValue == "Widget" }.count == 2)
        let note = try #require(rows.first { $0["type"]?.stringValue == "Text" })
        #expect(note["contents"]?.stringValue == "note text")
        #expect(note["iconType"]?.stringValue == "note")
        let link = try #require(rows.first { $0["type"]?.stringValue == "Link" })
        #expect(link["URL"]?.stringValue == "https://example.com/page")
        let line = try #require(rows.first { $0["type"]?.stringValue == "Line" })
        #expect(line["endLineStyle"]?.stringValue == "closedArrow")
        let ink = try #require(rows.first { $0["type"]?.stringValue == "Ink" })
        #expect(ink["paths"]?.list.first?.list.count == 2)
        let highlight = try #require(rows.first { $0["type"]?.stringValue == "Highlight" })
        #expect(highlight["quadrilateralPoints"]?.list.count == 4)
        let name = try #require(
            rows.first { $0["fieldName"]?.stringValue == "name" })
        #expect(name["widgetStringValue"]?.stringValue == "Bob")

        let markup: Set<String> = ["Text", "FreeText", "Line", "Square", "Circle", "Highlight", "Underline", "StrikeOut", "Ink", "Stamp"]
        for row in rows where markup.contains(row["type"]?.stringValue ?? "") {
            #expect(row["userName"]?.stringValue == "")
        }

        let noteRow = try #require(rows.first { $0["type"]?.stringValue == "Text" })
        let widgetRow = try #require(rows.first { $0["fieldName"]?.stringValue == "name" })
        let updated = workspace.path("updated.pdf")
        _ = try await workspace.succeed(
            "pdf_update_annotation",
            [
                "path": .string(output), "outputURL": .string(updated),
                "updates": [
                    [
                        "pageIndex": noteRow["pageIndex"]!, "index": noteRow["index"]!,
                        "properties": ["contents": "changed", "userName": "Reviewer"],
                    ],
                    [
                        "pageIndex": widgetRow["pageIndex"]!, "index": widgetRow["index"]!,
                        "properties": ["widgetStringValue": "Alice"],
                    ],
                ],
            ])
        let after = try await workspace.json(
            "pdf_list_annotations", ["path": .string(updated), "limit": 50])
        let afterRows = try #require(after["annotations"]?.list)
        #expect(afterRows.first { $0["type"]?.stringValue == "Text" }?["contents"]?.stringValue == "changed")
        #expect(afterRows.first { $0["type"]?.stringValue == "Text" }?["userName"]?.stringValue == "Reviewer")
        #expect(afterRows.first { $0["fieldName"]?.stringValue == "name" }?["widgetStringValue"]?.stringValue == "Alice")

        let removed = workspace.path("removed.pdf")
        let squares = afterRows.filter { ["Square", "Circle"].contains($0["type"]?.stringValue ?? "") }
        _ = try await workspace.succeed(
            "pdf_remove_annotation",
            [
                "path": .string(updated), "outputURL": .string(removed),
                "annotations": .array(squares.map { ["pageIndex": $0["pageIndex"]!, "index": $0["index"]!] }),
            ])
        let remaining = try await workspace.json("pdf_list_annotations", ["path": .string(removed), "limit": 50])
        #expect(remaining["total"]?.intValue == (afterRows.count - 2))
    }

    @Test("A single annotation's contents are read through a window")
    func annotationContentsWindow() async throws {
        let (workspace, path) = try fixture()
        let output = workspace.path("long.pdf")
        let long = String(repeating: "abcdefghij", count: 60)
        _ = try await workspace.succeed(
            "pdf_add_annotation",
            [
                "path": .string(path), "outputURL": .string(output),
                "annotations": [
                    ["pageIndex": 0, "type": "Text", "bounds": ["x": 1, "y": 1, "width": 20, "height": 20],
                     "properties": ["contents": .string(long)]]
                ],
            ])
        let clipped = try await workspace.succeed("pdf_list_annotations", ["path": .string(output)])
        #expect(clipped.contains("contents is clipped to \(ToolCatalog.annotationContentsWidth) characters in each row. Read one in full with pdf_list_annotations with pageIndex and index."))
        let window = try await workspace.succeed(
            "pdf_list_annotations",
            ["path": .string(output), "pageIndex": 0, "index": 0, "character_offset": 590])
        #expect(window.contains("contents: characters 591–600 of 600. That is all."))
    }

    @Test("Pages can be inserted, exchanged, updated and removed")
    func pageOperations() async throws {
        let (workspace, path) = try fixture()
        let other = workspace.makeTextPDF("other.pdf", pages: [["Other one"], ["Other two"]])

        let inserted = workspace.path("inserted.pdf")
        let receipt = try await workspace.json(
            "pdf_insert_pages",
            [
                "path": .string(path), "outputURL": .string(inserted), "at": 1,
                "insertions": [["path": .string(other), "pageIndexes": [1]], ["blank": true, "width": 200, "height": 300]],
            ])
        #expect(receipt["pageCount"]?.intValue == 5)
        let document = try workspace.document(inserted)
        #expect(document.page(at: 1)?.string?.contains("Other two") == true)
        #expect(document.page(at: 2)?.bounds(for: .mediaBox).width == 200)
        #expect(document.page(at: 3)?.string?.contains("Second page") == true)

        let exchanged = workspace.path("exchanged.pdf")
        _ = try await workspace.succeed(
            "pdf_exchange_pages",
            ["path": .string(path), "outputURL": .string(exchanged), "exchanges": [["pageIndexA": 0, "pageIndexB": 2]]])
        #expect(try workspace.document(exchanged).page(at: 0)?.string?.contains("Third") == true)

        let updated = workspace.path("updated-pages.pdf")
        _ = try await workspace.succeed(
            "pdf_update_page",
            [
                "path": .string(path), "outputURL": .string(updated),
                "updates": [
                    ["pageIndex": 0, "rotation": 90],
                    ["pageIndex": 1, "box": "cropBox", "bounds": ["x": 10, "y": 10, "width": 300, "height": 400]],
                ],
            ])
        let rotated = try workspace.document(updated)
        #expect(rotated.page(at: 0)?.rotation == 90)
        #expect(rotated.page(at: 1)?.bounds(for: .cropBox).width == 300)

        let removed = workspace.path("removed-pages.pdf")
        _ = try await workspace.succeed(
            "pdf_remove_pages",
            ["path": .string(path), "outputURL": .string(removed), "pageIndexes": [0, 2]])
        let kept = try workspace.document(removed)
        #expect(kept.pageCount == 1)
        #expect(kept.page(at: 0)?.string?.contains("Second page") == true)

        let everything = try await workspace.fail(
            "pdf_remove_pages",
            ["path": .string(path), "outputURL": .string(workspace.path("none.pdf")), "pageIndexes": [0, 1, 2]])
        #expect(everything.contains("every page"))
        let badRotation = try await workspace.fail(
            "pdf_update_page",
            ["path": .string(path), "outputURL": .string(workspace.path("bad.pdf")), "updates": [["pageIndex": 0, "rotation": 45]]])
        #expect(badRotation.contains("0, 90, 180 or 270"))
        let badBox = try await workspace.fail(
            "pdf_update_page",
            ["path": .string(path), "outputURL": .string(workspace.path("bad2.pdf")),
             "updates": [["pageIndex": 0, "box": "mediaBox", "bounds": ["x": 0, "y": 0, "width": 0, "height": 5]]]])
        #expect(badBox.contains("above 0"))
        let outOfRange = try await workspace.fail(
            "pdf_insert_pages",
            ["path": .string(path), "outputURL": .string(workspace.path("bad3.pdf")), "at": 9,
             "insertions": [["blank": true]]])
        #expect(outOfRange.contains("0 to 3 was expected"))
    }

    @Test("Images become pages, in a new PDF or an existing one")
    func images() async throws {
        let (workspace, path) = try fixture()
        let image = workspace.makeImage("picture.png")
        let fresh = workspace.path("images.pdf")
        let receipt = try await workspace.json(
            "pdf_insert_images",
            ["outputURL": .string(fresh), "images": [["path": .string(image)], ["path": .string(image), "rotation": 90]]])
        #expect(receipt["pageCount"]?.intValue == 2)
        let turned = try workspace.document(fresh).page(at: 1)?.bounds(for: .mediaBox)
        #expect(turned?.width == 80 && turned?.height == 120)

        let extended = workspace.path("extended.pdf")
        _ = try await workspace.succeed(
            "pdf_insert_images",
            ["path": .string(path), "outputURL": .string(extended), "at": 0,
             "images": [["path": .string(image), "mediaBox": ["x": 0, "y": 0, "width": 100, "height": 100], "compressionQuality": 0.5]]])
        #expect(try workspace.document(extended).pageCount == 4)
        let bad = try await workspace.fail(
            "pdf_insert_images",
            ["outputURL": .string(workspace.path("bad.pdf")), "images": [["path": .string(image), "compressionQuality": 3]]])
        #expect(bad.contains("0 to 1"))
        try "plain text".write(toFile: workspace.path("notes.txt"), atomically: true, encoding: .utf8)
        let notAnImage = try await workspace.fail(
            "pdf_insert_images",
            ["outputURL": .string(workspace.path("bad2.pdf")), "images": [["path": .string(workspace.path("notes.txt"))]]])
        #expect(notAnImage.contains("could not be read as an image"))
    }

    @Test("Document attributes are set, cleared and read back from the file")
    func attributes() async throws {
        let (workspace, path) = try fixture()
        let output = workspace.path("attributes.pdf")
        _ = try await workspace.succeed(
            "pdf_set_document_attributes",
            [
                "path": .string(path), "outputURL": .string(output),
                "attributes": [
                    "title": "Quarterly report", "author": "ACME Ltd", "creator": "Fixture tool",
                    "keywords": ["one", "two"], "creationDate": "2001-09-09T01:46:40Z",
                ],
            ])
        let info = try await workspace.json("pdf_get_document", ["path": .string(output)])
        let attributes = try #require(info["documentAttributes"])
        #expect(attributes["title"]?.stringValue == "Quarterly report")
        #expect(attributes["creator"]?.stringValue == "Fixture tool")
        #expect(attributes["keywords"]?.list.count == 2)
        #expect(attributes["creationDate"]?.stringValue == "2001-09-09T01:46:40Z")

        let cleared = workspace.path("cleared.pdf")
        _ = try await workspace.succeed(
            "pdf_set_document_attributes",
            ["path": .string(output), "outputURL": .string(cleared), "attributes": ["author": nil, "title": "T2"]])
        let after = try await workspace.json("pdf_get_document", ["path": .string(cleared)])
        #expect(after["documentAttributes"]?["author"] == nil)
        #expect(after["documentAttributes"]?["title"]?.stringValue == "T2")
        let bad = try await workspace.fail(
            "pdf_set_document_attributes",
            ["path": .string(path), "outputURL": .string(workspace.path("bad.pdf")), "attributes": ["modificationDate": "yesterday"]])
        #expect(bad.contains("ISO 8601"))
    }

    @Test("pdf_write encrypts with permissions, burns annotations in, and pdf_remove_password decrypts")
    func writeOptions() async throws {
        let (workspace, path) = try fixture()
        let annotated = workspace.path("annotated.pdf")
        _ = try await workspace.succeed(
            "pdf_add_annotation",
            ["path": .string(path), "outputURL": .string(annotated),
             "annotations": [["pageIndex": 0, "type": "Square", "bounds": ["x": 10, "y": 10, "width": 50, "height": 50]]]])
        let burned = workspace.path("burned.pdf")
        _ = try await workspace.succeed(
            "pdf_write", ["path": .string(annotated), "outputURL": .string(burned), "burnInAnnotations": true])
        #expect(try workspace.document(burned).page(at: 0)?.annotations.isEmpty == true)
        #expect(try workspace.document(annotated).page(at: 0)?.annotations.count == 1)

        let secured = workspace.path("secured.pdf")
        let receipt = try await workspace.json(
            "pdf_write",
            ["path": .string(path), "outputURL": .string(secured), "ownerPassword": "owner-secret", "userPassword": "user-secret", "accessPermissions": []])
        #expect(receipt["encrypted"]?.boolValue == true)
        #expect(try workspace.document(secured).isLocked)

        let denied = try await workspace.fail("pdf_get_text", ["path": .string(secured)])
        #expect(denied.contains("password-protected"))
        let wrong = try await workspace.fail(
            "pdf_remove_password",
            ["path": .string(secured), "password": "nope", "outputURL": .string(workspace.path("x.pdf"))])
        #expect(wrong.contains("password-protected"))

        let plain = workspace.path("plain.pdf")
        _ = try await workspace.succeed(
            "pdf_remove_password",
            ["path": .string(secured), "password": "user-secret", "outputURL": .string(plain)])
        let reopened = try workspace.document(plain)
        #expect(!reopened.isEncrypted)
        #expect(reopened.pageCount == 3)
        #expect(reopened.page(at: 0)?.string?.contains("Hello world") == true)

        let missingOwner = try await workspace.fail(
            "pdf_write", ["path": .string(path), "outputURL": .string(workspace.path("y.pdf")), "userPassword": "x"])
        #expect(missingOwner.contains("ownerPassword"))

        let forbidden = try await workspace.fail(
            "pdf_update_page",
            ["path": .string(secured), "password": "user-secret", "outputURL": .string(workspace.path("edited.pdf")), "updates": [["pageIndex": 0, "rotation": 180]]])
        #expect(forbidden.contains("did not keep the change"))
        #expect(!FileManager.default.fileExists(atPath: workspace.path("edited.pdf")))
    }

    @Test("The outline is inserted, listed, updated and removed")
    func outline() async throws {
        let (workspace, path) = try fixture()
        let annotated = workspace.path("with-annotation.pdf")
        _ = try await workspace.succeed(
            "pdf_add_annotation",
            ["path": .string(path), "outputURL": .string(annotated),
             "annotations": [["pageIndex": 0, "type": "Square", "bounds": ["x": 10, "y": 10, "width": 50, "height": 50]]]])

        let inserted = workspace.path("outline-1.pdf")
        _ = try await workspace.succeed(
            "pdf_insert_outline",
            [
                "path": .string(annotated), "outputURL": .string(inserted),
                "items": [
                    ["parent": [], "label": "Chapter 1", "isOpen": true, "destination": ["pageIndex": 0, "point": ["x": 0, "y": 700]]],
                    ["parent": [0], "label": "Section", "destination": ["pageIndex": 2, "point": ["x": 0, "y": 700]]],
                    ["parent": [], "label": "Site", "action": ["type": "URL", "URL": "https://example.com"]],
                ],
            ])
        let listed = try await workspace.json("pdf_list_outline", ["path": .string(inserted)])
        let entries = try #require(listed["entries"]?.list)
        #expect(listed["total"]?.intValue == 3)
        #expect(entries[0]["label"]?.stringValue == "Chapter 1")
        #expect(entries[1]["indexPath"]?.list.map(\.intValue) == [0, 0])
        #expect(entries[1]["destination"]?["pageIndex"]?.intValue == 2)
        #expect(entries[2]["action"]?["type"]?.stringValue == "URL")
        #expect(try workspace.document(inserted).page(at: 0)?.annotations.count == 1)

        let renamed = workspace.path("outline-2.pdf")
        _ = try await workspace.succeed(
            "pdf_update_outline",
            ["path": .string(inserted), "outputURL": .string(renamed), "items": [["indexPath": [0, 0], "label": "Renamed"]]])
        let afterRename = try await workspace.json("pdf_list_outline", ["path": .string(renamed)])
        #expect(afterRename["entries"]?.list[1]["label"]?.stringValue == "Renamed")

        let removed = workspace.path("outline-3.pdf")
        _ = try await workspace.succeed(
            "pdf_remove_outline", ["path": .string(renamed), "outputURL": .string(removed), "indexPaths": [[0]]])
        let afterRemove = try await workspace.json("pdf_list_outline", ["path": .string(removed)])
        #expect(afterRemove["total"]?.intValue == 1)
        #expect(afterRemove["entries"]?.list[0]["label"]?.stringValue == "Site")

        let outside = try await workspace.fail(
            "pdf_update_outline",
            ["path": .string(removed), "outputURL": .string(workspace.path("o4.pdf")), "items": [["indexPath": [5], "label": "x"]]])
        #expect(outside.contains("no outline entry at index 5"))
        let noLabel = try await workspace.fail(
            "pdf_insert_outline",
            ["path": .string(path), "outputURL": .string(workspace.path("o5.pdf")), "items": [["parent": []]]])
        #expect(noLabel.contains("label"))

        let secured = workspace.path("outline-secured.pdf")
        _ = try await workspace.succeed(
            "pdf_write", ["path": .string(path), "outputURL": .string(secured), "ownerPassword": "o"])
        let encrypted = try await workspace.fail(
            "pdf_insert_outline",
            ["path": .string(secured), "password": "o", "outputURL": .string(workspace.path("o6.pdf")), "items": [["parent": [], "label": "x"]]])
        #expect(encrypted.contains("pdf_remove_password"))
    }

    @Test("Pages render to PNG files, never over an existing file, and stop at the time limit")
    func rendering() async throws {
        let (workspace, path) = try fixture()
        let folder = workspace.path("images")
        let receipt = try await workspace.json(
            "pdf_render_pages",
            ["path": .string(path), "outputFolder": .string(folder), "pageIndexes": [0, 2], "scale": 1])
        let files = try #require(receipt["files"]?.list)
        #expect(files.count == 2)
        #expect(files[0]["width"]?.intValue == 612)
        let first = try #require(files[0]["path"]?.stringValue)
        let image = try #require(NSImage(contentsOfFile: first))
        #expect(image.representations.first?.pixelsWide == 612)

        let again = try await workspace.json(
            "pdf_render_pages",
            ["path": .string(path), "outputFolder": .string(folder), "pageIndexes": [0], "scale": 1])
        let secondPath = try #require(again["files"]?.list.first?["path"]?.stringValue)
        #expect(secondPath != first)
        #expect(secondPath.hasSuffix("report 0 2.png"))

        let large = workspace.path("large.pdf")
        _ = try await workspace.succeed(
            "pdf_insert_pages",
            ["path": .string(path), "outputURL": .string(large), "insertions": [["blank": true, "width": 2000, "height": 2000]]])
        let huge = try await workspace.fail(
            "pdf_render_pages", ["path": .string(large), "outputFolder": .string(folder), "scale": 8, "pageIndexes": [3]])
        #expect(huge.contains("more than \(ToolCatalog.maximumPixelsPerSide) pixels on a side"))
        let clamped = try await workspace.succeed(
            "pdf_render_pages", ["path": .string(path), "outputFolder": .string(folder), "pageIndexes": [1], "scale": 0.01])
        #expect(clamped.contains("scale=0.01 is outside 0.1–8.0; 0.1 was used."))

        let slow = try Workspace(renderTimeout: .zero)
        let slowPath = slow.makeTextPDF("three.pdf", pages: [["a"], ["b"], ["c"]])
        let partial = try await slow.succeed(
            "pdf_render_pages", ["path": .string(slowPath), "outputFolder": .string(slow.path("out")), "scale": 0.5])
        #expect(partial.contains("Partial: the time limit was reached after 1 pages."))
        #expect(partial.contains("Pass pageIndexes starting at 1 for the rest (pages are numbered from 0)."))
    }
}

@Suite("Removing tools name their PDF")
struct RemovingToolsNameTheirPDFTests {

    @Test("A name that does not match changes nothing and gives both names, and the name is required")
    func mismatch() async throws {
        let workspace = try Workspace()
        let source = workspace.makeTextPDF("invented-report.pdf", pages: [["a"], ["b"], ["c"]])
        let output = workspace.path("out.pdf")
        let base: [String: Value] = ["path": .string(source), "outputURL": .string(output), "expected_name": "other.pdf"]
        let calls: [(String, [String: Value])] = [
            (ToolCatalog.removePagesName, ["pageIndexes": [0]]),
            (ToolCatalog.removeOutlineName, ["indexPaths": [[0]]]),
            (ToolCatalog.removeAnnotationName, ["annotations": [["pageIndex": 0, "index": 0]]]),
            (ToolCatalog.removePasswordName, ["password": "x"]),
        ]
        for (tool, extra) in calls {
            let wrong = await workspace.call(tool, base.merging(extra) { _, new in new })
            #expect(wrong.isError && wrong.text.contains("other.pdf") && wrong.text.contains("invented-report.pdf"), "\(tool): \(wrong.text)")
            #expect(!FileManager.default.fileExists(atPath: output), "\(tool)")
        }
        var withoutName = base
        withoutName["expected_name"] = nil
        withoutName["pageIndexes"] = [0]
        let missing = await workspace.tools.handle(ToolCall(name: ToolCatalog.removePagesName, arguments: withoutName))
        #expect(missing.isError && missing.text.contains("expected_name"))
        #expect(!FileManager.default.fileExists(atPath: output))
    }
}
