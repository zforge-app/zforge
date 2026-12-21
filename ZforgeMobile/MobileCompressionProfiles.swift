import Foundation
import Observation

/// The compression profiles of the iPhone and iPad app, as on the Mac (Settings ▸ Compression):
/// named `CompressionOptions`, one of them the default that Compress uses. A profile never holds
/// a password; Compress asks for one when the profile requires it.
///
/// The Mac keeps its profiles in `FileBrowserPreferences`, which also holds AppKit-only
/// preferences; until the shared package extraction (ZF-97) this store repeats its rules: an
/// “Auto” profile first, unique names, at least one profile, options normalized on save.
@MainActor
@Observable
final class MobileCompressionProfiles {
    private static let profilesKey = "mobile.compressionProfiles"
    private static let defaultKey = "mobile.defaultCompressionProfileID"

    private(set) var profiles: [CompressionProfile]
    var defaultID: UUID {
        didSet { defaults.set(defaultID.uuidString, forKey: Self.defaultKey) }
    }
    @ObservationIgnored private let defaults: UserDefaults
    /// The memory compressing may use (`MobileCompressionMemory.budget()`); tests give a
    /// device's, since the Simulator reports the Mac's memory.
    @ObservationIgnored private let memoryBudget: @MainActor () -> UInt64

    init(defaults: UserDefaults = ZforgeDefaults.application,
         memoryBudget: @escaping @MainActor () -> UInt64 = MobileCompressionMemory.budget) {
        self.defaults = defaults
        self.memoryBudget = memoryBudget
        let budget = memoryBudget()
        let stored = defaults.data(forKey: Self.profilesKey)
            .flatMap { try? JSONDecoder().decode([CompressionProfile].self, from: $0) } ?? []
        let initial = stored.isEmpty
            ? [CompressionProfile(name: AppLocalization.string("Auto"), options: CompressionOptions())]
            : stored.map { CompressionProfile(id: $0.id, name: $0.name, options: Self.fitted($0.options, budget: budget)) }
        profiles = initial
        let storedID = UUID(uuidString: defaults.string(forKey: Self.defaultKey) ?? "")
        defaultID = initial.contains { $0.id == storedID } ? storedID! : initial[0].id
    }

    var defaultProfile: CompressionProfile {
        profiles.first { $0.id == defaultID } ?? profiles[0]
    }

    func profile(_ id: UUID) -> CompressionProfile? {
        profiles.first { $0.id == id }
    }

    /// Settings ▸ Compression ▸ Add Profile: the standard options, named “New Profile” (made unique).
    @discardableResult
    func add() -> UUID {
        create(name: AppLocalization.string("New Profile"), options: CompressionOptions())
    }

    /// A copy named after the profile (“Name 2”).
    @discardableResult
    func duplicate(_ id: UUID) -> UUID? {
        guard let profile = profile(id) else { return nil }
        return create(name: profile.name, options: profile.options)
    }

    /// Whether no other profile is named `name` (trimmed, ignoring case): profile names are unique.
    func isNameAvailable(_ name: String, for id: UUID) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !profiles.contains { $0.id != id && $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }
    }

    /// An empty name, or one another profile already has, is not saved.
    func update(_ id: UUID, name: String? = nil, options: CompressionOptions? = nil) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        if let name {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, isNameAvailable(trimmed, for: id) { profiles[index].name = trimmed }
        }
        if let options { profiles[index].options = Self.fitted(options, budget: memoryBudget()) }
        save()
    }

    /// The last profile cannot be deleted; deleting the default makes the first one the default.
    func delete(_ id: UUID) {
        guard profiles.count > 1 else { return }
        profiles.removeAll { $0.id == id }
        if defaultID == id { defaultID = profiles[0].id }
        save()
    }

    var canDelete: Bool { profiles.count > 1 }

    /// The Mac's normalization, then iOS's rules: no thread count (Compress uses the device's,
    /// `MobileCompressionMemory`), and a dictionary that fits this device's memory with one
    /// thread, or the largest that does.
    static func fitted(_ options: CompressionOptions,
                       budget: UInt64 = MobileCompressionMemory.budget()) -> CompressionOptions {
        var result = options.normalized()
        result.threads = nil
        if let dictionary = result.dictionaryMB {
            if !MobileCompressionMemory.allows(dictionaryMB: dictionary, in: result, budget: budget) {
                result.dictionaryMB = CompressionOptions.dictionaryChoices.last {
                    $0 < dictionary && MobileCompressionMemory.allows(dictionaryMB: $0, in: result, budget: budget)
                }
            }
        }
        return result
    }

    private func create(name: String, options: CompressionOptions) -> UUID {
        var unique = name
        var suffix = 2
        while profiles.contains(where: { $0.name.localizedCaseInsensitiveCompare(unique) == .orderedSame }) {
            unique = "\(name) \(suffix)"
            suffix += 1
        }
        let profile = CompressionProfile(name: unique, options: Self.fitted(options, budget: memoryBudget()))
        profiles.append(profile)
        save()
        return profile.id
    }

    private func save() {
        if let data = try? JSONEncoder().encode(profiles) { defaults.set(data, forKey: Self.profilesKey) }
    }
}
