import Foundation

public struct CanonicalPath: Sendable, Equatable {
    public let path: String

    public init(path: String) {
        self.path = path
    }
}

public enum FolderState: String, Sendable, Equatable {
    case reachable
    case missing
    case macOSRefused
    case modeRefused
}

public protocol PathResolver: Sendable {
    func canonicalise(_ path: String) throws -> CanonicalPath
    func probe(_ path: String) -> FolderState
    func itemExists(_ path: String) -> Bool
}

public struct SystemPathResolver: PathResolver {

    public init() {}

    private var fileManager: FileManager { .default }

    public func canonicalise(_ path: String) throws -> CanonicalPath {
        let expanded = UserHome.expandingTilde(in: path)
        guard expanded.hasPrefix("/") else {
            throw ToolError.badArgument(
                name: "path",
                reason: "'\(ToolStandard.echo(path))' is not absolute. Give a full path, or one starting with ~")
        }

        let standardised = URL(fileURLWithPath: expanded).standardizedFileURL
        if fileManager.fileExists(atPath: standardised.path) {
            return CanonicalPath(path: standardised.resolvingSymlinksInPath().path)
        }

        var missing: [String] = []
        var ancestor = standardised
        while ancestor.path != "/" {
            missing.append(ancestor.lastPathComponent)
            ancestor = ancestor.deletingLastPathComponent()
            if fileManager.fileExists(atPath: ancestor.path) {
                let resolved = missing.reversed().reduce(ancestor.resolvingSymlinksInPath()) {
                    $0.appendingPathComponent($1)
                }
                return CanonicalPath(path: resolved.path)
            }
        }
        return CanonicalPath(path: standardised.path)
    }

    public func probe(_ path: String) -> FolderState {
        let descriptor = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            switch errno {
            case ENOENT, ENOTDIR: return .missing
            case EACCES: return .modeRefused
            default: return .macOSRefused
            }
        }
        close(descriptor)
        return .reachable
    }

    public func itemExists(_ path: String) -> Bool {
        var status = stat()
        return lstat(path, &status) == 0
    }

    static func errnoCode(of error: Error) -> Int32? {
        let bridged = error as NSError
        if bridged.domain == NSPOSIXErrorDomain { return Int32(bridged.code) }
        if let underlying = bridged.userInfo[NSUnderlyingErrorKey] as? NSError, underlying.domain == NSPOSIXErrorDomain {
            return Int32(underlying.code)
        }
        return nil
    }

    static func refusal(of error: Error, path: String, writing: Bool) -> ToolError? {
        switch errnoCode(of: error) {
        case EPERM?: return .macOSRefused(path: path, writing: writing)
        case EACCES?: return .filePermissionRefused(path: path, writing: writing)
        default:
            let bridged = error as NSError
            guard bridged.domain == NSCocoaErrorDomain,
                bridged.code == NSFileReadNoPermissionError || bridged.code == NSFileWriteNoPermissionError
            else { return nil }
            return .macOSRefused(path: path, writing: writing)
        }
    }
}
