import AppKit
import Foundation
import PDFKit

public struct PDFTools: ToolHandler {
    let scope: PathScope
    private let timeout: Duration
    let renderTimeout: Duration
    private let log: @Sendable (String) -> Void

    public init(
        resolver: any PathResolver = SystemPathResolver(),
        timeout: Duration = ToolCatalog.callTimeout,
        renderTimeout: Duration = ToolCatalog.renderTimeout,
        log: (@Sendable (String) -> Void)? = nil
    ) {
        self.log = log ?? { Diagnostics.write($0) }
        self.scope = PathScope(resolver: resolver)
        self.timeout = timeout
        self.renderTimeout = renderTimeout
    }

    public func handle(_ parameters: ToolCall) async -> ToolOutput {
        let started = ContinuousClock.now
        let objects = Self.documents(in: parameters.arguments)
        let trail = FinderAlias.Trail()
        let outcome = await FinderAlias.$trail.withValue(trail) {
            await ToolStandard.$noticesAddedLater.withValue({ trail.notices }) {
                await Deadline.run(within: timeout) {
                    do {
                        return Result<String, any Error>.success(try run(parameters))
                    } catch {
                        return .failure(error)
                    }
                }
            }
        }
        switch outcome {
        case .success(let text)?:
            return ToolOutput(text: ToolStandard.withNotices(trail.notices, text), objects: objects)
        case .failure(let error)?:
            return failure(error, tool: parameters.name, since: started, objects: objects, notices: trail.notices)
        case nil:
            let writes =
                ToolCatalog.all().first { $0.name == parameters.name }?.annotations.readOnlyHint
                != true
            return failure(
                ToolError.timedOut(seconds: Int(timeout.components.seconds), writes: writes),
                tool: parameters.name, since: started, objects: objects, notices: trail.notices)
        }
    }

    static let pathArguments: Set<String> = ["path", "outputURL", "outputFolder"]

    static func documents(in arguments: [String: Value]?, depth: Int = 0) -> [TouchedObject] {
        guard depth < 4 else { return [] }
        var found: [TouchedObject] = []
        for (name, value) in (arguments ?? [:]).sorted(by: { $0.key < $1.key }) {
            switch value {
            case .string(let text) where pathArguments.contains(name):
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let path = URL(fileURLWithPath: UserHome.expandingTilde(in: trimmed)).standardizedFileURL.path
                found.append(TouchedObject(name: URL(fileURLWithPath: path).lastPathComponent, identifier: path))
            case .object:
                found += documents(in: value.objectValue, depth: depth + 1)
            case .array(let items):
                for item in items { found += documents(in: item.objectValue, depth: depth + 1) }
            default:
                continue
            }
        }
        var seen: Set<String> = []
        return found.filter { seen.insert($0.identifier ?? $0.name).inserted }
    }

    private func failure(
        _ error: any Error, tool: String, since started: ContinuousClock.Instant, objects: [TouchedObject],
        notices: [String]
    ) -> ToolOutput {
        Diagnostics.toolFailed(tool, error: error, since: started, to: log)
        let reported = error as? ToolError ?? ToolError.storeFailure(error.localizedDescription)
        return ToolOutput(failure: Diagnostics.kind(of: reported), text: ToolStandard.withNotices(notices, reported.message),
            objects: objects)
    }

    private func run(_ parameters: ToolCall) throws -> String {
        guard ToolCatalog.all().contains(where: { $0.name == parameters.name }) else {
            throw ToolError.unknownTool(parameters.name)
        }
        let arguments = Arguments(parameters.arguments)
        try arguments.requireOnly(ToolCatalog.argumentNames(of: parameters.name))
        switch parameters.name {
        case ToolCatalog.statusName: return try status(arguments)
        case ToolCatalog.getDocumentName: return try getDocument(arguments)
        case ToolCatalog.listPagesName: return try listPages(arguments)
        case ToolCatalog.getTextName: return try getText(arguments)
        case ToolCatalog.findStringName: return try findString(arguments)
        case ToolCatalog.listOutlineName: return try listOutline(arguments)
        case ToolCatalog.insertOutlineName: return try insertOutline(arguments)
        case ToolCatalog.updateOutlineName: return try updateOutline(arguments)
        case ToolCatalog.removeOutlineName: return try removeOutline(arguments)
        case ToolCatalog.listAnnotationsName: return try listAnnotations(arguments)
        case ToolCatalog.addAnnotationName: return try addAnnotation(arguments)
        case ToolCatalog.updateAnnotationName: return try updateAnnotation(arguments)
        case ToolCatalog.removeAnnotationName: return try removeAnnotation(arguments)
        case ToolCatalog.insertPagesName: return try insertPages(arguments)
        case ToolCatalog.insertImagesName: return try insertImages(arguments)
        case ToolCatalog.removePagesName: return try removePages(arguments)
        case ToolCatalog.exchangePagesName: return try exchangePages(arguments)
        case ToolCatalog.updatePageName: return try updatePage(arguments)
        case ToolCatalog.setDocumentAttributesName: return try setDocumentAttributes(arguments)
        case ToolCatalog.writeName: return try writeDocument(arguments)
        case ToolCatalog.renderPagesName: return try renderPages(arguments)
        case ToolCatalog.redactPagesName: return try redactPages(arguments)
        case ToolCatalog.removePasswordName: return try removePassword(arguments)
        default: throw ToolError.unknownTool(parameters.name)
        }
    }

    private func status(_ arguments: Arguments) throws -> String {
        Format.status(binaryPath: CommandLine.arguments.first ?? "apple-pdf-mcp")
    }

    private func getDocument(_ arguments: Arguments) throws -> String {
        let path = try scope.resolve(try arguments.requiredString("path"))
        let password = try arguments.password()
        let attribute = try arguments.choice("attribute", from: Names.documentAttributes.map(\.name))
        let characterOffset = try arguments.int("character_offset", default: 0, in: ToolCatalog.offsetRange)
        let maxCharacters = try arguments.int(
            "max_characters", default: ToolCatalog.defaultMaxCharacters,
            in: ToolCatalog.maxCharactersRange)
        guard let attribute else {
            for name in ["character_offset", "max_characters"] where arguments.has(name) {
                throw ToolError.badArgument(name: name, reason: "it needs attribute")
            }
            let (fields, clipper) = try Engine.getDocument(path, password: password)
            return ToolStandard.withNotices(
                arguments.notices + clipper.cutNotices, Format.json(.object(fields)))
        }
        let document = try Engine.openUnlocked(path, password: password)
        guard let text = Engine.attributeText(document, attribute) else {
            return ToolStandard.withNotices(
                arguments.notices,
                Format.json(["path": .string(path.path), "attribute": .string(attribute), "value": .null]))
        }
        return ToolStandard.fitting(maxCharacters) { size in
            let window = ToolStandard.window(
                of: text, characterOffset: characterOffset, maxCharacters: size, label: attribute)
            return ToolStandard.withNotices(
                arguments.notices + [window.notice].compactMap { $0 },
                Format.json([
                    "path": .string(path.path), "attribute": .string(attribute),
                    "value": .string(window.text),
                ]))
        }
    }

    private func listPages(_ arguments: Arguments) throws -> String {
        let path = try scope.resolve(try arguments.requiredString("path"))
        let password = try arguments.password()
        let (limit, offset) = try arguments.page(
            defaultLimit: ToolCatalog.defaultPageLimit, limits: ToolCatalog.pageLimitRange)
        let single = try arguments.optionalIdentifier("pageIndex", in: ToolCatalog.pageIndexRange)
        let characterOffset = try arguments.int("character_offset", default: 0, in: ToolCatalog.offsetRange)
        let maxCharacters = try arguments.int(
            "max_characters", default: ToolCatalog.defaultMaxCharacters,
            in: ToolCatalog.maxCharactersRange)
        if single == nil {
            for name in ["character_offset", "max_characters"] where arguments.has(name) {
                throw ToolError.badArgument(name: name, reason: "it needs pageIndex")
            }
        } else {
            for name in ["limit", "offset"] where arguments.has(name) {
                throw ToolError.badArgument(name: name, reason: "it cannot go with pageIndex")
            }
        }
        let document = try Engine.openUnlocked(path, password: password)
        if let single {
            _ = try Engine.page(document, single)
            return Format.listing(
                header: ["path": .string(path.path)], rowsKey: "pages", total: 1,
                offset: 0, limit: maxCharacters, things: "pages", notices: arguments.notices
            ) { _, size, clipper in
                [Engine.pageRow(
                    document, index: single, clipper: &clipper,
                    labelWindow: (characterOffset, size))]
            }
        }
        return Format.listing(
            header: ["path": .string(path.path)], rowsKey: "pages", total: document.pageCount,
            offset: offset, limit: limit, things: "pages", notices: arguments.notices
        ) { start, count, clipper in
            guard start < document.pageCount else { return [] }
            let shown = start..<Swift.min(start + count, document.pageCount)
            if start > 0 || shown.upperBound < document.pageCount {
                clipper.extraNotices.append(
                "These rows are \(Engine.pagesShown(shown.lowerBound...(shown.upperBound - 1))); the document has pageIndex 0–\(document.pageCount - 1). Pages are numbered from 0, so offset=\(start) starts at pageIndex \(start).")
            }
            return shown.map { Engine.pageRow(document, index: $0, clipper: &clipper) }
        }
    }

    private func getText(_ arguments: Arguments) throws -> String {
        let path = try scope.resolve(try arguments.requiredString("path"))
        let password = try arguments.password()
        let document = try Engine.openUnlocked(path, password: password)
        let characterOffset = try arguments.int("character_offset", default: 0, in: ToolCatalog.offsetRange)
        let maxCharacters = try arguments.int(
            "max_characters", default: ToolCatalog.defaultMaxCharacters,
            in: ToolCatalog.maxCharactersRange)

        if let pageIndex = try arguments.optionalIdentifier("pageIndex", in: ToolCatalog.pageIndexRange) {
            return try selectionText(
                arguments, document: document, pageIndex: pageIndex, characterOffset: characterOffset,
                maxCharacters: maxCharacters)
        }
        for name in ["rect", "range", "point", "endPoint", "granularity", "byLine", "limit", "offset"]
        where arguments.has(name) {
            throw ToolError.badArgument(name: name, reason: "it needs pageIndex")
        }
        guard document.pageCount > 0 else {
            return ToolStandard.withNotices(arguments.notices, "This PDF has no pages.")
        }
        let range = try Engine.pageRange(arguments, in: document) ?? 0...(document.pageCount - 1)
        let first = range.lowerBound
        let last = range.upperBound
        var pageNotice: String?
        if first > 0 || last < document.pageCount - 1 {
            let shown = "Showing \(Engine.pagesShown(first...last)) of pageIndex 0–\(document.pageCount - 1) (pages are numbered from 0)."
            pageNotice =
                last < document.pageCount - 1
                ? "\(shown) Pass firstPageIndex=\(last + 1) for the next pages." : "\(shown) That is all."
        }
        var emptyNotice: String?
        if !(first...last).contains(where: { !(document.page(at: $0)?.string ?? "").isEmpty }) {
            emptyNotice =
                "No text layer: \(Engine.pagesShown(first...last)) hold\(first == last ? "s" : "") no text PDFKit can read, so none is returned. Probably scans or images: this server does not recognise text. Render a page to an image with pdf_render_pages and give the image to a tool that recognises text in images, from another server."
        }
        return ToolStandard.fitting(maxCharacters) { size in
            let read = Engine.text(
                document, firstPageIndex: first, lastPageIndex: last,
                characterLimit: characterOffset + size)
            let window = ToolStandard.window(
                of: read.text, characterOffset: characterOffset, maxCharacters: size, label: "Text")
            var notice = window.notice
            if !read.complete {
                let end = characterOffset + window.text.count
                notice =
                    "Text: characters \(characterOffset + 1)–\(end) of at least \(read.text.count). "
                    + "Pass character_offset=\(end) for the rest."
            }
            return ToolStandard.withNotices(
                arguments.notices + [pageNotice, emptyNotice, notice].compactMap { $0 }, window.text)
        }
    }

    private func selectionText(
        _ arguments: Arguments, document: PDFDocument, pageIndex: Int, characterOffset: Int,
        maxCharacters: Int
    ) throws -> String {
        for name in ["firstPageIndex", "lastPageIndex"] where arguments.has(name) {
            throw ToolError.badArgument(name: name, reason: "it cannot be used with pageIndex")
        }
        let page = try Engine.page(document, pageIndex)
        let rect = try arguments.rect("rect")
        let range = try arguments.rawObject("range")
        let point = try arguments.point("point")
        let endPoint = try arguments.point("endPoint")
        let granularity = try arguments.choice("granularity", from: ["word", "line"])
        let selector: Engine.Selector
        switch (rect, range, point, endPoint) {
        case (let rect?, nil, nil, nil): selector = .rect(rect)
        case (nil, let range?, nil, nil):
            guard Set(range.keys) == ["location", "length"], let location = range["location"]?.intValue,
                let length = range["length"]?.intValue
            else {
                throw ToolError.badArgument(name: "range", reason: "{location, length} with whole numbers was expected")
            }
            selector = .range(NSRange(location: location, length: length))
        case (nil, nil, let point?, let end?): selector = .between(point, end)
        case (nil, nil, let point?, nil):
            guard let granularity else {
                throw ToolError.badArgument(
                    name: "granularity", reason: "word or line is needed with point alone")
            }
            selector = granularity == "word" ? .word(point) : .line(point)
        default:
            throw ToolError.badArgument(
                name: "rect", reason: "give exactly one of rect, range, point, or point with endPoint")
        }
        if granularity != nil, !(point != nil && endPoint == nil) {
            throw ToolError.badArgument(name: "granularity", reason: "it goes with point alone")
        }
        let byLine = try arguments.bool("byLine", default: false)
        if !byLine {
            for name in ["limit", "offset"] where arguments.has(name) {
                throw ToolError.badArgument(name: name, reason: "it goes with byLine=true")
            }
        }
        let (limit, offset) = try arguments.page(
            defaultLimit: ToolCatalog.defaultLineLimit, limits: ToolCatalog.lineLimitRange)
        guard let selection = try Engine.selection(page, selector) else {
            return ToolStandard.withNotices(
                arguments.notices,
                Format.json([
                    "pageIndex": .int(pageIndex), "string": .null, "bounds": .null,
                    "note": "Nothing is selected there; the page may have no text at that place.",
                ]))
        }
        let window = ToolStandard.window(
            of: selection.string ?? "", characterOffset: characterOffset,
            maxCharacters: maxCharacters, label: "Selection")
        var fields: [String: Value] = [
            "pageIndex": .int(pageIndex), "string": .string(window.text),
            "bounds": Format.rect(selection.bounds(for: page)),
        ]
        guard byLine else {
            return ToolStandard.withNotices(
                arguments.notices + [window.notice].compactMap { $0 }, Format.json(.object(fields)))
        }
        let lines = Engine.selectionLines(selection, on: page)
        return ToolStandard.fitting(limit) { size in
            let shown = Array(lines.dropFirst(offset).prefix(size))
            fields["lines"] = .array(shown)
            fields["lineCount"] = .int(lines.count)
            let position = Notice.page(
                offset: offset, count: shown.count, total: lines.count, things: "lines")
            return ToolStandard.withNotices(
                arguments.notices + [window.notice, position].compactMap { $0 },
                Format.json(.object(fields)))
        }
    }

    private func findString(_ arguments: Arguments) throws -> String {
        let path = try scope.resolve(try arguments.requiredString("path"))
        let password = try arguments.password()
        let query = try arguments.requiredString("query")
        guard query.count <= ToolCatalog.longestQuery else {
            throw ToolError.badArgument(
                name: "query", reason: "it has \(query.count) characters; at most \(ToolCatalog.longestQuery) are accepted")
        }
        let names = try arguments.strings("options", maximum: Names.findOptions.count) ?? []
        var options: NSString.CompareOptions = []
        for name in names {
            guard let option = Names.findOptions.first(where: { $0.name == name }) else {
                throw ToolError.badArgument(
                    name: "options",
                    reason: "'\(ToolStandard.echo(name))' is not one of \(Names.findOptions.map(\.name).joined(separator: ", "))")
            }
            options.insert(option.option)
        }
        let (limit, offset) = try arguments.page(
            defaultLimit: ToolCatalog.defaultHitLimit, limits: ToolCatalog.hitLimitRange)
        let document = try Engine.openUnlocked(path, password: password)
        let range = try Engine.pageRange(arguments, in: document)
        let hits = Engine.find(document, query: query, options: options, pages: range)
        return Format.listing(
            header: ["path": .string(path.path), "query": .string(ToolStandard.echo(query))],
            rowsKey: "hits", total: hits.count, offset: offset, limit: limit, things: "hits",
            notices: arguments.notices
                + [Engine.rangeNotice(range, in: document, verb: "was searched")].compactMap { $0 },
            emptyNote: "No hit does not prove the text is absent: only the text layer is searched, so a scanned page matches nothing. Render it with pdf_render_pages and read the image with a tool that recognises text."
        ) { start, count, clipper in
            hits.dropFirst(start).prefix(count).map { Engine.hitRow(document, $0, clipper: &clipper) }
        }
    }

    private func listOutline(_ arguments: Arguments) throws -> String {
        let path = try scope.resolve(try arguments.requiredString("path"))
        let password = try arguments.password()
        let (limit, offset) = try arguments.page(
            defaultLimit: ToolCatalog.defaultOutlineLimit, limits: ToolCatalog.outlineLimitRange)
        let characterOffset = try arguments.int("character_offset", default: 0, in: ToolCatalog.offsetRange)
        let maxCharacters = try arguments.int(
            "max_characters", default: ToolCatalog.defaultMaxCharacters,
            in: ToolCatalog.maxCharactersRange)
        let wanted = try arguments.wholeNumbers(
            "indexPath", in: ToolCatalog.annotationIndexRange, maximum: ToolCatalog.maximumOutlineDepth)
        if wanted == nil {
            for name in ["character_offset", "max_characters"] where arguments.has(name) {
                throw ToolError.badArgument(name: name, reason: "it needs indexPath")
            }
        } else {
            for name in ["limit", "offset"] where arguments.has(name) {
                throw ToolError.badArgument(name: name, reason: "it cannot go with indexPath")
            }
        }
        let document = try Engine.openUnlocked(path, password: password)
        if let wanted {
            guard !wanted.isEmpty, let root = document.outlineRoot else {
                throw ToolError.badArgument(
                    name: "indexPath", reason: "an entry's path was expected; [] is the root, which has no label")
            }
            let node = try Engine.node(at: wanted, in: root, argument: "indexPath")
            return Format.listing(
                header: ["path": .string(path.path)], rowsKey: "entries", total: 1,
                offset: 0, limit: maxCharacters, things: "outline entries", notices: arguments.notices
            ) { _, size, clipper in
                [Engine.wholeOutlineRow(
                    Engine.OutlineEntry(indexPath: wanted, node: node), in: document,
                    window: (characterOffset, size), clipper: &clipper)]
            }
        }
        let (entries, tooDeep) = Engine.flatten(document.outlineRoot)
        var notices = arguments.notices
        if tooDeep > 0 {
            notices.append(
                "\(tooDeep) outline entries nested deeper than \(ToolCatalog.maximumOutlineDepth) levels are not listed and cannot be reached by this server.")
        }
        return Format.listing(
            header: ["path": .string(path.path)], rowsKey: "entries", total: entries.count,
            offset: offset, limit: limit, things: "outline entries", notices: notices,
            emptyNote: "This PDF has no outline."
        ) { start, count, clipper in
            entries.dropFirst(start).prefix(count).map {
                Engine.outlineRow($0, in: document, clipper: &clipper)
            }
        }
    }

    private func listAnnotations(_ arguments: Arguments) throws -> String {
        let path = try scope.resolve(try arguments.requiredString("path"))
        let password = try arguments.password()
        let (limit, offset) = try arguments.page(
            defaultLimit: ToolCatalog.defaultAnnotationLimit, limits: ToolCatalog.annotationLimitRange)
        let pageIndex = try arguments.optionalIdentifier("pageIndex", in: ToolCatalog.pageIndexRange)
        let index = try arguments.optionalIdentifier("index", in: ToolCatalog.annotationIndexRange)
        let type = try arguments.choice("type", from: ToolCatalog.annotationTypeNames)
        let keys = try arguments.strings("keys", maximum: ToolCatalog.maximumKeys) ?? []
        for key in keys where !key.hasPrefix("/") || key.count < 2 {
            throw ToolError.badArgument(
                name: "keys", reason: "'\(ToolStandard.echo(key))' is not a PDF key such as /A")
        }
        let characterOffset = try arguments.int("character_offset", default: 0, in: ToolCatalog.offsetRange)
        let maxCharacters = try arguments.int(
            "max_characters", default: ToolCatalog.defaultMaxCharacters,
            in: ToolCatalog.maxCharactersRange)
        if index != nil, pageIndex == nil {
            throw ToolError.badArgument(name: "index", reason: "it needs pageIndex")
        }
        if pageIndex == nil || index == nil {
            for name in ["character_offset", "max_characters"] where arguments.has(name) {
                throw ToolError.badArgument(name: name, reason: "it needs pageIndex and index together")
            }
        }
        let document = try Engine.openUnlocked(path, password: password)

        var refs: [(pageIndex: Int, index: Int, annotation: PDFAnnotation)] = []
        let range = try Engine.pageRange(arguments, in: document)
        if range != nil, pageIndex != nil {
            throw ToolError.badArgument(
                name: "pageIndex", reason: "it cannot go with firstPageIndex or lastPageIndex")
        }
        let pages: [Int]
        if let pageIndex {
            _ = try Engine.page(document, pageIndex)
            pages = [pageIndex]
        } else if let range {
            pages = Array(range)
        } else {
            pages = Array(0..<document.pageCount)
        }
        for current in pages {
            guard let page = document.page(at: current) else { continue }
            for (position, annotation) in page.annotations.enumerated() {
                if let index, index != position { continue }
                if let type, annotation.type != type { continue }
                refs.append((current, position, annotation))
            }
        }
        let single = pageIndex != nil && index != nil
        return Format.listing(
            header: ["path": .string(path.path)], rowsKey: "annotations", total: refs.count,
            offset: offset, limit: single ? maxCharacters : limit, things: "annotations",
            notices: arguments.notices
                + [Engine.rangeNotice(range, in: document, verb: "was listed")].compactMap { $0 },
            emptyNote: "No annotation matches."
        ) { start, count, clipper in
            refs.dropFirst(start).prefix(single ? 1 : count).map {
                Engine.annotationRow(
                    $0.annotation, pageIndex: $0.pageIndex, index: $0.index, in: document,
                    keys: keys, contentsWindow: single ? (characterOffset, count) : nil,
                    clipper: &clipper)
            }
        }
    }
}
