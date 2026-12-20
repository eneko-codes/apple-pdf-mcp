import AppKit
import Foundation
import PDFKit

extension PDFTools {

    struct Target {
        let source: ScopedPath
        let output: WriteScopedPath
        let password: String?
    }

    func requireName(_ arguments: Arguments, of source: ScopedPath) throws {
        let expected = try arguments.requiredString("expected_name")
        let present = URL(fileURLWithPath: source.path).lastPathComponent
        guard expected.trimmingCharacters(in: .whitespaces)
            .compare(present.trimmingCharacters(in: .whitespaces), options: .caseInsensitive) == .orderedSame
        else { throw ToolError.nameMismatch(expected: expected, present: present) }
    }

    func target(_ arguments: Arguments, other: [ScopedPath] = []) throws -> Target {
        let source = try scope.resolve(try arguments.requiredString("path"))
        let password = try arguments.password()
        let output = try scope.resolveForWrite(
            try arguments.requiredString("outputURL"), avoiding: [source] + other)
        return Target(source: source, output: output, password: password)
    }

    func finish(
        _ document: PDFDocument, _ target: Target, expectedPageCount: Int,
        _ extra: [String: Value] = [:], _ arguments: Arguments,
        options: [PDFDocumentWriteOption: Any] = [:], expectEncrypted: Bool? = nil,
        verify: ((PDFDocument) -> String?)? = nil
    ) throws -> String {
        try finish(
            document, output: target.output, password: target.password,
            expectedPageCount: expectedPageCount, extra, arguments, options: options,
            expectEncrypted: expectEncrypted, verify: verify)
    }

    func finish(
        _ document: PDFDocument, output: WriteScopedPath, password: String?,
        expectedPageCount: Int, _ extra: [String: Value] = [:], _ arguments: Arguments,
        options: [PDFDocumentWriteOption: Any] = [:], expectEncrypted: Bool? = nil,
        verify: ((PDFDocument) -> String?)? = nil
    ) throws -> String {
        try Engine.write(
            document, to: output, options: options, password: password,
            expectedPageCount: expectedPageCount, expectEncrypted: expectEncrypted, verify: verify)
        return Format.receipt(
            Engine.receipt(output, pageCount: expectedPageCount, extra),
            notices: arguments.notices)
    }

    private func requireUnencrypted(_ document: PDFDocument, writing what: String) throws {
        guard !document.isEncrypted else {
            throw ToolError.badArgument(
                name: "path",
                reason: "it is encrypted, and \(what) writes a document built from the pages, which is not encrypted. Make an unencrypted copy with pdf_remove_password first")
        }
    }

    private func rebuiltForOutline(_ target: Target) throws -> PDFDocument {
        let document = try Engine.openUnlocked(target.source, password: target.password)
        try requireUnencrypted(document, writing: "an outline edit")
        return Engine.rebuilt(document)
    }

    private func outlineReceipt(
        _ document: PDFDocument, _ target: Target, _ arguments: Arguments, key: String, count: Int,
        edited: [Engine.Edit]
    ) throws -> String {
        let entries = Engine.flatten(document.outlineRoot).entries.count
        let reachable = edited.filter {
            Engine.outlineIndexPath(of: $0.node).count <= ToolCatalog.maximumOutlineDepth
        }
        let expected = reachable.map { Engine.outlineSignature($0.node, in: document, for: $0) }
        return try finish(
            document, target, expectedPageCount: document.pageCount, [key: .int(count)], arguments,
            verify: { written in
                guard Engine.flatten(written.outlineRoot).entries.count == entries else {
                    return "the outline has another number of entries than the edit made"
                }
                let nodes = Engine.flatten(written.outlineRoot).entries.map(\.node)
                var taken: Set<Int> = []
                for (edit, signature) in zip(reachable, expected) {
                    guard
                        let position = nodes.indices.first(where: {
                            !taken.contains($0)
                                && Engine.outlineSignature(nodes[$0], in: written, for: edit) == signature
                        })
                    else { return "an entry does not have the label, destination and action that were set" }
                    taken.insert(position)
                }
                return nil
            })
    }

    func insertOutline(_ arguments: Arguments) throws -> String {
        let target = try target(arguments)
        let items = try arguments.requiredObjects("items")
        let document = try rebuiltForOutline(target)
        var inserted: [Engine.Edit] = []
        for item in items {
            try item.requireOnly(["parent", "index", "label", "isOpen", "destination", "action"])
            let parentPath = try Engine.indexPath(item, "parent")
            let parent = try Engine.node(
                at: parentPath, in: Engine.ensureOutlineRoot(document), argument: "\(item.contextName).parent")
            let position = try item.optionalIdentifier("index", in: ToolCatalog.annotationIndexRange)
                ?? parent.numberOfChildren
            guard position <= parent.numberOfChildren else {
                throw ToolError.badArgument(
                    name: "\(item.contextName).index",
                    reason: "that entry has \(parent.numberOfChildren) children, so 0 to \(parent.numberOfChildren) was expected")
            }
            let node = PDFOutline()
            try Engine.configure(node, from: item, in: document, isNew: true)
            parent.insertChild(node, at: position)
            inserted.append(Engine.Edit(node, setting: item))
        }
        return try outlineReceipt(
            document, target, arguments, key: "inserted", count: items.count, edited: inserted)
    }

    func updateOutline(_ arguments: Arguments) throws -> String {
        let target = try target(arguments)
        let items = try arguments.requiredObjects("items")
        let document = try rebuiltForOutline(target)
        var changed: [Engine.Edit] = []
        for item in items {
            try item.requireOnly(["indexPath", "label", "isOpen", "destination", "action"])
            guard let root = document.outlineRoot else {
                throw ToolError.badArgument(name: "items", reason: "this PDF has no outline")
            }
            let path = try Engine.indexPath(item, "indexPath")
            guard !path.isEmpty else {
                throw ToolError.badArgument(
                    name: "\(item.contextName).indexPath", reason: "the root itself cannot be changed")
            }
            let node = try Engine.node(at: path, in: root, argument: "\(item.contextName).indexPath")
            try Engine.configure(node, from: item, in: document, isNew: false)
            changed.append(Engine.Edit(node, setting: item))
        }
        return try outlineReceipt(
            document, target, arguments, key: "updated", count: items.count, edited: changed)
    }

    func removeOutline(_ arguments: Arguments) throws -> String {
        let target = try target(arguments)
        try requireName(arguments, of: target.source)
        let paths = try arguments.requiredArray("indexPaths")
        let document = try rebuiltForOutline(target)
        guard let root = document.outlineRoot else {
            throw ToolError.badArgument(name: "indexPaths", reason: "this PDF has no outline")
        }
        var nodes: [PDFOutline] = []
        for (position, raw) in paths.enumerated() {
            guard case .array(let elements) = raw, !elements.isEmpty else {
                throw ToolError.badArgument(
                    name: "indexPaths[\(position)]", reason: "a non-empty list of indexes was expected")
            }
            guard elements.count <= ToolCatalog.maximumOutlineDepth else {
                throw ToolError.badArgument(
                    name: "indexPaths[\(position)]",
                    reason: "it has \(elements.count) entries; at most \(ToolCatalog.maximumOutlineDepth) are accepted")
            }
            let path = try elements.map { element -> Int in
                guard let number = element.intValue, ToolCatalog.annotationIndexRange.contains(number)
                else {
                    throw ToolError.badArgument(
                        name: "indexPaths[\(position)]", reason: "whole numbers were expected")
                }
                return number
            }
            nodes.append(try Engine.node(at: path, in: root, argument: "indexPaths[\(position)]"))
        }
        var seen: Set<ObjectIdentifier> = []
        var removed = 0
        for node in nodes where seen.insert(ObjectIdentifier(node)).inserted {
            node.removeFromParent()
            removed += 1
        }
        return try outlineReceipt(
            document, target, arguments, key: "removed", count: removed, edited: [])
    }

    func addAnnotation(_ arguments: Arguments) throws -> String {
        let target = try target(arguments)
        let items = try arguments.requiredObjects("annotations")
        let document = try Engine.openUnlocked(target.source, password: target.password)
        var expectedCounts: [Int: Int] = [:]
        var originalCounts: [Int: Int] = [:]
        var added: [Value] = []
        for item in items {
            try item.requireOnly(["pageIndex", "type", "bounds", "properties", "keyValues"])
            let pageIndex = try item.requiredIdentifier("pageIndex", in: ToolCatalog.pageIndexRange)
            let page = try Engine.page(document, pageIndex)
            let kind = try Engine.annotationType(item)
            let bounds = try item.requiredRect("bounds")
            let annotation = PDFAnnotation(bounds: bounds, forType: kind.subtype, withProperties: nil)
            if let properties = try item.object("properties") {
                if kind.name == "Widget", !properties.has("widgetFieldType") {
                    throw ToolError.badArgument(
                        name: "\(item.contextName).properties.widgetFieldType",
                        reason: "a Widget needs its widgetFieldType")
                }
                try Engine.apply(properties, to: annotation, type: kind.name, in: document, creating: true)
                if !properties.has("userName") { annotation.userName = "" }
            } else {
                if kind.name == "Widget" {
                    throw ToolError.badArgument(
                        name: "\(item.contextName).properties", reason: "a Widget needs its widgetFieldType")
                }
                annotation.userName = ""
            }
            try Engine.applyKeyValues(item, to: annotation)
            let existing = originalCounts[pageIndex] ?? page.annotations.count
            originalCounts[pageIndex] = existing
            let position = expectedCounts[pageIndex] ?? existing
            page.addAnnotation(annotation)
            expectedCounts[pageIndex] = position + 1
            added.append([
                "pageIndex": .int(pageIndex), "index": .int(position), "type": .string(kind.name),
            ])
        }
        return try finish(
            document, target, expectedPageCount: document.pageCount, ["added": .array(added)], arguments,
            verify: { Self.annotationCounts($0, match: expectedCounts) })
    }

    func updateAnnotation(_ arguments: Arguments) throws -> String {
        let target = try target(arguments)
        let items = try arguments.requiredObjects("updates")
        let document = try Engine.openUnlocked(target.source, password: target.password)
        var updated: [Value] = []
        var expectations: [(pageIndex: Int, index: Int, property: String, value: String?)] = []
        for item in items {
            try item.requireOnly(["pageIndex", "index", "properties", "keyValues", "removeKeys"])
            let pageIndex = try item.requiredIdentifier("pageIndex", in: ToolCatalog.pageIndexRange)
            let index = try item.requiredIdentifier("index", in: ToolCatalog.annotationIndexRange)
            let (_, annotation) = try Engine.annotation(document, pageIndex: pageIndex, index: index)
            let type = annotation.type ?? ""
            if let properties = try item.object("properties") {
                try Engine.apply(properties, to: annotation, type: type, in: document, creating: false)
                for name in ["contents", "widgetStringValue"] where properties.has(name) {
                    expectations.append(
                        (pageIndex, index, name, try properties.verbatimString(name)))
                }
            }
            try Engine.applyKeyValues(item, to: annotation)
            updated.append(["pageIndex": .int(pageIndex), "index": .int(index), "type": .string(type)])
        }
        return try finish(
            document, target, expectedPageCount: document.pageCount, ["updated": .array(updated)], arguments,
            verify: { written in
                for entry in expectations {
                    guard let page = written.page(at: entry.pageIndex),
                        entry.index < page.annotations.count
                    else { return "annotation \(entry.index) of pageIndex \(entry.pageIndex) is missing" }
                    let annotation = page.annotations[entry.index]
                    let actual = entry.property == "contents" ? annotation.contents : annotation.widgetStringValue
                    if (actual ?? "") != (entry.value ?? "") {
                        return "annotation \(entry.index) of pageIndex \(entry.pageIndex) kept another \(entry.property)"
                    }
                }
                return nil
            })
    }

    func removeAnnotation(_ arguments: Arguments) throws -> String {
        let target = try target(arguments)
        try requireName(arguments, of: target.source)
        let items = try arguments.requiredObjects("annotations")
        let document = try Engine.openUnlocked(target.source, password: target.password)
        var found: [(page: PDFPage, annotation: PDFAnnotation, pageIndex: Int, index: Int)] = []
        for item in items {
            try item.requireOnly(["pageIndex", "index"])
            let pageIndex = try item.requiredIdentifier("pageIndex", in: ToolCatalog.pageIndexRange)
            let index = try item.requiredIdentifier("index", in: ToolCatalog.annotationIndexRange)
            let (page, annotation) = try Engine.annotation(document, pageIndex: pageIndex, index: index)
            if !found.contains(where: { $0.pageIndex == pageIndex && $0.index == index }) {
                found.append((page, annotation, pageIndex, index))
            }
        }
        var expectedCounts: [Int: Int] = [:]
        for entry in found {
            entry.page.removeAnnotation(entry.annotation)
            expectedCounts[entry.pageIndex] = entry.page.annotations.count
        }
        let removed: [Value] = found.map {
            ["pageIndex": .int($0.pageIndex), "index": .int($0.index), "type": .string($0.annotation.type ?? "")]
        }
        return try finish(
            document, target, expectedPageCount: document.pageCount, ["removed": .array(removed)], arguments,
            verify: { Self.annotationCounts($0, match: expectedCounts) })
    }

    func insertPages(_ arguments: Arguments) throws -> String {
        let target = try target(arguments)
        let items = try arguments.requiredObjects("insertions")
        var insertions: [Engine.Insertion] = []
        var sources: [ScopedPath] = []
        for item in items {
            try item.requireOnly(["path", "password", "pageIndexes", "blank", "width", "height"])
            if try item.bool("blank") == true {
                for name in ["path", "password", "pageIndexes"] where item.has(name) {
                    throw ToolError.badArgument(name: "\(item.contextName).\(name)", reason: "it cannot go with blank")
                }
                let width = try item.optionalDouble("width")
                let height = try item.optionalDouble("height")
                guard (width == nil) == (height == nil) else {
                    throw ToolError.badArgument(name: "\(item.contextName).width", reason: "width and height go together")
                }
                if let width, let height {
                    guard width > 0, height > 0 else {
                        throw ToolError.badArgument(name: "\(item.contextName).width", reason: "width and height must be above 0")
                    }
                }
                insertions.append(
                    Engine.Insertion(
                        blank: true, blankSize: width.flatMap { w in height.map { CGSize(width: w, height: $0) } },
                        source: nil, password: nil, pageIndexes: nil))
            } else {
                for name in ["width", "height"] where item.has(name) {
                    throw ToolError.badArgument(name: "\(item.contextName).\(name)", reason: "it goes with blank=true")
                }
                if let listed = try item.wholeNumbers(
                    "pageIndexes", in: ToolCatalog.pageIndexRange, maximum: ToolCatalog.maximumPageIndexes),
                    listed.isEmpty
                {
                    throw ToolError.badArgument(
                        name: "\(item.contextName).pageIndexes",
                        reason: "it is empty; omit it to insert every page")
                }
                let source = try scope.resolve(try item.requiredString("path"), argument: "\(item.contextName).path")
                sources.append(source)
                insertions.append(
                    Engine.Insertion(
                        blank: false, blankSize: nil, source: source, password: try item.password(),
                        pageIndexes: try item.wholeNumbers(
                            "pageIndexes", in: ToolCatalog.pageIndexRange,
                            maximum: ToolCatalog.maximumPageIndexes)))
            }
        }
        try scope.requireDistinct(target.output, from: sources)
        let document = try Engine.openUnlocked(target.source, password: target.password)
        let before = document.pageCount
        let position = try arguments.optionalIdentifier("at", in: ToolCatalog.pageIndexRange) ?? before
        guard position <= before else {
            throw ToolError.badArgument(name: "at", reason: "0 to \(before) was expected: pages are numbered from 0, so 0 goes before the first of the PDF's \(before) pages and \(before) after the last")
        }
        let inserted = try Engine.insertPages(insertions, into: document, at: position)
        return try finish(
            document, target, expectedPageCount: before + inserted, ["inserted": .int(inserted), "at": .int(position)], arguments)
    }

    func insertImages(_ arguments: Arguments) throws -> String {
        let images = try arguments.requiredObjects("images")
        let password = try arguments.password()
        let sourcePath = try arguments.optionalString("path").map { try scope.resolve($0) }
        let output = try scope.resolveForWrite(
            try arguments.requiredString("outputURL"), avoiding: sourcePath.map { [$0] } ?? [])
        let document: PDFDocument
        if let sourcePath {
            document = try Engine.openUnlocked(sourcePath, password: password)
        } else {
            document = PDFDocument()
        }
        let before = document.pageCount
        let position = try arguments.optionalIdentifier("at", in: ToolCatalog.pageIndexRange) ?? before
        guard position <= before else {
            throw ToolError.badArgument(name: "at", reason: "0 to \(before) was expected: pages are numbered from 0, so 0 goes before the first of the PDF's \(before) pages and \(before) after the last")
        }
        let result = try Engine.imagePages(images, scope: scope, into: document, at: position)
        return try finish(
            document, output: output, password: password, expectedPageCount: before + result.inserted,
            ["inserted": .int(result.inserted), "at": .int(position)], arguments)
    }

    func removePages(_ arguments: Arguments) throws -> String {
        let target = try target(arguments)
        try requireName(arguments, of: target.source)
        guard let indexes = try arguments.wholeNumbers("pageIndexes", in: ToolCatalog.pageIndexRange, maximum: ToolCatalog.maximumPageIndexes),
            !indexes.isEmpty
        else { throw ToolError.missingArgument("pageIndexes") }
        let document = try Engine.openUnlocked(target.source, password: target.password)
        let unique = Array(Set(indexes)).sorted(by: >)
        for index in unique { _ = try Engine.page(document, index, argument: "pageIndexes") }
        guard unique.count < document.pageCount else {
            throw ToolError.badArgument(name: "pageIndexes", reason: "it would remove every page")
        }
        for index in unique { document.removePage(at: index) }
        return try finish(
            document, target, expectedPageCount: document.pageCount,
            ["removedCount": .int(unique.count)], arguments)
    }

    func exchangePages(_ arguments: Arguments) throws -> String {
        let target = try target(arguments)
        let items = try arguments.requiredObjects("exchanges")
        let document = try Engine.openUnlocked(target.source, password: target.password)
        var pairs: [(Int, Int)] = []
        for item in items {
            try item.requireOnly(["pageIndexA", "pageIndexB"])
            let first = try item.requiredIdentifier("pageIndexA", in: ToolCatalog.pageIndexRange)
            let second = try item.requiredIdentifier("pageIndexB", in: ToolCatalog.pageIndexRange)
            _ = try Engine.page(document, first, argument: "pageIndexA")
            _ = try Engine.page(document, second, argument: "pageIndexB")
            pairs.append((first, second))
        }
        var expectedText: [Int: String] = [:]
        for (first, second) in pairs {
            for index in [first, second] where expectedText[index] == nil {
                expectedText[index] = document.page(at: index)?.string ?? ""
            }
        }
        var swapped = expectedText
        for (first, second) in pairs {
            let held = swapped[first]
            swapped[first] = swapped[second]
            swapped[second] = held
        }
        for (first, second) in pairs { document.exchangePage(at: first, withPageAt: second) }
        return try finish(
            document, target, expectedPageCount: document.pageCount,
            ["exchanged": .int(items.count)], arguments,
            verify: { written in
                for (index, text) in swapped.sorted(by: { $0.key < $1.key })
                where (written.page(at: index)?.string ?? "") != text {
                    return "the page at pageIndex \(index) is not the one that was moved there"
                }
                return nil
            })
    }

    func updatePage(_ arguments: Arguments) throws -> String {
        let target = try target(arguments)
        let items = try arguments.requiredObjects("updates")
        let document = try Engine.openUnlocked(target.source, password: target.password)
        var changes: [(index: Int, rotation: Int?, box: PDFDisplayBox?, bounds: CGRect?)] = []
        for item in items { changes.append(try Engine.updatePage(item, in: document)) }
        return try finish(
            document, target, expectedPageCount: document.pageCount,
            ["updatedPageIndexes": .array(changes.map { .int($0.index) })], arguments,
            verify: { written in
                var rotations: [Int: Int] = [:]
                var boxes: [Int: [String: CGRect]] = [:]
                for change in changes {
                    if let rotation = change.rotation { rotations[change.index] = rotation }
                    if let box = change.box, let bounds = change.bounds {
                        boxes[change.index, default: [:]]["\(box.rawValue)"] = bounds
                    }
                }
                for (index, rotation) in rotations {
                    guard let page = written.page(at: index) else { return "a page is missing" }
                    if page.rotation != rotation {
                        return "pageIndex \(index) has rotation \(page.rotation), expected \(rotation)"
                    }
                }
                for (index, byBox) in boxes {
                    guard let page = written.page(at: index) else { return "a page is missing" }
                    for (raw, bounds) in byBox {
                        guard let box = PDFDisplayBox(rawValue: Int(raw) ?? -1) else { continue }
                        if page.bounds(for: box) != bounds {
                            return "pageIndex \(index) has other bounds than the ones set"
                        }
                    }
                }
                return nil
            })
    }

    func setDocumentAttributes(_ arguments: Arguments) throws -> String {
        let target = try target(arguments)
        let attributes = try arguments.requiredObject("attributes")
        try attributes.requireOnly(Names.documentAttributes.map(\.name))
        var document = try Engine.openUnlocked(target.source, password: target.password)
        if (document.documentAttributes ?? [:]).isEmpty, !document.isEncrypted {
            document = Engine.rebuilt(document)
        }
        var current = document.documentAttributes ?? [:]
        var expected: [(name: String, key: PDFDocumentAttribute, value: Any?)] = []
        for (name, key) in Names.documentAttributes where attributes.has(name) {
            var value: Any?
            if !attributes.isExplicitNull(name) {
                switch name {
                case "creationDate", "modificationDate":
                    let text = try attributes.requiredString(name)
                    guard let date = ISO8601DateFormatter().date(from: text) else {
                        throw ToolError.badArgument(name: "attributes.\(name)", reason: "an ISO 8601 date-time was expected")
                    }
                    value = date
                case "keywords":
                    guard let list = try attributes.strings(name) else { break }
                    value = list
                default:
                    value = try attributes.verbatimString(name)
                }
            }
            current[key.rawValue] = value
            if value == nil { current.removeValue(forKey: key.rawValue) }
            expected.append((name, key, value))
        }
        document.documentAttributes = current
        return try finish(
            document, target, expectedPageCount: document.pageCount,
            ["attributes": .array(expected.map { .string($0.name) })], arguments,
            verify: { written in
                let kept = written.documentAttributes ?? [:]
                for entry in expected {
                    let found = kept[entry.key.rawValue]
                    let matches: Bool
                    switch (entry.value, found) {
                    case (nil, nil): matches = true
                    case (let wanted as String, let actual as String): matches = wanted == actual
                    case (let wanted as [String], let actual as [String]): matches = wanted == actual
                    case (let wanted as Date, let actual as Date):
                        matches = abs(wanted.timeIntervalSince(actual)) < 1
                    default: matches = false
                    }
                    if !matches { return "the \(entry.name) attribute is not what was set" }
                }
                return nil
            })
    }

    func writeDocument(_ arguments: Arguments) throws -> String {
        let target = try target(arguments)
        let owner = try arguments.password("ownerPassword")
        let user = try arguments.password("userPassword")
        let permissions = try arguments.strings(
            "accessPermissions", maximum: Names.accessPermissions.count)
        if owner == nil, user != nil || permissions != nil {
            throw ToolError.badArgument(
                name: "ownerPassword", reason: "userPassword and accessPermissions need an ownerPassword to encrypt")
        }
        var options: [PDFDocumentWriteOption: Any] = [:]
        if let owner { options[.ownerPasswordOption] = owner }
        if let user { options[.userPasswordOption] = user }
        if let permissions {
            var mask: UInt = 0
            for name in permissions {
                guard let entry = Names.accessPermissions.first(where: { $0.name == name }) else {
                    throw ToolError.badArgument(
                        name: "accessPermissions",
                        reason: "'\(ToolStandard.echo(name))' is not one of \(Names.accessPermissions.map(\.name).joined(separator: ", "))")
                }
                mask |= entry.flag.rawValue
            }
            options[.accessPermissionsOption] = mask
        }
        if try arguments.bool("burnInAnnotations") == true { options[.burnInAnnotationsOption] = true }
        let document = try Engine.openUnlocked(target.source, password: target.password)
        let pages = document.pageCount
        let wasEncrypted = document.isEncrypted
        return try finish(
            document, output: target.output,
            password: owner != nil ? (user ?? owner) : target.password, expectedPageCount: pages,
            ["encrypted": .bool(owner != nil || wasEncrypted)], arguments, options: options,
            expectEncrypted: owner != nil ? true : (wasEncrypted ? true : nil))
    }

    func removePassword(_ arguments: Arguments) throws -> String {
        let source = try scope.resolve(try arguments.requiredString("path"))
        try requireName(arguments, of: source)
        guard let password = try arguments.password() else {
            throw ToolError.missingArgument("password")
        }
        let output = try scope.resolveForWrite(
            try arguments.requiredString("outputURL"), avoiding: [source])
        let document = try Engine.openUnlocked(source, password: password)
        let plain = Engine.rebuilt(document)
        let pages = plain.pageCount
        try Engine.write(plain, to: output, expectedPageCount: pages, expectEncrypted: false)
        return Format.receipt(
            Engine.receipt(output, pageCount: pages, ["encrypted": .bool(false)]),
            notices: arguments.notices)
    }

    func renderPages(_ arguments: Arguments) throws -> String {
        let source = try scope.resolve(try arguments.requiredString("path"))
        let password = try arguments.password()
        let folder = try scope.resolveForWrite(
            try arguments.requiredString("outputFolder"), argument: "outputFolder", mustBeNew: false)
        let box = try Engine.boxName(arguments) ?? .cropBox
        let scale = try arguments.double("scale", default: ToolCatalog.defaultScale, in: ToolCatalog.scaleRange)
        let displaysAnnotations = try arguments.bool("displaysAnnotations", default: true)
        let document = try Engine.openUnlocked(source, password: password)
        let requested = try arguments.wholeNumbers(
            "pageIndexes", in: ToolCatalog.pageIndexRange, maximum: ToolCatalog.maximumRenderedPages)
        var indexes = requested ?? Array(0..<document.pageCount)
        guard !indexes.isEmpty else {
            throw ToolError.badArgument(name: "pageIndexes", reason: "this PDF has no pages to render")
        }
        var notices = arguments.notices
        let perFile = folder.path.count + 100 + 90
        let perCall = Swift.max(1, Swift.min(ToolCatalog.maximumRenderedPages, 30_000 / perFile))
        if indexes.count > perCall {
            if requested != nil {
                throw ToolError.badArgument(
                    name: "pageIndexes",
                    reason: "it has \(indexes.count) entries; at most \(perCall) pages are rendered in one call into this folder")
            }
            notices.append(
                "Rendering the first \(perCall) of \(indexes.count) pages. Pass pageIndexes starting at \(perCall) for the rest (pages are numbered from 0).")
            indexes = Array(indexes.prefix(perCall))
        }
        for index in indexes {
            let page = try Engine.page(document, index, argument: "pageIndexes")
            guard Engine.fitsPixelLimit(page, box: box, scale: scale) else {
                throw ToolError.badArgument(
                    name: "scale",
                    reason: "pageIndex \(index) would be more than \(ToolCatalog.maximumPixelsPerSide) pixels on a side; use a smaller scale")
            }
        }
        var prefix = try arguments.optionalString("namePrefix")
            ?? URL(fileURLWithPath: source.path).deletingPathExtension().lastPathComponent
        if prefix.count > ToolCatalog.maximumNamePrefix {
            throw ToolError.badArgument(
                name: "namePrefix",
                reason: "it has \(prefix.count) characters; at most \(ToolCatalog.maximumNamePrefix) are accepted")
        }
        if prefix.contains("/") || prefix.contains(":") || prefix.hasPrefix(".") {
            throw ToolError.badArgument(
                name: "namePrefix", reason: "it cannot hold / or : or start with a dot")
        }
        prefix = prefix.trimmingCharacters(in: .whitespaces)
        do {
            try FileManager.default.createDirectory(atPath: folder.path, withIntermediateDirectories: true)
        } catch {
            throw SystemPathResolver.refusal(of: error, path: folder.path, writing: true) ?? error
        }

        let started = ContinuousClock.now
        var written: [Value] = []
        for index in indexes {
            if !written.isEmpty, ContinuousClock.now - started >= renderTimeout { break }
            let page = try Engine.page(document, index)
            let data = try Engine.renderPNG(
                page, box: box, scale: scale, displaysAnnotations: displaysAnnotations)
            let (width, height) = Engine.pixelSize(of: page, box: box, scale: scale)
            let destination = try Engine.placeNewFile(
                in: folder.path, stem: "\(prefix) \(index)", pathExtension: "png"
            ) { try data.write(to: $0) }
            written.append([
                "pageIndex": .int(index), "path": .string(destination), "width": .int(width),
                "height": .int(height),
            ])
        }
        if written.count < indexes.count {
            notices.append(
                Notice.partial(after: written.count, things: "pages", narrowBy: "pageIndexes")
                    + " Pass pageIndexes starting at \(indexes[written.count]) for the rest (pages are numbered from 0).")
        }
        return Format.receipt(
            [
                "outputFolder": .string(folder.path), "asked": .int(indexes.count),
                "files": .array(written),
            ], notices: notices)
    }

    func redactPages(_ arguments: Arguments) throws -> String {
        let target = try target(arguments)
        let scale = try arguments.double("scale", default: ToolCatalog.defaultScale, in: ToolCatalog.scaleRange)
        let items = try arguments.requiredObjects("redactions")
        let document = try Engine.openUnlocked(target.source, password: target.password)
        try requireUnencrypted(document, writing: "a redaction")
        var plan: [(Int, [CGRect])] = []
        var seen: Set<Int> = []
        for item in items {
            try item.requireOnly(["pageIndex", "rects"])
            let index = try item.requiredIdentifier("pageIndex", in: ToolCatalog.pageIndexRange)
            _ = try Engine.page(document, index)
            guard seen.insert(index).inserted else {
                throw ToolError.badArgument(
                    name: "\(item.contextName).pageIndex", reason: "pageIndex \(index) is listed twice")
            }
            let rects = try item.requiredObjects("rects").map { try $0.rectFields() }
            plan.append((index, rects))
        }
        for (index, _) in plan {
            let page = try Engine.page(document, index)
            guard Engine.fitsPixelLimit(page, box: .cropBox, scale: scale) else {
                throw ToolError.badArgument(
                    name: "scale",
                    reason: "pageIndex \(index) would be more than \(ToolCatalog.maximumPixelsPerSide) pixels on a side. Use a smaller scale")
            }
        }
        var words: Set<String> = []
        for (index, rects) in plan {
            words.formUnion(try Engine.redact(document, pageIndex: index, rects: rects, scale: scale))
        }
        let ordered = words.sorted { ($0.count, $1) > ($1.count, $0) }
        let rebuilt = Engine.rebuilt(document)
        let scrubbed = Engine.scrubMetadata(of: rebuilt, words: ordered)
        let redacted = plan.map(\.0)
        return try finish(
            rebuilt, target, expectedPageCount: rebuilt.pageCount,
            [
                "redactedPageIndexes": .array(redacted.map { .int($0) }),
                "scrubbedAttributes": .array(scrubbed.attributes.map { .string($0) }),
                "scrubbedOutlineEntries": .int(scrubbed.outlineEntries),
            ], arguments,
            verify: { written in
                for index in redacted {
                    guard let page = written.page(at: index) else { return "a page is missing" }
                    if page.numberOfCharacters != 0 || !page.annotations.isEmpty {
                        return "pageIndex \(index) still holds text or annotations"
                    }
                }
                return Engine.remainingWords(in: written, words: ordered)
            })
    }
}

extension PDFTools {

    static func annotationCounts(_ document: PDFDocument, match expected: [Int: Int]) -> String? {
        for (pageIndex, count) in expected.sorted(by: { $0.key < $1.key }) {
            let actual = document.page(at: pageIndex)?.annotations.count
            if actual != count {
                return "pageIndex \(pageIndex) holds \(actual.map(String.init) ?? "no") annotations, expected \(count)"
            }
        }
        return nil
    }
}
