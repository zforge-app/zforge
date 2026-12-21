import Foundation

/// What test runs leave in sandbox containers, and its cleanup (RNF-Q08, ZF-115, ZF-116, ZF-117).
///
/// Compiled into the app and into the UI test bundle: each process can clean only its own
/// container, since macOS keeps every other process (scripts included) out of it. Test runs
/// leave three kinds of files behind, and none is ever deleted by macOS:
/// - code coverage profiles (`<UUID>-<number>-<hex>` folders holding `.profraw` files) at the
///   container root, which Xcode reads but never deletes;
/// - fixtures in the temporary folder, under `fixturesRoot` (and the app's own fixture roots);
/// - in containers only tests use (the offscreen lanes' app copies and every UI test runner),
///   anything else a test or a system framework left in `tmp` or `Library/Caches`.
///
/// Every sweep deletes files last changed before a cutoff and then the folders the sweep
/// emptied, so a fixture still in use (a run in another checkout shares the container, and
/// tests run while the launch cleanup does) keeps every file it wrote recently.
nonisolated enum TestContainerCleanup {
    /// The app's own bundle identifier. Its container is also the user's app's, so only the
    /// test fixture roots and the coverage profiles are swept there.
    static let appBundleIdentifier = "io.libor.Zforge"

    /// How old a fixture, or anything in a test-only container, must be to be deleted.
    static let maximumAge: TimeInterval = 24 * 3_600

    /// A run that ended shortly before, possibly in another checkout, may not have had its
    /// coverage profile read by Xcode yet.
    static let coverageCollectionMargin: TimeInterval = 10 * 60

    /// The folder test fixtures are created in, inside this process's temporary folder.
    static func fixturesRoot(fileManager: FileManager = .default) -> URL {
        fileManager.temporaryDirectory.appendingPathComponent("ZforgeTests", isDirectory: true)
    }

    /// The sandbox container's root, or nil outside a sandbox (the home folder is then the
    /// user's own, and nothing outside the fixture roots is swept).
    static func containerDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) -> URL? {
        guard environment["APP_SANDBOX_CONTAINER_ID"] != nil else { return nil }
        return fileManager.homeDirectoryForCurrentUser
    }

    /// Whether only tests use this container: every container but the app's own.
    static func isTestOnlyContainer(bundleIdentifier: String?) -> Bool {
        bundleIdentifier != appBundleIdentifier
    }

    /// When an item last changed: its content modification date or, if later, its status
    /// change time. A copy keeps the original's modification (and creation) date, so a fixture
    /// copied now from an older resource would look old by its modification date alone; its
    /// status change time is always the copy's, and cannot be set back.
    static func lastChange(_ values: URLResourceValues) -> Date? {
        [values.contentModificationDate, values.attributeModificationDate].compactMap { $0 }.max()
    }

    /// What one cleanup deleted.
    struct Report: Sendable, Equatable {
        var coverageProfiles = 0
        var files = 0
        var bytes: Int64 = 0

        var isEmpty: Bool { coverageProfiles == 0 && files == 0 }
    }

    /// The cleanup a test launch runs once: coverage profiles at the container root, the
    /// fixture roots, and, in a test-only container, the whole `tmp` and `Library/Caches`.
    static func run(
        fixtureRoots: [URL],
        isTestOnlyContainer: Bool,
        launchDate: Date = Date(),
        container: URL? = containerDirectory(),
        temporaryDirectory: URL = FileManager.default.temporaryDirectory,
        fileManager: FileManager = .default,
        changedAt: (URLResourceValues) -> Date? = lastChange
    ) -> Report {
        let cutoff = launchDate.addingTimeInterval(-maximumAge)
        var report = Report()
        if let container {
            let profiles = sweepCoverageProfiles(
                olderThan: launchDate.addingTimeInterval(-coverageCollectionMargin), in: container, fileManager: fileManager)
            report.coverageProfiles = profiles.names.count
            report.bytes += profiles.bytes
        }
        var roots = fixtureRoots
        if isTestOnlyContainer, let container {
            roots = [temporaryDirectory,
                     container.appendingPathComponent("Library/Caches", isDirectory: true)]
        }
        for root in roots {
            let swept = sweepFiles(olderThan: cutoff, under: root, fileManager: fileManager, changedAt: changedAt)
            report.files += swept.files
            report.bytes += swept.bytes
        }
        return report
    }

    /// Deletes every file (or symbolic link) under `root` last changed before `date`, then
    /// every folder under `root` that is empty afterwards and was last changed before `date`
    /// when the sweep began.
    /// `root` itself stays. Symbolic links are deleted, never followed. `changedAt` reads when
    /// an item last changed (`lastChange`, unless a test needs dates it can set).
    @discardableResult
    static func sweepFiles(
        olderThan date: Date, under root: URL, fileManager: FileManager = .default,
        changedAt: (URLResourceValues) -> Date? = lastChange
    ) -> (files: Int, bytes: Int64) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey,
                                      .attributeModificationDateKey, .fileSizeKey]
        guard let enumerator = fileManager.enumerator(at: root, includingPropertiesForKeys: keys, options: [],
                                                      errorHandler: { _, _ in true }) else { return (0, 0) }
        var files = 0
        var bytes: Int64 = 0
        // Folder dates are read before anything is deleted: deleting a file dates its folder now.
        var folders: [(url: URL, changed: Date)] = []
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isDirectory == true && values.isSymbolicLink != true {
                if let changed = changedAt(values) { folders.append((url, changed)) }
                continue
            }
            guard let changed = changedAt(values), changed < date,
                  (try? fileManager.removeItem(at: url)) != nil else { continue }
            files += 1
            bytes += Int64(values.fileSize ?? 0)
        }
        // Deepest first, so a folder emptied by deleting its subfolders goes too.
        for folder in folders.sorted(by: { $0.url.pathComponents.count > $1.url.pathComponents.count })
        where folder.changed < date && (try? fileManager.contentsOfDirectory(atPath: folder.url.path))?.isEmpty == true {
            try? fileManager.removeItem(at: folder.url)
        }
        return (files, bytes)
    }

    private static var profileFolderPattern: Regex<Substring> {
        /^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}-[0-9]+-[0-9A-F]+$/
    }

    /// Deletes, at the root of `directory`, coverage profile folders (named as above and holding
    /// only `.profraw` files) and loose `.profraw` files last written before `date`. Anything else
    /// is untouched. Returns the names deleted and their size in bytes.
    @discardableResult
    static func sweepCoverageProfiles(
        olderThan date: Date, in directory: URL, fileManager: FileManager = .default
    ) -> (names: [String], bytes: Int64) {
        let names = ((try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
        var swept: [String] = []
        var bytes: Int64 = 0
        for name in names {
            let url = directory.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            let files: [URL]
            if isDirectory.boolValue {
                guard name.wholeMatch(of: profileFolderPattern) != nil,
                      let children = try? fileManager.contentsOfDirectory(atPath: url.path),
                      children.allSatisfy({ $0.hasSuffix(".profraw") }) else { continue }
                files = children.map { url.appendingPathComponent($0) }
            } else {
                guard name.hasSuffix(".profraw") else { continue }
                files = [url]
            }
            let attributes = ([url] + files).compactMap { try? fileManager.attributesOfItem(atPath: $0.path) }
            guard attributes.count == files.count + 1,
                  attributes.allSatisfy({ ($0[.modificationDate] as? Date).map { $0 < date } ?? false }) else { continue }
            let size = attributes.dropFirst().reduce(Int64(0)) { $0 + (($1[.size] as? NSNumber)?.int64Value ?? 0) }
            guard (try? fileManager.removeItem(at: url)) != nil else { continue }
            swept.append(name)
            bytes += size
        }
        return (swept, bytes)
    }

    /// Logs what a cleanup deleted, if anything.
    static func log(_ report: Report, process: String) {
        guard !report.isEmpty else { return }
        let size = ByteCountFormatter.string(fromByteCount: report.bytes, countStyle: .file)
        NSLog("%@ removed %ld coverage profiles and %ld old test files (%@) from its container.",
              process, report.coverageProfiles, report.files, size)
    }
}
