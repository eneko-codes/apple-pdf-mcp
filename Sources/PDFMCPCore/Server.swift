import Foundation

public enum PDFMCPServer {

    public static let name = "apple-pdf-mcp"
    public static let version = "3.0.0"

    public static func run(resolver: any PathResolver = SystemPathResolver()) async {
        Diagnostics.started(version: version)
        await serveStandardStreams(
            handler: handler(tools: PDFTools(resolver: resolver), log: CallLog(server: name).append))
    }

    public static func handler(tools: PDFTools, log: @escaping @Sendable (String) -> Void) -> MCPHandler {
        MCPHandler(
            name: name, version: version,
            catalog: ToolCatalog.all(), tools: FolderChoosing(tools, server: name), log: log)
    }
}
