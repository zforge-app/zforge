import Foundation
import Testing
@testable import Zforge

/// A single item (a preview, a shared file, an inner archive's own copy) is extracted to a file
/// that does not exist yet, inside a folder that does. Foundation resolves the two differently:
/// an existing folder loses its symbolic links and a leading `/private`, while the path of a
/// file not created yet comes back as given. The file then no longer looked contained in its
/// own folder and the extraction failed with “The archive could not be read.”
///
/// The temporary directory of an iPhone or iPad is spelled `/private/var/mobile/…`, so there
/// nothing inside an archive could be previewed, shared, or opened as an archive (D-118). The
/// Mac and the Simulator spell theirs without `/private`, which is why only a device showed it;
/// a temporary directory reached through a symbolic link shows it everywhere.
@Suite("Single-item extraction into a folder whose path resolves to another spelling (D-118)")
struct ArchiveOutputPathSpellingTests {
    /// How the folder the engine writes into is named, against how Foundation resolves it.
    enum Spelling: String, CaseIterable, CustomTestStringConvertible, Sendable {
        /// Reached through a symbolic link.
        case symbolicLink
        /// Spelled with the leading `/private` of an iOS container.
        case privatePrefix

        var testDescription: String { rawValue }

        /// The spellings the test host's temporary directory can take. A symbolic link works
        /// everywhere. `/private` exists only above `/var`: a device's temporary directory has
        /// it, the sandboxed Mac test host's and the Simulator's are under `/Users`, where the
        /// link stands for it (Foundation treats both the same way).
        static var available: [Spelling] {
            allCases.filter { $0 != .privatePrefix || privateSpelling(of: FileManager.default.temporaryDirectory) != nil }
        }

        /// `/private/var/…` for a folder under `/var` or already spelled so.
        static func privateSpelling(of folder: URL) -> String? {
            let path = folder.path
            if path.hasPrefix("/private/var/") { return path }
            return path.hasPrefix("/var/") ? "/private" + path : nil
        }
    }

    /// A real folder and the other spelling of it the tests hand to the engine.
    private struct Workspace {
        let base: URL
        /// The folder under the spelling being tested; it resolves to another path.
        let spelled: URL

        init(_ spelling: Spelling) throws {
            let fileManager = FileManager.default
            base = fileManager.temporaryDirectory.appendingPathComponent("ZforgeSpelling-\(UUID().uuidString)", isDirectory: true)
            let real = base.appendingPathComponent("Real", isDirectory: true)
            try fileManager.createDirectory(at: real, withIntermediateDirectories: true)
            switch spelling {
            case .symbolicLink:
                spelled = base.appendingPathComponent("Link", isDirectory: true)
                try fileManager.createSymbolicLink(at: spelled, withDestinationURL: real)
            case .privatePrefix:
                spelled = URL(fileURLWithPath: try #require(Spelling.privateSpelling(of: real)), isDirectory: true)
            }
            // The scenario itself: the folder resolves to a path other than the one given.
            #expect(spelled.resolvingSymlinksInPath().path != spelled.path)
        }

        func folder(_ name: String) throws -> URL {
            let url = spelled.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }

        func cleanUp() { try? FileManager.default.removeItem(at: base) }
    }

    /// The engine's own file manager, with the temporary directory an iOS container has.
    private final class SpelledTemporaryDirectory: FileManager {
        private let directory: URL

        init(_ directory: URL) {
            self.directory = directory
            super.init()
        }

        override var temporaryDirectory: URL { directory }
    }

    private static let hello = Data("Hello from Zforge.\n".utf8)
    private static let nested = Data("Nested fixture.\n".utf8)

    private var sample: URL { TestFixtures.directory.appendingPathComponent("sample-root.zip") }

    // MARK: Engine (what the archive screen calls)

    @Test("A file inside an archive is materialized for preview and for sharing", arguments: Spelling.available)
    func materializedItem(spelling: Spelling) async throws {
        let workspace = try Workspace(spelling)
        defer { workspace.cleanUp() }
        let engine = NativeSevenZipArchiveEngine(fileManager: SpelledTemporaryDirectory(try workspace.folder("tmp")))
        let opened = try await engine.openArchive(at: sample, password: nil)
        let item = try #require(try await engine.items(at: opened.address).first { $0.name == "hello.txt" })

        let preview = try await engine.materialize(item: item, purpose: .preview, automaticLimit: nil, password: nil)
        #expect(try Data(contentsOf: preview) == Self.hello)
        #expect(preview.lastPathComponent == "hello.txt")

        let shared = try await engine.materialize(item: item, purpose: .openExternally, automaticLimit: nil, password: nil)
        #expect(try Data(contentsOf: shared) == Self.hello)
        #expect(shared != preview)

        // The second preview of the same item is the file already written.
        #expect(try await engine.materialize(item: item, purpose: .preview, automaticLimit: nil, password: nil) == preview)
        await engine.closeSession(opened.address.sessionID)
    }

    @Test("An archive inside an archive opens from its own copy", arguments: Spelling.available)
    func innerArchive(spelling: Spelling) async throws {
        let workspace = try Workspace(spelling)
        defer { workspace.cleanUp() }
        let engine = NativeSevenZipArchiveEngine(fileManager: SpelledTemporaryDirectory(try workspace.folder("tmp")))
        let outer = try await engine.openArchive(
            at: TestFixtures.directory.appendingPathComponent("nested.7z"), password: nil)
        let inner = try #require(try await engine.items(at: outer.address).first { $0.name == "inner.zip" })

        let opened = try await engine.openInnerArchive(item: inner, password: nil)
        let items = try await engine.items(at: opened.address)
        #expect(!items.isEmpty)
        let file = try #require(items.first { !$0.isDirectory })
        let url = try await engine.materialize(item: file, purpose: .preview, automaticLimit: nil, password: nil)
        #expect(FileManager.default.fileExists(atPath: url.path))
        await engine.closeSession(opened.address.sessionID)
        await engine.closeSession(outer.address.sessionID)
    }

    @Test("Selected items and the whole archive extract into such a folder", arguments: Spelling.available)
    func extractedItems(spelling: Spelling) async throws {
        let workspace = try Workspace(spelling)
        defer { workspace.cleanUp() }
        let engine = NativeSevenZipArchiveEngine(fileManager: SpelledTemporaryDirectory(try workspace.folder("tmp")))
        let opened = try await engine.openArchive(at: sample, password: nil)
        let items = try await engine.items(at: opened.address)

        // Extract: the selected items, next to the archive.
        let selection = try workspace.folder("Selection")
        try await engine.extractItems(items, to: selection, password: nil,
            resolveConflict: { _ in .cancel }, progress: { _ in })
        #expect(try Data(contentsOf: selection.appendingPathComponent("hello.txt")) == Self.hello)
        #expect(try Data(contentsOf: selection.appendingPathComponent("Folder/nested.txt")) == Self.nested)

        // Extract All: a folder named after the archive, created by the extraction.
        let whole = workspace.spelled.appendingPathComponent("sample-root", isDirectory: true)
        try await engine.extractArchive(at: sample, to: whole, password: nil,
            resolveConflict: { _ in .cancel }, progress: { _ in })
        #expect(try Data(contentsOf: whole.appendingPathComponent("hello.txt")) == Self.hello)
        #expect(try Data(contentsOf: whole.appendingPathComponent("Folder/nested.txt")) == Self.nested)
        await engine.closeSession(opened.address.sessionID)
    }

    // MARK: Native backend (the containment the engine relies on)

    @Test("One item is written to the exact file asked for, inside the folder", arguments: Spelling.available)
    func outputFile(spelling: Spelling) async throws {
        let workspace = try Workspace(spelling)
        defer { workspace.cleanUp() }
        let folder = try workspace.folder("Preview")
        let output = folder.appendingPathComponent("renamed.txt")
        try await NativeSevenZipBackend().extract(at: sample, password: nil, paths: ["hello.txt"],
            destination: folder, outputFile: output)
        #expect(try Data(contentsOf: output) == Self.hello)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["renamed.txt"])
    }

    @Test("A promised file that does not exist yet is the only path written", arguments: Spelling.available)
    func promisedFile(spelling: Spelling) async throws {
        let workspace = try Workspace(spelling)
        defer { workspace.cleanUp() }
        let folder = try workspace.folder("Promise")
        let promised = folder.appendingPathComponent("promised.txt")
        try await NativeSevenZipBackend().extract(at: sample, password: nil, paths: ["hello.txt"],
            destination: promised, outputFile: promised)
        #expect(try Data(contentsOf: promised) == Self.hello)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["promised.txt"])
    }

    @Test("A file outside the folder stays refused", arguments: Spelling.available)
    func outputFileOutsideFolder(spelling: Spelling) async throws {
        let workspace = try Workspace(spelling)
        defer { workspace.cleanUp() }
        let folder = try workspace.folder("Output")
        let sibling = try workspace.folder("Sibling")
        for outside in [workspace.spelled.appendingPathComponent("Escaped.txt"),
                        sibling.appendingPathComponent("Escaped.txt"),
                        folder.appendingPathComponent("../Sibling/Escaped.txt")] {
            await #expect(throws: (any Error).self) {
                try await NativeSevenZipBackend().extract(at: sample, password: nil, paths: ["hello.txt"],
                    destination: folder, outputFile: outside)
            }
            #expect(!FileManager.default.fileExists(atPath: outside.path))
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: sibling.path).isEmpty)
    }

    @Test("A link standing where the file goes cannot redirect it", arguments: Spelling.available)
    func outputFileOverLink(spelling: Spelling) async throws {
        let workspace = try Workspace(spelling)
        defer { workspace.cleanUp() }
        let folder = try workspace.folder("Output")
        let target = try workspace.folder("Outside").appendingPathComponent("target.txt")
        try Data("outside".utf8).write(to: target)
        let output = folder.appendingPathComponent("hello.txt")
        try FileManager.default.createSymbolicLink(at: output, withDestinationURL: target)
        await #expect(throws: (any Error).self) {
            try await NativeSevenZipBackend().extract(at: sample, password: nil, paths: ["hello.txt"],
                destination: folder, outputFile: output)
        }
        #expect(try Data(contentsOf: target) == Data("outside".utf8))
    }
}
