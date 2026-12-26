import Foundation

public enum ToolError: Error, Equatable {
    case outputIsSource(path: String)
    case outputExists(path: String)
    case missingArgument(String)
    case badArgument(name: String, reason: String)
    case notFound(path: String)
    case macOSRefused(path: String, writing: Bool)
    case filePermissionRefused(path: String, writing: Bool)
    case notAPDF(path: String)
    case pdfEncrypted(path: String)
    case storeFailure(String)
    case unknownTool(String)
    case unknownArguments([String], allowed: [String], in: String? = nil)
    case timedOut(seconds: Int, writes: Bool)
    case pageOutOfDocument(argument: String, page: Int, pageCount: Int)
    case nameMismatch(expected: String, present: String)
    case aliasNotFollowed(FinderAlias.Problem)

    public var message: String {
        switch self {
        case .outputIsSource(let path):
            return """
                '\(ToolStandard.echo(path))' is a PDF this call reads. A tool never writes over \
                its source: choose another outputURL.
                """

        case .outputExists(let path):
            return """
                '\(ToolStandard.echo(path))' already exists. A tool never overwrites a file: \
                choose a path where nothing exists yet.
                """

        case .missingArgument(let name):
            return "Missing required argument '\(name)'."

        case .badArgument(let name, let reason):
            return "Argument '\(ToolStandard.echo(name))' is not valid: \(reason)"

        case .notFound(let path):
            return "Nothing exists at '\(ToolStandard.echo(path))'."

        case .notAPDF(let path):
            return """
                '\(ToolStandard.echo(path))' could not be opened as a PDF.

                PDFKit refused it, which usually means it is not really a PDF whatever the
                extension says, or the file is truncated.
                """

        case .pdfEncrypted(let path):
            return """
                '\(ToolStandard.echo(path))' is password-protected, and no password was given or the one given is wrong.

                PDFKit will not read a locked document. Every tool that opens a PDF takes \
                the password as `password`; pdf_get_document reports whether a PDF is locked.
                """

        case .macOSRefused(let path, let writing):
            return Self.macOSRefusal(path: path, writing: writing)

        case .filePermissionRefused(let path, let writing):
            return Self.filePermissionRefusal(path: path, writing: writing)

        case .storeFailure(let detail):
            let shown = detail.count > Self.longestDetail ? String(detail.prefix(Self.longestDetail)) + "…" : detail
            return "PDFKit returned an error: \(shown)"

        case .unknownTool(let name):
            return "'\(ToolStandard.echo(name))' is not a tool of this server."

        case .unknownArguments(let unknown, let allowed, let context):
            let names = unknown.prefix(Self.listedCandidates).map { "'\(ToolStandard.echo($0))'" }
                .joined(separator: ", ")
            let more =
                unknown.count > Self.listedCandidates
                ? " and \(unknown.count - Self.listedCandidates) more" : ""
            let place = context.map { " in \($0)" } ?? ""
            let accepted = allowed.isEmpty ? "none" : allowed.joined(separator: ", ")
            return "Not an argument\(place): \(names)\(more). It accepts: \(accepted)."

        case .timedOut(let seconds, let writes):
            let consequence =
                writes
                ? "The change may still have been made: look at outputURL, or at outputFolder for pdf_render_pages, before trying again."
                : "This call only reads, so nothing was changed."
            return """
                The call did not finish within \(seconds) seconds and was abandoned. \
                \(consequence)

                Ask for less: a smaller page range, fewer items in one call, or a PDF with \
                fewer pages. pdf_status says whether the server still answers at all.
                """

        case .nameMismatch(let expected, let present):
            return """
                expected_name is '\(ToolStandard.echo(expected))' but the file at path is named \
                '\(ToolStandard.echo(present))'. Nothing was changed: check path, or pass the name the file has.
                """

        case .aliasNotFollowed(let problem):
            return problem.localizedDescription

        case .pageOutOfDocument(let argument, let page, let pageCount):
            return """
                \(argument)=\(page) does not exist: this PDF has \(pageCount) \
                page\(pageCount == 1 ? "" : "s"), indexed from 0 to \(Swift.max(pageCount - 1, 0)).
                """
        }
    }

    static let listedCandidates = 5
    static let longestDetail = 1_000

    static func macOSRefusal(path: String, writing: Bool, home: String = UserHome.path) -> String {
        let folders = Folders.reachable(home: home)
        let reach = "The App Sandbox, which macOS enforces, decides what this server can reach: it can \(Folders.summary(folders))."
        guard let folder = Folders.containing(path, in: folders) else {
            let advice = writing ? "Give an output path inside ~/Downloads." : "Copy the file into one of those folders and pass its new path."
            return "macOS refused access to '\(ToolStandard.echo(path))': it is outside the folders this server can reach. \(reach) \(advice)"
        }
        if writing && !folder.canCreateFiles {
            return """
                macOS refused access to '\(ToolStandard.echo(path))': it is inside \(Folders.shortName(folder)), which this server \
                can only read. \(reach) Give an output path inside ~/Downloads.
                """
        }
        guard folder.isProtectedByPrivacy else {
            return """
                macOS refused access to '\(ToolStandard.echo(path))' although it is inside \(Folders.shortName(folder)), which the \
                sandbox allows. The file or its folder may carry a system flag such as Locked in Finder's Get Info, or an access \
                control entry that denies this server.
                """
        }
        return """
            macOS refused access to '\(ToolStandard.echo(path))' although it is inside \(Folders.shortName(folder)), which the \
            sandbox allows. That is macOS's privacy permission, not the file's own permissions: open System Settings → Privacy & \
            Security → Files & Folders → apple-pdf-mcp and turn on \(folder.name). It takes effect at once.
            """
    }

    static func filePermissionRefusal(path: String, writing: Bool) -> String {
        let doing = writing ? "create a file in its folder" : "read it"
        return """
            The file's own permissions do not let this account \(doing): '\(ToolStandard.echo(path))'. macOS reported an ordinary \
            permission error, not a sandbox or privacy refusal, so System Settings is not the fix. Change the permissions of \
            the \(writing ? "folder" : "file"), for example in Finder's Get Info → Sharing & Permissions.
            """
    }
}
