import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Zforge's own screen for an open archive: its levels, nested archives, previews and
/// extraction (ZF-101).
///
/// In a window the iPhone Duo's fold divides (`DuoFold`), the list and its bars keep to the
/// trailing or lower half, where the outer display showed them, and the other half becomes the
/// stage (`MobileArchiveStage`). Without a fold the list fills the window, as on every other
/// iPhone and on iPad.
struct MobileArchiveView: View {
    @Environment(MobileAppModel.self) private var model
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        @Bindable var model = model
        if let root = model.rootLocation {
            let fold = model.fold
            let rightToLeft = layoutDirection == .rightToLeft
            let listInset = fold.map { DuoArchiveLayout.listInset(fold: $0, rightToLeft: rightToLeft) } ?? 0
            // The stack keeps its identity when the fold appears or goes: only its frame changes.
            NavigationStack(path: $model.path) {
                MobileArchiveLevelView(location: root, isRoot: true)
                    .navigationDestination(for: BrowserLocation.self) { location in
                        MobileArchiveLevelView(location: location, isRoot: false)
                    }
            }
            .padding(.leading, fold?.axis == .vertical ? listInset : 0)
            .padding(.top, fold?.axis == .horizontal ? listInset : 0)
            // The lower pane is measured from the top of the window, not from under the status bar.
            .ignoresSafeArea(.container, edges: fold?.axis == .horizontal ? .top : [])
            .background {
                if fold != nil { Color(uiColor: .systemGroupedBackground).ignoresSafeArea() }
            }
            .overlay {
                if let fold, let content = model.stageContent {
                    GeometryReader { proxy in
                        let layout = DuoArchiveLayout(
                            fold: fold, size: Self.windowSize(fold: fold, proxy: proxy),
                            topSafeArea: proxy.safeAreaInsets.top, rightToLeft: rightToLeft)
                        MobileArchiveStage(content: content, axis: layout.axis)
                            .frame(width: layout.stage.width, height: layout.stage.height)
                            .padding(.leading, layout.stage.minX)
                            .padding(.top, layout.stage.minY)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .ignoresSafeArea()
                    }
                }
            }
        } else {
            Color(uiColor: .systemBackground)
                .ignoresSafeArea()
                .overlay { if model.isOpening { ProgressView() } }
        }
    }

    /// The window's size, from a reader that keeps to the safe area so that it can tell the
    /// stage where the status bar ends. Across the fold the size is the fold's own measure.
    private static func windowSize(fold: DuoFold, proxy: GeometryProxy) -> CGSize {
        let insets = proxy.safeAreaInsets
        switch fold.axis {
        case .vertical:
            return CGSize(width: fold.extent, height: proxy.size.height + insets.top + insets.bottom)
        case .horizontal:
            return CGSize(width: proxy.size.width + insets.leading + insets.trailing, height: fold.extent)
        }
    }
}

private struct MobileArchiveLevelView: View {
    @Environment(MobileAppModel.self) private var model
    let location: BrowserLocation
    let isRoot: Bool

    @State private var items: [BrowserItem] = []
    @State private var loaded = false
    @State private var failure: String?
    @State private var selection = Set<BrowserItemID>()
    @State private var editMode = EditMode.inactive

    private var isEditing: Bool { editMode.isEditing }
    private var selectedItems: [BrowserItem] { items.filter { selection.contains($0.id) } }

    var body: some View {
        List(items, selection: $selection) { item in
            Group {
                if isEditing {
                    // Without its button the row is not combined on its own: VoiceOver reads it
                    // as one element, labeled as outside Edit mode, with its check as a trait (D-123).
                    MobileItemRow(item: item)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(selection.contains(item.id) ? .isSelected : [])
                        // A double tap checks or unchecks the row, as a tap does.
                        .accessibilityAction { toggleSelection(of: item) }
                } else {
                    Button {
                        Task { await model.activate(item) }
                    } label: {
                        MobileItemRow(item: item)
                    }
                }
            }
            .contextMenu { menu(for: item) }
            // The row whose item is on the stage; there is no stage, and no mark, without a fold.
            .listRowBackground(
                model.fold != nil && !isEditing && model.focusedItem?.id == item.id
                    ? Color.accentColor.opacity(0.15) : nil)
        }
        .environment(\.editMode, $editMode)
        .overlay {
            if let failure {
                ContentUnavailableView(failure, systemImage: "exclamationmark.triangle")
            } else if loaded && items.isEmpty {
                ContentUnavailableView("Archive Is Empty", systemImage: "doc.zipper")
            } else if !loaded {
                ProgressView()
            }
        }
        .navigationTitle(model.title(for: location))
        // Stacked halves leave the list half the window's height: its title stays in the bar.
        .navigationBarTitleDisplayMode(isRoot && model.fold?.axis != .horizontal ? .large : .inline)
        // ...and its card starts right under that bar. Nil keeps the list's own margin.
        .contentMargins(.top, model.fold?.axis == .horizontal ? DuoArchiveLayout.stackedListTopMargin : nil, for: .scrollContent)
        .toolbar { toolbar }
        .task(id: model.revision) { await load() }
        .refreshable { await load() }
        .onChange(of: isEditing) { publishSelection() }
        .onChange(of: selection) { publishSelection() }
    }

    private func toggleSelection(of item: BrowserItem) {
        if selection.remove(item.id) == nil { selection.insert(item.id) }
    }

    /// What Edit mode has checked, for the stage.
    private func publishSelection() {
        guard model.currentLocation == location else { return }
        model.editingSelection = isEditing ? selectedItems : nil
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if isRoot && !isEditing {
            ToolbarItem(placement: .topBarLeading) {
                Button(role: .close) { model.close() }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            EditButton()
                .environment(\.editMode, $editMode)
        }
        if isEditing {
            ToolbarItem(placement: .bottomBar) {
                Button("Extract", systemImage: "arrow.up.doc") {
                    let chosen = selectedItems
                    editMode = .inactive
                    selection = []
                    Task { await model.extract(chosen) }
                }
                .disabled(selection.isEmpty)
            }
        } else {
            ToolbarItem(placement: .bottomBar) {
                Menu {
                    if let url = model.archiveURL {
                        Button("Validate", systemImage: "checkmark.seal") { Task { await model.validate([url]) } }
                        Button("Share", systemImage: "square.and.arrow.up") { model.presenter.share([url]) }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                Button { Task { await model.extractAll() } } label: {
                    Label("Extract All", systemImage: "arrow.up.doc").labelStyle(.titleAndIcon)
                }
                .buttonStyle(.glassProminent)
            }
        }
    }

    @ViewBuilder
    private func menu(for item: BrowserItem) -> some View {
        Button("Extract", systemImage: "arrow.up.doc") { Task { await model.extract([item]) } }
        if !item.isContainer {
            Button("Quick Look", systemImage: "eye") { Task { await model.preview(item) } }
            Button("Share", systemImage: "square.and.arrow.up") { Task { await model.share(item) } }
        }
    }

    private func load() async {
        do {
            items = try await model.items(at: location)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
        loaded = true
        if isEditing { publishSelection() }
    }
}

private struct MobileItemRow: View {
    let item: BrowserItem
    @Environment(\.locale) private var locale

    private var symbol: String {
        if item.isContainer { return "folder.fill" }
        if item.isArchive { return "doc.zipper" }
        if let type = item.contentType {
            if type.conforms(to: .image) { return "photo" }
            if type.conforms(to: .movie) || type.conforms(to: .audiovisualContent) { return "film" }
            if type.conforms(to: .pdf) { return "doc.richtext" }
            if type.conforms(to: .text) { return "doc.plaintext" }
        }
        return "doc"
    }

    private var detail: String {
        var parts: [String] = []
        if let date = item.modificationDate { parts.append(item.formattedDate(date, locale: locale)) }
        if !item.isContainer, item.size != nil { parts.append(item.formattedSize(locale: locale)) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            // The kind's symbol and the chevron are decorative: VoiceOver would read their system
            // names (`folder.fill` as “Move”, the chevron as “Forward”; D-123).
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(item.isContainer ? Color.accentColor : Color.secondary)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
            }
            Spacer(minLength: 0)
            if item.encrypted {
                Image(systemName: "lock.fill")
                    .foregroundStyle(Color.secondary)
                    .accessibilityLabel(Text("Encrypted"))
            }
            if item.isContainer || item.isArchive {
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    .accessibilityHidden(true)
            }
        }
        .contentShape(.rect)
    }
}
