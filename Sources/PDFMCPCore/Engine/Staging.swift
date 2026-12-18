import Darwin
import Foundation

enum Staging {

    static func place(at destination: String, produce: (URL) throws -> Void) throws {
        let target = URL(fileURLWithPath: destination)
        let folder = target.deletingLastPathComponent()
        let privateFolder = folder.appendingPathComponent(
            ".apple-pdf-mcp-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: privateFolder, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
        } catch {
            throw failure(error, folder: folder.path)
        }
        defer { try? FileManager.default.removeItem(at: privateFolder) }
        let staged = privateFolder.appendingPathComponent("staged")
        try produce(staged)
        try moveWithoutReplacing(staged, to: target)
    }

    static func moveWithoutReplacing(_ source: URL, to destination: URL) throws {
        let result = source.withUnsafeFileSystemRepresentation { from in
            destination.withUnsafeFileSystemRepresentation { to in
                guard let from, let to else { return Int32(-1) }
                return renamex_np(from, to, UInt32(RENAME_EXCL))
            }
        }
        guard result != 0 else { return }
        let code = errno
        switch code {
        case EEXIST:
            throw ToolError.outputExists(path: destination.path)
        case EPERM:
            throw ToolError.macOSRefused(path: destination.path, writing: true)
        case EACCES:
            throw ToolError.filePermissionRefused(path: destination.path, writing: true)
        case ENOTSUP, ENOSYS, EINVAL:
            throw ToolError.storeFailure(
                "the volume of \(ToolStandard.echo(destination.path)) cannot place a file without risking the replacement of another; choose a folder on another volume")
        default:
            throw ToolError.storeFailure(
                "could not place the file at \(ToolStandard.echo(destination.path)): \(String(cString: strerror(code)))")
        }
    }

    private static func failure(_ error: any Error, folder: String) -> ToolError {
        if let refusal = SystemPathResolver.refusal(of: error, path: folder, writing: true) { return refusal }
        if (error as NSError).code == NSFileNoSuchFileError {
            return ToolError.badArgument(
                name: "outputURL", reason: "its folder '\(ToolStandard.echo(folder))' does not exist")
        }
        return ToolError.storeFailure(
            "could not create a working folder in \(ToolStandard.echo(folder)): \((error as NSError).localizedDescription)"
        )
    }
}
