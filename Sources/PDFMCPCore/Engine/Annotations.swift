import AppKit
import Foundation
import PDFKit

extension Engine {

    static let commonProperties = [
        "bounds", "contents", "userName", "modificationDate", "color", "border", "shouldDisplay",
        "shouldPrint",
    ]

    static let widgetProperties = [
        "widgetFieldType", "widgetControlType", "fieldName", "caption", "backgroundColor",
        "widgetStringValue", "widgetDefaultStringValue", "isMultiline", "maximumLength", "hasComb",
        "isReadOnly", "isListChoice", "choices", "values", "buttonWidgetState",
        "allowsToggleToOff", "radiosInUnison", "font", "fontColor", "alignment", "action",
    ]

    static let nullable: Set<String> = [
        "contents", "userName", "border", "action", "widgetStringValue", "widgetDefaultStringValue",
        "caption", "fieldName",
    ]

    static func properties(of type: String) -> [String] {
        switch type {
        case "Text": return commonProperties + ["iconType", "isOpen"]
        case "Link": return commonProperties + ["destination", "URL", "action"]
        case "FreeText": return commonProperties + ["font", "fontColor", "alignment"]
        case "Line":
            return commonProperties + ["startPoint", "endPoint", "startLineStyle", "endLineStyle"]
        case "Square", "Circle": return commonProperties + ["interiorColor"]
        case "Highlight", "Underline", "StrikeOut":
            return commonProperties + ["quadrilateralPoints", "markupType"]
        case "Ink": return commonProperties + ["paths"]
        case "Stamp": return commonProperties + ["stampName"]
        case "Popup": return commonProperties + ["isOpen"]
        case "Widget": return commonProperties + widgetProperties
        default: return commonProperties
        }
    }

    static func colorValue(_ color: NSColor?) -> Value {
        guard let color, let converted = color.usingColorSpace(.sRGB) else { return .null }
        func byte(_ component: CGFloat) -> Int { Int((component * 255).rounded()) }
        let text = String(
            format: "#%02X%02X%02X%02X", byte(converted.redComponent), byte(converted.greenComponent),
            byte(converted.blueComponent), byte(converted.alphaComponent))
        return .string(text)
    }

    static func plain(
        _ any: Any, depth: Int = 0, clipper: inout Format.Clipper, field: String,
        window: (offset: Int, size: Int)? = nil
    ) -> Value {
        guard depth < 6 else { return .null }
        switch any {
        case let text as String:
            if let window {
                let part = ToolStandard.window(
                    of: text, characterOffset: window.offset, maxCharacters: window.size,
                    label: field)
                if let notice = part.notice { clipper.extraNotices.append(notice) }
                return .string(part.text)
            }
            return .string(
                clipper.clip(
                    text, field: field, width: ToolCatalog.keyValueWidth,
                    readWith: "pdf_list_annotations with pageIndex and index"))
        case let date as Date: return Format.date(date)
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return .bool(number.boolValue) }
            return Double(exactly: number.int64Value) == number.doubleValue
                ? .int(number.intValue) : .double(number.doubleValue)
        case let list as [Any]:
            return .array(
                clipper.cap(list, field: field, count: ToolCatalog.listedEntries).map {
                    plain($0, depth: depth + 1, clipper: &clipper, field: field, window: window)
                })
        case let table as [AnyHashable: Any]:
            var fields: [String: Value] = [:]
            let keys = clipper.cap(
                table.keys.map { "\($0)" }.sorted(), field: field, count: ToolCatalog.listedEntries)
            for key in keys {
                guard let value = table[key] else { continue }
                fields[key] = plain(
                    value, depth: depth + 1, clipper: &clipper, field: field, window: window)
            }
            return .object(fields)
        case let color as NSColor: return colorValue(color)
        case let value as NSValue where value.objCType.pointee == 0x7B:
            return .string(NSStringFromRect(value.rectValue))
        default:
            return .string(
                clipper.clip(
                    String(describing: any), field: field, width: ToolCatalog.keyValueWidth))
        }
    }

    static func shortened(
        _ text: String, field: String, width: Int, window: (offset: Int, size: Int)?,
        clipper: inout Format.Clipper
    ) -> String {
        guard let window else {
            return clipper.clip(
                text, field: field, width: width,
                readWith: "pdf_list_annotations with pageIndex and index")
        }
        let part = ToolStandard.window(
            of: text, characterOffset: window.offset, maxCharacters: window.size, label: field)
        if let notice = part.notice { clipper.extraNotices.append(notice) }
        return part.text
    }

    static func annotationRow(
        _ annotation: PDFAnnotation, pageIndex: Int, index: Int, in document: PDFDocument,
        keys: [String], contentsWindow: (offset: Int, size: Int)?, clipper: inout Format.Clipper
    ) -> Value {
        let type = annotation.type ?? ""
        var fields: [String: Value] = [
            "pageIndex": .int(pageIndex), "index": .int(index), "type": .string(type),
            "bounds": Format.rect(annotation.bounds),
            "userName": Format.text(
                annotation.userName.map {
                    shortened(
                        $0, field: "userName", width: ToolCatalog.shortFieldWidth,
                        window: contentsWindow, clipper: &clipper)
                }),
            "modificationDate": Format.date(annotation.modificationDate),
            "color": colorValue(annotation.color),
            "shouldDisplay": .bool(annotation.shouldDisplay),
            "shouldPrint": .bool(annotation.shouldPrint),
            "hasAppearanceStream": .bool(annotation.hasAppearanceStream),
            "hasPopup": .bool(annotation.popup != nil),
            "keys": .array(annotation.annotationKeyValues.keys.map { .string("\($0)") }.sorted {
                $0.stringValue! < $1.stringValue!
            }),
        ]
        if let contents = annotation.contents {
            if let contentsWindow {
                let window = ToolStandard.window(
                    of: contents, characterOffset: contentsWindow.offset,
                    maxCharacters: contentsWindow.size, label: "contents")
                fields["contents"] = .string(window.text)
                if let notice = window.notice { clipper.extraNotices.append(notice) }
            } else {
                fields["contents"] = .string(
                    clipper.clip(
                        Format.oneLine(contents), field: "contents",
                        width: ToolCatalog.annotationContentsWidth,
                        readWith: "pdf_list_annotations with pageIndex and index"))
            }
        } else {
            fields["contents"] = .null
        }
        if let border = annotation.border {
            fields["border"] = [
                "style": Format.text(Names.borderStyles.first { $0.style == border.style }?.name),
                "lineWidth": Format.number(border.lineWidth),
                "dashPattern": border.dashPattern.map { pattern in
                    .array(
                        clipper.cap(
                            pattern.compactMap { ($0 as? NSNumber)?.doubleValue }, field: "dashPattern",
                            count: ToolCatalog.listedEntries
                        ).filter(\.isFinite).map(Value.double))
                } ?? .null,
            ]
        }
        let allowed = Set(properties(of: type))
        func has(_ name: String) -> Bool { allowed.contains(name) }
        if has("iconType") {
            fields["iconType"] = Format.text(Names.iconTypes.first { $0.icon == annotation.iconType }?.name)
        }
        if has("isOpen") { fields["isOpen"] = .bool(annotation.isOpen) }
        if has("destination") {
            fields["destination"] = destinationValue(annotation.destination, in: document)
        }
        if has("URL") {
            fields["URL"] = Format.text(
                annotation.url.map {
                    shortened(
                        $0.absoluteString, field: "URL", width: ToolCatalog.annotationContentsWidth,
                        window: contentsWindow, clipper: &clipper)
                })
        }
        if has("action") {
            fields["action"] = actionValue(annotation.action, in: document, clipper: &clipper)
        }
        if has("font") {
            fields["font"] = annotation.font.map {
                ["name": .string($0.fontName), "size": Format.number($0.pointSize)]
            } ?? .null
        }
        if has("fontColor") { fields["fontColor"] = colorValue(annotation.fontColor) }
        if has("alignment") {
            fields["alignment"] = Format.text(
                Names.alignments.first { $0.alignment == annotation.alignment }?.name)
        }
        if has("startPoint") {
            fields["startPoint"] = Format.point(annotation.startPoint)
            fields["endPoint"] = Format.point(annotation.endPoint)
            fields["startLineStyle"] = Format.text(
                Names.lineStyles.first { $0.style == annotation.startLineStyle }?.name)
            fields["endLineStyle"] = Format.text(
                Names.lineStyles.first { $0.style == annotation.endLineStyle }?.name)
        }
        if has("interiorColor") { fields["interiorColor"] = colorValue(annotation.interiorColor) }
        if has("quadrilateralPoints") {
            fields["quadrilateralPoints"] = .array(
                clipper.cap(
                    annotation.quadrilateralPoints ?? [], field: "quadrilateralPoints",
                    count: ToolCatalog.listedEntries
                ).map { Format.point($0.pointValue) })
            fields["markupType"] = Format.text(
                Names.markupTypes.first { $0.markup == annotation.markupType }?.name)
        }
        if has("paths") {
            fields["paths"] = .array(
                clipper.cap(annotation.paths ?? [], field: "paths", count: ToolCatalog.listedEntries)
                    .map {
                        Value.array(
                            clipper.cap(
                                pathPoints($0), field: "path points", count: ToolCatalog.listedEntries))
                    })
        }
        if has("stampName") { fields["stampName"] = Format.text(annotation.stampName) }
        if type == "Widget" {
            widgetFields(
                annotation, into: &fields, contentsWindow: contentsWindow, clipper: &clipper)
        }
        if !keys.isEmpty {
            var values: [String: Value] = [:]
            var leftOut: [String] = []
            for key in keys {
                guard let value = annotation.value(forAnnotationKey: PDFAnnotationKey(rawValue: key))
                else { continue }
                var scratch = Format.Clipper()
                let shown = plain(
                    value, clipper: &scratch, field: "keyValues", window: contentsWindow)
                if contentsWindow == nil, Format.json(shown).count > ToolCatalog.keyValuesWidth {
                    leftOut.append(key)
                    continue
                }
                values[key] = plain(
                    value, clipper: &clipper, field: "keyValues", window: contentsWindow)
            }
            fields["keyValues"] = .object(values)
            if !leftOut.isEmpty {
                clipper.extraNotices.append(
                    "keyValues: \(leftOut.joined(separator: ", ")) of pageIndex \(pageIndex) index \(index) is larger than \(ToolCatalog.keyValuesWidth) characters and is not shown. Read it with pageIndex and index.")
            }
        }
        return .object(fields)
    }

    static func pathPoints(_ path: NSBezierPath) -> [Value] {
        var points = [NSPoint](repeating: .zero, count: 3)
        var result: [Value] = []
        for element in 0..<path.elementCount {
            switch path.element(at: element, associatedPoints: &points) {
            case .moveTo, .lineTo: result.append(Format.point(points[0]))
            case .curveTo: result.append(Format.point(points[2]))
            default: break
            }
        }
        return result
    }

    static func widgetFields(
        _ annotation: PDFAnnotation, into fields: inout [String: Value],
        contentsWindow: (offset: Int, size: Int)?, clipper: inout Format.Clipper
    ) {
        fields["widgetFieldType"] = Format.text(
            Names.widgetFieldTypes.first { $0.type == annotation.widgetFieldType }?.name)
        fields["widgetControlType"] = Format.text(
            Names.widgetControlTypes.first { $0.type == annotation.widgetControlType }?.name)
        fields["fieldName"] = Format.text(
            annotation.fieldName.map {
                shortened(
                    $0, field: "fieldName", width: ToolCatalog.annotationContentsWidth,
                    window: contentsWindow, clipper: &clipper)
            })
        fields["caption"] = Format.text(
            annotation.caption.map {
                shortened(
                    $0, field: "caption", width: ToolCatalog.shortFieldWidth,
                    window: contentsWindow, clipper: &clipper)
            })
        fields["backgroundColor"] = colorValue(annotation.backgroundColor)
        fields["widgetStringValue"] = annotation.widgetStringValue.map { text in
            if let window = contentsWindow {
                let part = ToolStandard.window(
                    of: text, characterOffset: window.offset, maxCharacters: window.size,
                    label: "widgetStringValue")
                if let notice = part.notice { clipper.extraNotices.append(notice) }
                return .string(part.text)
            }
            return .string(
                clipper.clip(
                    text, field: "widgetStringValue", width: ToolCatalog.fieldValueWidth,
                    readWith: "pdf_list_annotations with pageIndex and index"))
        } ?? .null
        fields["widgetDefaultStringValue"] = Format.text(
            annotation.widgetDefaultStringValue.map {
                shortened(
                    $0, field: "widgetDefaultStringValue", width: ToolCatalog.fieldValueWidth,
                    window: contentsWindow, clipper: &clipper)
            })
        fields["isMultiline"] = .bool(annotation.isMultiline)
        fields["isPasswordField"] = .bool(annotation.isPasswordField)
        fields["maximumLength"] = .int(annotation.maximumLength)
        fields["hasComb"] = .bool(annotation.hasComb)
        fields["isReadOnly"] = .bool(annotation.isReadOnly)
        fields["isListChoice"] = .bool(annotation.isListChoice)
        fields["choices"] = annotation.choices.map { list in
            .array(
                clipper.cap(list, field: "choices", count: ToolCatalog.listedEntries).map {
                    .string(clipper.clip($0, field: "choices", width: ToolCatalog.shortFieldWidth))
                })
        } ?? .null
        fields["values"] = annotation.values.map { list in
            .array(
                clipper.cap(list, field: "values", count: ToolCatalog.listedEntries).map {
                    .string(clipper.clip($0, field: "values", width: ToolCatalog.shortFieldWidth))
                })
        } ?? .null
        fields["buttonWidgetState"] = Format.text(
            Names.cellStates.first { $0.state == annotation.buttonWidgetState }?.name)
        fields["allowsToggleToOff"] = .bool(annotation.allowsToggleToOff)
        fields["radiosInUnison"] = .bool(annotation.radiosInUnison)
    }

    static func annotationType(_ reader: Arguments) throws -> (name: String, subtype: PDFAnnotationSubtype) {
        let name = try reader.requiredChoice("type", from: Names.annotationTypes.map(\.name))
        return Names.annotationTypes.first { $0.name == name }!
    }

    static func apply(
        _ reader: Arguments, to annotation: PDFAnnotation, type: String, in document: PDFDocument,
        creating: Bool
    ) throws {
        let allowed = properties(of: type)
        try reader.requireOnly(allowed)
        for name in reader.keys where reader.isExplicitNull(name) && !nullable.contains(name) {
            throw ToolError.badArgument(
                name: "\(reader.contextName).\(name)",
                reason: "null cannot clear it; null is accepted for \(nullable.sorted().joined(separator: ", "))")
        }

        func present(_ name: String) -> Bool { reader.has(name) }
        func clearing(_ name: String) -> Bool { reader.isExplicitNull(name) }

        if present("bounds"), !clearing("bounds") {
            let bounds = try reader.requiredRect("bounds")
            annotation.bounds = bounds
        }
        if type == "Widget", let name = try reader.choice("widgetFieldType", from: Names.widgetFieldTypes.map(\.name)) {
            annotation.widgetFieldType = Names.widgetFieldTypes.first { $0.name == name }!.type
        }
        if let name = try reader.choice("widgetControlType", from: Names.widgetControlTypes.map(\.name)) {
            annotation.widgetControlType = Names.widgetControlTypes.first { $0.name == name }!.type
        }
        if present("contents") { annotation.contents = try reader.verbatimString("contents") }
        if present("userName") { annotation.userName = try reader.verbatimString("userName") ?? "" }
        if let text = try reader.verbatimString("modificationDate") {
            guard let date = ISO8601DateFormatter().date(from: text) else {
                throw ToolError.badArgument(
                    name: "modificationDate", reason: "an ISO 8601 date-time was expected")
            }
            annotation.modificationDate = date
        }
        if let color = try reader.color("color") { annotation.color = NSColor(cgColor: color)! }
        if let flag = try reader.bool("shouldDisplay") { annotation.shouldDisplay = flag }
        if let flag = try reader.bool("shouldPrint") { annotation.shouldPrint = flag }
        if clearing("border") {
            annotation.border = nil
        } else if let border = try reader.object("border") {
            try border.requireOnly(["style", "lineWidth", "dashPattern"])
            let value = PDFBorder()
            if let name = try border.choice("style", from: Names.borderStyles.map(\.name)) {
                value.style = Names.borderStyles.first { $0.name == name }!.style
            }
            if let width = try border.optionalDouble("lineWidth") {
                guard width >= 0 else {
                    throw ToolError.badArgument(
                        name: "border.lineWidth", reason: "a number of 0 or more was expected")
                }
                value.lineWidth = CGFloat(width)
            }
            if let pattern = try border.optionalArray("dashPattern") {
                let numbers = try pattern.map { element -> NSNumber in
                    guard let number = element.doubleValue, number >= 0, number.isFinite else {
                        throw ToolError.badArgument(
                            name: "border.dashPattern", reason: "numbers of 0 or more were expected")
                    }
                    return NSNumber(value: number)
                }
                value.dashPattern = numbers
            }
            annotation.border = value
        }
        if let name = try reader.choice("iconType", from: Names.iconTypes.map(\.name)) {
            annotation.iconType = Names.iconTypes.first { $0.name == name }!.icon
        }
        if let flag = try reader.bool("isOpen") { annotation.isOpen = flag }
        if let destination = try reader.object("destination") {
            annotation.destination = try Engine.destination(from: destination, in: document)
        }
        if let text = try reader.optionalString("URL") {
            annotation.url = try url(from: text, argument: "URL")
        }
        if let action = try reader.object("action") {
            annotation.action = try Engine.action(from: action, in: document)
        } else if clearing("action") {
            annotation.action = nil
        }
        if let font = try reader.object("font") {
            try font.requireOnly(["name", "size"])
            let size = try font.requiredDouble("size")
            guard size > 0 else {
                throw ToolError.badArgument(name: "font.size", reason: "a number above 0 was expected")
            }
            let name = try font.requiredString("name")
            guard let resolved = NSFont(name: name, size: CGFloat(size)) else {
                throw ToolError.badArgument(
                    name: "font.name", reason: "'\(ToolStandard.echo(name))' is not an installed font")
            }
            annotation.font = resolved
        }
        if let color = try reader.color("fontColor") { annotation.fontColor = NSColor(cgColor: color) }
        if let name = try reader.choice("alignment", from: Names.alignments.map(\.name)) {
            annotation.alignment = Names.alignments.first { $0.name == name }!.alignment
        }
        if let point = try reader.point("startPoint") { annotation.startPoint = point }
        if let point = try reader.point("endPoint") { annotation.endPoint = point }
        if let name = try reader.choice("startLineStyle", from: Names.lineStyles.map(\.name)) {
            annotation.startLineStyle = Names.lineStyles.first { $0.name == name }!.style
        }
        if let name = try reader.choice("endLineStyle", from: Names.lineStyles.map(\.name)) {
            annotation.endLineStyle = Names.lineStyles.first { $0.name == name }!.style
        }
        if let color = try reader.color("interiorColor") {
            annotation.interiorColor = NSColor(cgColor: color)
        }
        if let points = try reader.points("quadrilateralPoints") {
            guard points.count % 4 == 0 else {
                throw ToolError.badArgument(
                    name: "quadrilateralPoints",
                    reason: "points come in groups of four, one group per quadrilateral")
            }
            annotation.quadrilateralPoints = points.map { NSValue(point: $0) }
        }
        if let name = try reader.choice("markupType", from: Names.markupTypes.map(\.name)) {
            annotation.markupType = Names.markupTypes.first { $0.name == name }!.markup
        }
        if let strokes = try reader.optionalArray("paths") {
            for (position, stroke) in strokes.enumerated() {
                guard case .array(let rawPoints) = stroke, !rawPoints.isEmpty else {
                    throw ToolError.badArgument(
                        name: "paths[\(position)]", reason: "a non-empty list of points was expected")
                }
                let path = NSBezierPath()
                for (pointPosition, rawPoint) in rawPoints.enumerated() {
                    guard let fields = rawPoint.objectValue, let x = fields["x"]?.doubleValue,
                        let y = fields["y"]?.doubleValue, x.isFinite, y.isFinite
                    else {
                        throw ToolError.badArgument(
                            name: "paths[\(position)][\(pointPosition)]",
                            reason: "an object with numeric x and y was expected")
                    }
                    let point = CGPoint(x: x, y: y)
                    if pointPosition == 0 { path.move(to: point) } else { path.line(to: point) }
                }
                annotation.add(path)
            }
        }
        if let name = try reader.verbatimString("stampName") { annotation.stampName = name }
        try applyWidget(reader, to: annotation)
    }

    static func applyWidget(_ reader: Arguments, to annotation: PDFAnnotation) throws {
        if reader.has("fieldName") { annotation.fieldName = try reader.verbatimString("fieldName") }
        if reader.has("caption") { annotation.caption = try reader.verbatimString("caption") }
        if let color = try reader.color("backgroundColor") {
            annotation.backgroundColor = NSColor(cgColor: color)
        }
        if let flag = try reader.bool("isMultiline") { annotation.isMultiline = flag }
        if let length = try reader.optionalIdentifier("maximumLength", in: 0...1_000_000) {
            annotation.maximumLength = length
        }
        if let flag = try reader.bool("hasComb") { annotation.hasComb = flag }
        if let flag = try reader.bool("isReadOnly") { annotation.isReadOnly = flag }
        if let flag = try reader.bool("isListChoice") { annotation.isListChoice = flag }
        if let choices = try reader.strings("choices") { annotation.choices = choices }
        if let values = try reader.strings("values") { annotation.values = values }
        if reader.has("widgetStringValue") {
            annotation.widgetStringValue = try reader.verbatimString("widgetStringValue")
        }
        if reader.has("widgetDefaultStringValue") {
            annotation.widgetDefaultStringValue = try reader.verbatimString("widgetDefaultStringValue")
        }
        if let name = try reader.choice("buttonWidgetState", from: Names.cellStates.map(\.name)) {
            annotation.buttonWidgetState = Names.cellStates.first { $0.name == name }!.state
        }
        if let flag = try reader.bool("allowsToggleToOff") { annotation.allowsToggleToOff = flag }
        if let flag = try reader.bool("radiosInUnison") { annotation.radiosInUnison = flag }
    }

    static func applyKeyValues(_ reader: Arguments, to annotation: PDFAnnotation) throws {
        if let table = try reader.rawObject("keyValues") {
            for (key, value) in table.sorted(by: { $0.key < $1.key }) {
                guard key.hasPrefix("/"), key.count > 1 else {
                    throw ToolError.badArgument(
                        name: "keyValues", reason: "'\(ToolStandard.echo(key))' is not a PDF key such as /Contents")
                }
                guard annotation.setValue(foundation(value), forAnnotationKey: PDFAnnotationKey(rawValue: key))
                else {
                    throw ToolError.badArgument(
                        name: "keyValues",
                        reason: "PDFKit refused the value for \(ToolStandard.echo(key))")
                }
            }
        }
        if let removals = try reader.strings("removeKeys") {
            for key in removals {
                guard key.hasPrefix("/"), key.count > 1 else {
                    throw ToolError.badArgument(
                        name: "removeKeys", reason: "'\(ToolStandard.echo(key))' is not a PDF key such as /Contents")
                }
                annotation.removeValue(forAnnotationKey: PDFAnnotationKey(rawValue: key))
            }
        }
    }

    static func foundation(_ value: Value) -> Any {
        switch value {
        case .null: return NSNull()
        case .bool(let flag): return flag
        case .int(let number): return number
        case .double(let number): return number
        case .string(let text): return text
        case .array(let items): return items.map(foundation)
        case .object(let fields): return fields.mapValues(foundation)
        }
    }

    static func annotation(
        _ document: PDFDocument, pageIndex: Int, index: Int
    ) throws -> (page: PDFPage, annotation: PDFAnnotation) {
        let page = try Engine.page(document, pageIndex)
        let annotations = page.annotations
        guard index >= 0, index < annotations.count else {
            throw ToolError.badArgument(
                name: "index",
                reason: "annotation \(index) does not exist on pageIndex \(pageIndex) (\(annotations.count) annotation(s))")
        }
        return (page, annotations[index])
    }
}
