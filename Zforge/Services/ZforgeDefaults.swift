import Foundation

/// The preferences every store of this process reads and writes (RNF-Q08, D-63, ZF-54).
///
/// Test launches never read or write the user's preferences. A UI test launch is any launch
/// with a `--ui-` argument: a test that checks persistence across launches names its own suite
/// (`ZFORGE_UI_PREFERENCES_SUITE`); any other UI test launch starts from the defaults in a
/// private suite cleared once, at launch, so one test's settings cannot reach the next test.
/// The unit test host (the app launched by XCTest to run the `Unit` plan) uses a private
/// suite of its own the same way.
nonisolated enum ZforgeDefaults {
    /// The private suite of UI test launches that do not name their own.
    static let fixtureSuite = "ZforgeUIFixturePreferences"
    /// The private suite of the unit test host.
    static let testHostSuite = "ZforgeUnitTestHostPreferences"

    /// Resolved once per process, so the preferences, the sidebar favorites, the language
    /// lookup and the automation folders share one suite and it is cleared only once.
    /// `UserDefaults` is documented as thread-safe; the constant itself never changes.
    nonisolated(unsafe) static let application: UserDefaults = resolve(
        arguments: ProcessInfo.processInfo.arguments, environment: ProcessInfo.processInfo.environment)

    static let isUITestLaunch = isUITestLaunch(arguments: ProcessInfo.processInfo.arguments)
    static let isTestHost = isTestHost(environment: ProcessInfo.processInfo.environment)
    /// UI test launches and the unit test host: neither touches the user's preferences.
    static let isIsolatedLaunch = isUITestLaunch || isTestHost

    static func isUITestLaunch(arguments: [String]) -> Bool {
        arguments.dropFirst().contains { $0.hasPrefix("--ui-") }
    }

    /// XCTest launches the app as the host of the `Unit` plan with its configuration file.
    static func isTestHost(environment: [String: String]) -> Bool {
        environment["XCTestConfigurationFilePath"] != nil
    }

    /// Where a launch keeps its preferences: the user's (`nil`), a suite a UI test named to
    /// keep across launches, or a private suite cleared at launch.
    enum Storage: Equatable {
        case user
        case named(String)
        case cleared(String)
    }

    static func storage(arguments: [String], environment: [String: String]) -> Storage {
        if isUITestLaunch(arguments: arguments) {
            if let suite = environment["ZFORGE_UI_PREFERENCES_SUITE"] { return .named(suite) }
            return .cleared(fixtureSuite)
        }
        return isTestHost(environment: environment) ? .cleared(testHostSuite) : .user
    }

    /// The defaults for a launch's arguments and environment. A private suite is cleared by
    /// this call, so only the process's own resolution (`application`) may run it for the
    /// suite the process is using.
    static func resolve(arguments: [String], environment: [String: String]) -> UserDefaults {
        switch storage(arguments: arguments, environment: environment) {
        case .user: return .standard
        case let .named(suite):
            guard let defaults = UserDefaults(suiteName: suite) else {
                preconditionFailure("The UI test preferences suite \(suite) could not be created")
            }
            return defaults
        case let .cleared(suite): return clearedSuite(suite)
        }
    }

    private static func clearedSuite(_ name: String) -> UserDefaults {
        // Only the app's own identifier and the global domain are refused as suite names.
        guard let defaults = UserDefaults(suiteName: name) else {
            preconditionFailure("The test preferences suite \(name) could not be created")
        }
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}
