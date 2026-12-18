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

    static func string(_ description: String) -> Value {
        ["type": "string", "description": .string(description)]
    }

    static func boolean(_ description: String) -> Value {
        ["type": "boolean", "description": .string(description)]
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

    static func array(
        _ description: String, items: Value, maxItems: Int = maximumItems
    ) -> Value {
        [
            "type": "array", "description": .string("\(description) At most \(maxItems) entries."),
            "items": items, "maxItems": .int(maxItems),
        ]
    }

    static func choice(_ description: String, values: [String]) -> Value {
        [
            "type": "string", "description": .string(description),
            "enum": .array(values.map { .string($0) }),
        ]
    }

    static func free(_ description: String) -> Value {
        ["type": "object", "description": .string(description)]
    }

    static let rectHelp = "{x, y, width, height} in page space: points, origin at the bottom left of the page."
    static let pointHelp = "{x, y} in page space: points, origin at the bottom left of the page."

    static let pathHelp = """
        Absolute path of a PDF inside ~/Desktop, ~/Documents, ~/Downloads or ~/Code, or one \
        starting with ~, such as ~/Documents/invoice.pdf.
        """

    static let outputHelp = """
        File path (not a web address) of the new PDF this call writes, inside ~/Downloads, the \
        only folder this server can create files in, such as ~/Downloads/invoice-edited.pdf. Nothing \
        may exist there yet, and it cannot be a PDF this call reads.
        """

    static let passwordHelp = "The document's password, if it has one. Omit for an unprotected PDF."

    static func limit(_ things: String, range: ClosedRange<Int>, default fallback: Int, order: String)
        -> Value
    {
        integer(
            "How many \(things) to return, \(range.lowerBound)–\(range.upperBound). Ordered \(order).",
            range: range, default: fallback)
    }

    static func offset(_ things: String) -> Value {
        integer("How many \(things) to skip, to reach the next page of them.", range: offsetRange, default: 0)
    }

    static let pageIndexHelp = "Index of the page counted from 0, as PDFKit does: 0 is the first page, 2 the third."

    static func pageIndex(_ extra: String = "") -> Value {
        integer("\(pageIndexHelp) \(extra)", range: pageIndexRange)
    }

    static let readOnly = Tool.Annotations(
        readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)
    static let writes = Tool.Annotations(
        readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false)

    static func writing(
        _ base: [String: Value], required: [String] = [], passwordApplies: Bool = true
    ) -> Value {
        var properties = base
        properties["path"] = string("PDF to take the edited copy from; it is never changed, and the result is a new file at outputURL. \(pathHelp)")
        properties["outputURL"] = string(outputHelp)
        if passwordApplies { properties["password"] = string(passwordHelp) }
        return object(properties: properties, required: ["path", "outputURL"] + required)
    }

    static let zeroBasedNote = """
        Pages are numbered from 0, as PDFKit does: pageIndex 0 is the first page and 2 the third.
        """

    static let authorNote = """
        An annotation added without a userName gets an empty one, because PDFKit would otherwise \
        write the full name of the macOS account as its author.
        """

    static let receiptText = """
        Returns the outputURL and the page count of the file written, read back from disk, \
        and what the call changed.
        """

    static let status = Tool(
        name: statusName, title: "PDF folders and permissions",
        description: """
            Reports the folders this server reads, the one it creates files in, and the program's \
            path. It opens no folder and reads no file, so it shows no macOS permission dialog and \
            cannot tell whether macOS lets the server into a folder.

            Returns a header naming ~/Desktop, ~/Documents, ~/Downloads and ~/Code (read) and \
            ~/Downloads (new files), the program's path and its process ID, then one row per \
            folder with its path, its access (read only, or read and create new files) and whether \
            macOS asks for permission, then the steps in System Settings to grant a refused folder.
            """,
        inputSchema: object(properties: [:]),
        annotations: readOnly, effect: .read, on: "folder")

    static let getDocument = Tool(
        name: getDocumentName, title: "Get a PDF document's properties",
        description: """
            Reads PDFDocument properties of one PDF. A locked PDF is reported as locked, with no \
            further properties, instead of refused.

            Returns majorVersion, minorVersion, isEncrypted, isLocked, permissionsStatus (none, \
            user or owner), accessPermissions (the granted PDFAccessPermissions names), the \
            allowsPrinting, allowsCopying, allowsDocumentChanges, allowsDocumentAssembly, \
            allowsContentAccessibility, allowsCommenting and allowsFormFieldEntry flags, \
            pageCount, outlineChildren and documentAttributes (title, author, subject, creator, \
            producer, creationDate, modificationDate, keywords). Attribute values are cut at \
            \(attributeWidth) characters; with attribute, that one attribute is returned whole, in \
            a window of character_offset and max_characters, and a locked PDF is refused.
            """,
        inputSchema: object(
            properties: [
                "path": string("PDF to read. \(pathHelp)"), "password": string(passwordHelp),
                "attribute": choice(
                    "Return only this document attribute, whole. keywords is read as its entries joined with a comma and a space.",
                    values: Names.documentAttributes.map(\.name)),
                "character_offset": integer(
                    "With attribute: how many characters of its value to skip.", range: offsetRange, default: 0),
                "max_characters": integer(
                    "With attribute: the most characters of its value to return.", range: maxCharactersRange,
                    default: defaultMaxCharacters),
            ],
            required: ["path"]),
        annotations: readOnly, effect: .read, on: "PDF document")

    static let listPages = Tool(
        name: listPagesName, title: "List a PDF's pages",
        description: """
            Lists the PDFPage properties of the pages of one PDF.

            Returns \(defaultPageLimit) pages to a page, in page order, each with pageIndex, \
            label, rotation, numberOfCharacters, annotationCount and the mediaBox, cropBox, \
            bleedBox, trimBox and artBox rectangles, and how many pages exist. offset counts \
            pages from 0, so offset=100 starts at pageIndex 100. label is cut at \
            \(shortFieldWidth) characters; with pageIndex, that one page is returned and its label \
            is read whole, in a window of character_offset and max_characters.

            \(zeroBasedNote)

            Refuses a locked PDF unless the correct password is given.
            """,
        inputSchema: object(
            properties: [
                "path": string("PDF to read. \(pathHelp)"), "password": string(passwordHelp),
                "limit": limit("pages", range: pageLimitRange, default: defaultPageLimit, order: "by page index"),
                "offset": offset("pages"),
                "pageIndex": pageIndex("Return only this page, with its label whole. Not with limit or offset."),
                "character_offset": integer(
                    "With pageIndex: how many characters of the label to skip.", range: offsetRange, default: 0),
                "max_characters": integer(
                    "With pageIndex: the most characters of the label to return.", range: maxCharactersRange,
                    default: defaultMaxCharacters),
            ], required: ["path"]),
        annotations: readOnly, effect: .read, on: "PDF document")

    static let getText = Tool(
        name: getTextName, title: "Get the text of a PDF",
        description: """
            Reads text through PDFPage and PDFSelection. Without pageIndex it reads the \
            string of the pages from firstPageIndex to lastPageIndex. With pageIndex it \
            selects text on that page by exactly one of: rect (PDFPage.selection(for: rect)), \
            range ({location, length} in the page's characters), point with granularity word or \
            line (selectionForWord, selectionForLine), or point with endPoint \
            (selection(from:to:)).

            Returns for a page read: one block per page headed by its pageIndex, in a window of \
            \(defaultMaxCharacters) characters. For a selection: pageIndex, string, bounds, and \
            with byLine=true the lines (selectionsByLine) each with its string and bounds, \
            \(defaultLineLimit) to a page. A document with no text layer, such as a scan, returns no \
            text and says so; this tool does not recognise text in images.

            Refuses a locked PDF unless the correct password is given.

            \(zeroBasedNote)
            """,
        inputSchema: object(
            properties: [
                "path": string("PDF to read. \(pathHelp)"), "password": string(passwordHelp),
                "firstPageIndex": pageIndex("First page to read. Default 0."),
                "lastPageIndex": pageIndex("Last page to read, included. Default: the last page."),
                "pageIndex": pageIndex("Select text on this page instead of reading whole pages."),
                "rect": free("Select the text inside this rectangle. \(rectHelp)"),
                "range": free("Select a range of characters of the page: {location, length}."),
                "point": free("\(pointHelp) With endPoint, the start of the selection; otherwise needs granularity. A point that is not on text selects nothing, so take one inside a line's bounds."),
                "endPoint": free("\(pointHelp) End of the selection that starts at point."),
                "granularity": choice("What to select around point.", values: ["word", "line"]),
                "byLine": boolean("Also return the selection's lines with their bounds. Default false."),
                "limit": limit("lines", range: lineLimitRange, default: defaultLineLimit, order: "as the selection reads"),
                "offset": offset("lines"),
                "character_offset": integer(
                    "How many characters of the text to skip.", range: offsetRange, default: 0),
                "max_characters": integer(
                    "The most characters of text to return.", range: maxCharactersRange,
                    default: defaultMaxCharacters),
            ], required: ["path"]),
        annotations: readOnly, effect: .read, on: "PDF document")

    static let findString = Tool(
        name: findStringName, title: "Find text in a PDF",
        description: """
            Searches one PDF with PDFDocument.findString and the options given, and looks up \
            the outline item of each hit.

            Returns how many hits exist and \(defaultHitLimit) to a page, in the order PDFKit \
            returns them, each with pageIndex, range {location, length}, string, bounds, lines \
            (the bounds of each line the hit covers), outlineLabel (cut at \(outlineLabelWidth) \
            characters) and outlineIndexPath, with which pdf_list_outline reads the label whole. \
            firstPageIndex and lastPageIndex keep the hits on those pages and stop PDFKit's \
            search past them where it can. No hits does not prove the text is absent: text inside \
            images is not searched.

            \(zeroBasedNote)

            Refuses a locked PDF unless the correct password is given.
            """,
        inputSchema: object(
            properties: [
                "path": string("PDF to search. \(pathHelp)"), "password": string(passwordHelp),
                "query": string("Text to find, at most \(longestQuery) characters."),
                "options": array(
                    "NSString.CompareOptions to search with: caseInsensitive, literal, backwards, diacriticInsensitive. None given means an exact, case-sensitive search.",
                    items: choice("A compare option.", values: Names.findOptions.map(\.name)),
                    maxItems: Names.findOptions.count),
                "firstPageIndex": pageIndex("First page to search. Default 0."),
                "lastPageIndex": pageIndex("Last page to search, included. Default: the last page."),
                "limit": limit("hits", range: hitLimitRange, default: defaultHitLimit, order: "as PDFKit returns them"),
                "offset": offset("hits"),
            ], required: ["path", "query"]),
        annotations: readOnly, effect: .read, on: "PDF document")

    static let outlineIndexPath = array(
        "Position of an outline entry as the indexes of its ancestors from the top, ending with its own index; [] is the root, which holds the top-level entries.",
        items: integer("Index within the parent.", range: annotationIndexRange),
        maxItems: maximumOutlineDepth)

    static let destinationHelp =
        "{pageIndex (counted from 0: 0 is the first page), point: {x, y}, zoom?}: a PDFDestination. zoom is a positive factor; omit it to leave it unspecified."
    static let actionHelp = """
        A PDFAction: {type: GoTo, destination} | {type: URL, URL} | {type: Named, name: \
        \(Names.namedActions.map(\.name).joined(separator: "/"))} | {type: ResetForm, fields?, \
        fieldsIncludedAreCleared?}. A RemoteGoTo action is listed when a file has one, but not \
        written: PDFKit drops its file and page.
        """

    static let listOutline = Tool(
        name: listOutlineName, title: "List a PDF's outline",
        description: """
            Walks the PDFOutline tree of one PDF depth first, down to \(maximumOutlineDepth) levels.

            Returns \(defaultOutlineLimit) entries to a page, each with indexPath, label (cut at \
            \(outlineLabelWidth) characters), isOpen, numberOfChildren, destination (pageIndex, \
            point, zoom; null where unspecified) and action, and how many entries exist. With \
            indexPath, only that entry is returned and its label and action URL are read whole, in \
            a window of character_offset and max_characters.

            \(zeroBasedNote)

            Refuses a locked PDF unless the correct password is given.
            """,
        inputSchema: object(
            properties: [
                "path": string("PDF to read. \(pathHelp)"), "password": string(passwordHelp),
                "limit": limit("entries", range: outlineLimitRange, default: defaultOutlineLimit, order: "depth first, in document order"),
                "offset": offset("entries"),
                "indexPath": array(
                    "Return only the entry at this position, whole: the indexes of its ancestors from the top, ending with its own index, as an entry's indexPath shows it. Not with limit or offset.",
                    items: integer("Index within the parent.", range: annotationIndexRange),
                    maxItems: maximumOutlineDepth),
                "character_offset": integer(
                    "With indexPath: how many characters of the label and the action URL to skip.", range: offsetRange, default: 0),
                "max_characters": integer(
                    "With indexPath: the most characters of the label and of the action URL to return.", range: maxCharactersRange,
                    default: defaultMaxCharacters),
            ], required: ["path"]),
        annotations: readOnly, effect: .read, on: "PDF document")

    static let insertOutline = Tool(
        name: insertOutlineName, title: "Insert PDF outline entries",
        description: """
            Inserts PDFOutline entries, in the order given, and writes a new PDF. PDFKit \
            writes outline edits only for a document built from its pages, so the new file is \
            built that way: pages, their annotations and the document attributes carry over.

            \(zeroBasedNote)

            \(receiptText)
            """,
        inputSchema: writing(
            [
                "items": array(
                    "Entries to insert, each {parent, index?, label, isOpen?, destination? | action?}. parent is the indexPath of the entry to insert under ([] for the top level); index is the position among its children (default: last).",
                    items: free("One entry to insert."))
            ], required: ["items"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let updateOutline = Tool(
        name: updateOutlineName, title: "Update PDF outline entries",
        description: """
            Changes PDFOutline entries in place, in the order given, and writes a new PDF built \
            from the pages of the source (PDFKit writes outline edits only that way). Only the \
            properties given change.

            \(zeroBasedNote)

            \(receiptText)
            """,
        inputSchema: writing(
            [
                "items": array(
                    "Changes, each {indexPath, label?, isOpen?, destination? | action?}.",
                    items: free("One change."))
            ], required: ["items"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let removeOutline = Tool(
        name: removeOutlineName, title: "Remove PDF outline entries",
        description: """
            Removes PDFOutline entries and their children, and writes a new PDF built from the \
            pages of the source (PDFKit writes outline edits only that way). The source stays as it was.

            \(receiptText)
            """,
        inputSchema: writing(
            [
                "indexPaths": array(
                    "Entries to remove, as indexPaths of the current outline.", items: outlineIndexPath)
            ], required: ["indexPaths"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let annotationTypeNames = Names.annotationTypes.map(\.name)

    static let propertiesHelp = """
        PDFAnnotation properties by their Apple names. All types: bounds, contents, userName, \
        modificationDate (ISO 8601), color, border {style \
        (\(Names.borderStyles.map(\.name).joined(separator: "/"))), lineWidth, dashPattern}, \
        shouldDisplay, shouldPrint. Text: iconType (\(Names.iconTypes.map(\.name).joined(separator: "/"))), \
        isOpen. Link: destination, URL, action. FreeText: font {name, size}, fontColor, alignment \
        (\(Names.alignments.map(\.name).joined(separator: "/"))). Line: startPoint, endPoint, \
        startLineStyle, endLineStyle (\(Names.lineStyles.map(\.name).joined(separator: "/"))). \
        Square, Circle: interiorColor. Highlight, Underline, StrikeOut: quadrilateralPoints, \
        markupType. Ink: paths (lists of points). Stamp: stampName. Popup: isOpen. Widget: \
        widgetFieldType (\(Names.widgetFieldTypes.map(\.name).joined(separator: "/"))), \
        widgetControlType (\(Names.widgetControlTypes.map(\.name).joined(separator: "/"))), \
        fieldName, caption, backgroundColor, widgetStringValue, widgetDefaultStringValue, \
        isMultiline, maximumLength, hasComb, isReadOnly, isListChoice, choices, values, \
        buttonWidgetState (\(Names.cellStates.map(\.name).joined(separator: "/"))), \
        allowsToggleToOff, radiosInUnison, font, fontColor, alignment, action. Colors are \
        "#RRGGBB" or "#RRGGBBAA". Points in startPoint, endPoint, quadrilateralPoints (four per \
        quadrilateral, in Z order) and paths are relative to the origin of bounds. action: \
        \(actionHelp) destination: \(destinationHelp)
        """

    static let listAnnotations = Tool(
        name: listAnnotationsName, title: "List a PDF's annotations",
        description: """
            Lists the PDFAnnotation objects of one PDF, form widgets included, by page and then \
            by index on the page. A sticky note and its popup are separate entries.

            Returns \(defaultAnnotationLimit) annotations to a page, each with pageIndex, index, \
            type, bounds, contents (cut at \(annotationContentsWidth) characters), userName, \
            modificationDate, color, border, shouldDisplay, shouldPrint, hasAppearanceStream, \
            hasPopup, keys (the PDF dictionary keys it holds), and the properties of its type \
            (names as in pdf_add_annotation). With keys, keyValues holds the dictionary value of \
            each key named. With pageIndex and index together, contents, userName, URL and a widget's \
            fieldName, caption, widgetStringValue and widgetDefaultStringValue are read through a \
            window of character_offset and max_characters instead of being cut. firstPageIndex and \
            lastPageIndex list only the annotations of those pages.

            \(zeroBasedNote)

            Refuses a locked PDF unless the correct password is given.
            """,
        inputSchema: object(
            properties: [
                "path": string("PDF to read. \(pathHelp)"), "password": string(passwordHelp),
                "pageIndex": pageIndex("Only the annotations of this page."),
                "firstPageIndex": pageIndex("First page to list. Default 0. Not with pageIndex."),
                "lastPageIndex": pageIndex("Last page to list, included. Default: the last page. Not with pageIndex."),
                "index": integer("With pageIndex: only the annotation at this position on the page.", range: annotationIndexRange),
                "type": choice("Only annotations of this type.", values: annotationTypeNames),
                "keys": array(
                    "PDF dictionary keys (such as /A or /QuadPoints) whose values to include. A value larger than \(keyValuesWidth) characters is left out of a listing and read with pageIndex and index.",
                    items: string("A key starting with a slash."), maxItems: maximumKeys),
                "limit": limit("annotations", range: annotationLimitRange, default: defaultAnnotationLimit, order: "by page, then by index on the page"),
                "offset": offset("annotations"),
                "character_offset": integer("With pageIndex and index: characters of contents to skip.", range: offsetRange, default: 0),
                "max_characters": integer("With pageIndex and index: the most characters of contents to return.", range: maxCharactersRange, default: defaultMaxCharacters),
            ], required: ["path"]),
        annotations: readOnly, effect: .read, on: "PDF document")

    static let addAnnotation = Tool(
        name: addAnnotationName, title: "Add annotations to a PDF",
        description: """
            Adds PDFAnnotation objects, in the order given, with PDFAnnotation(bounds:forType:withProperties:) \
            and writes a new PDF. All thirteen subtypes PDFKit supports can be added: \
            \(annotationTypeNames.joined(separator: ", ")). A Widget of the Signature field type only draws an empty field: \
            it signs nothing, and no tool of this server makes a cryptographic signature.

            \(authorNote)

            \(receiptText) It lists each added annotation's pageIndex, index and type.

            \(zeroBasedNote)
            """,
        inputSchema: writing(
            [
                "annotations": array(
                    "Annotations to add, each {pageIndex (counted from 0: 0 is the first page), type, bounds, properties?, keyValues?}. bounds is \(rectHelp) keyValues is {key: value} for PDF dictionary keys with no property, such as /QuadPoints.",
                    items: free("One annotation. properties: \(propertiesHelp)"))
            ], required: ["annotations"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let updateAnnotation = Tool(
        name: updateAnnotationName, title: "Update annotations of a PDF",
        description: """
            Changes PDFAnnotation objects in place, in the order given, and writes a new PDF. \
            Only the properties given change; null clears an optional one. Setting a widget's \
            widgetStringValue fills in the form field. PDFKit writes an appearance stream for every \
            annotation it saves, so a visual property such as color may show no change in a PDF that \
            was saved before.

            \(receiptText)

            \(zeroBasedNote)
            """,
        inputSchema: writing(
            [
                "updates": array(
                    "Changes, each {pageIndex (counted from 0: 0 is the first page), index, properties?, keyValues?, removeKeys?} with index as pdf_list_annotations shows it. keyValues is {key: value}; removeKeys lists PDF dictionary keys to remove.",
                    items: free("One change. properties: \(propertiesHelp)"))
            ], required: ["updates"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let removeAnnotation = Tool(
        name: removeAnnotationName, title: "Remove annotations from a PDF",
        description: """
            Removes PDFAnnotation objects from their pages and writes a new PDF. A sticky note \
            and its popup are two annotations: remove both.

            \(receiptText)

            \(zeroBasedNote)
            """,
        inputSchema: writing(
            [
                "annotations": array(
                    "Annotations to remove, each {pageIndex (counted from 0: 0 is the first page), index} as pdf_list_annotations shows them, all read before any is removed.",
                    items: free("One annotation to remove."))
            ], required: ["annotations"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let insertPages = Tool(
        name: insertPagesName, title: "Insert pages into a PDF",
        description: """
            Inserts copies of pages of other PDFs, or blank PDFPage objects, into the PDF at \
            path, and writes a new PDF. The sources are never changed.

            \(receiptText)

            \(zeroBasedNote)
            """,
        inputSchema: writing(
            [
                "at": integer("Position in the PDF where the pages go, counted from 0 as PDFKit does: 0 puts them first, 2 after the second page. Default: after the last page.", range: pageIndexRange),
                "insertions": array(
                    "Inserted in order: {path, password?, pageIndexes? (counted from 0: 0 is the first page)} copies those pages of another PDF (all of its pages when pageIndexes is omitted); {blank: true, width?, height?} inserts an empty page of that size in points.",
                    items: free("One insertion.")),
            ], required: ["insertions"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let insertImages = Tool(
        name: insertImagesName, title: "Insert images into a PDF as pages",
        description: """
            Makes a PDFPage from each image with PDFPage(image:options:) and inserts it, and \
            writes a new PDF. Without path it starts a new PDF made of the images alone.

            \(receiptText)

            \(zeroBasedNote)
            """,
        inputSchema: object(
            properties: [
                "path": string("PDF to add the pages to; it is never changed. Omit to start a new PDF. \(pathHelp)"),
                "password": string(passwordHelp), "outputURL": string(outputHelp),
                "at": integer("Position where the pages go, counted from 0 as PDFKit does: 0 puts them first, 2 after the second page. Default: after the last page.", range: pageIndexRange),
                "images": array(
                    "Images in page order, each {path, mediaBox?, rotation?, upscaleIfSmaller?, compressionQuality?}: path is a readable image file, mediaBox is \(rectHelp) rotation is 0, 90, 180 or 270, compressionQuality is from 0 to 1.",
                    items: free("One image.")),
            ], required: ["outputURL", "images"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let removePages = Tool(
        name: removePagesName, title: "Remove pages from a PDF",
        description: """
            Removes pages with PDFDocument.removePage(at:) and writes a new PDF.

            \(receiptText)

            Refuses to remove every page.

            \(zeroBasedNote)
            """,
        inputSchema: writing(
            [
                "pageIndexes": array(
                    "Pages to remove, by pageIndex in the source, counted from 0: 0 is the first page.", items: integer("A pageIndex, counted from 0: 0 is the first page, 2 the third.", range: pageIndexRange),
                    maxItems: maximumPageIndexes)
            ], required: ["pageIndexes"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let exchangePages = Tool(
        name: exchangePagesName, title: "Exchange pages of a PDF",
        description: """
            Swaps pairs of pages with PDFDocument.exchangePage(at:withPageAt:), in the order \
            given, and writes a new PDF.

            \(receiptText)

            \(zeroBasedNote)
            """,
        inputSchema: writing(
            [
                "exchanges": array(
                    "Pairs {pageIndexA, pageIndexB}, each counted from 0 (0 is the first page) and applied to the result of the one before.",
                    items: free("One pair."))
            ], required: ["exchanges"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let updatePage = Tool(
        name: updatePageName, title: "Update pages of a PDF",
        description: """
            Sets PDFPage.rotation (turning the page clockwise by 0, 90, 180 or 270 degrees, so \
            this is how a page is rotated) and the bounds of a display box (setBounds(_:for:)) and writes \
            a new PDF.

            \(receiptText)

            \(zeroBasedNote)
            """,
        inputSchema: writing(
            [
                "updates": array(
                    "Changes, each {pageIndex (counted from 0: 0 is the first page), rotation?, box?, bounds?}: rotation is 0, 90, 180 or 270 clockwise; box is one of \(Names.displayBoxes.map(\.name).joined(separator: ", ")) and goes with bounds, \(rectHelp)",
                    items: free("One change."))
            ], required: ["updates"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let setDocumentAttributes = Tool(
        name: setDocumentAttributesName, title: "Set a PDF's document attributes",
        description: """
            Sets PDFDocument.documentAttributes and writes a new PDF. Attributes not named are \
            kept; null removes one.

            \(receiptText)
            """,
        inputSchema: writing(
            [
                "attributes": free(
                    "Any of title, author, subject, creator, producer, keywords (a list of text), creationDate and modificationDate (ISO 8601). null clears one.")
            ], required: ["attributes"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let write = Tool(
        name: writeName, title: "Write a PDF with options",
        description: """
            Writes a copy of the PDF with PDFDocument.write(to:withOptions:). The options encrypt it \
            (an owner password is required, with an optional user password to open it and the \
            permissions the document grants) or burn annotations into the page content. With no \
            option it writes a plain copy; writing an encrypted source keeps its encryption.

            \(receiptText)
            """,
        inputSchema: writing(
            [
                "ownerPassword": string("Owner password: encrypts the file. Required with userPassword or accessPermissions."),
                "userPassword": string("Password needed to open the file."),
                "accessPermissions": array(
                    "PDFAccessPermissions the file grants; [] grants none. Omitted: everything.",
                    items: choice("A permission.", values: Names.accessPermissions.map(\.name)),
                    maxItems: Names.accessPermissions.count),
                "burnInAnnotations": boolean("Render annotations into the page content and drop them as annotations. Irreversible in the written file."),
            ]),
        annotations: writes, effect: .create, on: "PDF document")

    static let renderPages = Tool(
        name: renderPagesName, title: "Render PDF pages to PNG files",
        description: """
            Draws pages with PDFPage.draw(with:to:) onto a white bitmap, scaled from 72 dots per \
            inch, and writes each as a PNG file in outputFolder, which is created when it does \
            not exist. Existing files are never replaced: a taken name gets a number.

            Returns the path, pixel size and pageIndex of each file written, and how many pages \
            were asked for. A call stops after the page in progress once it has run \(Int(renderTimeout.components.seconds)) seconds.

            \(zeroBasedNote)
            """,
        inputSchema: object(
            properties: [
                "path": string("PDF to render; it is never changed. \(pathHelp)"),
                "password": string(passwordHelp),
                "outputFolder": string("Folder for the PNG files, inside ~/Downloads, such as ~/Downloads/invoice-pages. It is created when it does not exist."),
                "pageIndexes": array(
                    "Pages to render by pageIndex, counted from 0 (0 is the first page), in order. Default: all pages, the first \(maximumRenderedPages) when there are more.",
                    items: integer("A pageIndex, counted from 0: 0 is the first page, 2 the third.", range: pageIndexRange), maxItems: maximumRenderedPages),
                "box": choice("Display box to draw. Default cropBox.", values: Names.displayBoxes.map(\.name)),
                "scale": [
                    "type": "number",
                    "description": .string(
                        "Pixels per point, from \(scaleRange.lowerBound) to \(scaleRange.upperBound); outside that it is moved to the nearest end. \(defaultScale) is \(defaultDotsPerInch) dots per inch. A page that would exceed \(maximumPixelsPerSide) pixels on a side is refused."),
                    "minimum": .double(scaleRange.lowerBound), "maximum": .double(scaleRange.upperBound),
                    "default": .double(defaultScale),
                ],
                "displaysAnnotations": boolean("Draw annotations. Default true."),
                "namePrefix": string("Start of each file name. Default: the PDF's name."),
            ], required: ["path", "outputFolder"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let redactPages = Tool(
        name: redactPagesName, title: "Redact PDF pages",
        description: """
            Paints opaque black rectangles on pages and then replaces each listed page, whole, \
            with an image of it, and writes a new PDF. PDFKit's own redaction markup cannot be \
            applied, and painting a box alone leaves the text underneath, so this is the \
            server's own rasterisation: every listed page loses all its text, annotations, form \
            fields and images, not only what is under the boxes.

            The file is built from the pages, so nothing else of the source goes with it: no \
            metadata stream, form tree, named destination or earlier revision. Every word read \
            under a rectangle is also replaced by \(Engine.redactionMark) wherever it occurs in \
            an outline label or a document attribute (title, subject, keywords...); a word of \
            fewer than \(Engine.shortestWordMatchedInside) characters only where it stands alone. \
            Other pages keep everything, the same words included. A PDF with a password is \
            refused: make an unprotected copy with pdf_remove_password first, and encrypt the \
            result with pdf_write. \(zeroBasedNote)

            \(receiptText) It lists redactedPageIndexes, the scrubbedAttributes and the \
            number of scrubbedOutlineEntries.
            """,
        inputSchema: writing(
            [
                "redactions": array(
                    "Pages to redact, each {pageIndex, rects} with pageIndex counted from 0 (0 is the first page) and rects a list of \(rectHelp)",
                    items: free("One page.")),
                "scale": [
                    "type": "number",
                    "description": .string(
                        "Resolution of the replacement image in pixels per point, from \(scaleRange.lowerBound) to \(scaleRange.upperBound); outside that it is moved to the nearest end. \(defaultScale) is \(defaultDotsPerInch) dots per inch."),
                    "minimum": .double(scaleRange.lowerBound), "maximum": .double(scaleRange.upperBound),
                    "default": .double(defaultScale),
                ],
            ], required: ["redactions"]),
        annotations: writes, effect: .create, on: "PDF document")

    static let removePassword = Tool(
        name: removePasswordName, title: "Remove a PDF's password",
        description: """
            Opens a PDF with its password and writes an unencrypted copy built from its pages. \
            PDFKit keeps the encryption of a document it unlocked when it writes it, so the copy \
            is built page by page: pages, annotations, outline and document attributes carry over.

            \(receiptText)

            Refuses a wrong password.
            """,
        inputSchema: object(
            properties: [
                "path": string("Locked PDF; it is never changed. \(pathHelp)"),
                "password": string("The document's password."), "outputURL": string(outputHelp),
            ], required: ["path", "password", "outputURL"]),
        annotations: writes, effect: .create, on: "PDF document")
}
