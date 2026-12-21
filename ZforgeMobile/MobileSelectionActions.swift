import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Zforge's commands in the document browser (user decisions, 2026-12-21, ZF-111). The actions
/// on items appear as native items of the browser's long-press menu and in the sheet of the
/// single Zforge button (`MobileSelectionActionsView`), which replaces every Zforge command of
/// the top bar, the Settings gear included, and lists Settings last. Both run them through
/// `perform(on:model:)`.
enum MobileSelectionAction: String, Identifiable, Hashable {
    case extractHere = "extract-here"
    case validate
    case compress
    case compressCustom = "compress-custom"
    case settings

    var id: String { rawValue }

    /// The actions of the long-press menu, in its order. Settings is not about the items, so it
    /// is only in the sheet.
    static let menuActions: [MobileSelectionAction] = [.extractHere, .validate, .compress, .compressCustom]

    var title: String {
        switch self {
        case .extractHere: AppLocalization.string("Extract Here")
        case .validate: AppLocalization.string("Validate")
        case .compress: AppLocalization.string("Compress")
        case .compressCustom: AppLocalization.string("Compress Custom…")
        case .settings: AppLocalization.string("Settings")
        }
    }

    private var symbol: MenuSymbol {
        switch self {
        case .extractHere: MenuSymbol("arrow.up.doc")
        case .validate: MenuSymbol("checkmark.seal")
        case .compress: .compress
        case .compressCustom: .compressCustom
        case .settings: MenuSymbol("gearshape")
        }
    }

    var image: UIImage? { MenuSymbolUIImage.image(for: symbol) }

    /// Settings opens as a page of the sheet, pushed in place, instead of closing it (user
    /// decision, 2026-12-21); the other actions close the sheet and run.
    var opensPage: Bool { self == .settings }

    /// Extract Here and Validate apply only when every item is an archive.
    var isForArchivesOnly: Bool { self == .extractHere || self == .validate }

    /// Only applicable actions appear. An empty selection has no item commands.
    static func groups(for urls: [URL]) -> [[MobileSelectionAction]] {
        guard !urls.isEmpty else { return [[.settings]] }
        var groups: [[MobileSelectionAction]] = []
        if urls.allSatisfy(isArchive) { groups.append([.extractHere, .validate]) }
        groups.append([.compress, .compressCustom])
        groups.append([.settings])
        return groups
    }

    /// Whether the browser's long-press menu would offer the archive actions for `url`: its type
    /// conforms to one of `MobileBrowserActions.archiveTypes`. A folder named like an archive is
    /// a folder.
    static func isArchive(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.contentTypeKey, .isDirectoryKey])
        if values?.isDirectory == true || url.hasDirectoryPath { return false }
        guard let type = values?.contentType ?? UTType(filenameExtension: url.pathExtension) else { return false }
        return archiveTypes.contains { type.conforms(to: $0) }
    }

    private static let archiveTypes = MobileBrowserActions.archiveTypes.compactMap { UTType($0) }

    func perform(on urls: [URL], model: MobileAppModel) async {
        switch self {
        case .extractHere: await model.extractHere(urls)
        case .validate: await model.validate(urls)
        case .compress: await model.compress(urls, custom: false)
        case .compressCustom: await model.compress(urls, custom: true)
        case .settings: model.presenter.showSettings(model: model)
        }
    }
}

/// What the actions sheet says about the items it acts on.
enum MobileBrowserSelectionSummary {
    enum Kind: Equatable {
        case archive, folder, file

        var symbolName: String {
            switch self {
            case .archive: "doc.zipper"
            case .folder: "folder"
            case .file: "doc"
            }
        }
    }

    enum Row: Equatable, Hashable {
        case item(name: String, kind: Kind)
        /// The names of more items than fit one per row.
        case joined(String)
    }

    /// The most items listed one per row; more are joined in one row, so the actions stay in
    /// view.
    static let maximumItemRows = 3

    static func title(for urls: [URL]) -> String {
        switch urls.count {
        case 0: AppLocalization.string("Zforge")
        case 1: urls[0].lastPathComponent
        default: AppLocalization.string("\(urls.count) items")
        }
    }

    static func rows(for urls: [URL]) -> [Row] {
        guard urls.count > 1 else { return [] }
        guard urls.count > maximumItemRows else {
            return urls.map { .item(name: $0.lastPathComponent, kind: kind(of: $0)) }
        }
        return [.joined(ListFormatter.localizedString(byJoining: urls.map(\.lastPathComponent)))]
    }

    static func kind(of url: URL) -> Kind {
        if MobileSelectionAction.isArchive(url) { return .archive }
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? url.hasDirectoryPath
        return isDirectory ? .folder : .file
    }

    /// The height of a detent that shows the whole sheet at the current text size, for
    /// `rowCount` rows in `sectionCount` sections. An estimate from the system's inset grouped
    /// list metrics; the sheet also has the full height, and its list scrolls.
    static func estimatedHeight(rowCount: Int, sectionCount: Int, traits: UITraitCollection) -> CGFloat {
        let metrics = UIFontMetrics(forTextStyle: .body)
        let row = metrics.scaledValue(for: 52, compatibleWith: traits)
        let sectionSpacing: CGFloat = 16
        let navigationBar: CGFloat = 96
        return navigationBar + CGFloat(sectionCount) * sectionSpacing + CGFloat(rowCount) * row
    }
}

/// The sheet of the Zforge button: the selected items, then Zforge's actions for them, then
/// Settings, which opens as a page of the same sheet, left with Back. The title alone
/// identifies a single item.
struct MobileSelectionActionsView: View {
    let urls: [URL]
    let model: MobileAppModel
    /// Asked before the Settings page is pushed: starts growing the sheet to full height, laid
    /// out at that height, then calls back to push, so the page slides in whole.
    let pageWillShow: (_ push: @escaping () -> Void) -> Void
    /// Told once Back has been chosen: the page leaves first, then the sheet shrinks.
    let pageDidHide: () -> Void
    /// Gets the chosen action, or nil when the sheet is closed.
    let finish: (MobileSelectionAction?) -> Void
    @State private var path: [MobileSelectionAction] = []
    /// The actions' glyphs are images (the compression ones carry a badge), so they follow the
    /// text size through this height, like the symbols of the item rows.
    @ScaledMetric(relativeTo: .body) private var iconHeight: CGFloat = 24

    var body: some View {
        NavigationStack(path: pathRequests) {
            List {
                Section {
                    ForEach(MobileBrowserSelectionSummary.rows(for: urls), id: \.self) { row in
                        switch row {
                        case let .item(name, kind):
                            Label(name, systemImage: kind.symbolName)
                        case let .joined(names):
                            Label(names, systemImage: "doc.on.doc").lineLimit(2)
                        }
                    }
                }
                ForEach(MobileSelectionAction.groups(for: urls), id: \.self) { group in
                    Section {
                        ForEach(group) { action in
                            Group {
                                if action.opensPage {
                                    NavigationLink(value: action) { label(for: action) }
                                } else {
                                    Button { finish(action) } label: { label(for: action) }
                                }
                            }
                            .foregroundStyle(.primary)
                            .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground))
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(16)
            .environment(\.defaultMinListRowHeight, 52)
            .scrollContentBackground(.hidden)
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            // The navigation container's own background is white by default and showed as a
            // one-pixel strip at the bottom when the list ended short of the sheet, after Settings
            // and Back (user's iPhone, 2026-12-21).
            .containerBackground(Color(uiColor: .systemGroupedBackground), for: .navigation)
            .navigationTitle(MobileBrowserSelectionSummary.title(for: urls))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { finish(nil) }
                }
            }
            .navigationDestination(for: MobileSelectionAction.self) { _ in
                MobileSettingsView()
            }
        }
        // On the stack, not the destination: pages pushed from Settings (View Options…) take
        // their environment from the stack, and crashed without the model.
        .environment(model)
    }

    /// The stack's path, with a push from the actions held until the sheet has grown.
    private var pathRequests: Binding<[MobileSelectionAction]> {
        Binding {
            path
        } set: { requested in
            if path.isEmpty, !requested.isEmpty {
                pageWillShow { path = requested }
            } else {
                path = requested
                if requested.isEmpty { pageDidHide() }
            }
        }
    }

    private func label(for action: MobileSelectionAction) -> some View {
        Label {
            Text(action.title).fontWeight(.medium)
        } icon: {
            if let image = action.image {
                Image(uiImage: image.withRenderingMode(.alwaysTemplate))
                    .resizable()
                    .scaledToFit()
                    .frame(width: iconHeight * 1.2, height: iconHeight)
            }
        }
    }
}
