import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Zforge's own screen for an open archive: its levels, nested archives, previews and
/// extraction (ZF-101).
struct MobileArchiveView: View {
    @Environment(MobileAppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if let root = model.rootLocation {
            NavigationStack(path: $model.path) {
                MobileArchiveLevelView(location: root, isRoot: true)
                    .navigationDestination(for: BrowserLocation.self) { location in
                        MobileArchiveLevelView(location: location, isRoot: false)
                    }
            }
        } else {
            Color(uiColor: .systemBackground)
                .ignoresSafeArea()
                .overlay { if model.isOpening { ProgressView() } }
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
                    MobileItemRow(item: item)
                } else {
                    Button {
                        Task { await model.activate(item) }
                    } label: {
                        MobileItemRow(item: item)
                    }
                }
            }
            .contextMenu { menu(for: item) }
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
        .navigationBarTitleDisplayMode(isRoot ? .large : .inline)
        .toolbar { toolbar }
        .task(id: model.revision) { await load() }
        .refreshable { await load() }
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
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(item.isContainer ? Color.accentColor : Color.secondary)
                .frame(width: 32)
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
            }
        }
        .contentShape(.rect)
    }
}
