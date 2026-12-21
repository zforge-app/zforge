#if os(iOS)
import Foundation
import Testing
@testable import Zforge

/// iPhone and iPad compression profiles keep the Mac's naming rule: every profile has its own
/// name. Add and Duplicate make the name unique; renaming to a name another profile has, in any
/// case, is not saved.
@MainActor
@Suite("Mobile compression profile names")
struct MobileCompressionProfileNamesTests {
    private func makeProfiles() throws -> (MobileCompressionProfiles, UserDefaults, () -> Void) {
        let suite = "ZforgeTestSuite.MobileCompressionProfiles-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (MobileCompressionProfiles(defaults: defaults), defaults, { defaults.removePersistentDomain(forName: suite) })
    }

    @Test("Add and Duplicate make names unique")
    func addAndDuplicate() throws {
        let (profiles, _, cleanup) = try makeProfiles()
        defer { cleanup() }
        let auto = profiles.profiles[0]
        profiles.add()
        profiles.add()
        profiles.duplicate(auto.id)
        #expect(profiles.profiles.map(\.name) == [auto.name, "New Profile", "New Profile 2", "\(auto.name) 2"])
    }

    @Test("Renaming to a name another profile has, in any case, is not saved")
    func renameKeepsNamesUnique() throws {
        let (profiles, defaults, cleanup) = try makeProfiles()
        defer { cleanup() }
        let auto = profiles.profiles[0]
        let other = profiles.add()

        profiles.update(other, name: auto.name)
        profiles.update(other, name: "  \(auto.name.uppercased()) ")
        #expect(profiles.profile(other)?.name == "New Profile")
        #expect(!profiles.isNameAvailable(auto.name.lowercased(), for: other))

        // A profile may keep its own name, change its case or take a free one.
        #expect(profiles.isNameAvailable(auto.name.uppercased(), for: auto.id))
        profiles.update(auto.id, name: auto.name.uppercased())
        profiles.update(other, name: "Archive")
        #expect(profiles.profiles.map(\.name) == [auto.name.uppercased(), "Archive"])
        #expect(profiles.isNameAvailable("New Profile", for: auto.id))

        // The saved names are the ones that persist.
        let reopened = MobileCompressionProfiles(defaults: defaults)
        #expect(reopened.profiles.map(\.name) == [auto.name.uppercased(), "Archive"])
    }
}
#endif
