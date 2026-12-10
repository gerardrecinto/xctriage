import Foundation
import XCTest
@testable import XCTriageKit

final class FailureSitePathResolverTests: XCTestCase {

    func test_resolveAcceptsAbsoluteFileInsideRepoRoot() throws {
        let repo = try makeRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        let file = try write("source", to: repo.appendingPathComponent("Sources/Foo.swift"))

        XCTAssertEqual(
            FailureSitePathResolver.resolve(file: file.path, repoRoot: repo.path),
            file.resolvingSymlinksInPath().path
        )
    }

    func test_resolveAcceptsRelativeFileInsideRepoRoot() throws {
        let repo = try makeRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        let file = try write("source", to: repo.appendingPathComponent("Sources/Foo.swift"))

        XCTAssertEqual(
            FailureSitePathResolver.resolve(file: "Sources/Foo.swift", repoRoot: repo.path),
            file.resolvingSymlinksInPath().path
        )
    }

    func test_resolveRejectsParentTraversal() throws {
        let parent = try makeRepo()
        defer { try? FileManager.default.removeItem(at: parent) }
        let repo = parent.appendingPathComponent("repo", isDirectory: true)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        let outside = try write("outside secret", to: parent.appendingPathComponent("outside.swift"))

        XCTAssertNil(FailureSitePathResolver.resolve(file: "../outside.swift", repoRoot: repo.path))
        XCTAssertNil(FailureSitePathResolver.resolve(file: outside.path, repoRoot: repo.path))
    }

    func test_readDoesNotReturnOutsideFileContents() throws {
        let parent = try makeRepo()
        defer { try? FileManager.default.removeItem(at: parent) }
        let repo = parent.appendingPathComponent("repo", isDirectory: true)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        let outside = try write(
            "SDK secret that must not reach the model",
            to: parent.appendingPathComponent("SDK/Headers/Private.h")
        )

        var readPaths: [String] = []
        let absoluteResult = FailureSitePathResolver.read(file: outside.path, repoRoot: repo.path) { path in
            readPaths.append(path)
            return try String(contentsOfFile: path, encoding: .utf8)
        }
        let traversalResult = FailureSitePathResolver.read(file: "../private.swift", repoRoot: repo.path) { path in
            readPaths.append(path)
            return try String(contentsOfFile: path, encoding: .utf8)
        }

        XCTAssertNil(absoluteResult)
        XCTAssertNil(traversalResult)
        XCTAssertTrue(readPaths.isEmpty, "outside file contents must not be read or sent to the model")
    }

    func test_readReturnsContentsForInRepoFile() throws {
        let repo = try makeRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        _ = try write("safe source", to: repo.appendingPathComponent("Sources/Foo.swift"))

        let result = FailureSitePathResolver.read(file: "Sources/Foo.swift", repoRoot: repo.path)
        XCTAssertEqual(result?.contents, "safe source")
        XCTAssertEqual(result?.path, repo.appendingPathComponent("Sources/Foo.swift").path)
    }

    func test_readRejectsSymlinkEscapingRepoRoot() throws {
        let parent = try makeRepo()
        defer { try? FileManager.default.removeItem(at: parent) }
        let repo = parent.appendingPathComponent("repo", isDirectory: true)
        let links = repo.appendingPathComponent("Sources", isDirectory: true)
        try FileManager.default.createDirectory(at: links, withIntermediateDirectories: true)
        let outside = try write("symlink secret", to: parent.appendingPathComponent("outside.swift"))
        let link = links.appendingPathComponent("Linked.swift")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)

        XCTAssertNil(FailureSitePathResolver.resolve(file: "Sources/Linked.swift", repoRoot: repo.path))
        XCTAssertNil(FailureSitePathResolver.read(file: "Sources/Linked.swift", repoRoot: repo.path))
    }

    func test_repoRelativePathReturnsPathWithinRepo() throws {
        let repo = try makeRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        let file = try write("source", to: repo.appendingPathComponent("Sources/Foo.swift"))

        XCTAssertEqual(
            FailureSitePathResolver.repoRelativePath(forResolvedFile: file.path, repoRoot: repo.path),
            "Sources/Foo.swift"
        )
    }

    private func makeRepo() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("xctriage-path-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    @discardableResult
    private func write(_ contents: String, to file: URL) throws -> URL {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try contents.write(to: file, atomically: true, encoding: .utf8)
        return file
    }
}
