import AppKit
import Foundation
import PDFKit
import Testing

@testable import PDFMCPCore

@Suite("Redaction")
struct RedactionTests {

    private let secret = RedactionFixture.secret

    private func rectangle(_ rect: CGRect) -> Value {
        ["x": .double(rect.minX), "y": .double(rect.minY), "width": .double(rect.width), "height": .double(rect.height)]
    }

    private func redact(
        _ workspace: Workspace, _ input: String, _ output: String, rects: [CGRect], pageIndex: Int = 0
    ) async throws -> [String: Value] {
        try await workspace.json(
            "pdf_redact_pages",
            [
                "path": .string(input), "outputURL": .string(output),
                "redactions": [["pageIndex": .int(pageIndex), "rects": .array(rects.map(rectangle))]],
            ])
    }

    private func fixture() throws -> (workspace: Workspace, input: String, secretBounds: CGRect) {
        let workspace = try Workspace()
        let input = workspace.path("secret.pdf")
        try RedactionFixture.document().data.write(to: URL(fileURLWithPath: input))
        let document = try workspace.document(input)
        let hit = try #require(document.findString(secret, withOptions: []).first)
        return (workspace, input, hit.bounds(for: try #require(document.page(at: 0))))
    }

    @Test("The text is gone from the text layer, the bytes, the annotations, the form, the outline, the attributes and the metadata, and other pages keep theirs")
    func nothingOfTheTextRemains() async throws {
        let (workspace, input, bounds) = try fixture()
        let inputBytes = try Data(contentsOf: URL(fileURLWithPath: input))
        #expect(PDFBytes.holds(secret, in: inputBytes))
        let output = workspace.path("redacted.pdf")
        let receipt = try await redact(workspace, input, output, rects: [bounds])
        #expect(try Data(contentsOf: URL(fileURLWithPath: input)) == inputBytes)

        let bytes = try Data(contentsOf: URL(fileURLWithPath: output))
        let leftInBytes = PDFBytes.holds(secret, in: bytes)
        #expect(!leftInBytes)

        let document = try workspace.document(output)
        let redacted = try #require(document.page(at: 0))
        #expect(redacted.numberOfCharacters == 0)
        #expect(redacted.annotations.isEmpty)
        let inText = (document.string ?? "").localizedCaseInsensitiveContains(secret)
        #expect(!inText)
        let found = try await workspace.json(
            "pdf_find_string",
            ["path": .string(output), "query": .string(secret), "options": ["caseInsensitive"]])
        #expect(found["total"]?.intValue == 0)

        let attributes = document.documentAttributes ?? [:]
        #expect(attributes[PDFDocumentAttribute.titleAttribute] as? String == "Report █")
        #expect(attributes[PDFDocumentAttribute.subjectAttribute] as? String == "About █")
        #expect(attributes[PDFDocumentAttribute.keywordsAttribute] as? [String] == ["█", "tax"])
        #expect(attributes[PDFDocumentAttribute.authorAttribute] as? String == "Alice Example")
        #expect(attributes[PDFDocumentAttribute.creatorAttribute] as? String == "Tool █")
        #expect(receipt["scrubbedAttributes"]?.list.compactMap(\.stringValue).sorted() == ["creator", "keywords", "producer", "subject", "title"])

        let outline = try #require(document.outlineRoot)
        #expect(outline.numberOfChildren == 2)
        #expect(outline.child(at: 0)?.label == "Chapter █")
        #expect(outline.child(at: 1)?.label == "Second chapter")
        #expect(receipt["scrubbedOutlineEntries"]?.intValue == 1)
        let target = try #require(outline.child(at: 0)?.destination?.page)
        #expect(document.index(for: target) == 0)

        let other = try #require(document.page(at: 1))
        #expect(other.string?.contains(RedactionFixture.otherPageText) == true)
        #expect(other.annotations.first?.contents == RedactionFixture.otherPageNote)
        #expect(document.pageCount == 2)
    }

    @Test("An earlier revision kept in the source is not in the output")
    func earlierRevision() async throws {
        let workspace = try Workspace()
        let input = workspace.path("revisions.pdf")
        try RedactionFixture.documentWithEarlierRevision().data.write(to: URL(fileURLWithPath: input))
        let old = RedactionFixture.earlierRevisionSecret
        let inputBytes = try Data(contentsOf: URL(fileURLWithPath: input))
        #expect(PDFBytes.holds(old, in: inputBytes))
        let document = try workspace.document(input)
        #expect(document.page(at: 0)?.string?.contains(old) == false)
        let output = workspace.path("out.pdf")
        _ = try await redact(workspace, input, output, rects: [CGRect(x: 100, y: 680, width: 300, height: 50)])
        let leftInBytes = PDFBytes.holds(old, in: try Data(contentsOf: URL(fileURLWithPath: output)))
        #expect(!leftInBytes)
    }

    @Test("The pixels under a rectangle are black, wherever the page is turned or cropped, and the rest of the page is still there")
    func pixelsAreBlack() async throws {
        let geometries: [(rotate: Int, crop: String?)] = [
            (0, nil), (90, nil), (180, nil), (270, nil), (0, "50 60 560 700"), (90, "50 60 560 700"),
            (270, "30 100 500 650"),
        ]
        for geometry in geometries {
            let workspace = try Workspace()
            let alone = workspace.path("alone.pdf")
            try RedactionFixture.singlePage(rotate: geometry.rotate, cropBox: geometry.crop, includePublicLine: false)
                .data.write(to: URL(fileURLWithPath: alone))
            let aloneImage = try Pixels(
                try Engine.renderImage(
                    try #require(try workspace.document(alone).page(at: 0)), box: .cropBox, scale: 2,
                    displaysAnnotations: true))
            let secretBox = try #require(aloneImage.darkBox(), "no secret drawn for \(geometry)")

            let input = workspace.path("page.pdf")
            try RedactionFixture.singlePage(rotate: geometry.rotate, cropBox: geometry.crop).data
                .write(to: URL(fileURLWithPath: input))
            let source = try workspace.document(input)
            let page = try #require(source.page(at: 0))
            let hit = try #require(source.findString(secret, withOptions: []).first)
            let before = try Pixels(
                try Engine.renderImage(page, box: .cropBox, scale: 2, displaysAnnotations: true))
            let output = workspace.path("redacted.pdf")
            _ = try await redact(workspace, input, output, rects: [hit.bounds(for: page).insetBy(dx: -2, dy: -2)])
            let result = try #require(try workspace.document(output).page(at: 0))
            #expect(result.numberOfCharacters == 0)
            let after = try Pixels(
                try Engine.renderImage(result, box: .cropBox, scale: 2, displaysAnnotations: true))
            let sameSize = after.width == before.width && after.height == before.height
            #expect(sameSize, "size for \(geometry)")
            let black = after.allBlack(in: secretBox)
            #expect(black, "the secret's pixels are not all black for \(geometry)")
            let publicBefore = before.darkCount(outside: secretBox)
            let publicAfter = after.darkCount(outside: secretBox)
            let kept = publicBefore > 0 && publicAfter * 2 >= publicBefore
            #expect(kept, "the rest of the page is not kept for \(geometry)")
        }
    }

    @Test("An image under a rectangle is gone from the page and from the file")
    func imageIsGone() async throws {
        let (workspace, input, _) = try fixture()
        let source = try workspace.document(input)
        let scale = 2.0
        let region = Pixels.Box(
            x: Int(RedactionFixture.imageRectangle.minX * scale),
            y: Int((792 - RedactionFixture.imageRectangle.maxY) * scale),
            width: Int(RedactionFixture.imageRectangle.width * scale),
            height: Int(RedactionFixture.imageRectangle.height * scale))
        let before = try Pixels(
            try Engine.renderImage(
                try #require(source.page(at: 0)), box: .cropBox, scale: scale, displaysAnnotations: true))
        let wasBlack = before.allBlack(in: region)
        #expect(!wasBlack)

        let inputBytes = try Data(contentsOf: URL(fileURLWithPath: input))
        let pattern = Data(RedactionFixture.imageBytes().prefix(96))
        #expect(PDFBytes.everyReadableForm(of: inputBytes).contains { $0.range(of: pattern) != nil })

        let output = workspace.path("redacted.pdf")
        _ = try await redact(workspace, input, output, rects: [RedactionFixture.imageRectangle])
        let result = try #require(try workspace.document(output).page(at: 0))
        let after = try Pixels(
            try Engine.renderImage(result, box: .cropBox, scale: scale, displaysAnnotations: true))
        let isBlack = after.allBlack(in: region)
        #expect(isBlack)

        let bytes = try Data(contentsOf: URL(fileURLWithPath: output))
        let originalImageLeft = PDFBytes.everyReadableForm(of: bytes).contains { $0.range(of: pattern) != nil }
        #expect(!originalImageLeft)
        let imageObjects = bytes.ranges(of: Data("/Subtype /Image".utf8)).count
        #expect(imageObjects == 1)
    }

    @Test("A page that is not listed keeps everything, even the same words")
    func otherPagesAreNotTouched() async throws {
        let workspace = try Workspace()
        let input = workspace.makeTextPDF("two.pdf", pages: [["Account \(secret)"], ["Also \(secret) here"]])
        let source = try workspace.document(input)
        let hit = try #require(source.findString(secret, withOptions: []).first)
        let output = workspace.path("out.pdf")
        _ = try await redact(workspace, input, output, rects: [hit.bounds(for: try #require(source.page(at: 0)))])
        let document = try workspace.document(output)
        #expect(document.page(at: 0)?.numberOfCharacters == 0)
        #expect(document.page(at: 1)?.string?.contains(secret) == true)
    }

    @Test("A source with a password is refused, and nothing is written")
    func encryptedSource() async throws {
        let (workspace, input, bounds) = try fixture()
        let locked = workspace.path("locked.pdf")
        _ = try await workspace.succeed(
            "pdf_write", ["path": .string(input), "outputURL": .string(locked), "ownerPassword": "owner-pass"])
        let refusal = try await workspace.fail(
            "pdf_redact_pages",
            [
                "path": .string(locked), "password": "owner-pass", "outputURL": .string(workspace.path("x.pdf")),
                "redactions": [["pageIndex": 0, "rects": [rectangle(bounds)]]],
            ])
        #expect(refusal.contains("pdf_remove_password"))
        #expect(!FileManager.default.fileExists(atPath: workspace.path("x.pdf")))
    }

    @Test("A word is replaced whole when short, anywhere when long, whatever its case or accents")
    func scrubbing() {
        #expect(Engine.scrubbed("Résumé of SECRET-ALPHA", of: ["resume", "secret-alpha"]) == "█ of █")
        #expect(Engine.scrubbed("a cat sat, a bat", of: ["a"]) == "█ cat sat, █ bat")
        #expect(Engine.scrubbed("Account 123-45-6789.", of: ["123-45-6789"]) == "Account █.")
        #expect(Engine.scrubbed("redacted red", of: ["red", "act"]) == "██ed █")
        #expect(Engine.scrubbed("nothing here", of: ["secret"]) == "nothing here")
    }
}

struct Pixels: CustomStringConvertible {
    var description: String { "Pixels(\(width)x\(height))" }

    struct Box { let x: Int; let y: Int; let width: Int; let height: Int }

    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init(_ image: CGImage) throws {
        let columns = image.width
        let rows = image.height
        var data = [UInt8](repeating: 0, count: columns * rows * 4)
        let drawn = data.withUnsafeMutableBytes { raw -> Bool in
            guard
                let context = CGContext(
                    data: raw.baseAddress, width: columns, height: rows, bitsPerComponent: 8,
                    bytesPerRow: columns * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        guard drawn else { throw CocoaError(.fileReadCorruptFile) }
        width = columns
        height = rows
        bytes = data
    }

    func brightness(_ x: Int, _ y: Int) -> Int {
        let at = (y * width + x) * 4
        return Int(bytes[at]) + Int(bytes[at + 1]) + Int(bytes[at + 2])
    }

    func isDark(_ x: Int, _ y: Int) -> Bool { brightness(x, y) < 384 }

    func darkBox() -> Box? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where isDark(x, y) {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        return maxX < 0 ? nil : Box(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    func allBlack(in box: Box) -> Bool {
        for y in box.y..<(box.y + box.height) {
            for x in box.x..<(box.x + box.width) where brightness(x, y) > 48 { return false }
        }
        return true
    }

    func darkCount(inside box: Box) -> Int {
        var count = 0
        for y in box.y..<(box.y + box.height) {
            for x in box.x..<(box.x + box.width) where isDark(x, y) { count += 1 }
        }
        return count
    }

    func darkCount(outside box: Box) -> Int {
        var count = 0
        for y in 0..<height {
            for x in 0..<width where isDark(x, y) {
                let inside = x >= box.x && x < box.x + box.width && y >= box.y && y < box.y + box.height
                if !inside { count += 1 }
            }
        }
        return count
    }
}
