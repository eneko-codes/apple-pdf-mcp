import Foundation

public enum PDFMCPServer {

    public static let name = "apple-pdf-mcp"
    public static let version = "1.0.0"

    public static let instructions = """
        Reads and edits PDFs on this Mac through PDFKit, with PDFKit's own names. Each tool's \
        description holds what it needs.

        FOLDERS. It reads ~/Desktop, ~/Documents, ~/Downloads and ~/Code, and creates new files \
        only in ~/Downloads. A tool that changes a PDF never touches its source: it writes a new \
        file at outputURL and never overwrites anything.

        PAGES. Pages are numbered from 0, as PDFKit does: pageIndex 0 is the first page. \
        Coordinates are page space: points, origin at the bottom left.

        RESULTS COME IN PAGES. Every listing says in its first lines how much exists and the \
        exact argument that returns the rest. An argument a tool does not list is refused.

        This server does not recognise text in images: a page with no text layer is read by \
        rendering it to an image with pdf_render_pages and using a tool that recognises text.

        A call that runs longer than \(Int(ToolCatalog.callTimeout.components.seconds)) seconds \
        is abandoned; for a tool that writes, the change may still have been made.
        """

    public static func run(resolver: any PathResolver = SystemPathResolver()) async {
        Diagnostics.started(version: version)
        await serveStandardStreams(
            handler: handler(tools: PDFTools(resolver: resolver), log: CallLog(server: name).append))
    }

    public static func handler(tools: PDFTools, log: @escaping @Sendable (String) -> Void) -> MCPHandler {
        MCPHandler(
            name: name, version: version, instructions: instructions,
            catalog: ToolCatalog.all(), tools: tools, log: log)
    }
}
