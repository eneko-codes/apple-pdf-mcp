import Foundation

public enum ToolCatalog {

    public static let statusName = "pdf_status"
    public static let getDocumentName = "pdf_get_document"
    public static let listPagesName = "pdf_list_pages"
    public static let getTextName = "pdf_get_text"
    public static let findStringName = "pdf_find_string"
    public static let listOutlineName = "pdf_list_outline"
    public static let insertOutlineName = "pdf_insert_outline"
    public static let updateOutlineName = "pdf_update_outline"
    public static let removeOutlineName = "pdf_remove_outline"
    public static let listAnnotationsName = "pdf_list_annotations"
    public static let addAnnotationName = "pdf_add_annotation"
    public static let updateAnnotationName = "pdf_update_annotation"
    public static let removeAnnotationName = "pdf_remove_annotation"
    public static let insertPagesName = "pdf_insert_pages"
    public static let insertImagesName = "pdf_insert_images"
    public static let removePagesName = "pdf_remove_pages"
    public static let exchangePagesName = "pdf_exchange_pages"
    public static let updatePageName = "pdf_update_page"
    public static let setDocumentAttributesName = "pdf_set_document_attributes"
    public static let writeName = "pdf_write"
    public static let renderPagesName = "pdf_render_pages"
    public static let redactPagesName = "pdf_redact_pages"
    public static let removePasswordName = "pdf_remove_password"

    public static let offsetRange = 0...10_000_000
    public static let pageIndexRange = 0...99_999
    public static let annotationIndexRange = 0...100_000

    public static let maximumItems = 200
    public static let maximumPoints = 1_000
    public static let maximumOutlineDepth = 32
    public static let maximumRenderedPages = 100
    public static let maximumPageIndexes = 4_000
    public static let maximumKeys = 10
    public static let keyValuesWidth = 3_000
    public static let maximumNamePrefix = 100
    public static let listedEntries = 100
    public static let shortFieldWidth = 100
    public static let longestQuery = 1_000

    public static let pageLimitRange = 1...30
    public static let defaultPageLimit = 10
    public static let hitLimitRange = 1...50
    public static let defaultHitLimit = 15
    public static let outlineLimitRange = 1...75
    public static let defaultOutlineLimit = 25
    public static let annotationLimitRange = 1...25
    public static let defaultAnnotationLimit = 10
    public static let lineLimitRange = 1...100
    public static let defaultLineLimit = 50

    public static let maxCharactersRange = 1...16_000
    public static let defaultMaxCharacters = ToolStandard.usualPage

    public static let attributeWidth = 1_000
    public static let outlineLabelWidth = 200
    public static let annotationContentsWidth = 300
    public static let fieldValueWidth = 200
    public static let keyValueWidth = 300

    public static let scaleRange = 0.1...8.0
    public static let defaultScale = 2.0
    public static let pointsPerInch = 72.0
    static var defaultDotsPerInch: Int { Int(defaultScale * pointsPerInch) }
    public static let maximumPixelsPerSide = 10_000

    public static let callTimeout = Duration.seconds(60)
    public static let renderTimeout = Duration.seconds(40)

    static func argumentNames(of name: String) -> [String] {
        guard let tool = all().first(where: { $0.name == name }),
            case .object(let schema) = tool.inputSchema,
            case .object(let properties)? = schema["properties"]
        else { return [] }
        return properties.keys.sorted()
    }

    public static func all() -> [Tool] {
        [
            status, getDocument, listPages, getText, findString, listOutline, insertOutline,
            updateOutline, removeOutline, listAnnotations, addAnnotation, updateAnnotation,
            removeAnnotation, insertPages, insertImages, removePages, exchangePages, updatePage,
            setDocumentAttributes, write, renderPages, redactPages, removePassword,
        ]
    }

    static func object(properties: [String: Value], required: [String] = []) -> Value {
        var schema: [String: Value] = [
            "type": "object", "properties": .object(properties), "additionalProperties": false,
        ]
        if !required.isEmpty { schema["required"] = .array(required.map { .string($0) }) }
        return .object(schema)
    }

    static func string(_ description: String, maxLength: Int? = nil) -> Value {
        var schema: [String: Value] = ["type": "string", "description": .string(description)]
        if let maxLength { schema["maxLength"] = .int(maxLength) }
        return .object(schema)
    }

    static func boolean(_ description: String, default fallback: Bool? = nil) -> Value {
        var schema: [String: Value] = ["type": "boolean", "description": .string(description)]
        if let fallback { schema["default"] = .bool(fallback) }
        return .object(schema)
    }

    static func integer(_ description: String, range: ClosedRange<Int>, default fallback: Int? = nil)
        -> Value
    {
        var schema: [String: Value] = [
            "type": "integer", "description": .string(description),
            "minimum": .int(range.lowerBound), "maximum": .int(range.upperBound),
        ]
        if let fallback { schema["default"] = .int(fallback) }
        return .object(schema)
    }

    static func number(_ description: String) -> Value {
        ["type": "number", "description": .string(description)]
    }

    static func array(_ description: String, items: Value, maxItems: Int = maximumItems) -> Value {
        [
            "type": "array", "description": .string(description),
            "items": items, "maxItems": .int(maxItems),
        ]
    }

    static func choice(_ description: String, values: [String], default fallback: String? = nil) -> Value {
        var schema: [String: Value] = [
            "type": "string", "description": .string(description),
            "enum": .array(values.map { .string($0) }),
        ]
        if let fallback { schema["default"] = .string(fallback) }
        return .object(schema)
    }

    static func free(_ description: String) -> Value {
        ["type": "object", "description": .string(description)]
    }

    static func shape(_ properties: [String: Value], required: [String] = []) -> Value {
        object(properties: properties, required: required)
    }

    static let rectHelp = "Rectangle in points, origin at the bottom left of the page."
    static let pointHelp = "Point in points, origin at the bottom left of the page."

    static let rect = shape(
        [
            "x": number("Left edge."), "y": number("Bottom edge."),
            "width": number("Width."), "height": number("Height."),
        ], required: ["x", "y", "width", "height"])

    static let point = shape(["x": number("Horizontal position."), "y": number("Vertical position.")], required: ["x", "y"])

    static let pathHelp = "Absolute path of a PDF, or one starting with ~."

    static let outputHelp = "Path of the new PDF, inside ~/Downloads; nothing may exist there yet."

    static let passwordHelp = "The document's password; omitted for an unprotected PDF."

    static func limit(_ things: String, range: ClosedRange<Int>, default fallback: Int) -> Value {
        integer("\(things) to return.", range: range, default: fallback)
    }

    static func offset(_ things: String) -> Value {
        integer("\(things) to skip.", range: offsetRange, default: 0)
    }

    static func pageIndex(_ meaning: String) -> Value {
        integer("\(meaning), counted from 0.", range: pageIndexRange)
    }

    static let readOnly = Tool.Annotations(
        readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
    static let writes = Tool.Annotations(
        readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false)

    static func writing(
        _ base: [String: Value], required: [String] = [], passwordApplies: Bool = true, removes: Bool = false
    ) -> Value {
        var properties = base
        properties["path"] = string("PDF to copy and edit. \(pathHelp)")
        properties["outputURL"] = string(outputHelp)
        if removes { properties["expected_name"] = expectedName }
        if passwordApplies { properties["password"] = string(passwordHelp) }
        return object(properties: properties, required: ["path", "outputURL"] + (removes ? ["expected_name"] : []) + required)
    }

    static let expectedName = string("The file name the PDF at path has now.")

    static let zeroBasedNote = "Pages are numbered from 0: pageIndex 0 is the first page."

    static let indexPath = array(
        "Position of an outline entry: the indexes of its ancestors from the top, ending with its own; [] is the root.",
        items: integer("Index within the parent.", range: annotationIndexRange),
        maxItems: maximumOutlineDepth)

    static let destination = shape(
        [
            "pageIndex": pageIndex("Page of the destination"),
            "point": point,
            "zoom": number("Positive zoom factor; omitted, unspecified."),
        ], required: ["pageIndex", "point"])

    static let action = shape(
        [
            "type": choice("Kind of action.", values: ["GoTo", "URL", "Named", "ResetForm"]),
            "destination": destination,
            "URL": string("Address to open, for a URL action."),
            "name": choice("Named action, for a Named action.", values: Names.namedActions.map(\.name)),
            "fields": array("Field names, for a ResetForm action.", items: string("A field name.")),
            "fieldsIncludedAreCleared": boolean("Whether the listed fields are the ones cleared."),
        ], required: ["type"])

    static let annotationTypeNames = Names.annotationTypes.map(\.name)

    static let status = Tool(
        name: statusName, title: "PDF folders and permissions",
        description: "Shows the folders this server reads, the one it creates files in, and the program's path.",
        inputSchema: object(properties: [:]),
        annotations: readOnly, effect: .read, on: "folder")

    static let getDocument = Tool(
        name: getDocumentName, title: "Get a PDF document's properties",
        description: "Reads the properties of a PDF: version, encryption, access rights, page count and document attributes.",
        inputSchema: object(
            properties: [
                "path": string("PDF to read. \(pathHelp)"), "password": string(passwordHelp),
                "attribute": choice(
                    "Read only this document attribute, whole.",
                    values: Names.documentAttributes.map(\.name)),
                "character_offset": integer("Characters to skip.", range: offsetRange, default: 0),
                "max_characters": integer(
                    "Characters to return.", range: maxCharactersRange, default: defaultMaxCharacters),
            ],
            required: ["path"]),
        annotations: readOnly, effect: .read, on: "PDF document")

    static let listPages = Tool(
        name: listPagesName, title: "List a PDF's pages",
        description: "Lists the pages of a PDF with their label, rotation, character count, annotation count and page boxes.",
        inputSchema: object(
            properties: [
                "path": string("PDF to read. \(pathHelp)"), "password": string(passwordHelp),
                "limit": limit("Pages", range: pageLimitRange, default: defaultPageLimit),
                "offset": offset("Pages"),
                "pageIndex": pageIndex("Show only this page, with its label whole"),
                "character_offset": integer("Characters of the label to skip.", range: offsetRange, default: 0),
                "max_characters": integer(
                    "Characters of the label to return.", range: maxCharactersRange,
                    default: defaultMaxCharacters),
            ], required: ["path"]),
        annotations: readOnly, effect: .read, on: "PDF document")

    static let getText = Tool(
        name: getTextName, title: "Get the text of a PDF",
        description: "Reads the text of a range of pages of a PDF, or selects text on one page by rectangle, character range or point.",
        inputSchema: object(
            properties: [
                "path": string("PDF to read. \(pathHelp)"), "password": string(passwordHelp),
                "firstPageIndex": pageIndex("First page to read"),
                "lastPageIndex": pageIndex("Last page to read, included"),
                "pageIndex": pageIndex("Page on which to select text instead of reading whole pages"),
                "rect": rect,
                "range": shape(
                    [
                        "location": integer("First character of the range.", range: offsetRange),
                        "length": integer("Number of characters.", range: offsetRange),
                    ], required: ["location", "length"]),
                "point": point,
                "endPoint": point,
                "granularity": choice("What to select around point.", values: ["word", "line"]),
                "byLine": boolean("Also list the selection's lines with their bounds.", default: false),
                "limit": limit("Lines", range: lineLimitRange, default: defaultLineLimit),
                "offset": offset("Lines"),
                "character_offset": integer("Characters to skip.", range: offsetRange, default: 0),
                "max_characters": integer(
                    "Characters to return.", range: maxCharactersRange,
                    default: defaultMaxCharacters),
            ], required: ["path"]),
        annotations: readOnly, effect: .read, on: "PDF document")

    static let findString = Tool(
        name: findStringName, title: "Find text in a PDF",
        description: "Searches a PDF for a text and lists each hit with its page, position and outline entry.",
        inputSchema: object(
            properties: [
                "path": string("PDF to search. \(pathHelp)"), "password": string(passwordHelp),
                "query": string("Text to find.", maxLength: longestQuery),
                "options": array(
                    "Compare options; none given means an exact, case-sensitive search.",
                    items: choice("A compare option.", values: Names.findOptions.map(\.name)),
                    maxItems: Names.findOptions.count),
                "firstPageIndex": pageIndex("First page to search"),
                "lastPageIndex": pageIndex("Last page to search, included"),
                "limit": limit("Hits", range: hitLimitRange, default: defaultHitLimit),
                "offset": offset("Hits"),
            ], required: ["path", "query"]),
        annotations: readOnly, effect: .read, on: "PDF document")

    static let listOutline = Tool(
        name: listOutlineName, title: "List a PDF's outline",
        description: "Lists the outline entries of a PDF, depth first, with their destinations and actions.",
        inputSchema: object(
            properties: [
                "path": string("PDF to read. \(pathHelp)"), "password": string(passwordHelp),
                "limit": limit("Entries", range: outlineLimitRange, default: defaultOutlineLimit),
                "offset": offset("Entries"),
                "indexPath": array(
                    "Show only the entry at this position, whole.",
                    items: integer("Index within the parent.", range: annotationIndexRange),
                    maxItems: maximumOutlineDepth),
                "character_offset": integer("Characters of the label and action URL to skip.", range: offsetRange, default: 0),
                "max_characters": integer(
                    "Characters of the label and of the action URL to return.", range: maxCharactersRange,
                    default: defaultMaxCharacters),
            ], required: ["path"]),
        annotations: readOnly, effect: .read, on: "PDF document")

    static let insertOutline = Tool(
        name: insertOutlineName, title: "Insert PDF outline entries",
        description: "Writes a new PDF with outline entries inserted.",
        inputSchema: writing(
            [
                "items": array(
                    "Entries to insert.",
                    items: shape(
                        [
                            "parent": indexPath,
                            "index": integer("Position among the parent's children; omitted, last.", range: annotationIndexRange),
                            "label": string("Text of the entry."),
                            "isOpen": boolean("Whether the entry shows its children."),
                            "destination": destination,
                            "action": action,
                        ], required: ["parent", "label"]))
            ], required: ["items"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let updateOutline = Tool(
        name: updateOutlineName, title: "Update PDF outline entries",
        description: "Writes a new PDF with outline entries changed; only the properties given change.",
        inputSchema: writing(
            [
                "items": array(
                    "Changes to make.",
                    items: shape(
                        [
                            "indexPath": indexPath,
                            "label": string("New text of the entry."),
                            "isOpen": boolean("Whether the entry shows its children."),
                            "destination": destination,
                            "action": action,
                        ], required: ["indexPath"]))
            ], required: ["items"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let removeOutline = Tool(
        name: removeOutlineName, title: "Remove PDF outline entries",
        description: "Writes a new PDF with outline entries and their children removed.",
        inputSchema: writing(
            [
                "indexPaths": array("Entries to remove, by position in the current outline.", items: indexPath)
            ], required: ["indexPaths"], removes: true),
        annotations: writes, effect: .create, on: "PDF document")

    static let listAnnotations = Tool(
        name: listAnnotationsName, title: "List a PDF's annotations",
        description: "Lists the annotations of a PDF, form widgets included, by page and position on the page.",
        inputSchema: object(
            properties: [
                "path": string("PDF to read. \(pathHelp)"), "password": string(passwordHelp),
                "pageIndex": pageIndex("Only the annotations of this page"),
                "firstPageIndex": pageIndex("First page to list"),
                "lastPageIndex": pageIndex("Last page to list, included"),
                "index": integer("Only the annotation at this position on the page.", range: annotationIndexRange),
                "type": choice("Only annotations of this type.", values: annotationTypeNames),
                "keys": array(
                    "PDF dictionary keys whose values to include.",
                    items: string("A key starting with a slash."), maxItems: maximumKeys),
                "limit": limit("Annotations", range: annotationLimitRange, default: defaultAnnotationLimit),
                "offset": offset("Annotations"),
                "character_offset": integer("Characters of contents to skip.", range: offsetRange, default: 0),
                "max_characters": integer("Characters of contents to return.", range: maxCharactersRange, default: defaultMaxCharacters),
            ], required: ["path"]),
        annotations: readOnly, effect: .read, on: "PDF document")

    static let addAnnotation = Tool(
        name: addAnnotationName, title: "Add annotations to a PDF",
        description: "Writes a new PDF with annotations added to its pages.",
        inputSchema: writing(
            [
                "annotations": array(
                    "Annotations to add.",
                    items: shape(
                        [
                            "pageIndex": pageIndex("Page to add it to"),
                            "type": choice("Annotation subtype.", values: annotationTypeNames),
                            "bounds": rect,
                            "properties": free("Property name to value, by the annotation's Apple names."),
                            "keyValues": free("PDF dictionary key to value, for keys with no property."),
                        ], required: ["pageIndex", "type", "bounds"]))
            ], required: ["annotations"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let updateAnnotation = Tool(
        name: updateAnnotationName, title: "Update annotations of a PDF",
        description: "Writes a new PDF with annotations changed; only the properties given change.",
        inputSchema: writing(
            [
                "updates": array(
                    "Changes to make.",
                    items: shape(
                        [
                            "pageIndex": pageIndex("Page of the annotation"),
                            "index": integer("Position of the annotation on the page.", range: annotationIndexRange),
                            "properties": free("Property name to new value; null clears an optional one."),
                            "keyValues": free("PDF dictionary key to value."),
                            "removeKeys": array("PDF dictionary keys to remove.", items: string("A key starting with a slash."), maxItems: maximumKeys),
                        ], required: ["pageIndex", "index"]))
            ], required: ["updates"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let removeAnnotation = Tool(
        name: removeAnnotationName, title: "Remove annotations from a PDF",
        description: "Writes a new PDF with annotations removed from their pages.",
        inputSchema: writing(
            [
                "annotations": array(
                    "Annotations to remove, all located before any is removed.",
                    items: shape(
                        [
                            "pageIndex": pageIndex("Page of the annotation"),
                            "index": integer("Position of the annotation on the page.", range: annotationIndexRange),
                        ], required: ["pageIndex", "index"]))
            ], required: ["annotations"], removes: true),
        annotations: writes, effect: .create, on: "PDF document")

    static let insertPages = Tool(
        name: insertPagesName, title: "Insert pages into a PDF",
        description: "Writes a new PDF with copies of pages of other PDFs, or blank pages, inserted.",
        inputSchema: writing(
            [
                "at": integer("Position where the pages go, counted from 0; omitted, after the last page.", range: pageIndexRange),
                "insertions": array(
                    "Insertions in order: pages of another PDF, or a blank page.",
                    items: shape(
                        [
                            "path": string("Other PDF to copy pages from."),
                            "password": string("Password of the other PDF."),
                            "pageIndexes": array("Pages to copy, counted from 0; omitted, all.", items: integer("A page, counted from 0.", range: pageIndexRange), maxItems: maximumPageIndexes),
                            "blank": boolean("Insert an empty page."),
                            "width": number("Width of the blank page in points."),
                            "height": number("Height of the blank page in points."),
                        ])),
            ], required: ["insertions"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let insertImages = Tool(
        name: insertImagesName, title: "Insert images into a PDF as pages",
        description: "Writes a new PDF with images inserted as pages, or a new PDF made of the images alone.",
        inputSchema: object(
            properties: [
                "path": string("PDF to add the pages to; omitted, a new PDF is made. \(pathHelp)"),
                "password": string(passwordHelp), "outputURL": string(outputHelp),
                "at": integer("Position where the pages go, counted from 0; omitted, after the last page.", range: pageIndexRange),
                "images": array(
                    "Images in page order.",
                    items: shape(
                        [
                            "path": string("Image file to make a page from."),
                            "mediaBox": rect,
                            "rotation": .object(["type": "integer", "description": "Clockwise rotation in degrees.", "enum": [0, 90, 180, 270]]),
                            "upscaleIfSmaller": boolean("Enlarge an image smaller than the media box."),
                            "compressionQuality": .object(["type": "number", "description": "JPEG quality.", "minimum": .double(0), "maximum": .double(1)]),
                        ], required: ["path"])),
            ], required: ["outputURL", "images"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let removePages = Tool(
        name: removePagesName, title: "Remove pages from a PDF",
        description: "Writes a new PDF with pages removed.",
        inputSchema: writing(
            [
                "pageIndexes": array(
                    "Pages to remove, counted from 0 in the source.",
                    items: integer("A page, counted from 0.", range: pageIndexRange),
                    maxItems: maximumPageIndexes)
            ], required: ["pageIndexes"], removes: true),
        annotations: writes, effect: .create, on: "PDF document")

    static let exchangePages = Tool(
        name: exchangePagesName, title: "Exchange pages of a PDF",
        description: "Writes a new PDF with pairs of pages swapped.",
        inputSchema: writing(
            [
                "exchanges": array(
                    "Pairs of pages; each applies to the result of the one before.",
                    items: shape(
                        [
                            "pageIndexA": pageIndex("First page of the pair"),
                            "pageIndexB": pageIndex("Second page of the pair"),
                        ], required: ["pageIndexA", "pageIndexB"]))
            ], required: ["exchanges"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let updatePage = Tool(
        name: updatePageName, title: "Update pages of a PDF",
        description: "Writes a new PDF with pages rotated or the bounds of a display box changed.",
        inputSchema: writing(
            [
                "updates": array(
                    "Changes to make.",
                    items: shape(
                        [
                            "pageIndex": pageIndex("Page to change"),
                            "rotation": .object(["type": "integer", "description": "Clockwise rotation in degrees.", "enum": [0, 90, 180, 270]]),
                            "box": choice("Display box to set; goes with bounds.", values: Names.displayBoxes.map(\.name)),
                            "bounds": rect,
                        ], required: ["pageIndex"]))
            ], required: ["updates"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let setDocumentAttributes = Tool(
        name: setDocumentAttributesName, title: "Set a PDF's document attributes",
        description: "Writes a new PDF with document attributes set: title, author, subject, keywords, dates.",
        inputSchema: writing(
            [
                "attributes": free("Attribute name to value; null removes one, and attributes not named are kept.")
            ], required: ["attributes"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let write = Tool(
        name: writeName, title: "Write a PDF with options",
        description: "Writes a copy of a PDF, encrypting it or burning its annotations into the page content.",
        inputSchema: writing(
            [
                "ownerPassword": string("Owner password; encrypts the file."),
                "userPassword": string("Password needed to open the file."),
                "accessPermissions": array(
                    "Access rights the file grants; empty grants none, omitted grants all.",
                    items: choice("An access right.", values: Names.accessPermissions.map(\.name)),
                    maxItems: Names.accessPermissions.count),
                "burnInAnnotations": boolean("Draw annotations into the page content and drop them as annotations."),
            ]),
        annotations: writes, effect: .create, on: "PDF document")

    static let renderPages = Tool(
        name: renderPagesName, title: "Render PDF pages to PNG files",
        description: "Renders pages of a PDF to PNG image files in a folder inside Downloads.",
        inputSchema: object(
            properties: [
                "path": string("PDF to render. \(pathHelp)"),
                "password": string(passwordHelp),
                "outputFolder": string("Folder for the PNG files, inside ~/Downloads; created when missing."),
                "pageIndexes": array(
                    "Pages to render, counted from 0, in order; omitted, all pages.",
                    items: integer("A page, counted from 0.", range: pageIndexRange), maxItems: maximumRenderedPages),
                "box": choice("Display box to draw.", values: Names.displayBoxes.map(\.name), default: "cropBox"),
                "scale": [
                    "type": "number",
                    "description": "Pixels per point.",
                    "minimum": .double(scaleRange.lowerBound), "maximum": .double(scaleRange.upperBound),
                    "default": .double(defaultScale),
                ],
                "displaysAnnotations": boolean("Draw annotations.", default: true),
                "namePrefix": string("Start of each file name; omitted, the PDF's name."),
            ], required: ["path", "outputFolder"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let redactPages = Tool(
        name: redactPagesName, title: "Redact PDF pages",
        description: "Writes a new PDF with black boxes painted on pages, each listed page replaced by an image of itself.",
        inputSchema: writing(
            [
                "redactions": array(
                    "Pages to redact, each with the rectangles to black out.",
                    items: shape(
                        [
                            "pageIndex": pageIndex("Page to redact"),
                            "rects": array("Rectangles to black out.", items: rect),
                        ], required: ["pageIndex", "rects"])),
                "scale": [
                    "type": "number",
                    "description": "Resolution of the replacement image in pixels per point.",
                    "minimum": .double(scaleRange.lowerBound), "maximum": .double(scaleRange.upperBound),
                    "default": .double(defaultScale),
                ],
            ], required: ["redactions"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let removePassword = Tool(
        name: removePasswordName, title: "Remove a PDF's password",
        description: "Writes an unencrypted copy of a password-protected PDF.",
        inputSchema: object(
            properties: [
                "path": string("Locked PDF. \(pathHelp)"),
                "password": string("The document's password."), "outputURL": string(outputHelp),
                "expected_name": expectedName,
            ], required: ["path", "password", "outputURL", "expected_name"]),
        annotations: writes, effect: .create, on: "PDF document")
}
