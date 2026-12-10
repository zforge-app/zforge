import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The root of Browse: the app's own folder and the folders the user added (ZF-100).
struct MobileLocationsView: View {
    @Environment(MobileAppModel.self) private var model

    private var deviceFolderTitle: String {
        UIDevice.current.userInterfaceIdiom == .pad ? String(localized: "On My iPad") : String(localized: "On My iPhone")
    }

    var body: some View {
        @Bindable var model = model
        List {
            Section("Locations") {
                Button {
                    model.showFolder(model.locations.deviceFolder, title: deviceFolderTitle)
                } label: {
                    MobileLocationLabel(title: deviceFolderTitle, systemImage: UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone")
                }
                ForEach(model.locations.locations) { location in
                    Button {
                        if let url = location.url { model.showFolder(url, title: location.name) }
                    } label: {
                        MobileLocationLabel(title: location.name, systemImage: location.url == nil ? "externaldrive.badge.xmark" : "folder")
                    }
                    .disabled(location.url == nil)
                    .swipeActions {
                        Button("Remove", role: .destructive) { model.locations.remove(location.id) }
                    }
                    .contextMenu {
                        Button("Remove from Sidebar", systemImage: "minus.circle", role: .destructive) {
                            model.locations.remove(location.id)
                        }
                    }
                }
                Button {
                    model.isPickingLocation = true
                } label: {
                    Label("Add Location…", systemImage: "plus")
                }
            }
        }
        .navigationTitle("Browse")
        .refreshable { model.locations.resolveAll() }
        .fileImporter(isPresented: $model.isPickingLocation, allowedContentTypes: [.folder]) { result in
            if case let .success(url) = result { model.locations.add(url) }
        }
    }
}

/// A folder or a level of an archive, as a list (ZF-101; the other view modes are pending).
struct MobileItemListView: View {
    @Environment(MobileAppModel.self) private var model
    let location: BrowserLocation

    @State private var items: [BrowserItem] = []
    @State private var loaded = false
    @State private var failure: String?
    @State private var pendingDeletion: BrowserItem?

    private var isInsideArchive: Bool { location.archiveAddress != nil }

    var body: some View {
        List(items) { item in
            Button {
                Task { await model.activate(item) }
            } label: {
                MobileItemRow(item: item)
            }
            .contextMenu { menu(for: item) }
            .swipeActions(edge: .trailing) {
                if !isInsideArchive {
                    Button("Delete", role: .destructive) { pendingDeletion = item }
                }
            }
        }
        .overlay {
            if let failure {
                ContentUnavailableView(failure, systemImage: "exclamationmark.triangle")
            } else if loaded && items.isEmpty {
                ContentUnavailableView(
                    isInsideArchive ? "Archive Is Empty" : "Folder Is Empty",
                    systemImage: isInsideArchive ? "doc.zipper" : "folder")
            } else if !loaded {
                ProgressView()
            }
        }
        .navigationTitle(model.title(for: location))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.revision) { await load() }
        .refreshable { await load() }
        .confirmationDialog(
            pendingDeletion.map { String(localized: "Delete “\($0.name)”?") } ?? "",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { item in
            Button("Delete", role: .destructive) { model.delete(item) }
        }
    }

    @ViewBuilder
    private func menu(for item: BrowserItem) -> some View {
        if let address = location.archiveAddress {
            Button("Extract", systemImage: "arrow.up.doc") { model.extract([item], from: address) }
            if !item.isContainer {
                Button("Quick Look", systemImage: "eye") { Task { await model.preview(item) } }
                Button("Share", systemImage: "square.and.arrow.up") { Task { await model.share(item) } }
            }
        } else {
            if item.isArchive {
                Button("Open", systemImage: "doc.zipper") { Task { await model.openArchive(item) } }
                Button("Extract Here", systemImage: "arrow.up.doc") { model.extractHere(item) }
                Button("Validate", systemImage: "checkmark.seal") { model.validate(item) }
            }
            Button("Compress", systemImage: "archivebox") { model.compress([item]) }
            if !item.isContainer {
                Button("Share", systemImage: "square.and.arrow.up") { Task { await model.share(item) } }
            }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) { pendingDeletion = item }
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

/// Archives opened in Zforge (ZF-100).
struct MobileRecentsView: View {
    @Environment(MobileAppModel.self) private var model

    var body: some View {
        List(model.recents.entries) { entry in
            Button {
                if let url = entry.url { Task { await model.openRecent(url) } }
            } label: {
                MobileLocationLabel(title: entry.name, systemImage: "doc.zipper")
            }
            .disabled(entry.url == nil)
            .swipeActions {
                Button("Remove", role: .destructive) { model.recents.remove(entry.id) }
            }
        }
        .overlay {
            if model.recents.entries.isEmpty {
                ContentUnavailableView("No Recents", systemImage: "clock")
            }
        }
        .navigationTitle("Recents")
    }
}

/// A sidebar-style row: the symbol in the accent color, the title in the label color.
private struct MobileLocationLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        Label {
            Text(title).foregroundStyle(Color.primary)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(Color.accentColor)
        }
    }
}
