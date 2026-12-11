import QuickLookThumbnailing
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The folder or archive the list is in, as the stage describes it.
struct MobileLevelSummary: Equatable {
    let name: String
    let isFolder: Bool
    let kind: String
    let size: Int64?
    let date: Date?
    let itemCount: Int?

    /// “Archive · 86.4 MB”, “Folder · 9 Dec 2026 at 18:53”.
    func detail(locale: Locale) -> String {
        var parts = [kind]
        if let size { parts.append(AppLocalization.byteCount(size, locale: locale)) }
        if let date { parts.append(date.formatted(.dateTime.locale(locale).year().month(.abbreviated).day().hour().minute())) }
        return parts.joined(separator: " · ")
    }

    /// “6 items”; nil until the level is listed.
    func countText(locale: Locale) -> String? {
        itemCount.map { AppLocalization.string("\($0) items", locale: locale) }
    }
}

/// What the stage of the archive screen shows on the half of the window that the iPhone Duo's
/// fold leaves beside the list (direction A “In Place”, see `DuoFold`).
enum MobileStageContent: Equatable {
    /// Nothing is selected: the folder or archive the list is in.
    case level(MobileLevelSummary)
    /// The item that was tapped: its preview, its facts and its actions.
    case item(BrowserItem)
    /// Edit mode: the checked items.
    case selection([BrowserItem])
}

/// The checked items of Edit mode, as the stage words them (the Mac's rule for a selection:
/// one item is named, several are counted).
struct MobileSelectionSummary: Equatable {
    let items: [BrowserItem]

    func title(locale: Locale) -> String {
        switch items.count {
        case 0: AppLocalization.string("No selected items", locale: locale)
        case 1: items[0].name
        default: AppLocalization.string("\(items.count) items", locale: locale)
        }
    }

    /// The size of the checked files; nil when one of them is a folder or has no known size.
    var totalSize: Int64? {
        guard !items.isEmpty else { return nil }
        var total: Int64 = 0
        for item in items {
            guard !item.isDirectory, let size = item.size else { return nil }
            total += size
        }
        return total
    }
}

/// The stage: the half of the archive screen beside the list.
struct MobileArchiveStage: View {
    @Environment(\.locale) private var locale
    let content: MobileStageContent
    /// How the fold divides the window: the item's facts sit under its preview side by side,
    /// and beside its name when the halves are stacked.
    let axis: DuoFold.Axis

    var body: some View {
        switch content {
        case let .level(summary):
            MobileStageSummary(
                symbol: summary.isFolder ? "folder.fill" : "doc.zipper", symbolStyle: summary.isFolder ? .tint : .secondary,
                title: summary.name, lines: [summary.detail(locale: locale), summary.countText(locale: locale)].compactMap { $0 })
                .accessibilityIdentifier("stage.level")
        case let .item(item):
            MobileStageItem(item: item, axis: axis)
                .accessibilityIdentifier("stage.item")
        case let .selection(items):
            let summary = MobileSelectionSummary(items: items)
            MobileStageSummary(
                symbol: items.isEmpty ? "doc" : items.count == 1 ? "doc.fill" : "square.stack.3d.up.fill",
                symbolStyle: .secondary, title: summary.title(locale: locale),
                lines: [summary.totalSize.map { AppLocalization.byteCount($0, locale: locale) }].compactMap { $0 },
                isPlaceholder: items.isEmpty)
                .accessibilityIdentifier("stage.selection")
        }
    }
}

/// A symbol, a name and one or two facts, centered on the stage.
private struct MobileStageSummary: View {
    enum SymbolStyle { case tint, secondary }

    let symbol: String
    let symbolStyle: SymbolStyle
    let title: String
    let lines: [String]
    var isPlaceholder = false

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: isPlaceholder ? 54 : 72, weight: .light))
                .foregroundStyle(symbolStyle == .tint ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .padding(.bottom, 10)
                .accessibilityHidden(true)
            Text(verbatim: title)
                .font(.title2.weight(.semibold))
                .foregroundStyle(isPlaceholder ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.middle)
            ForEach(lines, id: \.self) { line in
                Text(verbatim: line)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// The tapped item: its preview, then its name, facts and actions.
private struct MobileStageItem: View {
    @Environment(MobileAppModel.self) private var model
    @Environment(\.locale) private var locale
    let item: BrowserItem
    let axis: DuoFold.Axis

    private var kind: String { item.displayKind(locale: locale) }
    private var size: String { item.formattedSize(locale: locale) }
    private var modified: String? { item.modificationDate.map { item.formattedDate($0, locale: locale) } }

    var body: some View {
        switch axis {
        case .vertical:
            VStack(alignment: .leading, spacing: 0) {
                MobileStagePreview(item: item)
                name.padding(.top, 16).padding(.horizontal, 4)
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 7) {
                    fact("Kind", kind)
                    if item.size != nil { fact("Size", size) }
                    if let modified { fact("Modified", modified) }
                }
                .font(.subheadline)
                .padding(.top, 10)
                .padding(.horizontal, 4)
                actions.padding(.top, 18)
            }
        case .horizontal:
            VStack(spacing: 12) {
                MobileStagePreview(item: item)
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        name
                        Text(verbatim: [kind, item.size != nil ? size : nil, modified].compactMap { $0 }.joined(separator: " · "))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    actions
                }
            }
        }
    }

    private var name: some View {
        Text(verbatim: item.name)
            .font(.title3.weight(.semibold))
            .lineLimit(1)
            .truncationMode(.middle)
    }

    private func fact(_ title: LocalizedStringKey, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            // The values end at the stage's trailing edge.
            Text(verbatim: value).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button("Extract", systemImage: "arrow.up.doc") { Task { await model.extract([item]) } }
            Button("Quick Look", systemImage: "eye") { Task { await model.preview(item) } }
            Button("Share", systemImage: "square.and.arrow.up") { Task { await model.share(item) } }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
        }
        .buttonStyle(.glass)
        .lineLimit(1)
        .fixedSize()
    }
}

/// The tile the item's picture is drawn in.
enum MobileStageTile {
    static let cornerRadius: CGFloat = 22
    /// A photo or a video fills the tile while the tile still shows this much of it.
    static let minimumVisibleFraction: CGFloat = 0.6

    /// Whether a picture of `picture` points fills a tile of `tile` points, cropped at its
    /// edges, instead of being shown whole inside it. A picture much taller or much wider than
    /// the tile is shown whole: filling would leave too little of it.
    static func fills(picture: CGSize, tile: CGSize) -> Bool {
        guard picture.width > 0, picture.height > 0, tile.width > 0, tile.height > 0 else { return false }
        let pictureRatio = picture.width / picture.height, tileRatio = tile.width / tile.height
        return min(pictureRatio, tileRatio) / max(pictureRatio, tileRatio) >= minimumVisibleFraction
    }
}

/// The item's picture: what Quick Look draws for the file, extracted first. A photo or a video
/// fills the tile (`MobileStageTile`); a document's page is shown whole. Items the app does not
/// extract without being asked (`MobileAppModel.stagePreview`) and files Quick Look cannot draw
/// show “No Preview”; the Quick Look button under it still opens them.
private struct MobileStagePreview: View {
    @Environment(MobileAppModel.self) private var model
    @Environment(\.displayScale) private var displayScale
    let item: BrowserItem

    private enum Phase: Equatable {
        case loading
        case image(UIImage)
        case unavailable
    }

    @State private var phase = Phase.loading

    private var isPicture: Bool {
        guard let type = item.contentType else { return false }
        return type.conforms(to: .image) || type.conforms(to: .movie)
    }

    var body: some View {
        ZStack {
            switch phase {
            case let .image(image):
                GeometryReader { proxy in
                    if isPicture, MobileStageTile.fills(picture: image.size, tile: proxy.size) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipShape(.rect(cornerRadius: MobileStageTile.cornerRadius))
                    } else {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(.rect(cornerRadius: MobileStageTile.cornerRadius))
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                }
                .accessibilityElement()
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel(Text(verbatim: item.name))
            case .loading:
                placeholder { ProgressView() }
            case .unavailable:
                placeholder {
                    VStack(spacing: 10) {
                        Image(systemName: item.encrypted ? "lock.fill" : "eye.slash")
                            .font(.system(size: 34, weight: .light))
                            .accessibilityHidden(true)
                        Text("No Preview").font(.subheadline)
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: item.id) {
            phase = .loading
            guard let url = await model.stagePreview(of: item),
                  let image = await MobileStageThumbnail.image(for: url, scale: displayScale) else {
                if !Task.isCancelled { phase = .unavailable }
                return
            }
            if !Task.isCancelled { phase = .image(image) }
        }
    }

    private func placeholder(@ViewBuilder _ content: () -> some View) -> some View {
        RoundedRectangle(cornerRadius: MobileStageTile.cornerRadius)
            .fill(Color(uiColor: .quaternarySystemFill))
            .overlay(content: content)
    }
}

/// The picture Quick Look draws for a file, large enough for the stage.
enum MobileStageThumbnail {
    static func image(for url: URL, scale: CGFloat) async -> UIImage? {
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: 900, height: 900), scale: scale, representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).uiImage
    }
}
