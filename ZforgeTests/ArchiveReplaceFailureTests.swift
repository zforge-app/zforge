import Foundation
import Testing
@testable import Zforge

/// Replace keeps the file it was to replace when the extraction fails (shared engine, Mac and
/// iPhone/iPad).
///
/// The user chose Replace for an item whose name is already taken in the destination, so the
/// file there is to give way to the item extracted from the archive, not to nothing. When the
/// extraction then fails (a wrong password, a damaged item, a cancellation), the user's file
/// must still be there, byte for byte.
///
/// The engine extracts each replacement beside the user's file and swaps them only once the
/// whole extraction succeeded (D-121, corrected 2026-12-15; before, it deleted the files before
/// 7-Zip started).
///
/// Out of space is not simulated: it needs a volume that fills during the extraction, which
/// neither the Mac test host nor the iOS Simulator can make without mounting a disk image.
@Suite("Replace keeps the existing file when the extraction fails")
struct ArchiveReplaceFailureTests {
    private static let password = "replace-secret"
    /// The bytes of the user's own file, which the extraction must not lose. Not text only, so
    /// the comparison is byte for byte.
    private static let original = Data("The user's own Secret.txt, kept in the destination.\n".utf8) + Data([0x00, 0xFF, 0x7F, 0x80])

    /// A destination folder holding the user's `Secret.txt`, and an archive whose `Secret.txt`
    /// conflicts with it.
    private final class Fixture: @unchecked Sendable {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReplaceFailure-\(UUID().uuidString)")
        let destination: URL
        let archive: URL
        let engine = NativeSevenZipArchiveEngine()

        /// - Parameter encrypted: the item's contents are encrypted (ZIP AES-256), its name is not.
        init(encrypted: Bool) async throws {
            destination = root.appendingPathComponent("Destination", isDirectory: true)
            let input = root.appendingPathComponent("Input", isDirectory: true)
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
            let source = input.appendingPathComponent("Secret.txt")
            try Data("The archive's Secret.txt".utf8).write(to: source)
            var options = CompressionOptions(format: .zip)
            if encrypted {
                options.requiresPassword = true
                options.encryptFileNames = false
                options.zipEncryption = .aes256
            }
            archive = root.appendingPathComponent("Contents.zip")
            try await engine.createArchive(from: [source], outputURL: archive, options: options,
                password: encrypted ? ArchiveReplaceFailureTests.password : nil, progress: { _ in })
            try ArchiveReplaceFailureTests.original.write(to: destination.appendingPathComponent("Secret.txt"))
        }

        /// The damaged `corrupt-item.zip` fixture (its one item fails its CRC check), with the
        /// user's `corrupt.txt` in the destination.
        init(damaged: Void) throws {
            destination = root.appendingPathComponent("Destination", isDirectory: true)
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            archive = root.appendingPathComponent("corrupt-item.zip")
            try FileManager.default.copyItem(at: TestFixtures.directory.appendingPathComponent("corrupt-item.zip"), to: archive)
            try ArchiveReplaceFailureTests.original.write(to: destination.appendingPathComponent("corrupt.txt"))
        }

        func kept(_ name: String) -> Data? {
            try? Data(contentsOf: destination.appendingPathComponent(name))
        }

        /// Every name in the destination, hidden ones included: a replacement written beside
        /// the user's file must not be left behind.
        var names: [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: destination.path)) ?? []).sorted()
        }

        func cleanUp() async {
            await engine.closeAllSessions()
            try? FileManager.default.removeItem(at: root)
        }
    }

    /// Records the conflicts the engine asked about and answers Replace.
    private final class ReplaceAnswers: @unchecked Sendable {
        private let lock = NSLock()
        private var names: [String] = []
        var asked: [String] { lock.withLock { names } }

        var resolver: ArchiveConflictResolver {
            { conflict in
                self.lock.withLock { self.names.append(conflict.destinationURL.lastPathComponent) }
                return .replace(applyToAll: false)
            }
        }
    }

    /// Runs `body` in a task of its own and returns its error; nil when it succeeded.
    private static func failure(of body: @escaping @Sendable () async throws -> Void) async -> Error? {
        await Task { () -> Error? in
            do {
                try await body()
                return nil
            } catch {
                return error
            }
        }.value
    }

    // MARK: - Extract All (`extractArchive`)

    @Test("Extract All: Replace, then a wrong password, keeps the existing file")
    func extractArchiveWrongPassword() async throws {
        let fixture = try await Fixture(encrypted: true)
        let answers = ReplaceAnswers()

        let error = await Self.failure {
            try await fixture.engine.extractArchive(at: fixture.archive, to: fixture.destination,
                password: "wrong-password", resolveConflict: answers.resolver, progress: { _ in })
        }

        #expect(error as? ArchiveEngineError == .invalidPassword, "The extraction did not fail as expected: \(String(describing: error))")
        #expect(answers.asked == ["Secret.txt"], "Replace was not chosen for the conflicting file")
        #expect(fixture.kept("Secret.txt") == Self.original, "The user's file was lost")
        #expect(fixture.names == ["Secret.txt"], "Something was left in the destination")
        await fixture.cleanUp()
    }

    @Test("Extract All: Replace, then a damaged item, keeps the existing file")
    func extractArchiveDamagedItem() async throws {
        let fixture = try Fixture(damaged: ())
        let answers = ReplaceAnswers()

        let error = await Self.failure {
            try await fixture.engine.extractArchive(at: fixture.archive, to: fixture.destination,
                password: nil, resolveConflict: answers.resolver, progress: { _ in })
        }

        #expect(error != nil, "The damaged item extracted without an error")
        #expect(answers.asked == ["corrupt.txt"], "Replace was not chosen for the conflicting file")
        #expect(fixture.kept("corrupt.txt") == Self.original, "The user's file was lost or overwritten with damaged data")
        #expect(fixture.names == ["corrupt.txt"], "Something was left in the destination")
        await fixture.cleanUp()
    }

    @Test("Extract All: Replace, then Cancel as the extraction starts, keeps the existing file")
    func extractArchiveCancelled() async throws {
        let fixture = try await Fixture(encrypted: false)
        let answers = ReplaceAnswers()

        // Cancel in the progress panel as the extraction starts: the operation's task is
        // cancelled, as `MobileAppModel.cancelOperation` and the Mac's progress do.
        let error = await Self.failure {
            try await fixture.engine.extractArchive(at: fixture.archive, to: fixture.destination,
                password: nil, resolveConflict: answers.resolver, progress: { update in
                    if update.phase == .extracting, update.fraction == 0 { withUnsafeCurrentTask { $0?.cancel() } }
                })
        }

        #expect(error is CancellationError || error as? ArchiveEngineError == .cancelled,
                "The extraction was not cancelled: \(String(describing: error))")
        #expect(answers.asked == ["Secret.txt"], "Replace was not chosen for the conflicting file")
        #expect(fixture.kept("Secret.txt") == Self.original, "The user's file was lost")
        #expect(fixture.names == ["Secret.txt"], "Something was left in the destination")
        await fixture.cleanUp()
    }

    // MARK: - Extract of selected items (`extractItems`)

    @Test("Extract of selected items: Replace, then a wrong password, keeps the existing file")
    func extractItemsWrongPassword() async throws {
        let fixture = try await Fixture(encrypted: true)
        let answers = ReplaceAnswers()
        let opened = try await fixture.engine.openArchive(at: fixture.archive, password: nil)
        let item = try #require(try await fixture.engine.items(at: opened.address).first { $0.name == "Secret.txt" })

        let error = await Self.failure {
            try await fixture.engine.extractItems([item], to: fixture.destination, password: "wrong-password",
                resolveConflict: answers.resolver, progress: { _ in })
        }

        #expect(error as? ArchiveEngineError == .invalidPassword, "The extraction did not fail as expected: \(String(describing: error))")
        #expect(answers.asked == ["Secret.txt"], "Replace was not chosen for the conflicting file")
        #expect(fixture.kept("Secret.txt") == Self.original, "The user's file was lost")
        #expect(fixture.names == ["Secret.txt"], "Something was left in the destination")
        await fixture.cleanUp()
    }

    @Test("Extract of selected items: Replace, then a damaged item, keeps the existing file")
    func extractItemsDamagedItem() async throws {
        let fixture = try Fixture(damaged: ())
        let answers = ReplaceAnswers()
        let opened = try await fixture.engine.openArchive(at: fixture.archive, password: nil)
        let item = try #require(try await fixture.engine.items(at: opened.address).first { $0.name == "corrupt.txt" })

        let error = await Self.failure {
            try await fixture.engine.extractItems([item], to: fixture.destination, password: nil,
                resolveConflict: answers.resolver, progress: { _ in })
        }

        #expect(error != nil, "The damaged item extracted without an error")
        #expect(answers.asked == ["corrupt.txt"], "Replace was not chosen for the conflicting file")
        #expect(fixture.kept("corrupt.txt") == Self.original, "The user's file was lost or overwritten with damaged data")
        #expect(fixture.names == ["corrupt.txt"], "Something was left in the destination")
        await fixture.cleanUp()
    }

    @Test("Extract of selected items: Replace, then Cancel as the extraction starts, keeps the existing file")
    func extractItemsCancelled() async throws {
        let fixture = try await Fixture(encrypted: false)
        let answers = ReplaceAnswers()
        let opened = try await fixture.engine.openArchive(at: fixture.archive, password: nil)
        let item = try #require(try await fixture.engine.items(at: opened.address).first { $0.name == "Secret.txt" })

        let error = await Self.failure {
            try await fixture.engine.extractItems([item], to: fixture.destination, password: nil,
                resolveConflict: answers.resolver, progress: { update in
                    if update.phase == .extracting, update.fraction == 0 { withUnsafeCurrentTask { $0?.cancel() } }
                })
        }

        #expect(error is CancellationError || error as? ArchiveEngineError == .cancelled,
                "The extraction was not cancelled: \(String(describing: error))")
        #expect(answers.asked == ["Secret.txt"], "Replace was not chosen for the conflicting file")
        #expect(fixture.kept("Secret.txt") == Self.original, "The user's file was lost")
        #expect(fixture.names == ["Secret.txt"], "Something was left in the destination")
        await fixture.cleanUp()
    }

    // MARK: - The contract's other side

    @Test("Replace with the right password replaces the existing file with the archive's", arguments: [false, true])
    func replaceSucceeds(selectedItems: Bool) async throws {
        let fixture = try await Fixture(encrypted: true)
        let answers = ReplaceAnswers()

        if selectedItems {
            let opened = try await fixture.engine.openArchive(at: fixture.archive, password: nil)
            let item = try #require(try await fixture.engine.items(at: opened.address).first { $0.name == "Secret.txt" })
            try await fixture.engine.extractItems([item], to: fixture.destination, password: Self.password,
                resolveConflict: answers.resolver, progress: { _ in })
        } else {
            try await fixture.engine.extractArchive(at: fixture.archive, to: fixture.destination,
                password: Self.password, resolveConflict: answers.resolver, progress: { _ in })
        }

        #expect(answers.asked == ["Secret.txt"])
        #expect(fixture.kept("Secret.txt") == Data("The archive's Secret.txt".utf8))
        #expect(fixture.names == ["Secret.txt"], "Something was left in the destination")
        await fixture.cleanUp()
    }

    @Test("Replace of a link replaces the link, not the file it points to", arguments: [false, true])
    func replaceLink(selectedItems: Bool) async throws {
        let fixture = try await Fixture(encrypted: false)
        let answers = ReplaceAnswers()
        let outside = fixture.root.appendingPathComponent("Outside.txt")
        try Self.original.write(to: outside)
        let link = fixture.destination.appendingPathComponent("Secret.txt")
        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)

        if selectedItems {
            let opened = try await fixture.engine.openArchive(at: fixture.archive, password: nil)
            let item = try #require(try await fixture.engine.items(at: opened.address).first { $0.name == "Secret.txt" })
            try await fixture.engine.extractItems([item], to: fixture.destination, password: nil,
                resolveConflict: answers.resolver, progress: { _ in })
        } else {
            try await fixture.engine.extractArchive(at: fixture.archive, to: fixture.destination,
                password: nil, resolveConflict: answers.resolver, progress: { _ in })
        }

        #expect(answers.asked == ["Secret.txt"])
        let values = try link.resourceValues(forKeys: [.isSymbolicLinkKey])
        #expect(values.isSymbolicLink == false, "The link is still there")
        #expect(fixture.kept("Secret.txt") == Data("The archive's Secret.txt".utf8))
        #expect(try Data(contentsOf: outside) == Self.original, "The file the link pointed to was changed")
        #expect(fixture.names == ["Secret.txt"], "Something was left in the destination")
        await fixture.cleanUp()
    }

    @Test("Replace of a folder with a file of its name replaces the folder once extracted", arguments: [false, true])
    func replaceFolder(selectedItems: Bool) async throws {
        let fixture = try await Fixture(encrypted: false)
        let answers = ReplaceAnswers()
        let folder = fixture.destination.appendingPathComponent("Secret.txt", isDirectory: true)
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try Self.original.write(to: folder.appendingPathComponent("Inside.txt"))

        if selectedItems {
            let opened = try await fixture.engine.openArchive(at: fixture.archive, password: nil)
            let item = try #require(try await fixture.engine.items(at: opened.address).first { $0.name == "Secret.txt" })
            try await fixture.engine.extractItems([item], to: fixture.destination, password: nil,
                resolveConflict: answers.resolver, progress: { _ in })
        } else {
            try await fixture.engine.extractArchive(at: fixture.archive, to: fixture.destination,
                password: nil, resolveConflict: answers.resolver, progress: { _ in })
        }

        #expect(answers.asked == ["Secret.txt"])
        #expect(fixture.kept("Secret.txt") == Data("The archive's Secret.txt".utf8))
        #expect(fixture.names == ["Secret.txt"], "Something was left in the destination")
        await fixture.cleanUp()
    }
}
