import Foundation

public struct ScopedPath: Sendable, Equatable, Hashable {
    public let path: String

    fileprivate init(path: String) {
        self.path = path
    }
}

public struct WriteScopedPath: Sendable, Equatable, Hashable {
    public let path: String

    fileprivate init(path: String) {
        self.path = path
    }
}

public struct PathScope: Sendable {
    private let resolver: any PathResolver

    public init(resolver: any PathResolver) {
        self.resolver = resolver
    }

    private static func normalise(_ path: String) -> String {
        guard path.count > 1, path.hasSuffix("/") else { return path }
        return String(path.dropLast())
    }

    private func followingAliases(_ path: String, includingLast: Bool = true) throws -> String {
        let expanded = UserHome.expandingTilde(in: path)
        guard expanded.hasPrefix("/") else { return path }
        do {
            return try FinderAlias.following(
                URL(fileURLWithPath: expanded).standardizedFileURL.path, includingLast: includingLast
            ) { resolver.probe($0) == .reachable }
        } catch let problem as FinderAlias.Problem {
            throw ToolError.aliasNotFollowed(problem)
        }
    }

    public func resolve(_ raw: String, argument: String = "path") throws -> ScopedPath {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ToolError.badArgument(name: argument, reason: "it is empty")
        }
        let path = Self.normalise(try resolver.canonicalise(try followingAliases(trimmed)).path)
        switch resolver.probe(path) {
        case .reachable: return ScopedPath(path: path)
        case .missing: throw ToolError.notFound(path: path)
        case .macOSRefused: throw ToolError.macOSRefused(path: path, writing: false)
        case .modeRefused: throw ToolError.filePermissionRefused(path: path, writing: false)
        }
    }

    public func resolveForWrite(
        _ raw: String, argument: String = "outputURL", avoiding sources: [ScopedPath] = [],
        mustBeNew: Bool = true
    ) throws -> WriteScopedPath {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ToolError.badArgument(name: argument, reason: "it is empty")
        }
        let followed = try followingAliases(trimmed, includingLast: !mustBeNew)
        let path = Self.normalise(try resolver.canonicalise(followed).path)
        let output = WriteScopedPath(path: path)
        try requireDistinct(output, from: sources)
        if mustBeNew, resolver.itemExists(path) {
            throw ToolError.outputExists(path: path)
        }
        return output
    }

    public func requireDistinct(_ output: WriteScopedPath, from sources: [ScopedPath]) throws {
        func key(_ path: String) -> String {
            path.precomposedStringWithCanonicalMapping.lowercased()
        }
        guard !sources.contains(where: { key($0.path) == key(output.path) }) else {
            throw ToolError.outputIsSource(path: output.path)
        }
    }
}
