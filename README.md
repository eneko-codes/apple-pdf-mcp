# apple-pdf-mcp

A local MCP server, written in Swift on Apple's own PDFKit, that exposes to Claude what PDFKit exposes to developers: documents, pages, text, search, the outline, every annotation property and the write options. It ships as a Claude extension, and each of its 23 tools is a permission switch in Claude.

Everything runs through PDFKit, with PDFKit's own names and its page indexes counted from 0. There is no PDF parser of our own and no third-party library. Two tools are the server's own code because PDFKit offers nothing for them, and say so: `pdf_redact_pages` and `pdf_remove_password`.

Not affiliated with or endorsed by Apple Inc.

## Tools

Reading, creating and removing are separate tools. Every tool that changes a PDF writes a new file in `~/Downloads`, reads it back before it is placed there, and never overwrites a file, even one that appears at that path while the call runs. Pages are numbered from 0, as PDFKit numbers them, in every argument, result and message. The four tools that remove something from a copy (`pdf_remove_pages`, `pdf_remove_outline`, `pdf_remove_annotation`, `pdf_remove_password`) take `expected_name`, the file name of the PDF at `path`, and change nothing when it differs.

| Tool | Effect | PDFKit | What it does |
|---|---|---|---|
| `pdf_status` | read | | The folders this server reads, the one it creates files in, and its program's path. It opens no folder. |
| `pdf_get_document` | read | `PDFDocument` | Version, encryption, lock state, permissions, page count, document attributes; `attribute` reads one attribute whole through a window. |
| `pdf_list_pages` | read | `PDFPage` | Label, rotation, character count, annotation count and the five boxes of each page; `pageIndex` reads one page with its label whole. |
| `pdf_get_text` | read | `PDFPage`, `PDFSelection` | Text of a page range in a window, or a selection by rectangle, range, point or two points, with line bounds. Says when the pages have no text layer. |
| `pdf_find_string` | read | `findString(_:withOptions:)` | Hits with page, range, bounds, per-line bounds, outline label and the outline entry's index path; `firstPageIndex` and `lastPageIndex` limit the search to some pages. |
| `pdf_list_outline` | read | `PDFOutline` | The outline tree with destinations and actions; `indexPath` reads one entry whole through a window. |
| `pdf_insert_outline`, `pdf_update_outline`, `pdf_remove_outline` | create | `PDFOutline` | Edit the outline into a new file built from the pages. |
| `pdf_list_annotations` | read | `PDFAnnotation` | Every annotation, form widgets included, with all properties of its type; `pageIndex` with `index` reads one annotation's texts whole. |
| `pdf_add_annotation` | create | `PDFAnnotation(bounds:forType:withProperties:)` | All thirteen subtypes: Text, Link, FreeText, Line, Square, Circle, Highlight, Underline, StrikeOut, Ink, Stamp, Popup, Widget. |
| `pdf_update_annotation` | create | property setters, `setValue(_:forAnnotationKey:)` | Change properties and raw keys; fills form widgets. |
| `pdf_remove_annotation` | create | `removeAnnotation(_:)` | A copy without the annotations named by page index and index. |
| `pdf_insert_pages` | create | `PDFPage.copy()`, `insert(_:at:)`, `PDFPage()` | Pages of other PDFs, or blank pages. |
| `pdf_insert_images` | create | `PDFPage(image:options:)` | Pages made from images, in a new or an existing PDF. |
| `pdf_remove_pages`, `pdf_exchange_pages` | create | `removePage(at:)`, `exchangePage(at:withPageAt:)` | A copy without some pages, or with pairs of pages swapped. |
| `pdf_update_page` | create | `rotation`, `setBounds(_:for:)` | Rotate pages clockwise and set a display box. |
| `pdf_set_document_attributes` | create | `documentAttributes` | Title, author, subject, creator, producer, keywords, dates; null clears. |
| `pdf_write` | create | `PDFDocumentWriteOption` | Owner and user passwords, access permissions, burn annotations in. |
| `pdf_render_pages` | create | `draw(with:to:)` | Pages to PNG files in a new folder; returns the paths; stops at the time limit and says where to continue. |
| `pdf_redact_pages` | create | own code | Paints rectangles, replaces each listed page, whole, with an image and scrubs the words read under the rectangles from outline labels and attributes. |
| `pdf_remove_password` | create | own code | Writes an unencrypted copy built from the pages. |

A document is named in every result and in the log by its file name, beside its path. A password is an argument and is never in a result, an error or the log.

## What it can reach

The server runs inside the macOS App Sandbox, and the sandbox, not the server's own code, decides which files it can reach. It has no setting for folders.

A Finder alias given as a PDF, an image or a folder is followed to its original, and the result says so. An original that is gone or that the server cannot read fails the call. An alias that already stands at `outputURL` is never followed, so nothing is written through it. When `path` is an alias, `expected_name` is the original's file name.

- It can read `~/Desktop`, `~/Documents`, `~/Downloads` and `~/Code`.
- It creates new files only in `~/Downloads`, through the standard entitlement `com.apple.security.files.downloads.read-write`. Desktop, Documents and Code are read-only home-relative exceptions.
- It never overwrites or deletes a file, and never changes its source.
- It has no network entitlement and sends no Apple event.

The permission macOS asks for is the Files & Folders one, the first time a call reaches `~/Desktop`, `~/Documents` or `~/Downloads`. `~/Code` is not protected by macOS and asks for nothing. If the answer was no, turn the folder on under System Settings → Privacy & Security → Files & Folders → `apple-pdf-mcp` (add the server with + first if it is not listed); it takes effect at once. Before macOS 27.3 that list cannot be edited, and the only way is Full Disk Access, which is the whole disk.

An error says which of two things refused a path. A refusal by macOS (the sandbox or the privacy permission) names the folders above and says what to do. An ordinary permission error (the file's own mode) says so, and System Settings is not the fix. `pdf_status` opens no folder, so it never shows a permission dialog, and the server shows none at launch either.

## Log

Every call is logged to `~/Library/Logs/codes.eneko.mcp/apple-pdf-mcp-<date>.jsonl`, one JSON object a line, readable by your account only and kept for 90 days. A line holds the time, the server and its version, the tool, its effect, the kind of object, the file name and path of each PDF, image or folder named in the call (names cut to 60 characters), how many there were, the outcome, the kind of error and the duration. It never holds a password, text from a document or the value of any other argument.

## Install

### Requirements

- macOS 27 or later on Apple silicon
- Swift 6.0 or later (Xcode 27 ships it)
- A code signing identity. Ad hoc works, but every rebuild then asks for permission again.

### Build and install

Releases on GitHub carry the source only, so you build the package yourself. With Xcode or its command line tools installed, run `./scripts/pack.sh` from the repository folder. It builds the release binary for Apple silicon, signs it with the entitlements in `Resources/entitlements.plist`, checks the sandbox and the tools, takes the icon of Preview from the Mac when it is installed and uses a drawing of its own when it is not, and writes `dist/apple-pdf-mcp.mcpb`. Open that file with Claude Desktop: double-click it, or choose Settings › Extensions › Advanced settings › Install Extension.

To keep permissions across rebuilds, sign with a certificate of your own: set `MCPB_SIGN_IDENTITY` to its name or its hash before running the script. An ad-hoc signature has no designated requirement, so macOS ties each permission to the hash of that one binary.

### Development

```bash
swift build
swift test
```

The tests run PDFKit on PDFs they generate in a temporary folder, never on a real document, and `PathScopeTests` models the path checks with a stub that knows nothing about the disk. `RedactionTests` proves on generated PDFs that redacted text is gone from the output, that the pixels under a rectangle are black and that other pages keep their text. `PlacementTests` proves that a file which appears at the output path while a call runs is never replaced or deleted. `AuthorTests` looks for the account's real full name in what every tool writes and returns. `PasswordTests` looks for a password in every result, error and log line. `FolderTests` holds the entitlements, the usage descriptions and the manifest to what this README says. The suite needs no documents, no folder permissions and no signing identity.

## Known limits

- **No text recognition.** `pdf_get_text` and `pdf_find_string` read the text layer only, and `pdf_get_text` says when pages have none. `pdf_render_pages` writes PNG files that a tool recognising text in images, from another server, can read. PDFKit's `saveTextFromOCR` write option is not offered.
- **No digital signatures.** Public PDFKit has no API for a cryptographic signature.
- **Not exposed because PDFKit cannot:** page labels (read only), file attachments, the Polygon, PolyLine, Squiggly, Caret, Sound, Movie and 3D annotation types, `PDFView` and printing.
- **PDF/A, linearized output, JPEG re-encoding and screen-resolution images have no effect.** PDFKit accepts `kCGPDFContextCreatePDFA`, `kCGPDFContextCreateLinearizedPDF`, `saveImagesAsJPEGOption` and `optimizeImagesForScreenOption` and writes the same file (measured on a 2000 by 2000 image in memory and in a loaded file), so they are not offered.
- **A RemoteGoTo action cannot be written.** PDFKit writes the action without its file and page, so it is listed when a file has one and refused as input.
- **Outline edits rebuild the document.** PDFKit writes outline changes only for a document built from its pages, so the three outline tools build the new file that way: pages, their annotations and the document attributes carry over. An encrypted source is refused; remove its password first.
- **Redaction flattens the whole page**, not just the boxes: the page loses all its text, annotations, form fields and images. The file is built from the pages, so no metadata stream, form tree or earlier revision of the source goes with it, and every word read under a rectangle is replaced by █ in outline labels and document attributes (words of fewer than three characters only where they stand alone). Other pages keep all they have, the same words included, and a source with a password is refused: remove it first and encrypt the result afterwards.
- **A password-protected source stays protected.** PDFKit writes a document it unlocked with its encryption. `pdf_remove_password` rebuilds the document from its pages to get a plain copy. A document whose permissions deny an edit makes PDFKit drop the edit; the tools read the file back and report that.
- **Annotation authors.** PDFKit writes the macOS account's full name as the author of an annotation it creates and writes without one. `pdf_add_annotation` sets an empty author on what it adds, and the tests check with the real account name that no tool puts it in a file or a result. An author a PDF already has, or one you give in `userName`, is kept.
- **A push button's caption is not written.** PDFKit accepts `caption` on a new button widget and writes none (measured); a push button also reads back with an unknown `widgetControlType`. Checkboxes, radio buttons, text and choice fields keep theirs.
- **A new Text annotation's popup** is created in memory by PDFKit and is not written. The receipt gives the index the annotation has in the written file.
- **Run against the packed server, with invented PDFs in a folder under `~/Code`:** reading, text, a locked PDF with a right and a wrong password, a scan with no text layer, writing and rendering into one writable folder, and the refusals for a write into a read-only folder and for a read outside the readable folder. The program was signed ad hoc with a one-folder readable and a one-folder writable list for that, because `~/Downloads` is protected by macOS and was not touched.
- **Not run:** a read or a write in `~/Desktop`, `~/Documents` or `~/Downloads`, so the macOS permission dialog, the refusal of a denied folder and `com.apple.security.files.downloads.read-write` were not seen working. PDFs from other producers (unusual outlines, broken form trees) are not tested.

## Licence

MIT.
