import Foundation
import XCTest

/// The UI test bundle's principal class (`NSPrincipalClass`): XCTest creates it when the runner
/// loads the bundle. The runner's container is used only by tests, so at the start of a run it
/// deletes, in the background, whatever is older than 24 hours in its `tmp` and
/// `Library/Caches`, and old coverage profiles (`TestContainerCleanup`, ZF-117).
@objc(ZforgeUITestBundleObserver)
final class ZforgeUITestBundleObserver: NSObject, XCTestObservation {
    override init() {
        super.init()
        XCTestObservationCenter.shared.addTestObserver(self)
    }

    func testBundleWillStart(_ testBundle: Bundle) {
        Task.detached(priority: .utility) {
            let report = TestContainerCleanup.run(
                fixtureRoots: [TestContainerCleanup.fixturesRoot()], isTestOnlyContainer: true)
            TestContainerCleanup.log(report, process: "ZforgeUITests-Runner")
        }
    }
}

/// The folder UI test fixtures are created in, inside the runner's temporary folder; never
/// create them in the temporary folder itself (`Scripts/tests/test_test_fixtures.py`).
enum UITestFixtures {
    static let root: URL = {
        let root = TestContainerCleanup.fixturesRoot()
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }()
}
