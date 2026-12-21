import Foundation
@testable import Zforge

nonisolated enum TestFixtures {
    /// The folder of the test fixtures (`ZforgeTests/Fixtures`).
    ///
    /// On the Mac the tests read the fixtures in place, next to this file. The iOS test bundle
    /// carries its own copy: the Simulator's test runner cannot read a checkout under `~/Documents`,
    /// where macOS privacy protection blocks it inside `open()` (ZF-95, ZF-108).
    static var directory: URL {
        #if os(macOS)
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
        #else
        Bundle(for: BundleToken.self).bundleURL.appendingPathComponent("Fixtures", isDirectory: true)
        #endif
    }

    /// The folder every unit test fixture is created in (ZF-116). On the Mac it is the app's
    /// `TestFixtureStorage.root()`, inside the test host's temporary folder: test launches delete
    /// what earlier runs left there after 24 hours, so a test that stops before its own cleanup
    /// does not leave its files for good. On iPhone and iPad it is a folder of the test host's
    /// temporary folder, which the system empties. Create fixtures here, never directly in
    /// `TestFixtures.root` (`Scripts/tests/test_test_fixtures.py` checks it).
    static let root: URL = {
        #if os(macOS)
        let root = TestFixtureStorage.root()
        #else
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ZforgeTestFixtures", isDirectory: true)
        #endif
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }()

    private final class BundleToken {}
}
