import Foundation
@testable import Zforge

/// The folder every unit test fixture is created in (ZF-116): the app's
/// `TestFixtureStorage.root()`, inside the test host's temporary folder. Test launches delete
/// what earlier runs left there after 24 hours, so a test that stops before its own cleanup
/// does not leave its files for good. Create fixtures here, never directly in
/// `TestFixtures.root` (`Scripts/tests/test_test_fixtures.py` checks it).
enum TestFixtures {
    static let root: URL = {
        let root = TestFixtureStorage.root()
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }()
}
