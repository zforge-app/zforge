#if os(iOS)
import Foundation
import Testing
@testable import Zforge

/// The compression profiles of the iPhone and iPad app (Settings ▸ Compression), kept in the
/// app's preferences (`MobileCompressionProfiles`): they survive a relaunch, deleting the
/// default makes the first profile the default, the last profile cannot be deleted, options are
/// normalized as the Mac does and fitted to iOS (no thread count, a dictionary that fits the
/// device's memory with one thread). Unique names are covered by `MobileCompressionProfileNamesTests`.
///
/// Each test reads and writes a preference suite of its own; a relaunch is a second store
/// reading the same suite.
@MainActor
@Suite("Mobile compression profiles", .serialized)
struct MobileCompressionProfilesTests {
    private static let profilesKey = "mobile.compressionProfiles"
    private static let defaultKey = "mobile.defaultCompressionProfileID"

    /// A preference suite of the test's own, emptied before and after.
    @MainActor
    final class Preferences {
        let name = "ZforgeTestSuite.MobileCompressionProfiles-\(UUID().uuidString)"
        let defaults: UserDefaults

        init() throws {
            defaults = try #require(UserDefaults(suiteName: name))
            defaults.removePersistentDomain(forName: name)
        }

        /// The store a launch of the app makes.
        func launch() -> MobileCompressionProfiles { MobileCompressionProfiles(defaults: defaults) }

        /// The store a launch makes on a device whose memory budget is `budget` bytes.
        func launch(budget: UInt64) -> MobileCompressionProfiles {
            MobileCompressionProfiles(defaults: defaults, memoryBudget: { budget })
        }

        func cleanUp() { defaults.removePersistentDomain(forName: name) }
    }

    private static func sevenZip(level: Int = 7, dictionaryMB: Int? = 16, solid: Bool = false) -> CompressionOptions {
        var options = CompressionOptions(format: .sevenZip)
        options.level = level
        options.dictionaryMB = dictionaryMB
        options.solid = solid
        return options
    }

    // MARK: - First launch

    @Test("The first launch has one profile, Auto, with the standard options, and it is the default")
    func firstLaunch() throws {
        let preferences = try Preferences()
        defer { preferences.cleanUp() }
        let store = preferences.launch()

        #expect(store.profiles.count == 1)
        #expect(store.profiles.first?.name == AppLocalization.string("Auto"))
        #expect(store.profiles.first?.options == MobileCompressionProfiles.fitted(CompressionOptions()))
        #expect(store.defaultID == store.profiles.first?.id)
        #expect(store.defaultProfile.id == store.defaultID)
        #expect(!store.canDelete)
    }

    // MARK: - Persistence

    @Test("Profiles, their order, names and options, and the default survive a relaunch")
    func persistsAcrossRelaunch() throws {
        let preferences = try Preferences()
        defer { preferences.cleanUp() }
        let store = preferences.launch()
        let archival = store.add()
        store.update(archival, name: "Archival", options: Self.sevenZip(level: 9, dictionaryMB: 64, solid: true))
        let quick = store.add()
        var zip = CompressionOptions(format: .zip)
        zip.level = 1
        zip.requiresPassword = true
        zip.zipEncryption = .aes256
        store.update(quick, name: "  Quick Mail  ", options: zip)
        store.defaultID = archival
        let saved = store.profiles

        let relaunched = preferences.launch()

        #expect(relaunched.profiles == saved)
        #expect(relaunched.profiles.map(\.name) == [AppLocalization.string("Auto"), "Archival", "Quick Mail"],
                "Names are kept trimmed, in the order they were added")
        #expect(relaunched.defaultID == archival)
        #expect(relaunched.defaultProfile.name == "Archival")
        #expect(relaunched.profile(quick)?.options.requiresPassword == true)
        #expect(relaunched.profile(quick)?.options.zipEncryption == .aes256)
        #expect(relaunched.profile(archival)?.options.solid == true)
        #expect(relaunched.profile(archival)?.options.level == 9)
    }

    @Test("A blank name keeps the profile's name, and is not saved")
    func blankNameIsIgnored() throws {
        let preferences = try Preferences()
        defer { preferences.cleanUp() }
        let store = preferences.launch()
        let id = store.add()
        store.update(id, name: "Backups")

        store.update(id, name: "   \n")

        #expect(store.profile(id)?.name == "Backups")
        #expect(preferences.launch().profile(id)?.name == "Backups")
    }

    @Test("A duplicate is a new profile with the same options, and is saved")
    func duplicatePersists() throws {
        let preferences = try Preferences()
        defer { preferences.cleanUp() }
        let store = preferences.launch()
        let original = store.add()
        store.update(original, name: "Backups", options: Self.sevenZip(level: 9, dictionaryMB: 32))

        let copy = try #require(store.duplicate(original))

        #expect(copy != original)
        #expect(store.profile(copy)?.options == store.profile(original)?.options)
        #expect(preferences.launch().profile(copy)?.options == store.profile(original)?.options)
        #expect(store.duplicate(UUID()) == nil, "A profile that no longer exists is not duplicated")
    }

    @Test("Unreadable stored profiles start over with Auto; a stored default that names no profile falls back to the first")
    func damagedPreferences() throws {
        let preferences = try Preferences()
        defer { preferences.cleanUp() }
        preferences.defaults.set(Data("not JSON".utf8), forKey: Self.profilesKey)
        preferences.defaults.set(UUID().uuidString, forKey: Self.defaultKey)

        let store = preferences.launch()
        #expect(store.profiles.map(\.name) == [AppLocalization.string("Auto")])
        #expect(store.defaultID == store.profiles[0].id)

        // Profiles that read, with a default that is not one of them.
        let stored = [CompressionProfile(name: "First", options: Self.sevenZip()),
                      CompressionProfile(name: "Second", options: CompressionOptions(format: .zip))]
        preferences.defaults.set(try JSONEncoder().encode(stored), forKey: Self.profilesKey)
        preferences.defaults.set("not a UUID", forKey: Self.defaultKey)
        let relaunched = preferences.launch()
        #expect(relaunched.profiles.map(\.id) == stored.map(\.id))
        #expect(relaunched.defaultID == stored[0].id)
    }

    // MARK: - Deleting

    @Test("Deleting the default profile makes the first remaining one the default, after a relaunch too")
    func deletingTheDefault() throws {
        let preferences = try Preferences()
        defer { preferences.cleanUp() }
        let store = preferences.launch()
        let auto = store.profiles[0].id
        let second = store.add()
        let third = store.add()
        store.defaultID = third

        store.delete(third)
        #expect(store.profiles.map(\.id) == [auto, second])
        #expect(store.defaultID == auto)
        #expect(preferences.launch().defaultID == auto)

        // The first profile itself, when it is the default.
        store.delete(auto)
        #expect(store.profiles.map(\.id) == [second])
        #expect(store.defaultID == second)
        let relaunched = preferences.launch()
        #expect(relaunched.profiles.map(\.id) == [second])
        #expect(relaunched.defaultID == second)
    }

    @Test("Deleting another profile keeps the default")
    func deletingAnotherProfile() throws {
        let preferences = try Preferences()
        defer { preferences.cleanUp() }
        let store = preferences.launch()
        let second = store.add()
        let third = store.add()
        store.defaultID = third

        store.delete(second)

        #expect(store.defaultID == third)
        #expect(preferences.launch().defaultID == third)
        #expect(preferences.launch().profiles.count == 2)
    }

    @Test("The last profile cannot be deleted, even when it is not Auto")
    func lastProfileStays() throws {
        let preferences = try Preferences()
        defer { preferences.cleanUp() }
        let store = preferences.launch()
        let auto = store.profiles[0].id
        #expect(!store.canDelete)
        store.delete(auto)
        #expect(store.profiles.map(\.id) == [auto])
        #expect(store.defaultID == auto)

        let other = store.add()
        #expect(store.canDelete)
        store.delete(auto)
        #expect(!store.canDelete)
        store.delete(other)
        #expect(store.profiles.map(\.id) == [other])
        #expect(store.defaultID == other)
        #expect(preferences.launch().profiles.map(\.id) == [other])
    }

    // MARK: - Normalized options

    @Test("Options a format does not support are dropped when a profile is saved")
    func incompatibleOptionsAreNormalized() throws {
        let preferences = try Preferences()
        defer { preferences.cleanUp() }
        let store = preferences.launch()
        let id = store.add()

        // tar has no level, dictionary, fast bytes, threads, password or volumes.
        var tar = Self.sevenZip(level: 9, dictionaryMB: 64)
        tar.format = .tar
        tar.fastBytes = 64
        tar.threads = 4
        tar.requiresPassword = true
        tar.encryptFileNames = true
        tar.volumeSize = 100 * CompressionOptions.minimumVolumeSize
        store.update(id, options: tar)

        let saved = try #require(store.profile(id)?.options)
        #expect(saved.format == .tar)
        #expect(saved.dictionaryMB == nil)
        #expect(saved.fastBytes == nil)
        #expect(saved.threads == nil)
        #expect(!saved.requiresPassword)
        #expect(!saved.encryptFileNames)
        #expect(saved.volumeSize == nil)
        #expect(preferences.launch().profile(id)?.options == saved, "The normalized options are what is saved")
    }

    @Test("A level, dictionary or fast bytes outside the offered choices, and any thread count, are not kept")
    func outOfRangeValuesAreNormalized() throws {
        let preferences = try Preferences()
        defer { preferences.cleanUp() }
        let store = preferences.launch()
        let id = store.add()

        var options = Self.sevenZip(level: 4, dictionaryMB: 48)
        options.fastBytes = 100
        options.threads = 2
        options.volumeSize = CompressionOptions.minimumVolumeSize - 1
        store.update(id, options: options)

        let saved = try #require(store.profile(id)?.options)
        #expect(saved.level == 5, "An unknown level becomes Normal")
        #expect(saved.dictionaryMB == nil, "A dictionary that is not offered becomes Automatic")
        #expect(saved.fastBytes == nil)
        #expect(saved.threads == nil, "iOS profiles keep no thread count, even a valid one")
        #expect(saved.volumeSize == nil, "A volume under the minimum is no split")
    }

    @Test("Profiles stored with options that are no longer valid are normalized at launch")
    func storedOptionsAreNormalizedAtLaunch() throws {
        let preferences = try Preferences()
        defer { preferences.cleanUp() }
        // As written by an earlier build, or under the Mac's rules: a thread count and a level
        // that is not offered. `CompressionProfile` normalizes at creation, so the stored JSON
        // is edited directly.
        var options = Self.sevenZip(level: 9, dictionaryMB: nil)
        options.format = .zip
        options.requiresPassword = true
        let profile = CompressionProfile(name: "Old", options: options)
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode([profile])) as? [[String: Any]])
        var stored = try #require(json[0]["options"] as? [String: Any])
        stored["threads"] = 8
        stored["level"] = 4
        json[0]["options"] = stored
        preferences.defaults.set(try JSONSerialization.data(withJSONObject: json), forKey: Self.profilesKey)

        let store = preferences.launch()

        let loaded = try #require(store.profile(profile.id)?.options)
        #expect(loaded.threads == nil)
        #expect(loaded.level == 5)
        #expect(loaded.format == .zip)
        #expect(loaded.requiresPassword)
        #expect(loaded == MobileCompressionProfiles.fitted(loaded), "What is loaded is already fitted")
    }

    // MARK: - Dictionary and memory

    @Test("A saved dictionary is the one chosen when it fits this device's memory, else the largest smaller one that does")
    func dictionaryFitsTheDevice() throws {
        let preferences = try Preferences()
        defer { preferences.cleanUp() }
        let store = preferences.launch()
        let id = store.add()
        let budget = MobileCompressionMemory.budget()

        for chosen in CompressionOptions.dictionaryChoices {
            let options = Self.sevenZip(level: 9, dictionaryMB: chosen)
            store.update(id, options: options)
            let saved = try #require(store.profile(id)?.options.dictionaryMB, "Dictionary \(chosen) MB was dropped")
            #expect(MobileCompressionMemory.allows(dictionaryMB: saved, in: options, budget: budget),
                    "\(chosen) MB was saved as \(saved) MB, which does not fit this device")
            if MobileCompressionMemory.allows(dictionaryMB: chosen, in: options, budget: budget) {
                #expect(saved == chosen)
            } else {
                #expect(saved < chosen)
                let larger = CompressionOptions.dictionaryChoices.filter { $0 > saved && $0 < chosen }
                #expect(!larger.contains { MobileCompressionMemory.allows(dictionaryMB: $0, in: options, budget: budget) },
                        "\(saved) MB is not the largest dictionary under \(chosen) MB that fits")
            }
        }
    }

    /// 2 GiB: an iPhone's or iPad's budget, under 7-Zip's estimate for 256 MB with one thread
    /// (2.66 GiB). The Simulator reports the Mac's memory (no per-app limit), so the test gives
    /// the store this budget instead of the one it reads.
    private static let deviceBudget: UInt64 = 2 << 30

    @Test("A dictionary over the device's memory is saved smaller, and loads smaller after a relaunch")
    func dictionaryOverTheBudgetIsReduced() throws {
        let preferences = try Preferences()
        defer { preferences.cleanUp() }
        let store = preferences.launch(budget: Self.deviceBudget)
        let id = store.add()
        let options = Self.sevenZip(level: 9, dictionaryMB: 256)
        try #require(!MobileCompressionMemory.allows(dictionaryMB: 256, in: options, budget: Self.deviceBudget),
                     "256 MB fits the budget: nothing to reduce")

        store.update(id, options: options)

        let saved = try #require(store.profile(id)?.options.dictionaryMB)
        #expect(saved < 256)
        #expect(MobileCompressionMemory.allows(dictionaryMB: saved, in: options, budget: Self.deviceBudget))
        let larger = CompressionOptions.dictionaryChoices.filter { $0 > saved && $0 < 256 }
        #expect(!larger.contains { MobileCompressionMemory.allows(dictionaryMB: $0, in: options, budget: Self.deviceBudget) },
                "\(saved) MB is not the largest dictionary that fits")
        #expect(preferences.launch(budget: Self.deviceBudget).profile(id)?.options.dictionaryMB == saved)
    }

    @Test("A profile saved where its dictionary fit loads with a smaller one on a device with less memory")
    func storedDictionaryIsReducedAtLaunch() throws {
        let preferences = try Preferences()
        defer { preferences.cleanUp() }
        let roomy = preferences.launch(budget: 8 << 30)
        let id = roomy.add()
        roomy.update(id, options: Self.sevenZip(level: 9, dictionaryMB: 256))
        try #require(roomy.profile(id)?.options.dictionaryMB == 256, "256 MB did not fit 8 GiB")

        let loaded = try #require(preferences.launch(budget: Self.deviceBudget).profile(id)?.options.dictionaryMB)

        #expect(loaded < 256)
        #expect(MobileCompressionMemory.allows(dictionaryMB: loaded, in: Self.sevenZip(level: 9, dictionaryMB: 256),
                                               budget: Self.deviceBudget))
    }
}
#endif
