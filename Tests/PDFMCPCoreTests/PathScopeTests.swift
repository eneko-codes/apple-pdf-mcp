import Foundation
import Testing

@testable import PDFMCPCore

struct StubResolver: PathResolver {

    var resolutions: [String: String] = [:]
    var existing: Set<String> = []
    var states: [String: FolderState] = [:]

    func canonicalise(_ path: String) throws -> CanonicalPath {
        let expanded = (path as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else {
            throw ToolError.badArgument(name: "path", reason: "it is not absolute")
        }
        return CanonicalPath(
            path: resolutions[expanded] ?? (expanded as NSString).standardizingPath)
    }

    func probe(_ path: String) -> FolderState { states[path] ?? .reachable }

    func itemExists(_ path: String) -> Bool { existing.contains(path) }
}

@Suite("Path scope")
struct PathScopeTests {

    private func scope(_ resolver: StubResolver = StubResolver()) -> PathScope {
        PathScope(resolver: resolver)
    }

    private func refusal(_ body: () throws -> Any) -> ToolError? {
        do {
            _ = try body()
            return nil
        } catch {
            return error as? ToolError
        }
    }

    @Test("A path resolves to where it lands, never to the string that was written")
    func resolvesCanonically() throws {
        let landing = StubResolver(resolutions: ["/Users/invented/Documents/shortcut": "/private/tmp/invented/file.pdf"])
        #expect(try scope(landing).resolve("/Users/invented/Documents/shortcut").path == "/private/tmp/invented/file.pdf")
        #expect(
            try scope().resolve("/Users/invented/Documents/drafts/../report.pdf").path
                == "/Users/invented/Documents/report.pdf")
    }

    @Test("What the system says about a path decides the refusal and names the path")
    func systemStates() {
        let path = "/Users/invented/Documents/report.pdf"
        let cases: [(FolderState, ToolError)] = [
            (.missing, .notFound(path: path)),
            (.macOSRefused, .macOSRefused(path: path, writing: false)),
            (.modeRefused, .filePermissionRefused(path: path, writing: false)),
        ]
        for (state, expected) in cases {
            #expect(refusal { try scope(StubResolver(states: [path: state])).resolve(path) } == expected, "\(state)")
        }
    }

    @Test("An empty path is refused")
    func emptyPathIsRefused() {
        #expect(
            refusal { try scope().resolve("   ") } == .badArgument(name: "path", reason: "it is empty"))
    }

    @Test("An empty output path is refused")
    func emptyOutputPathIsRefused() {
        #expect(
            refusal { try scope().resolveForWrite("   ") }
                == .badArgument(name: "outputURL", reason: "it is empty"))
    }

    @Test("An output where anything exists is refused")
    func existingOutputIsRefused() {
        let taken = "/Users/invented/Downloads/report.pdf"
        #expect(
            refusal { try scope(StubResolver(existing: [taken])).resolveForWrite(taken) }
                == .outputExists(path: taken))
    }

    @Test("An output path that resolves to a source is refused, in any case, and no other is")
    func outputMustDifferFromItsSources() throws {
        let both = scope()
        let source = try both.resolve("/Users/invented/Documents/report.pdf")
        let same = try both.resolveForWrite("/Users/invented/Documents/drafts/../report.pdf")
        #expect(
            refusal { try both.requireDistinct(same, from: [source]) }
                == .outputIsSource(path: "/Users/invented/Documents/report.pdf"))
        let otherCase = try both.resolveForWrite("/Users/invented/Documents/REPORT.pdf")
        #expect(
            refusal { try both.requireDistinct(otherCase, from: [source]) }
                == .outputIsSource(path: "/Users/invented/Documents/REPORT.pdf"))
        let other = try both.resolveForWrite("/Users/invented/Documents/report-signed.pdf")
        try both.requireDistinct(other, from: [source])
    }

    @Test("A refusal by macOS names the tool that lets the person choose the folder")
    func refusalWording() {
        let folders = ChosenFolders(paths: ["/Users/invented/Work"], canWrite: true)
        let outside = ToolError.macOSRefusal(path: "/etc/a.pdf", folders: folders)
        #expect(outside.contains("outside the folders the person chose"))
        #expect(outside.contains("/Users/invented/Work"))
        #expect(outside.contains("pdf_choose_folder"))
        #expect(!ToolError.macOSRefusal(path: "/Users/invented/Work/a.pdf", folders: folders).contains("pdf_choose_folder"))
    }

    @Test("A mode refusal is not sent to System Settings")
    func modeRefusal() {
        #expect(!ToolError.filePermissionRefusal(path: "/a.pdf", writing: false).contains("Files & Folders"))
    }
}
