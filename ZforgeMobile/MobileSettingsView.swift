import SwiftUI
import UIKit

/// Zforge's Settings on iPhone and iPad: a page of the Zforge button's sheet, pushed from its
/// last row and left with Back (user decision, 2026-12-21), or, given `close`, a sheet of its
/// own with a Close button (the launch scene's root is the system browser, which the app cannot
/// push onto). Changes
/// apply as they are made. Language, Version and Acknowledgments are in Zforge's page of the
/// iOS Settings app (System Options). Design: Documentation/Design/iPhoneMocks/in-app-settings-iphone-mock.html.
struct MobileSettingsView: View {
    @Environment(MobileAppModel.self) private var model
    /// Closes the sheet of its own; nil for the page of the Zforge button's sheet.
    var close: (() -> Void)?

    @State private var openFromOtherApps = MobileSettings.openFromOtherApps
    @State private var extractTo = MobileSettings.extractTo

    var body: some View {
        if let close {
            NavigationStack {
                form.toolbar {
                    // Leading, like the close button of Zforge's other sheets (user decision, 2026-12-21).
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close, action: close)
                    }
                }
            }
        } else {
            form
        }
    }

    private var form: some View {
        Form {
            Section {
                NavigationLink {
                    MobileViewOptionsPage()
                } label: {
                    SettingsTileLabel("View Options", symbol: "eye.fill", color: .blue)
                }
                NavigationLink {
                    MobileCompressionPage()
                } label: {
                    LabeledContent {
                        Text(model.profiles.defaultProfile.name)
                    } label: {
                        SettingsTileLabel("Compression", symbol: "doc.zipper", color: .orange)
                    }
                }
                NavigationLink {
                    MobileAllowedFoldersPage()
                } label: {
                    LabeledContent {
                        Text(verbatim: "\(model.folders.folders.count)")
                    } label: {
                        SettingsTileLabel("Allowed Folders", symbol: "key.fill", color: .teal)
                    }
                }
            }

            Section {
                Picker(selection: $openFromOtherApps) {
                    ForEach(MobileSettings.OpenFromOtherApps.allCases, id: \.self) { choice in
                        Text(verbatim: AppLocalization.string(choice.titleKey)).tag(choice)
                    }
                } label: {
                    EmptyView()
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Archives from Other Apps")
            } footer: {
                Text("When you open an archive in Zforge from Files, Mail or another app, Zforge asks, opens it, or extracts it into a folder named after it, next to it.")
            }

            Section {
                Picker(selection: $extractTo) {
                    ForEach(MobileSettings.ExtractTo.allCases, id: \.self) { choice in
                        Text(verbatim: AppLocalization.string(choice.titleKey)).tag(choice)
                    }
                } label: {
                    EmptyView()
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Extract To")
            } footer: {
                Text("Extract Here writes next to the archive. Ask Each Time opens the folder picker for every extraction.")
            }

            Section {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: {
                    LabeledContent {
                        Image(systemName: "arrow.up.forward")
                            .foregroundStyle(.tertiary)
                    } label: {
                        Text("System Options")
                    }
                }
            } footer: {
                Text("Language, Version and Acknowledgments are in Zforge’s page of the Settings app.")
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        // The form's color behind it too, so no white of the container shows at its edges.
        .containerBackground(Color(uiColor: .systemGroupedBackground), for: .navigation)
        .onChange(of: openFromOtherApps) { _, value in MobileSettings.openFromOtherApps = value }
        .onChange(of: extractTo) { _, value in MobileSettings.extractTo = value }
    }
}

/// A settings row with a colored symbol tile, as in the iOS Settings app.
private struct SettingsTileLabel: View {
    let title: LocalizedStringKey
    let symbol: String
    let color: Color

    init(_ title: LocalizedStringKey, symbol: String, color: Color) {
        self.title = title
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 29, height: 29)
                .background(color.gradient, in: .rect(cornerRadius: 7))
        }
    }
}

// MARK: - View Options

private struct MobileViewOptionsPage: View {
    @Environment(MobileAppModel.self) private var model
    @State private var showHidden = MobileSettings.showHiddenFiles

    var body: some View {
        Form {
            Section {
                Toggle("Show hidden files", isOn: $showHidden)
            } footer: {
                Text("These options apply inside archives. Outside archives, the browser is the system’s and keeps its own view options.")
            }
        }
        .navigationTitle("View Options")
        .onChange(of: showHidden) { _, value in
            MobileSettings.showHiddenFiles = value
            model.settingsChanged()
        }
    }
}

// MARK: - Compression

private struct MobileCompressionPage: View {
    @Environment(MobileAppModel.self) private var model
    @State private var editing: UUID?
    @State private var pendingDeletion: CompressionProfile?

    var body: some View {
        @Bindable var profiles = model.profiles
        Form {
            Section {
                Picker("Default compression profile", selection: $profiles.defaultID) {
                    ForEach(profiles.profiles) { profile in
                        Text(verbatim: profile.name).tag(profile.id)
                    }
                }
            }
            Section {
                ForEach(profiles.profiles) { profile in
                    // A destination link: a value link for UUID would compete with the
                    // `navigationDestination(item:)` that Add Profile uses, and not open.
                    NavigationLink {
                        MobileProfileEditorPage(id: profile.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: profile.name)
                            Text(verbatim: profile.options.summary(locale: AppLocalization.currentLocale))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        if profiles.canDelete {
                            Button("Delete Profile", role: .destructive) { pendingDeletion = profile }
                        }
                    }
                }
                Button("Add Profile", systemImage: "plus") {
                    editing = profiles.add()
                }
            } header: {
                Text("Profiles")
            } footer: {
                Text("Profiles used to create archives.")
            }
        }
        .navigationTitle("Compression")
        .navigationDestination(item: $editing) { id in
            MobileProfileEditorPage(id: id)
        }
        .confirmationDialog(
            pendingDeletion.map { AppLocalization.string("Delete “\($0.name)”?") } ?? "",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { profile in
            Button("Delete Profile", role: .destructive) { profiles.delete(profile.id) }
        } message: { _ in
            Text("Archives created with this profile are not affected.")
        }
    }
}

private struct MobileProfileEditorPage: View {
    @Environment(MobileAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: UUID

    @State private var name = ""
    @State private var options = CompressionOptions()
    @State private var loaded = false
    @State private var confirmDeletion = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        Form {
            Section {
                LabeledContent("Profile name") {
                    TextField("Profile name", text: $name)
                        .multilineTextAlignment(.trailing)
                        .focused($nameFocused)
                        .onSubmit(restoreUnsavedName)
                }
            } footer: {
                if loaded && !model.profiles.isNameAvailable(name, for: id) {
                    Text("Another profile already has this name.")
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("mobile-profile-name-taken")
                }
            }
            MobileCompressionFields(options: $options)
            Section {
                Button("Duplicate Profile") {
                    model.profiles.duplicate(id)
                    dismiss()
                }
                if model.profiles.canDelete {
                    Button("Delete Profile", role: .destructive) { confirmDeletion = true }
                }
            }
        }
        .navigationTitle(model.profiles.profile(id)?.name ?? name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded, let profile = model.profiles.profile(id) else { return }
            name = profile.name
            options = profile.options
            loaded = true
        }
        .onChange(of: name) { _, value in
            guard loaded else { return }
            model.profiles.update(id, name: value)
            // The field's last edit can arrive after it lost focus.
            if !nameFocused { restoreUnsavedName() }
        }
        .onChange(of: nameFocused) { _, focused in if !focused { restoreUnsavedName() } }
        .onChange(of: options) { _, value in if loaded { model.profiles.update(id, options: value) } }
        .confirmationDialog(
            AppLocalization.string("Delete “\(name)”?"),
            isPresented: $confirmDeletion,
            titleVisibility: .visible
        ) {
            Button("Delete Profile", role: .destructive) {
                model.profiles.delete(id)
                dismiss()
            }
        } message: {
            Text("Archives created with this profile are not affected.")
        }
    }

    /// An emptied name, or one another profile already has, is never saved; once editing ends
    /// the field shows the saved name again (as on the Mac).
    private func restoreUnsavedName() {
        guard loaded,
              name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !model.profiles.isNameAvailable(name, for: id),
              let saved = model.profiles.profile(id)?.name else { return }
        name = saved
    }
}

/// The options of a compression profile, as the Mac's profile editor shows them: rows appear
/// with the format and method that support them (`CompressionOptions`'s rules).
struct MobileCompressionFields: View {
    @Binding var options: CompressionOptions

    private var locale: Locale { AppLocalization.currentLocale }
    private var normalized: CompressionOptions { MobileCompressionProfiles.fitted(options) }
    private static let customVolume: UInt64 = 1

    var body: some View {
        let current = normalized
        Section {
            Picker("Archive format", selection: field(\.format)) {
                ForEach(ArchiveCompressionFormat.allCases) { format in
                    Text(verbatim: format.title(locale: locale)).tag(format)
                }
            }
            if current.supportsLevel {
                Picker("Compression level", selection: field(\.level)) {
                    ForEach(CompressionOptions.levelChoices, id: \.self) { level in
                        Text(verbatim: AppLocalization.string(CompressionOptions.levelTitleKey(level))).tag(level)
                    }
                }
            }
            if current.availableMethods.count > 1 {
                Picker("Compression method", selection: field(\.method)) {
                    ForEach(current.availableMethods) { method in
                        Text(verbatim: AppLocalization.string(method.titleKey)).tag(method)
                    }
                }
            }
            if current.supportsDictionary {
                Picker("Dictionary size", selection: field(\.dictionaryMB)) {
                    Text("Automatic").tag(Int?.none)
                    ForEach(allowedDictionaries(current), id: \.self) { size in
                        Text("\(size) MB").tag(Int?.some(size))
                    }
                }
            }
            if current.supportsFastBytes {
                Picker("Fast bytes", selection: field(\.fastBytes)) {
                    Text("Automatic").tag(Int?.none)
                    ForEach(CompressionOptions.fastBytesChoices, id: \.self) { count in
                        Text(verbatim: "\(count)").tag(Int?.some(count))
                    }
                }
            }
            if current.format == .sevenZip {
                Toggle("Solid archive", isOn: field(\.solid))
            }
        } footer: {
            if current.supportsDictionary || current.supportsThreads {
                memoryFooter(current)
            }
        }
        if current.supportsVolumes {
            Section {
                Picker("Split into volumes", selection: volumeChoice) {
                    Text("Don’t split").tag(UInt64?.none)
                    ForEach(CompressionOptions.volumeSizeChoices, id: \.self) { size in
                        Text(verbatim: volumeTitle(size)).tag(UInt64?.some(size))
                    }
                    Text("Custom Size").tag(UInt64?.some(Self.customVolume))
                }
                if let size = current.volumeSize, !CompressionOptions.volumeSizeChoices.contains(size) {
                    LabeledContent("Volume size in MB") {
                        TextField("Volume size in MB", value: customMegabytes, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
        }
        if current.supportsPassword {
            Section {
                Toggle("Protect with password", isOn: field(\.requiresPassword))
                if current.requiresPassword && current.format == .sevenZip {
                    Toggle("Encrypt file names", isOn: field(\.encryptFileNames))
                }
                if current.requiresPassword && current.format == .zip {
                    Picker("ZIP encryption", selection: field(\.zipEncryption)) {
                        ForEach(ZIPEncryption.allCases) { encryption in
                            Text(verbatim: AppLocalization.string(encryption.titleKey)).tag(encryption)
                        }
                    }
                }
            } footer: {
                if current.requiresPassword && current.format == .zip && current.zipEncryption == .zipCrypto {
                    Text("ZipCrypto offers weaker protection than AES-256.")
                }
            }
        }
    }

    /// The dictionaries this device can compress with (one thread within the memory budget).
    private func allowedDictionaries(_ current: CompressionOptions) -> [Int] {
        let budget = MobileCompressionMemory.budget()
        return CompressionOptions.dictionaryChoices.filter {
            MobileCompressionMemory.allows(dictionaryMB: $0, in: current, budget: budget)
        }
    }

    /// What Compress will use: 7-Zip's memory estimate for the options as they are fitted to
    /// this device, and a note when fitting them took threads or dictionary away.
    private func memoryFooter(_ current: CompressionOptions) -> some View {
        let used = MobileCompressionMemory.fitting(current)
        let reduced = (used.threads ?? MobileCompressionMemory.maximumThreads) < MobileCompressionMemory.maximumThreads
            || MobileCompressionMemory.dictionary(of: used) < MobileCompressionMemory.dictionary(of: current)
        let size = AppLocalization.byteCount(Int64(MobileCompressionMemory.estimate(used)), locale: locale)
        var text = AppLocalization.string("Compressing uses up to \(size) of memory.")
        if reduced {
            text += " " + AppLocalization.string("Zforge uses fewer threads or a smaller dictionary to stay within the memory available on this device.")
        }
        return Text(verbatim: text)
    }

    /// A binding to one option that saves the whole set normalized, as the Mac does.
    private func field<Value>(_ path: WritableKeyPath<CompressionOptions, Value>) -> Binding<Value> {
        Binding(
            get: { normalized[keyPath: path] },
            set: { value in
                var changed = options
                changed[keyPath: path] = value
                options = MobileCompressionProfiles.fitted(changed)
            })
    }

    private var volumeChoice: Binding<UInt64?> {
        Binding(
            get: {
                guard let size = normalized.volumeSize else { return nil }
                return CompressionOptions.volumeSizeChoices.contains(size) ? size : Self.customVolume
            },
            set: { choice in
                var changed = options
                if choice == Self.customVolume {
                    changed.volumeSize = normalized.volumeSize.flatMap { CompressionOptions.volumeSizeChoices.contains($0) ? nil : $0 }
                        ?? 50 * CompressionOptions.minimumVolumeSize
                } else {
                    changed.volumeSize = choice
                }
                options = MobileCompressionProfiles.fitted(changed)
            })
    }

    private var customMegabytes: Binding<Int> {
        Binding(
            get: { Int((normalized.volumeSize ?? 0) / CompressionOptions.minimumVolumeSize) },
            set: { megabytes in
                var changed = options
                changed.volumeSize = UInt64(max(1, megabytes)) * CompressionOptions.minimumVolumeSize
                options = MobileCompressionProfiles.fitted(changed)
            })
    }

    private func volumeTitle(_ size: UInt64) -> String {
        let bytes = AppLocalization.byteCount(Int64(size), locale: locale)
        return CompressionOptions.volumeMedium(size).map { "\(bytes) – \($0)" } ?? bytes
    }
}

// MARK: - Allowed Folders

private struct MobileAllowedFoldersPage: View {
    @Environment(MobileAppModel.self) private var model
    @State private var confirmForget = false

    var body: some View {
        let access = model.folders
        Form {
            Section {
                if access.folders.isEmpty {
                    Text("No folders allowed")
                        .foregroundStyle(.secondary)
                }
                ForEach(access.folders) { folder in
                    Label {
                        Text(verbatim: Self.displayName(folder.url))
                    } icon: {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .onDelete { offsets in
                    for id in offsets.map({ access.folders[$0].id }) { access.remove(id) }
                }
            } footer: {
                Text("Zforge asks once for each folder it writes into. Remove a folder to revoke it; Zforge asks again the next time it writes there.")
            }
            Section {
                Button("Forget All Allowed Folders", role: .destructive) { confirmForget = true }
                    .disabled(access.folders.isEmpty)
            }
        }
        .navigationTitle("Allowed Folders")
        .toolbar {
            if !access.folders.isEmpty { EditButton() }
        }
        .confirmationDialog(
            AppLocalization.string("Forget All Allowed Folders?"),
            isPresented: $confirmForget,
            titleVisibility: .visible
        ) {
            Button("Forget All", role: .destructive) { access.forgetAll() }
        } message: {
            Text("Zforge will ask again before it writes into these folders.")
        }
    }

    /// The root of On My iPhone/iPad is a folder named “File Provider Storage”; it takes the
    /// name Files gives it. iOS names other apps' folders only “Documents”.
    static func displayName(_ url: URL) -> String {
        guard url.lastPathComponent == "File Provider Storage" else { return url.lastPathComponent }
        return UIDevice.current.userInterfaceIdiom == .pad
            ? AppLocalization.string("On My iPad") : AppLocalization.string("On My iPhone")
    }
}
