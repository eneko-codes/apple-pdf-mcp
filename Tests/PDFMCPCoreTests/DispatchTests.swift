import Foundation
import Testing

@testable import PDFMCPCore

/// Records what it was called with and hands back synthetic content, so a test can assert
/// what `PDFTools.handle` actually asked the store for — the argument parsing and routing
/// in `Dispatch.swift` — without touching a real file. `@unchecked Sendable` because the
/// tests that use it are strictly sequential; nothing here is ever called concurrently.
final class RecordingStore: PDFStore, @unchecked Sendable {
    var lastReadPassword: String?
    var lastPageRange: PageRange?
    var lastSearchQuery: String?
    var lastCaseSensitive: Bool?
    var lastAccentSensitive: Bool?
    var lastPassword: String?
    var lastSearchWindow: Range<Int>?
    /// The form `listFormFields` reports, which `pdf_fill_form` checks names against.
    var formFields = [
        PDFFormField(
            page: 1, index: 0, name: "full_name", kind: "text", value: nil, isReadOnly: false),
        PDFFormField(
            page: 1, index: 1, name: "agree", kind: "button", value: "Off", isReadOnly: false),
        PDFFormField(
            page: 2, index: 0, name: "signature", kind: "signature", value: nil, isReadOnly: false),
    ]
    var searchTotal = 1
    /// What `readPDF` hands back, when a test needs a document other than the default.
    var content = PDFContent(
        pageCount: 2, pages: [PDFContent.Page(number: 1, text: "hello")], outline: [],
        metadata: [], isEncrypted: false)
    /// Thrown by every method that opens a document, as the real store throws a refusal.
    var refusal: ToolError?
    /// How many times a method that opens a document was reached.
    private(set) var opened = 0

    private func refuse() throws {
        opened += 1
        if let refusal { throw refusal }
    }

    func canonicalise(_ path: String) throws -> CanonicalPath {
        CanonicalPath(path: path)
    }

    func probe(_ path: String) -> RootState { .reachable }

    func readPDF(
        _ path: ScopedPath, pages: PageRange?, password: String?, characterLimit: Int
    ) throws -> PDFContent {
        try refuse()
        lastPageRange = pages
        lastReadPassword = password
        return content
    }

    func searchPDF(
        _ path: ScopedPath, query: String, caseSensitive: Bool, accentSensitive: Bool,
        password: String?, window: Range<Int>
    ) throws -> PDFSearchPage {
        try refuse()
        lastSearchQuery = query
        lastCaseSensitive = caseSensitive
        lastAccentSensitive = accentSensitive
        lastPassword = password
        lastSearchWindow = window
        return PDFSearchPage(
            total: searchTotal,
            matches: window.clamped(to: 0..<searchTotal).map {
                PDFSearchMatch(page: 3, text: "line \($0) containing \(query)")
            })
    }

    func listAnnotations(_ path: ScopedPath, password: String?) throws -> [PDFAnnotationEntry] {
        try refuse()
        lastPassword = password
        return [
            PDFAnnotationEntry(
                page: 1, index: 0, type: "Highlight", contents: "worth remembering",
                author: "user", x: 10, y: 20, width: 100, height: 12)
        ]
    }

    func listFormFields(_ path: ScopedPath, password: String?) throws -> [PDFFormField] {
        try refuse()
        lastPassword = password
        return formFields
    }

    var lastMergeSources: [PDFMergeSource]?
    var lastMergeOutput: WriteScopedPath?
    var lastRotations: [PDFPageRotation]?
    var lastRotateOutput: WriteScopedPath?

    func mergePages(_ sources: [PDFMergeSource], to output: WriteScopedPath) throws -> Int {
        try refuse()
        lastMergeSources = sources
        lastMergeOutput = output
        return sources.reduce(0) { $0 + ($1.pages?.count ?? 1) }
    }

    func rotatePages(
        _ path: ScopedPath, rotations: [PDFPageRotation], to output: WriteScopedPath
    ) throws -> Int {
        try refuse()
        lastRotations = rotations
        lastRotateOutput = output
        return 5
    }

    var lastNewAnnotation: PDFNewAnnotation?
    var lastRemovedPage: Int?
    var lastRemovedIndex: Int?
    var lastHighlightQuery: String?
    var lastHighlightColor: String?

    func addAnnotation(
        _ annotation: PDFNewAnnotation, to path: ScopedPath, output: WriteScopedPath
    ) throws -> Int {
        try refuse()
        lastNewAnnotation = annotation
        return 2
    }

    func removeAnnotation(
        _ path: ScopedPath, page: Int, index: Int, to output: WriteScopedPath
    ) throws {
        try refuse()
        lastRemovedPage = page
        lastRemovedIndex = index
    }

    func highlightText(
        _ path: ScopedPath, query: String, caseSensitive: Bool, accentSensitive: Bool,
        color: String?, to output: WriteScopedPath
    ) throws -> Int {
        try refuse()
        lastHighlightQuery = query
        lastHighlightColor = color
        return 3
    }

    var lastFormValues: [String: String]?
    var lastFlatten: Bool?

    func fillForm(
        _ path: ScopedPath, values: [String: String], flatten: Bool, to output: WriteScopedPath
    ) throws -> Int {
        try refuse()
        lastFormValues = values
        lastFlatten = flatten
        return values.count
    }

    var lastUserPassword: String?
    var lastOwnerPassword: String?
    var lastPermissions: Set<PDFPermission>?
    var lastRemovePasswordArg: String?
    var lastMetadataUpdate: PDFMetadataUpdate?

    func setPassword(
        _ path: ScopedPath, userPassword: String?, ownerPassword: String,
        permissions: Set<PDFPermission>, to output: WriteScopedPath
    ) throws {
        try refuse()
        lastUserPassword = userPassword
        lastOwnerPassword = ownerPassword
        lastPermissions = permissions
    }

    func removePassword(_ path: ScopedPath, password: String, to output: WriteScopedPath) throws {
        try refuse()
        lastRemovePasswordArg = password
    }

    func setMetadata(
        _ path: ScopedPath, update: PDFMetadataUpdate, to output: WriteScopedPath
    ) throws {
        try refuse()
        lastMetadataUpdate = update
    }

    var lastRenderPage: Int?
    var lastRenderScale: Double?
    var lastRedactionRegions: [PDFRedactionRegion]?
    var lastRedactionScale: Double?

    func renderPage(
        _ path: ScopedPath, page: Int, scale: Double, to output: WriteScopedPath
    ) throws {
        try refuse()
        lastRenderPage = page
        lastRenderScale = scale
    }

    func redactPages(
        _ path: ScopedPath, regions: [PDFRedactionRegion], scale: Double, to output: WriteScopedPath
    ) throws -> Int {
        try refuse()
        lastRedactionRegions = regions
        lastRedactionScale = scale
        return regions.count
    }
}

/// End-to-end through `PDFTools.handle`, proving `Dispatch` routes each tool name to the
/// right handler, passes arguments through unmangled and refuses what each description
/// says it refuses.
@Suite("Dispatch")
struct DispatchTests {

    private func tools(_ store: RecordingStore) -> PDFTools {
        var configuration = Configuration()
        configuration.readRoots = ["/"]
        configuration.writeRoots = ["/"]
        return PDFTools(store: store, configuration: configuration)
    }

    private func call(_ name: String, _ arguments: [String: Value]) -> ToolCall {
        .init(name: name, arguments: arguments)
    }

    // MARK: Status

    @Test("pdf_status reports both the read and write scopes")
    func statusReportsBothScopes() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(call(ToolCatalog.statusName, [:]))
        #expect(result.isError == false)
        guard case .text(let text) = result.content.first else {
            Issue.record("expected text content")
            return
        }
        #expect(text.contains("1 read root(s), 1 write root(s)"))
        #expect(text.contains("Readable folders:"))
        #expect(text.contains("Writable folders:"))
    }

    @Test("pdf_status reports nothing configured when both scopes are empty")
    func statusReportsNothingConfigured() async throws {
        let store = RecordingStore()
        let empty = PDFTools(store: store, configuration: Configuration())
        let result = await empty.handle(call(ToolCatalog.statusName, [:]))
        #expect(result.isError == false)
        guard case .text(let text) = result.content.first else {
            Issue.record("expected text content")
            return
        }
        #expect(text.contains("NOTHING configured"))
    }

    @Test("pdf_read passes its password through to the store")
    func readPassesPassword() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(ToolCatalog.readName, ["path": .string("/x.pdf"), "password": .string("hunter2")]))
        #expect(result.isError == false)
        #expect(store.lastReadPassword == "hunter2")
    }

    @Test("pdf_read omits the password when none was given")
    func readOmitsPassword() async throws {
        let store = RecordingStore()
        _ = await tools(store).handle(call(ToolCatalog.readName, ["path": .string("/x.pdf")]))
        #expect(store.lastReadPassword == nil)
    }

    @Test("pdf_search passes query, case sensitivity and password through")
    func searchPassesArguments() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.searchName,
                [
                    "path": .string("/x.pdf"), "query": .string("confidential information"),
                    "case_sensitive": .bool(true), "password": .string("s3cret"),
                ]))
        #expect(result.isError == false)
        #expect(store.lastSearchQuery == "confidential information")
        #expect(store.lastCaseSensitive == true)
        #expect(store.lastPassword == "s3cret")
    }

    @Test("pdf_search defaults to case-insensitive")
    func searchDefaultsCaseInsensitive() async throws {
        let store = RecordingStore()
        _ = await tools(store).handle(
            call(ToolCatalog.searchName, ["path": .string("/x.pdf"), "query": .string("agreement")]))
        #expect(store.lastCaseSensitive == false)
    }

    /// Accent-insensitivity is the default because one document often spells a term two
    /// ways — "resume" in one section, "résumé" in another — and an accent-exact search
    /// then finds one set or the other, never both. A caller who wants the distinction has
    /// to ask for it.
    @Test("pdf_search is accent-insensitive by default and exact on request")
    func searchAccentSensitivity() async throws {
        let store = RecordingStore()
        _ = await tools(store).handle(
            call(ToolCatalog.searchName, ["path": .string("/x.pdf"), "query": .string("resume")]))
        #expect(store.lastAccentSensitive == false)

        _ = await tools(store).handle(
            call(
                ToolCatalog.searchName,
                [
                    "path": .string("/x.pdf"), "query": .string("resume"),
                    "accent_sensitive": .bool(true),
                ]))
        #expect(store.lastAccentSensitive == true)
    }

    @Test("pdf_search requires a query")
    func searchRequiresQuery() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(ToolCatalog.searchName, ["path": .string("/x.pdf")]))
        #expect(result.isError == true)
    }

    @Test("pdf_list_annotations renders what the store returns")
    func listAnnotationsRenders() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(ToolCatalog.listAnnotationsName, ["path": .string("/x.pdf")]))
        #expect(result.isError == false)
        guard case .text(let text) = result.content.first else {
            Issue.record("expected text content")
            return
        }
        #expect(text.contains("Highlight"))
        #expect(text.contains("worth remembering"))
    }

    @Test("pdf_list_form_fields renders what the store returns")
    func listFormFieldsRenders() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(ToolCatalog.listFormFieldsName, ["path": .string("/x.pdf")]))
        #expect(result.isError == false)
        guard case .text(let text) = result.content.first else {
            Issue.record("expected text content")
            return
        }
        #expect(text.contains("full_name"))
    }

    @Test("An unknown tool name is refused")
    func unknownToolIsRefused() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(call("pdf_frobnicate", [:]))
        #expect(result.isError == true)
    }

    // MARK: Page assembly

    @Test("pdf_merge_pages parses multiple sources, each with its own page list")
    func mergePagesParsesSources() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.mergePagesName,
                [
                    "sources": .array([
                        .object([
                            "path": .string("/a.pdf"),
                            "pages": .array([.int(2), .int(1)]),
                        ]),
                        .object(["path": .string("/b.pdf")]),
                    ]),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == false)
        #expect(store.lastMergeSources?.count == 2)
        #expect(store.lastMergeSources?[0].path.path == "/a.pdf")
        #expect(store.lastMergeSources?[0].pages == [2, 1])
        #expect(store.lastMergeSources?[1].pages == nil)
        #expect(store.lastMergeOutput?.path == "/out.pdf")
    }

    @Test("pdf_merge_pages requires at least one source")
    func mergePagesRequiresSources() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.mergePagesName,
                ["sources": .array([]), "output_path": .string("/out.pdf")]))
        #expect(result.isError == true)
    }

    @Test("pdf_merge_pages's output_path is refused outside the write scope")
    func mergePagesOutputOutsideWriteScopeIsRefused() async throws {
        let store = RecordingStore()
        var configuration = Configuration()
        configuration.readRoots = ["/"]
        configuration.writeRoots = ["/Users/user/Output"]
        let narrow = PDFTools(store: store, configuration: configuration)

        let result = await narrow.handle(
            call(
                ToolCatalog.mergePagesName,
                [
                    "sources": .array([.object(["path": .string("/a.pdf")])]),
                    "output_path": .string("/Users/user/Elsewhere/out.pdf"),
                ]))
        #expect(result.isError == true)
        #expect(store.lastMergeSources == nil)
    }

    @Test("pdf_rotate_pages parses page/degrees pairs")
    func rotatePagesParsesRotations() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.rotatePagesName,
                [
                    "path": .string("/a.pdf"),
                    "rotations": .array([
                        .object(["page": .int(1), "degrees": .int(90)]),
                        .object(["page": .int(3), "degrees": .int(-90)]),
                    ]),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == false)
        #expect(store.lastRotations == [PDFPageRotation(page: 1, degrees: 90), PDFPageRotation(page: 3, degrees: -90)])
        #expect(store.lastRotateOutput?.path == "/out.pdf")
    }

    @Test("pdf_rotate_pages requires at least one rotation")
    func rotatePagesRequiresRotations() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.rotatePagesName,
                [
                    "path": .string("/a.pdf"), "rotations": .array([]),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == true)
    }

    // MARK: Annotations

    @Test("pdf_add_annotation parses a whole-number rect sent as JSON integers")
    func addAnnotationParsesIntegerCoordinates() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.addAnnotationName,
                [
                    "path": .string("/a.pdf"), "page": .int(1), "kind": .string("highlight"),
                    "x": .int(10), "y": .int(20), "width": .int(100), "height": .int(12),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == false)
        #expect(store.lastNewAnnotation?.kind == .highlight)
        #expect(store.lastNewAnnotation?.x == 10)
        #expect(store.lastNewAnnotation?.y == 20)
        #expect(store.lastNewAnnotation?.width == 100)
        #expect(store.lastNewAnnotation?.height == 12)
    }

    @Test("pdf_add_annotation parses a fractional rect")
    func addAnnotationParsesFractionalCoordinates() async throws {
        let store = RecordingStore()
        _ = await tools(store).handle(
            call(
                ToolCatalog.addAnnotationName,
                [
                    "path": .string("/a.pdf"), "page": .int(1), "kind": .string("note"),
                    "x": .double(10.5), "y": .double(20.25), "width": .double(50.0),
                    "height": .double(20.0), "contents": .string("worth remembering"),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(store.lastNewAnnotation?.x == 10.5)
        #expect(store.lastNewAnnotation?.contents == "worth remembering")
    }

    @Test("pdf_add_annotation refuses an unrecognised kind")
    func addAnnotationRefusesUnknownKind() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.addAnnotationName,
                [
                    "path": .string("/a.pdf"), "page": .int(1), "kind": .string("sparkle"),
                    "x": .int(0), "y": .int(0), "width": .int(1), "height": .int(1),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == true)
        #expect(store.lastNewAnnotation == nil)
    }

    @Test("pdf_remove_annotation passes page and index through")
    func removeAnnotationPassesArguments() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.removeAnnotationName,
                [
                    "path": .string("/a.pdf"), "page": .int(2), "index": .int(1),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == false)
        #expect(store.lastRemovedPage == 2)
        #expect(store.lastRemovedIndex == 1)
    }

    @Test("pdf_highlight_text passes query and color through")
    func highlightTextPassesArguments() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.highlightTextName,
                [
                    "path": .string("/a.pdf"), "query": .string("confidential information"),
                    "color": .string("#FFCC00"), "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == false)
        #expect(store.lastHighlightQuery == "confidential information")
        #expect(store.lastHighlightColor == "#FFCC00")
    }

    // MARK: Forms

    @Test("pdf_fill_form passes the field map and flatten flag through")
    func fillFormPassesArguments() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.fillFormName,
                [
                    "path": .string("/a.pdf"),
                    "fields": .object(["full_name": .string("Alex Example"), "agree": .string("Yes")]),
                    "flatten": .bool(true), "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == false)
        #expect(store.lastFormValues == ["full_name": "Alex Example", "agree": "Yes"])
        #expect(store.lastFlatten == true)
        #expect(Self.text(result) == "Set 2 fields in /out.pdf, flattened.")
    }

    @Test("pdf_fill_form refuses, naming it, a field the form does not have, before writing")
    func fillFormRefusesAnUnknownName() async {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.fillFormName,
                [
                    "path": .string("/a.pdf"),
                    "fields": .object(["full_name": .string("Alex Example"), "fullname": .string("x")]),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError)
        #expect(Self.text(result).contains("no field named 'fullname' exists"))
        #expect(!Self.text(result).contains("'full_name'"))
        #expect(store.lastFormValues == nil, "nothing was written")
    }

    @Test("pdf_fill_form accepts a named signature field, which the store then skips")
    func fillFormAcceptsASignatureName() async {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.fillFormName,
                [
                    "path": .string("/a.pdf"), "fields": .object(["signature": .string("x")]),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == false)
        #expect(store.lastFormValues == ["signature": "x"])
    }

    @Test("pdf_read with an outline_query on a scan answers with the outline and a notice")
    func readOutlineQueryOnAScan() async {
        let store = RecordingStore()
        store.content = PDFContent(
            pageCount: 2, pages: [.init(number: 1, text: "")],
            outline: [.init(level: 0, title: "Cover", page: 1)], metadata: [], isEncrypted: false)
        let result = await tools(store).handle(
            call(ToolCatalog.readName, ["path": .string("/a.pdf"), "outline_query": .string("cover")]))
        #expect(result.isError == false)
        #expect(Self.text(result).hasPrefix(PDFTools.scanNotice(pageCount: 2)))
        #expect(Self.text(result).contains("Cover · p1"))
        #expect(store.lastPageRange == PageRange(first: 1, last: 1))
    }

    @Test("pdf_read on empty chosen pages of a PDF with text says so instead of calling it a scan")
    func readEmptyChosenPages() async {
        let store = RecordingStore()
        store.content = PDFContent(
            pageCount: 3, pages: [.init(number: 1, text: "")], outline: [], metadata: [],
            isEncrypted: false, documentHasText: true)
        let result = await tools(store).handle(
            call(ToolCatalog.readName, ["path": .string("/a.pdf"), "last_page": .int(1)]))
        #expect(result.isError == false)
        #expect(Self.text(result).hasPrefix(PDFTools.emptyPagesNotice))
        #expect(store.lastPageRange == PageRange(first: 1, last: 1))
    }

    @Test("pdf_fill_form defaults flatten to false")
    func fillFormDefaultsFlattenFalse() async throws {
        let store = RecordingStore()
        _ = await tools(store).handle(
            call(
                ToolCatalog.fillFormName,
                [
                    "path": .string("/a.pdf"), "fields": .object(["full_name": .string("Alex Example")]),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(store.lastFlatten == false)
    }

    @Test("pdf_fill_form requires a non-empty fields object")
    func fillFormRequiresFields() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.fillFormName,
                ["path": .string("/a.pdf"), "fields": .object([:]), "output_path": .string("/out.pdf")]
            ))
        #expect(result.isError == true)
    }

    @Test("pdf_fill_form refuses a non-string field value")
    func fillFormRefusesNonStringValue() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.fillFormName,
                [
                    "path": .string("/a.pdf"), "fields": .object(["age": .int(30)]),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == true)
    }

    // MARK: Security & metadata

    @Test("pdf_set_password defaults owner_password to user_password when omitted")
    func setPasswordDefaultsOwnerToUser() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.setPasswordName,
                [
                    "path": .string("/a.pdf"), "user_password": .string("open-me"),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == false)
        #expect(store.lastUserPassword == "open-me")
        #expect(store.lastOwnerPassword == "open-me")
        #expect(store.lastPermissions == Set(PDFPermission.allCases))
    }

    @Test("pdf_set_password keeps distinct user and owner passwords")
    func setPasswordKeepsDistinctPasswords() async throws {
        let store = RecordingStore()
        _ = await tools(store).handle(
            call(
                ToolCatalog.setPasswordName,
                [
                    "path": .string("/a.pdf"), "user_password": .string("open-me"),
                    "owner_password": .string("admin-only"), "output_path": .string("/out.pdf"),
                ]))
        #expect(store.lastUserPassword == "open-me")
        #expect(store.lastOwnerPassword == "admin-only")
    }

    @Test("pdf_set_password requires at least one password")
    func setPasswordRequiresAPassword() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(ToolCatalog.setPasswordName, ["path": .string("/a.pdf"), "output_path": .string("/out.pdf")])
        )
        #expect(result.isError == true)
        #expect(store.lastOwnerPassword == nil)
    }

    @Test("pdf_set_password's empty permissions list means deny everything, not the default")
    func setPasswordEmptyPermissionsMeansDenyAll() async throws {
        let store = RecordingStore()
        _ = await tools(store).handle(
            call(
                ToolCatalog.setPasswordName,
                [
                    "path": .string("/a.pdf"), "user_password": .string("open-me"),
                    "permissions": .array([]), "output_path": .string("/out.pdf"),
                ]))
        #expect(store.lastPermissions == [])
    }

    @Test("pdf_set_password refuses an unrecognised permission")
    func setPasswordRefusesUnknownPermission() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.setPasswordName,
                [
                    "path": .string("/a.pdf"), "user_password": .string("open-me"),
                    "permissions": .array([.string("nonsense")]),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == true)
    }

    @Test("pdf_remove_password passes the password through")
    func removePasswordPassesArgument() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.removePasswordName,
                [
                    "path": .string("/a.pdf"), "password": .string("open-me"),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == false)
        #expect(store.lastRemovePasswordArg == "open-me")
    }

    @Test("pdf_set_metadata only sets the fields given")
    func setMetadataOnlySetsGivenFields() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.setMetadataName,
                [
                    "path": .string("/a.pdf"), "title": .string("New Title"),
                    "keywords": .array([.string("a"), .string("b")]),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == false)
        #expect(store.lastMetadataUpdate?.title == "New Title")
        #expect(store.lastMetadataUpdate?.author == nil)
        #expect(store.lastMetadataUpdate?.subject == nil)
        #expect(store.lastMetadataUpdate?.keywords == ["a", "b"])
    }

    // MARK: Rendering & redaction

    @Test("pdf_render_page defaults scale to the stated default")
    func renderPageDefaultsScale() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.renderPageName,
                ["path": .string("/a.pdf"), "page": .int(3), "output_path": .string("/out.png")]))
        #expect(result.isError == false)
        #expect(store.lastRenderPage == 3)
        #expect(store.lastRenderScale == ToolCatalog.defaultScale)
    }

    @Test("pdf_render_page passes an explicit scale through")
    func renderPagePassesScale() async throws {
        let store = RecordingStore()
        _ = await tools(store).handle(
            call(
                ToolCatalog.renderPageName,
                [
                    "path": .string("/a.pdf"), "page": .int(1), "scale": .double(4.0),
                    "output_path": .string("/out.png"),
                ]))
        #expect(store.lastRenderScale == 4.0)
    }

    @Test("pdf_render_page renders at the lowest scale when asked for less, and says so")
    func renderPageMovesAScaleTooSmall() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.renderPageName,
                [
                    "path": .string("/a.pdf"), "page": .int(1), "scale": .double(0),
                    "output_path": .string("/out.png"),
                ]))
        #expect(result.isError == false)
        #expect(store.lastRenderScale == ToolCatalog.scaleRange.lowerBound)
    }

    @Test("pdf_redact_pages parses regions with multiple rects")
    func redactPagesParsesRegions() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.redactPagesName,
                [
                    "path": .string("/a.pdf"),
                    "regions": .array([
                        .object([
                            "page": .int(1),
                            "rects": .array([
                                .object([
                                    "x": .int(10), "y": .int(20), "width": .int(100),
                                    "height": .int(30),
                                ])
                            ]),
                        ])
                    ]),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == false)
        #expect(store.lastRedactionRegions?.count == 1)
        #expect(store.lastRedactionRegions?[0].page == 1)
        #expect(store.lastRedactionRegions?[0].rects == [
            PDFPageRect(x: 10, y: 20, width: 100, height: 30)
        ])
    }

    @Test("pdf_redact_pages requires at least one region")
    func redactPagesRequiresRegions() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.redactPagesName,
                ["path": .string("/a.pdf"), "regions": .array([]), "output_path": .string("/out.pdf")])
        )
        #expect(result.isError == true)
    }

    @Test("pdf_redact_pages requires at least one rect per region")
    func redactPagesRequiresRectsPerRegion() async throws {
        let store = RecordingStore()
        let result = await tools(store).handle(
            call(
                ToolCatalog.redactPagesName,
                [
                    "path": .string("/a.pdf"),
                    "regions": .array([.object(["page": .int(1), "rects": .array([])])]),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(result.isError == true)
    }

    // MARK: What every writing tool shares

    /// A valid call of each tool that writes, reading `/a.pdf` (and `/b.pdf` for a merge)
    /// and writing `output`.
    private static func writingCall(_ name: String, output: String) -> [String: Value] {
        let rect: Value = .object(["x": .int(1), "y": .int(2), "width": .int(3), "height": .int(4)])
        var arguments: [String: Value] = ["path": .string("/a.pdf"), "output_path": .string(output)]
        switch name {
        case ToolCatalog.mergePagesName:
            arguments["path"] = nil
            arguments["sources"] = .array([
                .object(["path": .string("/b.pdf")]), .object(["path": .string("/a.pdf")]),
            ])
        case ToolCatalog.rotatePagesName:
            arguments["rotations"] = .array([.object(["page": .int(1), "degrees": .int(90)])])
        case ToolCatalog.addAnnotationName:
            arguments.merge(
                ["page": .int(1), "kind": .string("square"), "x": .int(1), "y": .int(2),
                 "width": .int(3), "height": .int(4)]) { $1 }
        case ToolCatalog.removeAnnotationName:
            arguments.merge(["page": .int(1), "index": .int(0)]) { $1 }
        case ToolCatalog.highlightTextName:
            arguments["query"] = .string("term")
        case ToolCatalog.fillFormName:
            arguments["fields"] = .object(["full_name": .string("Alex Example")])
        case ToolCatalog.setPasswordName:
            arguments["user_password"] = .string("open-me")
        case ToolCatalog.removePasswordName:
            arguments["password"] = .string("open-me")
        case ToolCatalog.setMetadataName:
            arguments["title"] = .string("A title")
        case ToolCatalog.renderPageName:
            arguments["page"] = .int(1)
        case ToolCatalog.redactPagesName:
            arguments["regions"] = .array([.object(["page": .int(1), "rects": .array([rect])])])
        default:
            break
        }
        return arguments
    }

    private static var writingTools: [Tool] {
        ToolCatalog.all().filter { $0.annotations.readOnlyHint == false }
    }

    private static func text(_ output: ToolOutput) -> String {
        guard case .text(let text)? = output.content.first else { return "" }
        return text
    }

    @Test("Every writing tool answers with a receipt naming the file it wrote")
    func writingToolsName() async {
        #expect(!Self.writingTools.isEmpty)
        for tool in Self.writingTools {
            let store = RecordingStore()
            let result = await tools(store).handle(
                call(tool.name, Self.writingCall(tool.name, output: "/out/result.pdf")))
            #expect(result.isError == false, "\(tool.name): \(Self.text(result))")
            #expect(Self.text(result).contains("/out/result.pdf"), "\(tool.name)")
        }
    }

    /// Each of these descriptions says the source is not modified, so writing over it is
    /// refused before the store is reached — for a merge, over any of its sources.
    @Test("Every writing tool refuses an output_path that is a file it reads")
    func writingToolsRefuseTheirSource() async {
        for tool in Self.writingTools {
            let store = RecordingStore()
            let result = await tools(store).handle(
                call(tool.name, Self.writingCall(tool.name, output: "/a.pdf")))
            #expect(result.isError, "\(tool.name)")
            #expect(Self.text(result) == ToolError.outputIsSource(path: "/a.pdf").message, "\(tool.name)")
            #expect(store.opened == 0, "\(tool.name) reached the store")
        }
    }

    /// The real store throws `pdfEncrypted` for a locked source; the tool must hand that
    /// refusal back as an error, not as an empty result.
    @Test("A password-protected source is refused by every tool that says so")
    func lockedSourceIsRefused() async {
        let refusing = ToolCatalog.all().filter {
            ($0.description ?? "").contains("password-protected")
                || $0.name == ToolCatalog.removePasswordName
        }
        #expect(refusing.count == 7)
        for tool in refusing {
            let store = RecordingStore()
            store.refusal = .pdfEncrypted(path: "/a.pdf")
            var arguments = Self.writingCall(tool.name, output: "/out.pdf")
            if tool.annotations.readOnlyHint == true {
                arguments = ["path": .string("/a.pdf")]
                if tool.name == ToolCatalog.searchName { arguments["query"] = .string("term") }
            }
            let result = await tools(store).handle(call(tool.name, arguments))
            #expect(result.isError, "\(tool.name)")
            #expect(
                Self.text(result) == ToolError.pdfEncrypted(path: "/a.pdf").message, "\(tool.name)")
        }
    }

    // MARK: Refusals and bounds stated by one tool

    @Test("pdf_read refuses a locked PDF that the password did not open")
    func readRefusesLockedDocument() async {
        let store = RecordingStore()
        store.content = PDFContent(pageCount: 0, pages: [], outline: [], metadata: [], isEncrypted: true)
        let result = await tools(store).handle(call(ToolCatalog.readName, ["path": .string("/a.pdf")]))
        #expect(result.isError)
        #expect(Self.text(result) == ToolError.pdfEncrypted(path: "/a.pdf").message)
    }

    @Test("pdf_read reports a PDF with no text layer as a scan, not as empty pages")
    func readReportsAScan() async {
        let store = RecordingStore()
        store.content = PDFContent(
            pageCount: 2, pages: [.init(number: 1, text: ""), .init(number: 2, text: "")],
            outline: [], metadata: [], isEncrypted: false)
        let result = await tools(store).handle(call(ToolCatalog.readName, ["path": .string("/a.pdf")]))
        #expect(result.isError)
        #expect(Self.text(result) == ToolError.noTextLayer(path: "/a.pdf", pageCount: 2).message)
    }

    @Test("pdf_search asks the store only for the occurrences on the page it shows")
    func searchAsksForItsPageOnly() async {
        let store = RecordingStore()
        store.searchTotal = 500
        let result = await tools(store).handle(
            call(
                ToolCatalog.searchName,
                ["path": .string("/a.pdf"), "query": .string("term"), "offset": .int(40), "limit": .int(5)]))
        #expect(store.lastSearchWindow == 40..<45)
        let text = Self.text(result)
        #expect(text.hasPrefix("Showing 41–45 of 500 matches. Pass offset=45 for the next page."))
        #expect(text.contains("500 matches for \"term\""))
        #expect(text.contains("line 44 containing"))
        #expect(!text.contains("line 45 containing"))
    }

    @Test("A malformed color is refused, not replaced by the default")
    func malformedColorIsRefused() async {
        for (tool, argument) in [
            (ToolCatalog.addAnnotationName, "color"), (ToolCatalog.addAnnotationName, "interior_color"),
            (ToolCatalog.highlightTextName, "color"),
        ] {
            for color in ["red", "#FFF", "#GGGGGG", "#1234567"] {
                let store = RecordingStore()
                var arguments = Self.writingCall(tool, output: "/out.pdf")
                arguments[argument] = .string(color)
                let result = await tools(store).handle(call(tool, arguments))
                #expect(result.isError, "\(tool) \(argument)=\(color)")
                #expect(Self.text(result).contains("'\(argument)'"))
                #expect(store.opened == 0)
            }
        }
        let store = RecordingStore()
        var arguments = Self.writingCall(ToolCatalog.highlightTextName, output: "/out.pdf")
        arguments["color"] = .string("#00ff7F")
        let accepted = await tools(store).handle(call(ToolCatalog.highlightTextName, arguments))
        #expect(accepted.isError == false)
        #expect(store.lastHighlightColor == "#00ff7F")
    }

    @Test("pdf_set_password grants the narrower rights a broader one implies")
    func setPasswordAddsImpliedRights() async {
        for (given, expected) in [
            (["printing_high"], [PDFPermission.printingHigh, .printingLow]),
            (["document_changes"], [.documentChanges, .commenting, .formFieldEntry]),
            (["content_copying"], [.contentCopying, .contentAccessibility]),
            (["commenting"], [.commenting, .formFieldEntry]),
            (["document_assembly"], [.documentAssembly]),
        ] {
            let store = RecordingStore()
            var arguments = Self.writingCall(ToolCatalog.setPasswordName, output: "/out.pdf")
            arguments["permissions"] = .array(given.map { .string($0) })
            _ = await tools(store).handle(call(ToolCatalog.setPasswordName, arguments))
            #expect(store.lastPermissions == Set(expected), "\(given)")
        }
    }

    @Test("pdf_set_metadata empties no field: an empty or blank keyword list is refused")
    func setMetadataEmptiesNothing() async {
        for keywords: [Value] in [[], [.string("kept"), .string("  ")]] {
            let store = RecordingStore()
            var arguments = Self.writingCall(ToolCatalog.setMetadataName, output: "/out.pdf")
            arguments["keywords"] = .array(keywords)
            let result = await tools(store).handle(call(ToolCatalog.setMetadataName, arguments))
            #expect(result.isError, "\(keywords)")
            #expect(store.lastMetadataUpdate == nil)
        }
        let store = RecordingStore()
        var arguments = Self.writingCall(ToolCatalog.setMetadataName, output: "/out.pdf")
        arguments["author"] = .string("   ")
        _ = await tools(store).handle(call(ToolCatalog.setMetadataName, arguments))
        #expect(store.lastMetadataUpdate?.author == nil, "a blank author leaves the author as it was")

        let nothing = RecordingStore()
        var blank = Self.writingCall(ToolCatalog.setMetadataName, output: "/out.pdf")
        blank["title"] = .string(" ")
        let refused = await tools(nothing).handle(call(ToolCatalog.setMetadataName, blank))
        #expect(refused.isError, "a call that would change no field is refused")
        #expect(nothing.lastMetadataUpdate == nil)
    }

    @Test("pdf_redact_pages rasterizes a page named twice once, with the rects of both")
    func redactPagesMergesARepeatedPage() async {
        let store = RecordingStore()
        func region(_ page: Int, _ x: Int) -> Value {
            .object([
                "page": .int(page),
                "rects": .array([.object(["x": .int(x), "y": .int(0), "width": .int(1), "height": .int(1)])]),
            ])
        }
        let result = await tools(store).handle(
            call(
                ToolCatalog.redactPagesName,
                [
                    "path": .string("/a.pdf"), "regions": .array([region(2, 1), region(1, 2), region(2, 3)]),
                    "output_path": .string("/out.pdf"),
                ]))
        #expect(store.lastRedactionRegions?.map(\.page) == [2, 1])
        #expect(store.lastRedactionRegions?.first?.rects.map(\.x) == [1, 3])
        #expect(Self.text(result).hasPrefix("Redacted 2 pages in /out.pdf."))
    }
}
