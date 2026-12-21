import Foundation

/// The names of the archives Zforge creates, shared by the browser and the operations
/// that run without a window.
nonisolated enum ArchiveOutputNaming {
    /// A stream format (gzip, xz…) holds one file: several items or a folder go in a tar first.
    static func fileExtension(for format: ArchiveCompressionFormat, sources: [URL]) -> String {
        let containsDirectory = sources.contains(where: isDirectory)
        return format.isStream && (sources.count != 1 || containsDirectory)
            ? "tar.\(format.fileExtension)" : format.fileExtension
    }

    /// The first free name for compressing `sources` into `directory`: the item's name for
    /// one item, “Archive” for several, then “Name 2”, “Name 3”…
    static func uniqueURL(for sources: [URL], in directory: URL, format: ArchiveCompressionFormat) -> URL {
        let baseName = sources.count == 1 ? sources[0].deletingPathExtension().lastPathComponent : "Archive"
        let extensionName = fileExtension(for: format, sources: sources)
        var candidate = directory.appendingPathComponent("\(baseName).\(extensionName)")
        var index = 2
        // A split archive's first volume takes the name as well (ZF-83).
        while FileManager.default.fileExists(atPath: candidate.path)
                || FileManager.default.fileExists(atPath: candidate.path + ".001") {
            candidate = directory.appendingPathComponent("\(baseName) \(index).\(extensionName)")
            index += 1
        }
        return candidate
    }

    /// The archive named in Compress Custom…: the typed name without its format suffix,
    /// followed by the chosen format's.
    static func customURL(named name: String, in directory: URL, format: ArchiveCompressionFormat,
                          sources: [URL]) -> URL {
        directory.appendingPathComponent(
            "\(ArchiveNaming.baseName(name)).\(fileExtension(for: format, sources: sources))")
    }

    /// Whether the archive, or the first volume of a split archive (`Name.7z.001`), exists.
    static func exists(_ outputURL: URL, options: CompressionOptions) -> Bool {
        FileManager.default.fileExists(atPath: options.volumeSize == nil ? outputURL.path : outputURL.path + ".001")
    }

    /// The folder an archive of `sources` is created in: their folder when they share one;
    /// otherwise the folder of the first by path.
    static func creationDirectory(for sources: [URL]) -> URL? {
        guard let first = sources.first else { return nil }
        let parent = first.deletingLastPathComponent().standardizedFileURL
        guard sources.dropFirst().allSatisfy({ $0.deletingLastPathComponent().standardizedFileURL.path == parent.path })
        else {
            return sources.min { $0.standardizedFileURL.path < $1.standardizedFileURL.path }?
                .deletingLastPathComponent().standardizedFileURL
        }
        return parent
    }

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }
}
