import QuickLook
import SwiftUI
import UIKit

/// Recents and Browse. The adaptable tab view is a tab bar on iPhone and in compact iPad
/// windows, and a sidebar in regular iPad windows, as the mockups ask (ZF-101, ZF-104).
struct MobileRootView: View {
    @Environment(MobileAppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            Tab("Recents", systemImage: "clock", value: MobileTab.recents) {
                NavigationStack { MobileRecentsView() }
            }
            Tab("Browse", systemImage: "folder", value: MobileTab.browse) {
                NavigationStack(path: $model.browsePath) {
                    MobileLocationsView()
                        .navigationDestination(for: BrowserLocation.self) { location in
                            MobileItemListView(location: location)
                        }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .modifier(MobilePromptsModifier())
    }
}

/// Password, conflict, message, progress, Quick Look and Share, presented over every tab.
private struct MobilePromptsModifier: ViewModifier {
    @Environment(MobileAppModel.self) private var model
    @State private var password = ""

    func body(content: Content) -> some View {
        @Bindable var model = model
        content
            .alert(
                Text("Encrypted Archive"),
                isPresented: Binding(get: { model.passwordPrompt != nil }, set: { if !$0 { model.answerPassword(nil) } }),
                presenting: model.passwordPrompt
            ) { _ in
                SecureField(String(localized: "Archive Password"), text: $password)
                Button("Unlock") {
                    let typed = password
                    password = ""
                    model.answerPassword(typed)
                }
                Button("Cancel", role: .cancel) {
                    password = ""
                    model.answerPassword(nil)
                }
            } message: { prompt in
                if prompt.isRetry {
                    Text("Incorrect password. Try again.")
                } else {
                    Text(prompt.archiveName)
                }
            }
            .alert(
                Text("Replace existing item?"),
                isPresented: Binding(get: { model.conflictPrompt != nil }, set: { if !$0 { model.answerConflict(.cancel) } }),
                presenting: model.conflictPrompt
            ) { _ in
                Button("Replace", role: .destructive) { model.answerConflict(.replace(applyToAll: false)) }
                Button("Keep") { model.answerConflict(.keep(applyToAll: false)) }
                Button("Cancel", role: .cancel) { model.answerConflict(.cancel) }
            } message: { prompt in
                Text(prompt.conflict.path)
            }
            .alert(
                model.message?.title ?? "",
                isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } }),
                presenting: model.message
            ) { _ in
                Button("OK") { model.message = nil }
            } message: { message in
                if let detail = message.detail { Text(detail) }
            }
            .quickLookPreview($model.previewURL)
            .sheet(isPresented: Binding(get: { !model.shareURLs.isEmpty }, set: { if !$0 { model.shareURLs = [] } })) {
                MobileShareSheet(items: model.shareURLs)
                    .presentationDetents([.medium, .large])
            }
            .overlay {
                if let operation = model.operation {
                    MobileProgressView(operation: operation) { model.cancelOperation() }
                }
            }
    }
}

private struct MobileProgressView: View {
    let operation: MobileOperation
    let cancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.2).ignoresSafeArea()
            VStack(spacing: 14) {
                Text(operation.title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                if let fraction = operation.fraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView()
                }
                Button("Cancel", role: .cancel, action: cancel)
                    .buttonStyle(.bordered)
            }
            .padding(24)
            .frame(maxWidth: 340)
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
            .padding(32)
        }
        .transition(.opacity)
    }
}

private struct MobileShareSheet: UIViewControllerRepresentable {
    let items: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
