import Foundation
import Testing
@testable import Zforge

/// What test runs leave in sandbox containers is deleted by test launches (RNF-Q08, ZF-115,
/// ZF-116, ZF-117): old coverage profiles, old fixture files and, in containers only tests use,
/// anything old in `tmp` and `Library/Caches`. Recent files and the user's app data stay.
@Suite("Test container cleanup")
struct TestContainerCleanupTests {
    private let fileManager = FileManager.default
    private let cutoff = Date()
    private var old: Date { cutoff.addingTimeInterval(-2 * TestContainerCleanup.maximumAge) }
    private var recent: Date { cutoff.addingTimeInterval(60) }
    /// The sweeps' own rule counts from the status change time, which a test cannot set back;
    /// the cases that need old items date them by modification and sweep by that date.
    private let byModification: (URLResourceValues) -> Date? = { $0.contentModificationDate }

    /// Writes a file (creating its folders) and dates it.
    @discardableResult
    private func file(_ path: String, in base: URL, modified: Date, bytes: Int = 100) throws -> URL {
        let url = base.appendingPathComponent(path)
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(count: bytes).write(to: url)
        try fileManager.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
        return url
    }

    private func date(_ url: URL, _ modified: Date) throws {
        try fileManager.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
    }

    private func exists(_ url: URL) -> Bool { fileManager.fileExists(atPath: url.path) }

    @Test("Coverage profiles left by earlier runs are deleted; recent profiles and other items are kept")
    func earlierCoverageProfilesAreSwept() throws {
        let directory = try TestFixtureStorage.uniqueDirectory("CoverageSweep")
        defer { try? fileManager.removeItem(at: directory) }
        func profileFolder(_ name: String, files: [String], modified: Date) throws -> URL {
            let folder = directory.appendingPathComponent(name, isDirectory: true)
            for name in files { try file(name, in: folder, modified: modified, bytes: 1_000) }
            try date(folder, modified)
            return folder
        }
        let earlier = try profileFolder("4261A0A9-1D02-415E-8B9A-0C1D2E3F4A5B-13591-0000000738F2CC12",
                                        files: ["2130F73F-1C62-4BE3-9A00-11223A690EF66-15048.profraw"], modified: old)
        let latest = try profileFolder("0504A0F8-EDD1-410B-BC80-112233440920-12345-000009CE7A3D60C6",
                                       files: ["A-1.profraw"], modified: recent)
        let mixed = try profileFolder("7A997DCC-CA99-44AC-9200-AABBCCDD9873-9873-000000050E60639F",
                                      files: ["B-2.profraw", "notes.txt"], modified: old)
        let unrelated = try profileFolder("Documents", files: ["C-3.profraw"], modified: old)
        let lowercase = try profileFolder("7a997dcc-ca99-44ac-9200-aabbccdd9873-9873-000000050e60639f",
                                          files: ["D-4.profraw"], modified: old)
        let loose = try file("default.profraw", in: directory, modified: old, bytes: 500)
        let other = try file("default.txt", in: directory, modified: old, bytes: 500)

        let swept = TestContainerCleanup.sweepCoverageProfiles(olderThan: cutoff, in: directory)
        #expect(swept.names == [earlier.lastPathComponent, loose.lastPathComponent])
        #expect(swept.bytes == 1_500)
        #expect(!exists(earlier))
        #expect(!exists(loose))
        #expect(exists(latest), "A recent run's profile stays until Xcode has read it")
        #expect(exists(mixed), "A folder holding anything but profiles is not a profile folder")
        #expect(exists(unrelated), "Only folders named like a profile folder are deleted")
        #expect(exists(lowercase), "The name must match exactly")
        #expect(exists(other), "Only .profraw files are deleted")
    }

    @Test("Old files are deleted with the folders they leave empty; recent files keep their folders")
    func oldFilesAreSwept() throws {
        let base = try TestFixtureStorage.uniqueDirectory("FileSweep")
        defer { try? fileManager.removeItem(at: base) }
        let root = base.appendingPathComponent("Root", isDirectory: true)
        let outside = base.appendingPathComponent("Outside", isDirectory: true)
        let oldFixture = root.appendingPathComponent("ExtractionCleanup-Old", isDirectory: true)
        try file("Docs/Contract.txt", in: oldFixture, modified: old, bytes: 300)
        try file("Notes.txt", in: oldFixture, modified: old, bytes: 200)
        let mixedFixture = root.appendingPathComponent("SplitArchive-Running", isDirectory: true)
        let oldPart = try file("Old.7z.001", in: mixedFixture, modified: old, bytes: 50)
        let newPart = try file("Parts/New.7z.002", in: mixedFixture, modified: recent)
        let emptyOldFolder = root.appendingPathComponent("Empty-Old", isDirectory: true)
        try fileManager.createDirectory(at: emptyOldFolder, withIntermediateDirectories: true)
        let emptyNewFolder = root.appendingPathComponent("Empty-New", isDirectory: true)
        try fileManager.createDirectory(at: emptyNewFolder, withIntermediateDirectories: true)
        let kept = try file("UserFile.txt", in: outside, modified: old)
        let link = root.appendingPathComponent("LinkToOutside")
        try fileManager.createSymbolicLink(at: link, withDestinationURL: outside)
        for folder in [oldFixture.appendingPathComponent("Docs"), oldFixture, emptyOldFolder] { try date(folder, old) }
        try date(mixedFixture, old)

        let swept = TestContainerCleanup.sweepFiles(olderThan: cutoff, under: root, changedAt: byModification)
        #expect(swept.files == 3)
        #expect(swept.bytes >= 550)
        #expect(!exists(oldFixture), "A fixture whose files are all old goes with its folders")
        #expect(!exists(emptyOldFolder))
        #expect(!exists(oldPart))
        #expect(exists(newPart), "A file written recently stays")
        #expect(exists(mixedFixture), "A folder that still holds a recent file stays")
        #expect(exists(emptyNewFolder), "A folder created recently stays, even empty")
        #expect((try? fileManager.destinationOfSymbolicLink(atPath: link.path)) != nil, "A recent link stays")
        #expect(exists(kept), "A link is never followed out of the root, so the old file it reaches stays")
        #expect(exists(root), "The root stays")
    }

    @Test("A fixture copied now from an older file counts as recent, so a cleanup running alongside the tests keeps it")
    func copiedFixturesCountFromTheirCopy() throws {
        let base = try TestFixtureStorage.uniqueDirectory("CopiedFixture")
        defer { try? fileManager.removeItem(at: base) }
        let resource = try file("Resources/Sample.zip", in: base, modified: old)
        try fileManager.setAttributes([.creationDate: old], ofItemAtPath: resource.path)
        let root = base.appendingPathComponent("Root", isDirectory: true)
        let fixture = root.appendingPathComponent("SplitArchive-Running", isDirectory: true)
        try fileManager.createDirectory(at: fixture, withIntermediateDirectories: true)
        let copy = fixture.appendingPathComponent("Sample.zip")
        try fileManager.copyItem(at: resource, to: copy)
        let values = try copy.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey])
        #expect(values.contentModificationDate == old && values.creationDate == old,
                "The copy keeps the resource's dates, as fixtures copied from the test bundle do")

        let swept = TestContainerCleanup.sweepFiles(olderThan: Date().addingTimeInterval(-TestContainerCleanup.maximumAge), under: root)
        #expect(swept.files == 0)
        #expect(exists(copy), "A fixture copied during the run stays")
        #expect(TestContainerCleanup.sweepFiles(olderThan: cutoff, under: root, changedAt: byModification).files == 1,
                "By its modification date alone the copy would have been deleted")
    }

    @Test("The app's container keeps everything but old fixtures and profiles; a test-only container is swept whole")
    func testOnlyContainersAreSweptWhole() throws {
        for isTestOnly in [false, true] {
            let container = try TestFixtureStorage.uniqueDirectory("Container")
            defer { try? fileManager.removeItem(at: container) }
            let temporary = container.appendingPathComponent("tmp", isDirectory: true)
            let fixtures = temporary.appendingPathComponent("ZforgeTests", isDirectory: true)
            let oldFixture = try file("Fixture-Old/File.txt", in: fixtures, modified: old)
            let newFixture = try file("Fixture-New/File.txt", in: fixtures, modified: recent)
            let oldTemporary = try file("ZforgeFinderDrag-Old/File.txt", in: temporary, modified: old)
            let oldCache = try file("Library/Caches/com.apple.SwiftUI.Drag-Old/Big.bin", in: container, modified: old)
            let newCache = try file("Library/Caches/Fresh/Cache.db", in: container, modified: recent)
            let preferences = try file("Library/Preferences/io.libor.Zforge.plist", in: container, modified: old)
            let profile = try file("default.profraw", in: container, modified: old)

            let report = TestContainerCleanup.run(
                fixtureRoots: [fixtures], isTestOnlyContainer: isTestOnly, launchDate: cutoff,
                container: container, temporaryDirectory: temporary, changedAt: byModification)
            #expect(report.coverageProfiles == 1)
            #expect(!exists(profile))
            #expect(!exists(oldFixture))
            #expect(exists(newFixture))
            #expect(exists(newCache))
            #expect(exists(preferences), "Nothing outside tmp and Library/Caches is swept")
            #expect(exists(oldTemporary) == !isTestOnly, "Other old files in tmp go only in a test-only container")
            #expect(exists(oldCache) == !isTestOnly, "Old caches go only in a test-only container")
            #expect(report.files == (isTestOnly ? 3 : 1))
        }
    }

    @Test("Only the app's own container is shared with the user's app")
    func testOnlyContainers() {
        #expect(!TestContainerCleanup.isTestOnlyContainer(bundleIdentifier: "io.libor.Zforge"))
        #expect(TestContainerCleanup.isTestOnlyContainer(bundleIdentifier: "io.libor.Zforge.lane1"))
        #expect(TestContainerCleanup.isTestOnlyContainer(bundleIdentifier: "io.libor.ZforgeUITests.xctrunner"))
        #expect(!TestContainerCleanup.isTestOnlyContainer(bundleIdentifier: Bundle.main.bundleIdentifier),
                "The unit test host is the app itself")
    }

    @Test("Unit fixtures stand for user folders; UI working-copy fixtures sit among Zforge's working copies")
    func fixtureRootsAreWhereTheirFixturesBelong() throws {
        #expect(TestFixtureStorage.root().deletingLastPathComponent().standardizedFileURL
                == ZforgeTemporaryStorage.root().deletingLastPathComponent().standardizedFileURL,
                "Both live in the temporary folder")
        #expect(!ZforgeTemporaryStorage.contains(TestFixtureStorage.root()), "Unit fixtures are not hidden as Zforge's working copies")
        #expect(ZforgeTemporaryStorage.contains(TestFixtureStorage.workingCopiesRoot()))
        #expect(TestFixtures.root == TestFixtureStorage.root())
        let directory = try TestFixtureStorage.uniqueDirectory("UniqueFixture")
        defer { try? fileManager.removeItem(at: directory) }
        #expect(directory.deletingLastPathComponent().standardizedFileURL == TestFixtureStorage.root().standardizedFileURL)
        #expect(directory.lastPathComponent.hasPrefix("UniqueFixture-"))
        #expect(try fileManager.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    /// The live container of this test host: after the launch cleanup, no coverage profile
    /// older than its margin remains at the root (whatever its name) and no fixture file older
    /// than 24 hours remains in the fixture roots.
    @Test("The test host's launch cleanup leaves no old profile or fixture in its container")
    func launchCleanupCleansTheContainer() async throws {
        let cleanup = try #require(TestFixtureStorage.launchSweep, "The unit test host is a test launch")
        _ = await cleanup.value
        let container = try #require(TestContainerCleanup.containerDirectory(), "The unit test host runs in the app's sandbox container")
        #expect(container.path.contains("/Library/Containers/"))
        func modified(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantFuture
        }
        func changed(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey, .attributeModificationDateKey]))
                .flatMap(TestContainerCleanup.lastChange) ?? .distantFuture
        }
        let profileCutoff = TestSuites.processStart.addingTimeInterval(-TestContainerCleanup.coverageCollectionMargin)
        let profiles = try fileManager.contentsOfDirectory(at: container, includingPropertiesForKeys: [.contentModificationDateKey])
            .filter { url in
                let children = (try? fileManager.contentsOfDirectory(atPath: url.path)) ?? []
                let isProfile = url.pathExtension == "profraw" || (!children.isEmpty && children.allSatisfy { $0.hasSuffix(".profraw") })
                return isProfile && modified(url) < profileCutoff
            }
        #expect(profiles.isEmpty, "Coverage profiles older than the margin remain: \(profiles.map(\.lastPathComponent))")
        let fixtureCutoff = TestSuites.processStart.addingTimeInterval(-TestContainerCleanup.maximumAge)
        let fixtures = [TestFixtureStorage.root(), TestFixtureStorage.workingCopiesRoot()].flatMap { root in
            (fileManager.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey])?
                .compactMap { $0 as? URL } ?? [])
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true && changed($0) < fixtureCutoff }
        }
        #expect(fixtures.isEmpty, "Fixture files older than 24 hours remain: \(fixtures.map(\.path))")
    }
}
