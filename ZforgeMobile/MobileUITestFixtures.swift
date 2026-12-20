import Foundation

/// What an iOS UI test launch opens (ZF-108). XCUITest's runner is another app and cannot put
/// files into Zforge's container, so a launch with `--ui-open-fixture <name>` makes the archive
/// itself, in the app's own folder (where writing asks for no permission), and opens it as if
/// it had been picked in the browser. A `--ui-` argument also keeps the launch out of the
/// user's preferences (`ZforgeDefaults`). Ordinary launches never reach this code.
enum MobileUITestFixture: String, CaseIterable {
    /// `Sample.zip`: `Alpha.txt`, `Beta.txt` and `Docs/Gamma.txt`.
    case sample
    /// `Locked.7z`: the same items, contents encrypted with `password`, names readable.
    case encrypted

    static let argument = "--ui-open-fixture"
    static let password = "zforge-ui"
    /// Inside the app's own folder; emptied at every fixture launch.
    static let folderName = "UI Test Fixtures"

    /// The fixture a launch asks for, if it is a UI test launch that names one.
    static func requested(arguments: [String] = ProcessInfo.processInfo.arguments) -> MobileUITestFixture? {
        guard ZforgeDefaults.isUITestLaunch(arguments: arguments),
              let index = arguments.firstIndex(of: argument), arguments.indices.contains(index + 1)
        else { return nil }
        return MobileUITestFixture(rawValue: arguments[index + 1])
    }

    var fileName: String {
        switch self {
        case .sample: "Sample.zip"
        case .encrypted: "Locked.7z"
        }
    }

    /// Empties the fixture folder and writes this fixture's archive into it.
    func make(with engine: some ArchiveServing, in documents: URL = Self.documents) async throws -> URL {
        let manager = FileManager.default
        let folder = documents.appendingPathComponent(Self.folderName, isDirectory: true)
        try? manager.removeItem(at: folder)
        let sources = folder.appendingPathComponent(".sources", isDirectory: true)
        try manager.createDirectory(at: sources.appendingPathComponent("Docs"), withIntermediateDirectories: true)
        let contents = ["Alpha.txt": "Alpha", "Beta.txt": "Beta", "Docs/Gamma.txt": "Gamma"]
        for (path, text) in contents {
            try Data(text.utf8).write(to: sources.appendingPathComponent(path))
        }
        let output = folder.appendingPathComponent(fileName)
        var options = CompressionOptions(format: self == .encrypted ? .sevenZip : .zip)
        // The engine applies a password only to options that ask for one.
        options.requiresPassword = self == .encrypted
        options.encryptFileNames = false
        try await engine.createArchive(
            from: ["Alpha.txt", "Beta.txt", "Docs"].map { sources.appendingPathComponent($0) },
            outputURL: output, options: options,
            password: self == .encrypted ? Self.password : nil, progress: { _ in })
        try manager.removeItem(at: sources)
        return output
    }

    private static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
}
