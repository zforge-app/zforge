#if os(iOS)
import Foundation
import Testing
import UIKit
@testable import Zforge

/// Answers the model's prompts and records what it was asked to show, in order.
@MainActor
final class ScriptedPresenter: MobilePresenter {
    enum Event: Equatable, CustomStringConvertible {
        case askedFolderAccess
        case pickedFolder(startingAt: String)
        case progressShown(String)
        case progressHidden
        case message(String)
        case toast(String, String?)

        var description: String {
            switch self {
            case .askedFolderAccess: "askedFolderAccess"
            case let .pickedFolder(folder): "pickedFolder(\(folder))"
            case let .progressShown(title): "progressShown(\(title))"
            case .progressHidden: "progressHidden"
            case let .message(text): "message(\(text))"
            case let .toast(title, detail): "toast(\(title), \(detail ?? "nil"))"
            }
        }
    }

    private(set) var events: [Event] = []
    /// The answer to “Allow Zforge to Access This Folder”.
    var allowsFolder = true
    /// The folder picked in the system picker opened on the given folder; nil cancels.
    var pick: (URL) -> URL? = { $0 }

    func takeEvents() -> [Event] {
        defer { events = [] }
        return events
    }

    override func askFolderAccess() async -> Bool {
        events.append(.askedFolderAccess)
        return allowsFolder
    }

    override func pickFolder(startingAt folder: URL) async -> URL? {
        events.append(.pickedFolder(startingAt: folder.lastPathComponent))
        return pick(folder)
    }

    override func showMessage(_ title: String) {
        events.append(.message(title))
    }

    override func showProgress(_ title: String, cancel: @escaping () -> Void) -> MobileProgress {
        events.append(.progressShown(title))
        return MobileProgress(title: title, cancel: cancel)
    }

    override func hideProgress(_ progress: MobileProgress) {
        events.append(.progressHidden)
    }

    override func toast(_ title: String, detail: String?) {
        events.append(.toast(title, detail))
    }
}

/// Writing next to an item the user picked in the system browser (Compress, Compress Custom…,
/// Extract Here, Extract) needs the item's folder: iOS gives Zforge the picked items, not their
/// folder. Zforge asks for the folder once and remembers it (CURRENT-STATE “Actions in the
/// browser's menus”).
///
/// On the user's iPad (2026-12-10) a remembered folder no longer carried its permission, and
/// Compress failed with “couldn’t be copied because you don’t have permission to access
/// “Downloads”” instead of asking again. The tests stand in for a lost permission with a folder
/// made read-only; picking it in the scripted folder picker makes it writable again, as picking
/// a folder in the system picker grants it.
@MainActor
@Suite("Mobile folder permission for writing next to picked items", .serialized)
struct MobileFolderPermissionTests {
    private static let suiteName = "ZforgeTestSuite.MobileFolderPermission"
    private static let compressing = AppLocalization.string("Compressing selected items…")
    private static let created = AppLocalization.string("Archive created successfully.")

    /// A folder standing for one of another app or of iCloud Drive, with two files in it, a
    /// model whose prompts are scripted, and preferences of its own.
    @MainActor
    final class Fixture {
        let root: URL
        let downloads: URL
        let items: [URL]
        let defaults: UserDefaults
        let presenter: ScriptedPresenter
        let model: MobileAppModel

        /// - Parameter extractTo: Settings › Extract To for this model alone; the process's
        ///   setting is never changed, since suites running alongside read it.
        init(isWritable: ((URL) -> Bool)? = nil, extractTo: MobileSettings.ExtractTo = .nextToArchive) throws {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("MobileFolderPermission-\(UUID().uuidString)", isDirectory: true)
            let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
            try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
            items = try ["First.txt", "Second.txt"].map { name in
                let url = downloads.appendingPathComponent(name)
                try Data("Contents of \(name)".utf8).write(to: url)
                return url
            }
            let suite = MobileFolderPermissionTests.suiteName
            let defaults = try #require(UserDefaults(suiteName: suite))
            defaults.removePersistentDomain(forName: suite)
            let folders = isWritable.map { MobileFolderAccess(defaults: defaults, isWritable: $0) }
                ?? MobileFolderAccess(defaults: defaults)
            // The scripted presenter presents nothing; its window is never shown.
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let presenter = ScriptedPresenter(window: UIWindow(windowScene: scene))
            model = MobileAppModel(presenter: presenter, folders: folders,
                                   profiles: MobileCompressionProfiles(defaults: defaults), extractTo: { extractTo })
            self.root = root
            self.downloads = downloads
            self.defaults = defaults
            self.presenter = presenter
        }

        func setWritable(_ writable: Bool, _ folder: URL? = nil) {
            try? FileManager.default.setAttributes(
                [.posixPermissions: writable ? 0o755 : 0o555], ofItemAtPath: (folder ?? downloads).path)
        }

        func names(in folder: URL? = nil) -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: (folder ?? downloads).path)) ?? []).sorted()
        }

        /// A second launch: a model reading the same preferences.
        func relaunchedModel() -> MobileAppModel {
            MobileAppModel(presenter: presenter, folders: MobileFolderAccess(defaults: defaults),
                           profiles: MobileCompressionProfiles(defaults: defaults))
        }

        func cleanUp() {
            model.folders.forgetAll()
            setWritable(true)
            try? FileManager.default.removeItem(at: root)
            defaults.removePersistentDomain(forName: MobileFolderPermissionTests.suiteName)
        }
    }

    @Test("The first Compress in a folder asks for it once, writes next to the items and remembers it")
    func firstCompressAsksOnce() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }

        await fixture.model.compress(fixture.items, custom: false)
        #expect(fixture.presenter.takeEvents() == [
            .askedFolderAccess, .pickedFolder(startingAt: "Downloads"),
            .progressShown(Self.compressing), .progressHidden, .toast(Self.created, "Archive.zip")
        ])
        #expect(fixture.names() == ["Archive.zip", "First.txt", "Second.txt"])
        #expect(fixture.model.folders.folders.map(\.url.lastPathComponent) == ["Downloads"])

        await fixture.model.compress(fixture.items, custom: false)
        #expect(fixture.presenter.takeEvents() == [
            .progressShown(Self.compressing), .progressHidden, .toast(Self.created, "Archive 2.zip")
        ])

        // The folder is still allowed after the app is launched again.
        await fixture.relaunchedModel().compress([fixture.items[0]], custom: false)
        #expect(fixture.presenter.takeEvents() == [
            .progressShown(Self.compressing), .progressHidden, .toast(Self.created, "First.zip")
        ])
    }

    @Test("Declining the folder, or cancelling its picker, writes nothing and shows nothing else")
    func decliningWritesNothing() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }

        fixture.presenter.allowsFolder = false
        await fixture.model.compress(fixture.items, custom: false)
        #expect(fixture.presenter.takeEvents() == [.askedFolderAccess])

        fixture.presenter.allowsFolder = true
        fixture.presenter.pick = { _ in nil }
        await fixture.model.compress(fixture.items, custom: false)
        #expect(fixture.presenter.takeEvents() == [.askedFolderAccess, .pickedFolder(startingAt: "Downloads")])

        #expect(fixture.names() == ["First.txt", "Second.txt"])
        #expect(fixture.model.folders.folders.isEmpty)
    }

    @Test("Picking another folder writes the archive there")
    func pickingAnotherFolder() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let other = fixture.root.appendingPathComponent("Other", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)

        fixture.presenter.pick = { _ in other }
        await fixture.model.compress(fixture.items, custom: false)

        #expect(fixture.names(in: other) == ["Archive.zip"])
        #expect(fixture.names() == ["First.txt", "Second.txt"])
        #expect(fixture.presenter.takeEvents().last == .toast(Self.created, "Archive.zip"))
    }

    @Test("A remembered folder whose permission was lost is asked for again instead of failing")
    func lostPermissionAsksAgain() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        await fixture.model.compress(fixture.items, custom: false)
        _ = fixture.presenter.takeEvents()

        // The folder is still remembered, but the system no longer lets Zforge write into it.
        fixture.setWritable(false)
        fixture.presenter.pick = { folder in
            fixture.setWritable(true)
            return folder
        }
        await fixture.model.compress(fixture.items, custom: false)

        #expect(fixture.presenter.takeEvents() == [
            .askedFolderAccess, .pickedFolder(startingAt: "Downloads"),
            .progressShown(Self.compressing), .progressHidden, .toast(Self.created, "Archive 2.zip")
        ])
        #expect(fixture.names() == ["Archive 2.zip", "Archive.zip", "First.txt", "Second.txt"])
        #expect(fixture.model.folders.folders.map(\.url.lastPathComponent) == ["Downloads"],
                "The folder is listed once under Allowed Folders")
    }

    @Test("A lost permission found only at launch is asked for again as well")
    func lostPermissionAfterRelaunch() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        await fixture.model.compress(fixture.items, custom: false)
        _ = fixture.presenter.takeEvents()

        fixture.setWritable(false)
        fixture.presenter.pick = { folder in
            fixture.setWritable(true)
            return folder
        }
        let relaunched = fixture.relaunchedModel()
        await relaunched.compress(fixture.items, custom: false)

        #expect(fixture.presenter.takeEvents() == [
            .askedFolderAccess, .pickedFolder(startingAt: "Downloads"),
            .progressShown(Self.compressing), .progressHidden, .toast(Self.created, "Archive 2.zip")
        ])
        #expect(relaunched.folders.folders.map(\.url.lastPathComponent) == ["Downloads"])
    }

    @Test("A write the system refuses in a folder just picked is reported once, after its progress ended")
    func refusalInAPickedFolderIsReported() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        fixture.setWritable(false)

        await fixture.model.compress(fixture.items, custom: false)

        let events = fixture.presenter.takeEvents()
        try #require(events.count == 5, "Events: \(events)")
        #expect(Array(events.prefix(4)) == [
            .askedFolderAccess, .pickedFolder(startingAt: "Downloads"),
            .progressShown(Self.compressing), .progressHidden
        ])
        guard case let .message(text) = events[4] else {
            Issue.record("The refusal was not reported: \(events)")
            return
        }
        #expect(text.contains("Archive.zip"))
        #expect(fixture.names() == ["First.txt", "Second.txt"])
    }

    @Test("A write the system refuses in a remembered folder asks for the folder again and runs once more")
    func refusalInARememberedFolderAsksAgain() async throws {
        // The system still reports the folder as writable, and refuses the write itself.
        let fixture = try Fixture(isWritable: { _ in true })
        defer { fixture.cleanUp() }
        await fixture.model.compress(fixture.items, custom: false)
        _ = fixture.presenter.takeEvents()

        fixture.setWritable(false)
        fixture.presenter.pick = { folder in
            fixture.setWritable(true)
            return folder
        }
        await fixture.model.compress(fixture.items, custom: false)

        #expect(fixture.presenter.takeEvents() == [
            .progressShown(Self.compressing), .progressHidden,
            .askedFolderAccess, .pickedFolder(startingAt: "Downloads"),
            .progressShown(Self.compressing), .progressHidden, .toast(Self.created, "Archive 2.zip")
        ])
        #expect(fixture.names() == ["Archive 2.zip", "Archive.zip", "First.txt", "Second.txt"])
        #expect(fixture.model.folders.folders.map(\.url.lastPathComponent) == ["Downloads"])
    }

    @Test("Declining to allow a folder again after a refusal ends the operation and forgets the folder")
    func decliningAfterARefusal() async throws {
        let fixture = try Fixture(isWritable: { _ in true })
        defer { fixture.cleanUp() }
        await fixture.model.compress(fixture.items, custom: false)
        _ = fixture.presenter.takeEvents()

        fixture.setWritable(false)
        fixture.presenter.allowsFolder = false
        await fixture.model.compress(fixture.items, custom: false)

        #expect(fixture.presenter.takeEvents() == [
            .progressShown(Self.compressing), .progressHidden, .askedFolderAccess
        ])
        #expect(fixture.names() == ["Archive.zip", "First.txt", "Second.txt"])
        #expect(fixture.model.folders.folders.isEmpty, "A folder without permission is not listed as allowed")
    }

    @Test("A failed operation hides its progress before it reports the error, and confirms nothing")
    func failureHidesProgressFirst() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }

        await fixture.model.validate([fixture.items[0]])

        let events = fixture.presenter.takeEvents()
        try #require(events.count == 3, "Events: \(events)")
        #expect(events[0] == .progressShown(AppLocalization.string("Validating archives…")))
        #expect(events[1] == .progressHidden)
        guard case .message = events[2] else {
            Issue.record("The failure was not reported: \(events)")
            return
        }
    }

    @Test("Extract Here asks for the archive's folder once and extracts next to the archive")
    func extractHereAsksOnce() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let archive = fixture.downloads.appendingPathComponent("sample.zip")
        try FileManager.default.copyItem(at: TestFixtures.directory.appendingPathComponent("sample.zip"), to: archive)

        await fixture.model.extractHere([archive])
        let first = fixture.presenter.takeEvents()
        #expect(Array(first.prefix(2)) == [.askedFolderAccess, .pickedFolder(startingAt: "Downloads")])
        #expect(first.last == .toast(AppLocalization.string("Archives extracted successfully."), "sample"))
        #expect(fixture.names().contains("sample"))

        await fixture.model.extractHere([archive])
        let second = fixture.presenter.takeEvents()
        #expect(!second.contains(.askedFolderAccess))
        #expect(second.last == .toast(AppLocalization.string("Archives extracted successfully."), "sample 2"))
    }

    @Test("Extract To › Ask Each Time opens the folder picker for every extraction, without the permission alert")
    func extractToAskEachTime() async throws {
        let fixture = try Fixture(extractTo: .ask)
        defer { fixture.cleanUp() }
        let archive = fixture.downloads.appendingPathComponent("sample.zip")
        try FileManager.default.copyItem(at: TestFixtures.directory.appendingPathComponent("sample.zip"), to: archive)
        let other = fixture.root.appendingPathComponent("Other", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        fixture.presenter.pick = { _ in other }

        for expected in ["sample", "sample 2"] {
            await fixture.model.extractHere([archive])
            let events = fixture.presenter.takeEvents()
            #expect(events.first == .pickedFolder(startingAt: "Downloads"), "Events: \(events)")
            #expect(!events.contains(.askedFolderAccess))
            #expect(events.last == .toast(AppLocalization.string("Archives extracted successfully."), expected))
        }
        #expect(fixture.names(in: other) == ["sample", "sample 2"])
        #expect(fixture.model.folders.folders.map(\.url.lastPathComponent) == ["Other"],
                "A folder picked twice is remembered once")
    }

    @Test("Extracting items of an open archive asks for the archive's folder once and writes next to it")
    func extractItemsOfAnOpenArchive() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let archive = fixture.downloads.appendingPathComponent("sample.zip")
        try FileManager.default.copyItem(at: TestFixtures.directory.appendingPathComponent("sample.zip"), to: archive)
        await fixture.model.openDocument(archive)
        let root = try #require(fixture.model.rootLocation)
        let item = try #require(try await fixture.model.items(at: root).first)
        let extracted = AppLocalization.string("Items extracted successfully.")

        await fixture.model.extract([item])
        let first = fixture.presenter.takeEvents()
        #expect(Array(first.prefix(2)) == [.askedFolderAccess, .pickedFolder(startingAt: "Downloads")])
        #expect(first.last == .toast(extracted, nil), "Events: \(first)")
        #expect(fixture.names().contains(item.name))

        // Lost afterwards: asked again, and the item is written once the folder is allowed.
        try FileManager.default.removeItem(at: fixture.downloads.appendingPathComponent(item.name))
        fixture.setWritable(false)
        fixture.presenter.pick = { folder in
            fixture.setWritable(true)
            return folder
        }
        await fixture.model.extract([item])
        let second = fixture.presenter.takeEvents()
        #expect(Array(second.prefix(2)) == [.askedFolderAccess, .pickedFolder(startingAt: "Downloads")])
        #expect(second.last == .toast(extracted, nil), "Events: \(second)")
        #expect(fixture.names().contains(item.name))
        fixture.model.close()
    }

    /// The archive screen reloads its listing when `revision` changes. No operation of the iOS
    /// app changes the open archive, so none of them may reload it (2026-12-14); a setting that
    /// changes listings does.
    @Test("Operations on the open archive and next to it do not reload its listing; Show hidden files does")
    func operationsLeaveTheListingAlone() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let archive = fixture.downloads.appendingPathComponent("sample.zip")
        try FileManager.default.copyItem(at: TestFixtures.directory.appendingPathComponent("sample.zip"), to: archive)
        await fixture.model.openDocument(archive)
        let root = try #require(fixture.model.rootLocation)
        let item = try #require(try await fixture.model.items(at: root).first)
        let revision = fixture.model.revision

        await fixture.model.extract([item])
        await fixture.model.extractAll()
        await fixture.model.validate([archive])
        await fixture.model.compress([fixture.items[0]], custom: false)
        let events = fixture.presenter.takeEvents()
        #expect(events.filter { if case .toast = $0 { true } else { false } }.count == 4, "Events: \(events)")
        #expect(fixture.model.revision == revision, "An operation reloaded the open archive's listing")

        fixture.model.settingsChanged()
        #expect(fixture.model.revision == revision + 1)
        fixture.model.close()
    }

    @Test("Extract Here in a remembered folder whose permission was lost asks for it again")
    func extractHereAfterLostPermission() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let archive = fixture.downloads.appendingPathComponent("sample.zip")
        try FileManager.default.copyItem(at: TestFixtures.directory.appendingPathComponent("sample.zip"), to: archive)
        await fixture.model.extractHere([archive])
        _ = fixture.presenter.takeEvents()

        fixture.setWritable(false)
        fixture.presenter.pick = { folder in
            fixture.setWritable(true)
            return folder
        }
        await fixture.model.extractHere([archive])

        let events = fixture.presenter.takeEvents()
        #expect(Array(events.prefix(2)) == [.askedFolderAccess, .pickedFolder(startingAt: "Downloads")])
        #expect(events.last == .toast(AppLocalization.string("Archives extracted successfully."), "sample 2"))
        #expect(!events.contains { if case .message = $0 { true } else { false } }, "Events: \(events)")
    }

    // MARK: - Allowed folders

    @Test("The app's own folder is always writable and never listed")
    func ownFolderIsAlwaysWritable() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

        #expect(fixture.model.folders.canWrite(into: documents))
        #expect(fixture.model.folders.canWrite(into: documents.appendingPathComponent("Inner", isDirectory: true)))
        #expect(fixture.model.folders.folders.isEmpty)
    }

    @Test("A folder is allowed with what it contains, not its parent or a sibling whose name starts the same")
    func allowedFolderCoversItsContents() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let inner = fixture.downloads.appendingPathComponent("Inner", isDirectory: true)
        let sibling = fixture.root.appendingPathComponent("Downloads 2", isDirectory: true)
        for folder in [inner, sibling] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let access = fixture.model.folders
        #expect(!access.canWrite(into: fixture.downloads))

        access.add(fixture.downloads)

        #expect(access.canWrite(into: fixture.downloads))
        #expect(access.canWrite(into: inner))
        #expect(!access.canWrite(into: fixture.root))
        #expect(!access.canWrite(into: sibling))
    }

    @Test("An allowed folder the system no longer lets Zforge write into does not count as allowed")
    func lostPermissionDoesNotCount() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let access = fixture.model.folders
        access.add(fixture.downloads)

        fixture.setWritable(false)
        #expect(!access.canWrite(into: fixture.downloads))
        #expect(!MobileFolderAccess(defaults: fixture.defaults).canWrite(into: fixture.downloads),
                "Nor after the app is launched again")

        fixture.setWritable(true)
        #expect(access.canWrite(into: fixture.downloads))
    }

    @Test("Forgetting the folders around a refused one removes them from Allowed Folders and keeps the others")
    func forgettingLostFolders() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let inner = fixture.downloads.appendingPathComponent("Inner", isDirectory: true)
        let other = fixture.root.appendingPathComponent("Other", isDirectory: true)
        for folder in [inner, other] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let access = fixture.model.folders
        for folder in [fixture.downloads, inner, other] { access.add(folder) }

        access.forgetFolders(around: inner)

        #expect(access.folders.map(\.url.lastPathComponent) == ["Other"])
        #expect(MobileFolderAccess(defaults: fixture.defaults).folders.map(\.url.lastPathComponent) == ["Other"],
                "The removal is saved")
    }

    @Test("Removing one allowed folder, or all of them, makes Zforge ask again")
    func revokingAllowedFolders() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let other = fixture.root.appendingPathComponent("Other", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let access = fixture.model.folders
        access.add(fixture.downloads)
        access.add(other)

        access.remove(try #require(access.folders.first { $0.url.lastPathComponent == "Other" }).id)
        #expect(!access.canWrite(into: other))
        #expect(access.canWrite(into: fixture.downloads))

        access.forgetAll()
        #expect(access.folders.isEmpty)
        #expect(MobileFolderAccess(defaults: fixture.defaults).folders.isEmpty)
        await fixture.model.compress(fixture.items, custom: false)
        #expect(fixture.presenter.takeEvents().first == .askedFolderAccess)
    }
}
#endif
