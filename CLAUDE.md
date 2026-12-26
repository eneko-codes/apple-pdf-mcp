# CLAUDE.md

This server exposes PDFKit with PDFKit's own names: documents, pages, text, search, the outline, all thirteen annotation subtypes, page operations, images to PDF, the write options and page rendering.

## Data

Tests run PDFKit on PDFs they generate in a temporary folder, with invented text and placeholder identities, never a real document. A live check of the signed binary uses invented PDFs in a folder of its own under `~/Code`, with an ad hoc copy signed for that folder, and deletes them afterwards.

## Frameworks

[PDFKit](https://developer.apple.com/documentation/pdfkit) is the whole of the document work. [Core Graphics](https://developer.apple.com/documentation/coregraphics) rasterises a page, and [AppKit](https://developer.apple.com/documentation/appkit) `NSBitmapImageRep` turns it into PNG and `NSImage` reads images.

## Native surface not used

- Annotation types PDFKit cannot render or write: Polygon, PolyLine, Squiggly, Caret, FileAttachment, Sound, Movie, Screen, PrinterMark, TrapNet, Watermark, 3D.
- Page labels (`label` is read only), `PDFAppearanceCharacteristics`, `PDFView`, `PDFThumbnailView`, `PDFPageOverlayViewProvider`, printing, the `PDFDocument` find notifications and the asynchronous `beginFindString`.
- `PDFDocumentSaveTextFromOCROption`: text recognition is another server's job.
- `kCGPDFContextCreateLinearizedPDF`, `kCGPDFContextCreatePDFA`, `PDFDocumentWriteOption.saveImagesAsJPEGOption` and `.optimizeImagesForScreenOption`: PDFKit writes the same file (measured), so `CoverageTests.ignoredOptions` keeps the two image options refused.
- `PDFActionRemoteGoTo` as input: PDFKit writes the action without its file and page. Reading its `url` as a Swift `URL` traps when PDFKit has none, so `actionValue` reads it with `value(forKey:)`.
- No public PDFKit API makes a CMS/PKCS7 signature, and no tool may imply otherwise.

## Architecture

- Native interfaces only, with two declared exceptions: `pdf_redact_pages` and `pdf_remove_password` are the server's own code, because PDFKit offers no way to do either. The outline tools also build the new file from the pages, because PDFKit writes outline edits no other way. Do not add logic of the model's own: PDFKit's result is the result.
- Pages are numbered from 0, as PDFKit does, everywhere. This departs from the tool standard's one-based `first_page` and `last_page`, so `Notice.pages` is not used. Windows of text keep `character_offset` and `max_characters`, listings `limit` and `offset`.
- Sizes are constants in `ToolCatalog`, and the schemas quote them by interpolation. `Arguments.int` moves a quantity into its range; `optionalIdentifier` refuses a page or annotation index outside its range; `Arguments.requireOnly` refuses an argument the schema does not list, at every depth, and the annotation `properties` are checked against the list of the annotation's own type.
- A listing goes through `Format.listing`, which puts the notices, the position of the page and what was clipped before the rows. A field clipped to a width is read in full with the tool the notice names. Every call runs under `Deadline`; `pdf_render_pages` stops earlier and says which `pageIndex` to continue from.
- The folders are the sandbox's: `Folders` names the four, `FolderTests` holds them to the entitlements, and no code limits a path. `PathScope` only canonicalises, opens a source to tell which refusal it was (`EPERM` is macOS, `EACCES` the file's own mode) and checks that an output does not exist and is not a source. `ScopedPath` and `WriteScopedPath` have `fileprivate` initialisers, so a function that takes a path cannot be handed one that did not pass through `PathScope`, and a source cannot stand where an output is required. `PathScope` also follows Finder aliases with `FinderAlias`, before canonicalising, in every source and `outputFolder` and in the parent folders of an `outputURL`; an alias at the output name is never followed.
- Every writing tool takes `path`, `password` and `outputURL` and ends in `Engine.write`. `Staging.place` makes a working folder next to the destination with `createDirectory` (which fails when the name exists), writes there, reads the file back and checks the page count, the encryption and what was changed, and only then moves it with `renamex_np(RENAME_EXCL)`, which refuses an existing name in the same step. Nothing ever deletes or replaces anything at the final name. A volume that cannot do the exclusive move is refused. PDFKit drops an edit that the document's permissions deny without an error; the read-back reports it.
- The objects of a call are the `path`, `outputURL` and `outputFolder` it names, found in the arguments by `PDFTools.documents`, by file name and path, so a tool cannot leave one out. The password is never read by it.
- A locked PDF is refused unless a password is given: `PDFDocument` reports a locked document's page count as 0, which reads as an empty PDF. `pdf_get_document` reports the lock instead.
- Validate whatever can raise an Objective-C exception before calling it: `PDFDocument.page(at:)`, `PDFOutline.child(at:)`, `insert(_:at:)` and `removePage(at:)` out of range, a `PDFPage.rotation` that is not a multiple of 90, an invalid box, a `compressionQuality` outside 0–1, and a character range past the page.
- PDFKit writes the macOS account's full name as the author of an annotation made with `PDFAnnotation(bounds:forType:withProperties:)` and written without a `userName`, so `pdf_add_annotation` sets an empty one. `AuthorTests` holds this.
- Redaction rasterizes the affected page and replaces it, because burning an opaque annotation in leaves the text operators underneath. The words read under the rectangles (`Engine.wordsRead`) are replaced in every outline label and document attribute. `RedactionTests` holds all of it on generated PDFs.
- An outline edit is read back entry by entry (`outlineReceipt`), and outline tools build the new file from the pages, never by editing `outlineRoot` of a loaded document.
- `pdf_get_text` says when every page it read has no text layer, and where to read it instead: an image of the page from `pdf_render_pages` and a tool that recognises text in images.

## Diagnostics

Logs go to stderr through `Diagnostics`: a fixed event, the tool name, the error's kind and a duration, never an argument, a result or an error's text. stdout is the JSON-RPC stream: never `print`.
