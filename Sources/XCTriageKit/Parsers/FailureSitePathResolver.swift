import Foundation

// Resolves and reads failure-site files only when their canonical path stays
// inside repoRoot. Absolute diagnostic paths are accepted only when they
// identify files in that checkout; SDK and other outside paths are rejected.
public enum FailureSitePathResolver {
    public static func resolve(file: String, repoRoot: String) -> String? {
        let input = URL(fileURLWithPath: file)
        guard !input.pathComponents.contains("..") else { return nil }

        let root = URL(fileURLWithPath: repoRoot, isDirectory: true)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return nil
        }

        let candidate = NSString(string: file).isAbsolutePath
            ? input
            : root.appendingPathComponent(file)
        let canonicalFile = candidate.standardizedFileURL.resolvingSymlinksInPath().standardizedFileURL
        guard isWithinRoot(canonicalFile.path, root: root.path),
              FileManager.default.fileExists(atPath: canonicalFile.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            return nil
        }
        return canonicalFile.path
    }

    /// Returns file contents only after canonical containment and symlink
    /// checks succeed. Remediation uses this so rejected paths never reach the
    /// model request.
    public static func read(file: String, repoRoot: String) -> (path: String, contents: String)? {
        read(file: file, repoRoot: repoRoot) { path in
            try String(contentsOfFile: path, encoding: .utf8)
        }
    }

    static func read(
        file: String,
        repoRoot: String,
        readContents: (String) throws -> String
    ) -> (path: String, contents: String)? {
        guard let path = resolve(file: file, repoRoot: repoRoot),
              let contents = try? readContents(path) else {
            return nil
        }
        return (path, contents)
    }

    // The inverse: given a resolved in-repository file path, compute its
    // relative path for the model prompt and patch headers.
    public static func repoRelativePath(forResolvedFile resolvedFile: String, repoRoot: String) -> String {
        let root = URL(fileURLWithPath: repoRoot, isDirectory: true)
            .standardizedFileURL
            .resolvingSymlinksInPath()
            .path
        let canonicalFile = URL(fileURLWithPath: resolvedFile)
            .standardizedFileURL
            .resolvingSymlinksInPath()
            .path
        let prefix = root.hasSuffix("/") ? root : root + "/"
        guard isWithinRoot(canonicalFile, root: root) else { return canonicalFile }
        return String(canonicalFile.dropFirst(prefix.count))
    }

    private static func isWithinRoot(_ path: String, root: String) -> Bool {
        let prefix = root.hasSuffix("/") ? root : root + "/"
        return path.hasPrefix(prefix)
    }
}
