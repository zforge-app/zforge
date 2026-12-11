import Foundation

// Shared by the app and its Finder extension. The browser's context menu and
// Finder's Zforge submenu must offer the same actions for the same selection.

nonisolated enum BrowserSelectionAction: String, CaseIterable, Codable, Hashable, Sendable {
    case open
    case compress
    case compressCustom
    case addToArchive
    case removeFromArchive
    case extractHere
    case extractNamed
    case extractChoose
    case validate

    /// The menu symbol. A badge is drawn over the symbol's lower trailing corner.
    var menuSymbol: MenuSymbol? {
        switch self {
        case .open: MenuSymbol("arrow.up.forward.app")
        case .compress: .compress
        case .compressCustom: .compressCustom
        case .addToArchive: MenuSymbol("archivebox", badge: "plus.circle.fill")
        case .removeFromArchive: MenuSymbol("trash")
        case .extractHere: .extract
        case .extractNamed: MenuSymbol("folder.badge.plus")
        case .extractChoose: MenuSymbol("folder")
        case .validate: MenuSymbol("checkmark.circle")
        }
    }
}

nonisolated struct MenuSymbol: Equatable, Sendable {
    let name: String
    let badge: String?

    init(_ name: String, badge: String? = nil) {
        self.name = name
        self.badge = badge
    }

    /// Compress and extract, shared by the menus and the toolbar's archive action.
    static let compress = MenuSymbol("archivebox", badge: "arrow.down.circle.fill")
    static let compressCustom = MenuSymbol("archivebox", badge: "gearshape.fill")
    static let extract = MenuSymbol("archivebox", badge: "arrow.up.circle.fill")
}

nonisolated enum BrowserSelectionActionPolicy {
    /// Actions for a selection of local items, one archive flag per item.
    static func actions(localItemsAreArchives archives: [Bool]) -> [BrowserSelectionAction] {
        guard !archives.isEmpty else { return [] }
        guard archives.allSatisfy({ $0 }) else {
            return [.open, .compress, .compressCustom, .addToArchive]
        }
        let extraction: [BrowserSelectionAction] = [
            .open, .extractHere, .extractNamed, .extractChoose, .validate
        ]
        return archives.count > 1 ? extraction + [.compress, .compressCustom, .addToArchive] : extraction + [.addToArchive]
    }
}

nonisolated enum ArchiveNaming {
    /// The archive name without its format suffix, including compound tar suffixes and the
    /// volume suffix of a split archive (`Backup.7z.001`, `Backup.part2.rar`, `Backup.z01` → `Backup`).
    /// A compressed tar (`Backup.tar.zst`) loses both suffixes, for every single-stream
    /// compression `ArchiveFormatRegistry` recognizes; the shorthands (`.tgz`, `.tzst`…) are
    /// single suffixes.
    static func baseName(_ name: String) -> String {
        if let volume = ArchiveVolumeName.parse(name) { return volume.stem }
        let stem = (name as NSString).deletingPathExtension
        let compression = (name as NSString).pathExtension.lowercased()
        if ArchiveFormatRegistry.streamCompressionExtensions.contains(compression), stem.lowercased().hasSuffix(".tar") {
            return String(stem.dropLast(".tar".count))
        }
        return stem
    }

    /// The folder name used by Extract to "Name"; `fallback` replaces names that cannot name a folder.
    static func extractionDirectoryName(for archiveName: String, fallback: String) -> String {
        let baseName = baseName(archiveName)
        return baseName.isEmpty || baseName == "." || baseName == ".." ? fallback : baseName
    }
}

nonisolated enum ArchiveFormatRegistry {
    /// Single-stream compressions: a file with one of these suffixes holds one compressed
    /// file, a tar when the name ends in `.tar.<suffix>`.
    static let streamCompressionExtensions: Set<String> = ["gz", "gzip", "bz2", "bzip2", "xz", "zst", "lzma"]

    /// Single-suffix shorthands of a compressed tar.
    static let compressedTarShorthandExtensions: Set<String> = ["tgz", "tbz", "tbz2", "txz", "tzst"]

    static let commonExtensions: Set<String> = streamCompressionExtensions
        .union(compressedTarShorthandExtensions)
        .union(["7z", "zip", "rar", "tar", "cab", "arj", "lzh", "lha", "cpio", "xar", "wim", "swm", "iso"])

    /// Archive names, including every volume of a split archive (ZF-83): any volume opens,
    /// extracts and validates the whole set.
    static func recognizes(_ name: String) -> Bool {
        let lowercased = name.lowercased()
        if ArchiveVolumeName.parse(name) != nil { return true }
        // This is filename classification, not URL resolution. Constructing a
        // relative file URL repeatedly consults the working directory.
        return commonExtensions.contains((lowercased as NSString).pathExtension)
    }

    /// Archives the engine rewrites: ZIP, 7z and their `.NNN` split sets (ZF-83 stage 3). A
    /// `.zip` whose `.z01` sibling makes it a spanned ZIP passes this name check; the file
    /// check (`ArchiveVolumeName.parse(_: URL)`) refuses it.
    static func supportsUpdating(_ name: String) -> Bool {
        if let volume = ArchiveVolumeName.parse(name) { return volume.scheme.isNumbered }
        let lowercased = name.lowercased()
        return lowercased.hasSuffix(".zip") || lowercased.hasSuffix(".7z")
    }

    /// Formats whose directory metadata can be read without walking a
    /// sequentially compressed payload. Keep this deliberately conservative:
    /// inline list expansion must feel as immediate as expanding a folder.
    static func supportsFastTreeListing(_ name: String) -> Bool {
        // A `.7z.NNN`/`.zip.NNN` set reads as one 7z or ZIP stream; its first volume expands
        // (ZF-83 stage 2). A spanned ZIP expands from its `.zip`; RAR never does.
        if let volume = ArchiveVolumeName.parse(name), volume.scheme.isNumbered { return volume.opensSet }
        let extensionName = URL(fileURLWithPath: name.lowercased()).pathExtension
        return extensionName == "zip" || extensionName == "7z"
    }
}
