<p align="center">
  <img src="extension/icon.png" width="128" height="128" alt="apple-pdf-mcp icon">
</p>

# apple-pdf-mcp

A local MCP server, written in Swift on Apple's own PDFKit, that lets Claude work with your
PDFs the way you would in Preview — read, search, annotate, fill forms, encrypt and redact.
It ships as a Claude extension: install it, choose which folders Claude may touch, done.

*No network. No Finder. No Apple events. Nothing leaves your Mac.* Everything runs through
**PDFKit** — the same framework Preview uses: no PDF parsing of its own and no third-party
library.

Not affiliated with or endorsed by Apple Inc.

<p align="center">
  <a href="https://github.com/eneko-codes/apple-pdf-mcp/actions/workflows/ci.yml"><img src="https://github.com/eneko-codes/apple-pdf-mcp/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-black" alt="macOS 26+">
  <img src="https://img.shields.io/badge/Swift-6.0-orange" alt="Swift 6.0">
  <img src="https://img.shields.io/badge/licence-MIT-blue" alt="MIT licence">
</p>

## Tools

| Tool | What it does |
|---|---|
| `pdf_status` | Checks which folders this server may read and whether macOS actually lets it reach them. It reads no file contents. |
| `pdf_read` | Reads one PDF: its metadata, its outline (bookmarks) and the text of the pages chosen, which is every page unless 'first_page' and 'last_page' (1-based, both included) say otherwise. The outline does not depend on the page range; 'outline_query' keeps only the entries whose title contains a text, and with it and no page range only the text of page 1 is read; include_outline=false leaves the outline out. |
| `pdf_search` | Finds the occurrences of a string in one PDF, ignoring case and accents unless 'accent_sensitive' is set. A phrase of several words is found even where the document wraps it across a line break, by retrying each space as a break; a phrase that wraps at two points at once is not found. |
| `pdf_list_annotations` | Lists the annotations on one PDF: highlights, sticky notes, free text, shapes, links and form widgets. It changes nothing. A sticky note is two entries, the "Text" annotation and a paired "Popup" with the same contents. |
| `pdf_list_form_fields` | Lists the AcroForm fields of one PDF: text boxes, checkboxes, radio buttons, choice lists and signature fields. It changes nothing. |
| `pdf_merge_pages` | Builds a new PDF by copying pages from one or more source PDFs in the exact order given, which merges several sources, reorders one, extracts some of its pages or drops the pages left out. No source is modified. What a page number listed twice within one source does is unverified. |
| `pdf_rotate_pages` | Rotates the given pages of one PDF clockwise and writes the result to a new file. The source is not modified. |
| `pdf_add_annotation` | Adds one annotation to a page and writes the result to a new file; the source is not modified. The kinds are highlight, underline and strike_out (text markup drawn over the given rectangle), note (a sticky note), free_text (a text box drawn on the page), and square and circle (shapes, optionally filled); freehand ink, lines and image stamps are not offered. Coordinates are in PDF page space: points, with the origin at the bottom-left of the page, as pdf_list_annotations reports them. |
| `pdf_remove_annotation` | Removes one annotation, addressed by its page number and its index within that page's list as pdf_list_annotations reports them, and writes the result to a new file; the source is not modified. Removing a sticky note ("Text") also removes its paired "Popup". |
| `pdf_highlight_text` | Adds a Highlight annotation over every occurrence of a string, found with the same search pdf_search uses, and writes the result to a new file; the source is not modified. A highlight follows the text across line breaks as one shape per line. |
| `pdf_fill_form` | Sets values on the AcroForm fields of one PDF by name and writes the result to a new file; the source is not modified. Every kind of field takes a string: a checkbox or a radio button takes its own on-state value to select it, or "Off" to clear it, and selecting one option of a radio group turns the others off. A signature field is skipped even when it is named. 'flatten' burns the values into the page and removes the editable widgets, which cannot be reversed. |
| `pdf_set_password` | Encrypts one PDF and writes the result to a new file; the source is not modified. 'user_password' is needed to open the file; 'owner_password' is needed to change permissions or remove the protection, and is the user password when not given. Without 'user_password' anyone can open the file, limited only by 'permissions', which lists what is allowed once the file is open: left out, everything is allowed; an empty list allows nothing. A broader right grants the narrower ones it implies: printing_high implies printing_low; document_changes implies commenting and form_field_entry; content_copying implies content_accessibility; commenting implies form_field_entry. |
| `pdf_remove_password` | Unlocks one PDF with the given password and writes a plain, unencrypted copy; the source is not modified. |
| `pdf_set_metadata` | Sets title, author, subject and keywords, any of them, in the metadata of one PDF and writes the result to a new file; the source is not modified. A field left out keeps its value, and no field can be emptied. Creator, producer and the two dates are set by PDFKit and cannot be changed here. |
| `pdf_render_page` | Renders one page to a PNG image, as it displays and with its annotations, and writes it to 'output_path'; the source PDF is not modified. 'scale' multiplies the page's own point size, from 0.1 to 8.0; the default, 2.0, is roughly 144 DPI. |
| `pdf_redact_pages` | Redacts the given rectangles on the given pages and writes the result to a new file; the source is not modified. It paints the boxes and then replaces each page listed with an image of itself, so the text under a box is removed, not merely covered, and cannot be recovered. Every page listed loses its whole text layer, not only the redacted rectangles; the pages not listed keep theirs. 'scale' sets the resolution of the redacted pages, from 0.1 to 8.0; the default, 2.0, is roughly 144 DPI. |

## Install

### Requirements

- An Apple silicon Mac on macOS 26 or later
- Xcode 26 (Swift 6.0 or later)
- A code-signing identity. Ad-hoc signing works too, but then macOS re-asks for folder
  permission on every rebuild. See what you have with
  `security find-identity -v -p codesigning`.

### Build and install

Releases on GitHub carry the source only, with no package, so you build the package yourself. With Xcode or its command line tools installed, run `./scripts/pack.sh` from the repository folder. It builds the release binary for Apple silicon, signs it and writes `dist/apple-pdf-mcp.mcpb`. Then open `dist/apple-pdf-mcp.mcpb` with Claude Desktop: double-click it, or choose Settings › Extensions › Advanced settings › Install Extension.

### Signing

The Swift build leaves a signature made by the linker. macOS treats a binary signed that way as signed by nobody and never shows it a permission dialog, so the packaging script always signs the binary again.

Unless told otherwise, it signs ad hoc: a signature with no certificate behind it. That is enough for macOS to run the server and to ask for the permissions it needs. But an ad-hoc signature carries no designated requirement, so macOS ties each permission to the hash of that one binary and asks again after every rebuild.

To keep permissions across rebuilds, sign with a certificate of your own: set `MCPB_SIGN_IDENTITY` to its name or its hash before running the script. Moving from ad hoc to a certificate, or from one certificate to another, costs one fresh round of permission dialogs.

### Set up

#### Choose the folders

In **Claude → Settings → Extensions → PDF**:

| Setting | |
|---|---|
| **Folders Claude may read** | Required. Nothing outside these is reachable. |
| **Folders Claude may write** | Optional. Leave blank to keep everything read-only. |

Neither has a default. An unconfigured install reaches nothing, deliberately.

#### Grant macOS permission

The first time a tool touches Desktop, Documents or Downloads, a removable disk or a network
share, macOS asks — say yes. Anywhere else, such as iCloud Drive or another folder of your
home, needs **Full Disk Access**, granted by hand in System Settings with no prompt.

Run `pdf_status` to confirm. If no permission dialog ever appears, the binary lost its
embedded `Info.plist`:

```bash
otool -P extension/server/apple-pdf-mcp | grep UsageDescription
```

## Known limits

- **No OCR.** A scan is reported as having no text layer; nothing here reads pixels as text.
- **No digital signatures.** Public PDFKit has no API for a real CMS/PKCS7 signature, so there
  is no signing tool at all rather than one that pretends. `pdf_fill_form` skips signature
  fields instead of writing something meaningless into them.
- **Redaction flattens the whole page**, not just the boxes — that page stops being searchable.
- **No freehand ink, lines or image stamps.** None has a shape you could sensibly describe as
  a tool argument, so none is offered half-working.
- **`pdf_merge_pages` drops document metadata**, since it builds a new file. Set it again after.
- **A sticky note is two entries.** PDFKit pairs a `Text` annotation with a `Popup` holding a
  copy of the same words, and `pdf_list_annotations` shows both. `pdf_remove_annotation`
  deletes the pair together, matching them by contents — so two notes with *identical* text on
  one page would lose both popups and keep both notes.
- **Placing annotations by coordinate is only as good as your coordinates.** For text you can
  name, `pdf_highlight_text` finds it exactly. Save `pdf_add_annotation` for shapes and notes.

## Development

```bash
swift build
swift test
```

The tests (`PathScopeTests`, `ConfigurationTests`, `CatalogueTests`, `DispatchTests`,
`FormatTests`, `BoundsTests`, `DiagnosticsTests`, `ToolStandardTests` and `MCPProtocolTests`)
run entirely against a modelled scope and recording doubles, **never a real file**.
`StubStore` throws from every method except `canonicalise` and `probe`, so a scope test that
accidentally reached a real file fails loudly instead of quietly passing. That is also why the suite runs
unchanged in CI on a fresh `macos-26` runner: it needs no documents, no folder permissions and
no signing identity.

CI additionally runs `scripts/pack.sh` itself, which is the only way to check what the tests
cannot: that the embedded `Info.plist` survives both linking and signing (without it macOS
denies folder access with no prompt at all), that the binary is arm64 alone and not left
linker-signed, that the archive keeps its executable bit, and that the version agrees across `manifest.json`,
`Info.plist` and `Server.swift`. The bundle it uploads is ad-hoc signed and meant for
inspection, not for installing.

**The security boundary lives in one small file.** `PathScope` turns a string into a
`ScopedPath` (for reading) or a `WriteScopedPath` (for writing), or refuses. Both initialisers
are `fileprivate` to that file, so nothing else can mint one: forgetting the check is a
compile error, and a read-scoped path cannot be passed where a write destination is required.

Paths are canonicalised **before** they are compared — `~` expanded, `..` removed, symlinks
resolved — because comparing the raw string would let `~/Documents/../../../etc` pass a prefix
test while landing somewhere else entirely. Containment is checked by path component, so
`Documents-private` is never mistaken for something inside `Documents`.

`CLAUDE.md` carries the rules for anyone — human or agent — working in this repository.

## Licence

MIT. Not affiliated with or endorsed by Apple Inc.
