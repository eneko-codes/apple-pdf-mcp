import AppKit
import Foundation
import PDFKit

extension Engine {

    static func coordinate(_ value: CGFloat) -> Value {
        value == kPDFDestinationUnspecifiedValue ? .null : .double(Double(value))
    }

    static func destinationValue(_ destination: PDFDestination?, in document: PDFDocument) -> Value {
        guard let destination else { return .null }
        return [
            "pageIndex": destination.page.map { .int(document.index(for: $0)) } ?? .null,
            "point": ["x": coordinate(destination.point.x), "y": coordinate(destination.point.y)],
            "zoom": coordinate(destination.zoom),
        ]
    }

    static func actionValue(
        _ action: PDFAction?, in document: PDFDocument, clipper: inout Format.Clipper
    ) -> Value {
        guard let action else { return .null }
        switch action {
        case let goTo as PDFActionGoTo:
            return [
                "type": "GoTo", "destination": destinationValue(goTo.destination, in: document),
            ]
        case let link as PDFActionURL:
            return [
                "type": "URL",
                "URL": Format.text(
                    link.url.map {
                        clipper.clip(
                            $0.absoluteString, field: "action.URL",
                            width: ToolCatalog.annotationContentsWidth)
                    }),
            ]
        case let named as PDFActionNamed:
            return [
                "type": "Named",
                "name": Format.text(Names.namedActions.first { $0.action == named.name }?.name),
            ]
        case let remote as PDFActionRemoteGoTo:
            return [
                "type": "RemoteGoTo", "pageIndex": .int(Int(remote.pageIndex)),
                "point": ["x": coordinate(remote.point.x), "y": coordinate(remote.point.y)],
                "URL": Format.text(
                    (remote.value(forKey: "URL") as? URL).map {
                        clipper.clip(
                            $0.absoluteString, field: "action.URL",
                            width: ToolCatalog.annotationContentsWidth)
                    }),
            ]
        case let reset as PDFActionResetForm:
            return [
                "type": "ResetForm",
                "fields": reset.fields.map { names in
                    .array(
                        clipper.cap(names, field: "action.fields", count: ToolCatalog.listedEntries)
                            .map {
                                .string(
                                    clipper.clip(
                                        $0, field: "action.fields",
                                        width: ToolCatalog.shortFieldWidth))
                            })
                } ?? .null,
                "fieldsIncludedAreCleared": .bool(reset.fieldsIncludedAreCleared),
            ]
        default:
            return ["type": .string(action.type)]
        }
    }

    static let actionTypes = ["GoTo", "URL", "Named", "ResetForm"]

    static func destination(from reader: Arguments, in document: PDFDocument) throws
        -> PDFDestination
    {
        try reader.requireOnly(["pageIndex", "point", "zoom"])
        let index = try reader.requiredIdentifier("pageIndex", in: ToolCatalog.pageIndexRange)
        let page = try Engine.page(document, index, argument: "pageIndex")
        let destination = PDFDestination(page: page, at: try reader.requiredPoint("point"))
        if let zoom = try reader.optionalDouble("zoom") {
            guard zoom > 0 else {
                throw ToolError.badArgument(name: "zoom", reason: "a number above 0 was expected")
            }
            destination.zoom = CGFloat(zoom)
        }
        return destination
    }

    static func url(from text: String, argument: String) throws -> URL {
        guard let url = URL(string: text), url.scheme != nil else {
            throw ToolError.badArgument(
                name: argument, reason: "an absolute URL with a scheme was expected")
        }
        return url
    }

    static func action(from reader: Arguments, in document: PDFDocument) throws -> PDFAction {
        try reader.requireOnly(["type", "destination", "URL", "name", "fields", "fieldsIncludedAreCleared"])
        switch try reader.requiredChoice("type", from: actionTypes) {
        case "GoTo":
            return PDFActionGoTo(
                destination: try destination(from: try reader.requiredObject("destination"), in: document))
        case "URL":
            return PDFActionURL(url: try url(from: try reader.requiredString("URL"), argument: "URL"))
        case "Named":
            let name = try reader.requiredChoice("name", from: Names.namedActions.map(\.name))
            return PDFActionNamed(name: Names.namedActions.first { $0.name == name }!.action)
        default:
            let reset = PDFActionResetForm()
            reset.fields = try reader.strings("fields")
            reset.fieldsIncludedAreCleared = try reader.bool("fieldsIncludedAreCleared", default: false)
            return reset
        }
    }
}
