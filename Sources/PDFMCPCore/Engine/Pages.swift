import AppKit
import CoreGraphics
import Foundation
import PDFKit

extension Engine {

    static func boxName(_ reader: Arguments, _ name: String = "box") throws -> PDFDisplayBox? {
        guard let text = try reader.choice(name, from: Names.displayBoxes.map(\.name)) else {
            return nil
        }
        return Names.displayBoxes.first { $0.name == text }!.box
    }

    static func validBounds(_ rect: CGRect, argument: String) throws {
        guard rect.width > 0, rect.height > 0 else {
            throw ToolError.badArgument(
                name: argument, reason: "width and height must be above 0")
        }
    }

    static func updatePage(_ reader: Arguments, in document: PDFDocument) throws -> (
        index: Int, rotation: Int?, box: PDFDisplayBox?, bounds: CGRect?
    ) {
        try reader.requireOnly(["pageIndex", "rotation", "box", "bounds"])
        let index = try reader.requiredIdentifier("pageIndex", in: ToolCatalog.pageIndexRange)
        let page = try Engine.page(document, index)
        let rotation = try reader.optionalIdentifier("rotation", in: 0...270)
        if let rotation, rotation % 90 != 0 {
            throw ToolError.badArgument(
                name: "\(reader.contextName).rotation", reason: "0, 90, 180 or 270 was expected")
        }
        let box = try boxName(reader)
        let bounds = try reader.rect("bounds")
        guard rotation != nil || bounds != nil else {
            throw ToolError.badArgument(
                name: reader.contextName, reason: "give rotation, or box with bounds")
        }
        if (box != nil) != (bounds != nil) {
            throw ToolError.badArgument(
                name: "\(reader.contextName).box", reason: "box and bounds go together")
        }
        if let rotation { page.rotation = rotation }
        if let box, let bounds {
            try validBounds(bounds, argument: "\(reader.contextName).bounds")
            page.setBounds(bounds, for: box)
        }
        return (index, rotation, box, bounds)
    }

    struct Insertion {
        let blank: Bool
        let blankSize: CGSize?
        let source: ScopedPath?
        let password: String?
        let pageIndexes: [Int]?
    }

    static func insertPages(
        _ insertions: [Insertion], into document: PDFDocument, at position: Int
    ) throws -> Int {
        var cursor = position
        var inserted = 0
        for insertion in insertions {
            if insertion.blank {
                let page = PDFPage()
                if let size = insertion.blankSize {
                    page.setBounds(CGRect(origin: .zero, size: size), for: .mediaBox)
                }
                document.insert(page, at: cursor)
                cursor += 1
                inserted += 1
                continue
            }
            guard let source = insertion.source else { continue }
            let other = try openUnlocked(source, password: insertion.password)
            let indexes = insertion.pageIndexes ?? Array(0..<other.pageCount)
            for index in indexes {
                guard let page = try Engine.page(other, index, argument: "pageIndexes").copy() as? PDFPage
                else {
                    throw ToolError.storeFailure("PDFKit could not copy a page")
                }
                document.insert(page, at: cursor)
                cursor += 1
                inserted += 1
            }
        }
        return inserted
    }

    static func imagePages(
        _ images: [Arguments], scope: PathScope, into document: PDFDocument, at position: Int
    ) throws -> (inserted: Int, sources: [ScopedPath]) {
        var cursor = position
        var sources: [ScopedPath] = []
        for reader in images {
            try reader.requireOnly([
                "path", "mediaBox", "rotation", "upscaleIfSmaller", "compressionQuality",
            ])
            let path = try scope.resolve(try reader.requiredString("path"), argument: "images.path")
            sources.append(path)
            guard let image = NSImage(contentsOf: URL(fileURLWithPath: path.path)) else {
                throw ToolError.badArgument(
                    name: "images.path",
                    reason: "'\(ToolStandard.echo(path.path))' could not be read as an image")
            }
            var options: [PDFPage.ImageInitializationOption: Any] = [:]
            if let box = try reader.rect("mediaBox") {
                try validBounds(box, argument: "\(reader.contextName).mediaBox")
                options[.mediaBox] = NSValue(rect: box)
            }
            if let rotation = try reader.optionalIdentifier("rotation", in: 0...270) {
                guard rotation % 90 == 0 else {
                    throw ToolError.badArgument(
                        name: "\(reader.contextName).rotation", reason: "0, 90, 180 or 270 was expected")
                }
                options[.rotation] = rotation
            }
            if let upscale = try reader.bool("upscaleIfSmaller") { options[.upscaleIfSmaller] = upscale }
            if let quality = try reader.optionalDouble("compressionQuality") {
                guard (0...1).contains(quality) else {
                    throw ToolError.badArgument(
                        name: "\(reader.contextName).compressionQuality",
                        reason: "a number from 0 to 1 was expected")
                }
                options[.compressionQuality] = quality
            }
            guard let page = PDFPage(image: image, options: options) else {
                throw ToolError.storeFailure(
                    "PDFKit could not make a page from \(ToolStandard.echo(path.path))")
            }
            document.insert(page, at: cursor)
            cursor += 1
        }
        return (images.count, sources)
    }

    static func renderImage(
        _ page: PDFPage, box: PDFDisplayBox, scale: Double, displaysAnnotations: Bool,
        redactions: [CGRect] = []
    ) throws -> CGImage {
        let bounds = page.bounds(for: box)
        let turned = (page.rotation / 90) % 2 != 0
        let shown = turned ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
        let pixelWidth = Swift.max(1, Int((shown.width * scale).rounded()))
        let pixelHeight = Swift.max(1, Int((shown.height * scale).rounded()))
        guard
            let context = CGContext(
                data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else {
            throw ToolError.storeFailure("could not create a bitmap context to render this page")
        }
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        let showed = page.displaysAnnotations
        page.displaysAnnotations = displaysAnnotations
        page.draw(with: box, to: context)
        page.displaysAnnotations = showed
        if !redactions.isEmpty {
            context.concatenate(page.transform(for: box))
            context.setFillColor(NSColor.black.cgColor)
            for rect in redactions { context.fill(rect) }
        }
        guard let image = context.makeImage() else {
            throw ToolError.storeFailure("could not extract the rendered page image")
        }
        return image
    }

    static func renderPNG(
        _ page: PDFPage, box: PDFDisplayBox, scale: Double, displaysAnnotations: Bool
    ) throws -> Data {
        let image = try renderImage(
            page, box: box, scale: scale, displaysAnnotations: displaysAnnotations)
        guard
            let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else {
            throw ToolError.storeFailure("could not encode the rendered page as PNG")
        }
        return data
    }

    static func fitsPixelLimit(_ page: PDFPage, box: PDFDisplayBox, scale: Double) -> Bool {
        let bounds = page.bounds(for: box)
        let limit = Double(ToolCatalog.maximumPixelsPerSide)
        let width = Double(bounds.width) * scale
        let height = Double(bounds.height) * scale
        return width.isFinite && height.isFinite && Swift.max(width, height) <= limit
    }

    static func pixelSize(of page: PDFPage, box: PDFDisplayBox, scale: Double) -> (Int, Int) {
        let bounds = page.bounds(for: box)
        let turned = (page.rotation / 90) % 2 != 0
        let width = turned ? bounds.height : bounds.width
        let height = turned ? bounds.width : bounds.height
        return (Int((width * scale).rounded()), Int((height * scale).rounded()))
    }

    static func placeNewFile(
        in folder: String, stem: String, pathExtension: String, produce: (URL) throws -> Void
    ) throws -> String {
        var number = 1
        while true {
            let name = number == 1 ? stem : "\(stem) \(number)"
            let candidate = "\(folder)/\(name).\(pathExtension)"
            do {
                try Staging.place(at: candidate, produce: produce)
                return candidate
            } catch ToolError.outputExists {
                number += 1
            }
        }
    }

    static let redactionMark = "█"
    static let shortestWordMatchedInside = 3

    static func wordsRead(under rects: [CGRect], on page: PDFPage) -> [String] {
        var words: Set<String> = []
        let edges = CharacterSet.punctuationCharacters.union(.symbols)
        for rect in rects {
            guard let text = page.selection(for: rect)?.string else { continue }
            for token in text.split(whereSeparator: \.isWhitespace) {
                let word = token.trimmingCharacters(in: edges)
                if !word.isEmpty { words.insert(word) }
            }
        }
        return words.sorted { ($0.count, $1) > ($1.count, $0) }
    }

    static func scrubbed(_ text: String, of words: [String]) -> String {
        var result = text
        for word in words {
            var from = result.startIndex
            while let found = result.range(
                of: word, options: [.caseInsensitive, .diacriticInsensitive],
                range: from..<result.endIndex)
            {
                if word.count < shortestWordMatchedInside, !isWholeWord(found, in: result) {
                    from = found.upperBound
                    continue
                }
                let resume = result.distance(from: result.startIndex, to: found.lowerBound) + redactionMark.count
                result.replaceSubrange(found, with: redactionMark)
                from = result.index(result.startIndex, offsetBy: resume)
            }
        }
        return result
    }

    private static func isWholeWord(_ range: Range<String.Index>, in text: String) -> Bool {
        func isLetterOrDigit(_ character: Character) -> Bool {
            character.isLetter || character.isNumber
        }
        let before = range.lowerBound > text.startIndex ? text[text.index(before: range.lowerBound)] : nil
        let after = range.upperBound < text.endIndex ? text[range.upperBound] : nil
        return !(before.map(isLetterOrDigit) ?? false) && !(after.map(isLetterOrDigit) ?? false)
    }

    static func scrubMetadata(of document: PDFDocument, words: [String]) -> (
        attributes: [String], outlineEntries: Int
    ) {
        guard !words.isEmpty else { return ([], 0) }
        var attributes = document.documentAttributes ?? [:]
        var changed: [String] = []
        for (name, key) in Names.documentAttributes {
            if let text = attributes[key.rawValue] as? String {
                let clean = scrubbed(text, of: words)
                if clean != text {
                    attributes[key.rawValue] = clean
                    changed.append(name)
                }
            } else if let list = attributes[key.rawValue] as? [String] {
                let clean = list.map { scrubbed($0, of: words) }
                if clean != list {
                    attributes[key.rawValue] = clean
                    changed.append(name)
                }
            }
        }
        document.documentAttributes = attributes
        var entries = 0
        for entry in flatten(document.outlineRoot).entries {
            guard let label = entry.node.label else { continue }
            let clean = scrubbed(label, of: words)
            if clean != label {
                entry.node.label = clean
                entries += 1
            }
        }
        return (changed, entries)
    }

    static func remainingWords(in document: PDFDocument, words: [String]) -> String? {
        for (name, key) in Names.documentAttributes where key != .producerAttribute {
            let texts = (document.documentAttributes?[key.rawValue] as? String).map { [$0] }
                ?? (document.documentAttributes?[key.rawValue] as? [String]) ?? []
            if texts.contains(where: { scrubbed($0, of: words) != $0 }) {
                return "the \(name) attribute still holds a word that was read under a rectangle"
            }
        }
        for entry in flatten(document.outlineRoot).entries {
            if let label = entry.node.label, scrubbed(label, of: words) != label {
                return "an outline label still holds a word that was read under a rectangle"
            }
        }
        return nil
    }

    static func redact(
        _ document: PDFDocument, pageIndex: Int, rects: [CGRect], scale: Double
    ) throws -> [String] {
        let page = try Engine.page(document, pageIndex)
        let words = wordsRead(under: rects, on: page)
        let image = try renderImage(
            page, box: .cropBox, scale: scale, displaysAnnotations: true, redactions: rects)
        let turned = (page.rotation / 90) % 2 != 0
        let size = page.bounds(for: .cropBox).size
        let shown = turned ? CGSize(width: size.height, height: size.width) : size
        guard let replacement = PDFPage(image: NSImage(cgImage: image, size: shown)) else {
            throw ToolError.storeFailure(
                "PDFKit could not build a replacement page for pageIndex \(pageIndex)")
        }
        document.removePage(at: pageIndex)
        document.insert(replacement, at: pageIndex)
        return words
    }
}
