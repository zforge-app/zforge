#if os(iOS)
import Foundation
import Testing
import UIKit
@testable import Zforge

/// Extract of selected items asks for the password of an archive whose names are visible and
/// whose contents are encrypted, as Extract All, Quick Look and Share do (CURRENT-STATE
/// “Passwords” on iPhone and iPad; D-116 on the Mac).
///
/// The archive opens without a password (ZIP AES-256 without encrypted names), the user checks
/// one item or several in Edit mode, or picks Extract in a row's menu, and taps Extract: Zforge
/// asks for the password; a wrong one asks again, saying so; Cancel ends the extraction and
/// leaves nothing in the destination; the right one extracts.
///
/// D-122 (corrected 2026-12-15): `MobileAppModel.extract(_:)` called `extractItems` with
/// `password: nil` and without `withPassword`, so the engine's “A password is required” reached
/// the user as an error message and no password was asked for.
@MainActor
@Suite("Mobile Extract of selected items asks for the password", .serialized)
struct MobileSelectedItemsPasswordTests {
    private static let password = "selected-secret"
    private static let suiteName = "ZforgeTestSuite.MobileSelectedItemsPassword"
    private static let contents = ["First.txt": "First secret contents", "Second.txt": "Second secret contents"]

    /// Answers the password prompt from a script and records every prompt and message.
    @MainActor
    final class PasswordPresenter: MobilePresenter {
        struct Prompt: Equatable, CustomStringConvertible {
            let archiveName: String
            let isRetry: Bool
            var description: String { "askPassword(\(archiveName), isRetry: \(isRetry))" }
        }

        /// The answers, in order; nil is Cancel. Running out cancels.
        var answers: [String?] = []
        private(set) var prompts: [Prompt] = []
        private(set) var messages: [String] = []
        private(set) var toasts: [String] = []

        override func askPassword(archiveName: String, isRetry: Bool) async -> String? {
            prompts.append(Prompt(archiveName: archiveName, isRetry: isRetry))
            return answers.isEmpty ? nil : answers.removeFirst()
        }

        /// Folder prompts this suite never expects (the archive's folder is allowed and Extract
        /// To is “Next to the Archive”); answered at once, so one shows as a failure, not a
        /// picker waiting in a window nobody sees.
        private(set) var folderPrompts: [String] = []

        override func askFolderAccess() async -> Bool {
            folderPrompts.append("askFolderAccess")
            return false
        }

        override func pickFolder(startingAt folder: URL) async -> URL? {
            folderPrompts.append("pickFolder(\(folder.lastPathComponent))")
            return nil
        }

        override func askConflict(_ conflict: ArchiveConflict) async -> ArchiveConflictDecision { .cancel }
        override func showMessage(_ title: String) { messages.append(title) }
        override func showProgress(_ title: String, cancel: @escaping () -> Void) -> MobileProgress {
            MobileProgress(title: title, cancel: cancel)
        }
        override func hideProgress(_ progress: MobileProgress) {}
        override func toast(_ title: String, detail: String?) { toasts.append(title) }
    }

    /// `Contents.zip` (two items, names visible, contents encrypted with AES-256) in a folder
    /// Zforge may write into, open in a model without a password.
    @MainActor
    final class Fixture {
        let root: URL
        let folder: URL
        let archive: URL
        let presenter: PasswordPresenter
        let model: MobileAppModel
        let items: [BrowserItem]
        private let defaults: UserDefaults

        init() async throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("MobileSelectedItemsPassword-\(UUID().uuidString)", isDirectory: true)
            folder = root.appendingPathComponent("Archives", isDirectory: true)
            let input = root.appendingPathComponent("Input", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
            let sources = try MobileSelectedItemsPasswordTests.contents.keys.sorted().map { name in
                let url = input.appendingPathComponent(name)
                try Data(MobileSelectedItemsPasswordTests.contents[name]!.utf8).write(to: url)
                return url
            }
            var options = CompressionOptions(format: .zip)
            options.requiresPassword = true
            options.encryptFileNames = false
            options.zipEncryption = .aes256
            archive = folder.appendingPathComponent("Contents.zip")
            try await NativeSevenZipArchiveEngine().createArchive(from: sources, outputURL: archive, options: options,
                password: MobileSelectedItemsPasswordTests.password, progress: { _ in })
            try FileManager.default.removeItem(at: input)

            let suite = MobileSelectedItemsPasswordTests.suiteName
            defaults = try #require(UserDefaults(suiteName: suite))
            defaults.removePersistentDomain(forName: suite)
            let folders = MobileFolderAccess(defaults: defaults)
            // The archive's folder is already allowed: this suite is about the password, not
            // the folder permission (MobileFolderPermissionTests).
            folders.add(folder)
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            presenter = PasswordPresenter(window: UIWindow(windowScene: scene))
            model = MobileAppModel(presenter: presenter, folders: folders,
                                   profiles: MobileCompressionProfiles(defaults: defaults), extractTo: { .nextToArchive })
            await model.openDocument(archive)
            let root = try #require(model.rootLocation, "The archive did not open without a password: \(presenter.messages)")
            items = try await model.items(at: root)
        }

        func named(_ names: [String]) throws -> [BrowserItem] {
            try names.map { name in try #require(items.first { $0.name == name }, "No item named \(name)") }
        }

        /// What the folder holds besides the archive.
        func written() -> [String] {
            let all = (FileManager.default.enumerator(atPath: folder.path)?.allObjects as? [String]) ?? []
            return all.filter { $0 != archive.lastPathComponent }.sorted()
        }

        func contents(of name: String) -> String? {
            try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
        }

        func cleanUp() {
            #expect(presenter.folderPrompts.isEmpty, "Unexpected folder prompts: \(presenter.folderPrompts)")
            model.close()
            model.folders.forgetAll()
            try? FileManager.default.removeItem(at: root)
            defaults.removePersistentDomain(forName: MobileSelectedItemsPasswordTests.suiteName)
        }
    }

    @Test("The archive opens without a password and marks its items encrypted")
    func opensWithoutPassword() async throws {
        let fixture = try await Fixture()
        defer { fixture.cleanUp() }
        #expect(fixture.presenter.prompts.isEmpty)
        #expect(fixture.items.map(\.name) == ["First.txt", "Second.txt"])
        #expect(fixture.items.allSatisfy { $0.encrypted })
    }

    @Test("Extract of one item or several asks for the password, asks again after a wrong one, and extracts with the right one",
          arguments: [["First.txt"], ["First.txt", "Second.txt"]])
    func asksAgainThenExtracts(names: [String]) async throws {
        let fixture = try await Fixture()
        defer { fixture.cleanUp() }
        fixture.presenter.answers = ["wrong-password", Self.password]

        await fixture.model.extract(try fixture.named(names))

        #expect(fixture.presenter.prompts == [
            .init(archiveName: "Contents.zip", isRetry: false), .init(archiveName: "Contents.zip", isRetry: true)
        ], "Prompts: \(fixture.presenter.prompts), messages: \(fixture.presenter.messages)")
        #expect(fixture.presenter.messages.isEmpty, "No error message: the password is asked for")
        #expect(fixture.written() == names.sorted())
        for name in names {
            #expect(fixture.contents(of: name) == Self.contents[name])
        }
        #expect(fixture.presenter.toasts == [AppLocalization.string("Items extracted successfully.")])
    }

    @Test("Cancelling the password prompt ends the extraction silently and writes nothing",
          arguments: [["First.txt"], ["First.txt", "Second.txt"]])
    func cancelWritesNothing(names: [String]) async throws {
        let fixture = try await Fixture()
        defer { fixture.cleanUp() }
        fixture.presenter.answers = [nil]

        await fixture.model.extract(try fixture.named(names))

        #expect(fixture.written().isEmpty, "A cancelled extraction left \(fixture.written())")
        #expect(fixture.presenter.toasts.isEmpty)
        #expect(fixture.presenter.prompts == [.init(archiveName: "Contents.zip", isRetry: false)])
        #expect(fixture.presenter.messages.isEmpty, "Cancel ends the extraction silently: \(fixture.presenter.messages)")
    }

    @Test("Cancelling after a wrong password writes nothing either")
    func cancelAfterWrongPasswordWritesNothing() async throws {
        let fixture = try await Fixture()
        defer { fixture.cleanUp() }
        fixture.presenter.answers = ["wrong-password", nil]

        await fixture.model.extract(try fixture.named(["First.txt", "Second.txt"]))

        #expect(fixture.written().isEmpty, "A cancelled extraction left \(fixture.written())")
        #expect(fixture.presenter.toasts.isEmpty)
        #expect(fixture.presenter.prompts == [
            .init(archiveName: "Contents.zip", isRetry: false), .init(archiveName: "Contents.zip", isRetry: true)
        ])
        #expect(fixture.presenter.messages.isEmpty)
    }

    @Test("Once the right password is given, a second Extract does not ask again")
    func passwordIsKeptForTheSession() async throws {
        let fixture = try await Fixture()
        defer { fixture.cleanUp() }
        fixture.presenter.answers = [Self.password]
        await fixture.model.extract(try fixture.named(["First.txt"]))

        await fixture.model.extract(try fixture.named(["Second.txt"]))

        #expect(fixture.presenter.prompts == [.init(archiveName: "Contents.zip", isRetry: false)],
                "The second extraction asked again: \(fixture.presenter.prompts)")
        #expect(fixture.written() == ["First.txt", "Second.txt"])
    }
}
#endif
