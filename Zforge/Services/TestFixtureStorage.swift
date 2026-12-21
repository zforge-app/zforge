import Foundation

/// Where the app's test fixtures live, and the cleanup test launches run (RNF-Q08, ZF-115,
/// ZF-116, ZF-117).
///
/// The unit test host and UI test launches share the app's sandbox container, which macOS
/// never empties. Every fixture is created under one of two roots, and each test launch runs
/// `TestContainerCleanup` once, in the background: it deletes old coverage profiles and fixture
/// files and, in a container only tests use (an offscreen lane's app copy), whatever is old in
/// `tmp` and `Library/Caches`. Ordinary launches clean nothing here.
nonisolated enum TestFixtureStorage {
    static var maximumAge: TimeInterval { TestContainerCleanup.maximumAge }

    /// Fixtures that stand for the user's own folders: every unit test fixture, and UI
    /// fixtures that must not count as Zforge's working copies.
    static func root(fileManager: FileManager = .default) -> URL {
        TestContainerCleanup.fixturesRoot(fileManager: fileManager)
    }

    /// UI fixtures that live among Zforge's working copies (kept out of Recents and search
    /// like the archive sessions).
    static func workingCopiesRoot(fileManager: FileManager = .default) -> URL {
        ZforgeTemporaryStorage.root(fileManager: fileManager).appendingPathComponent("UITestFixtures", isDirectory: true)
    }

    /// A new, empty fixture folder under `root`, named `<name>-<UUID>`.
    static func uniqueDirectory(
        _ name: String, in root: URL = root(), fileManager: FileManager = .default
    ) throws -> URL {
        let directory = root.appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Starts the test launch's cleanup; ordinary launches do nothing.
    static func sweepIfTestLaunch() {
        _ = launchSweep
    }

    /// The test launch's cleanup, started once per process; `nil` in ordinary launches.
    static let launchSweep: Task<TestContainerCleanup.Report, Never>? = {
        guard ZforgeDefaults.isIsolatedLaunch else { return nil }
        let launchDate = Date()
        let isTestOnly = TestContainerCleanup.isTestOnlyContainer(bundleIdentifier: Bundle.main.bundleIdentifier)
        return Task.detached(priority: .utility) {
            let report = TestContainerCleanup.run(
                fixtureRoots: [root(), workingCopiesRoot()], isTestOnlyContainer: isTestOnly, launchDate: launchDate)
            TestContainerCleanup.log(report, process: "Zforge")
            return report
        }
    }()
}
