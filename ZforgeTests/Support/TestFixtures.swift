import Foundation

/// The folder of the test fixtures (`ZforgeTests/Fixtures`).
///
/// On the Mac the tests read the fixtures in place, next to this file. The iOS test bundle
/// carries its own copy: the Simulator's test runner cannot read a checkout under `~/Documents`,
/// where macOS privacy protection blocks it inside `open()` (ZF-95, ZF-108).
nonisolated enum TestFixtures {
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

    private final class BundleToken {}
}
