import SwiftUI
import WebKit
import WidgetKit

struct MiniportRunner: View {
    let library: MiniportLibrary
    let id: String
    let content: MPContent
    @State private var permissions = false
    @State private var webFailure: String?
    @State private var webAttempt = 0
    @Environment(\.dismiss) private var dismiss

    private var app: MPSavedApp? { library.apps.first { $0.id == id } }

    var body: some View {
        Group {
            if let app {
                switch content.format {
                case .native:
                    PocketTallyModule(count: app.state["count"] ?? 0) { count in
                        library.update(id, state: ["count": count], snapshot: MPWidget(
                            title: content.name, subtitle: "Every little thing counts", value: String(count), unit: "count"))
                    }
                case .web:
                    if let publisher = library.catalog.first(where: { $0.id == id }) {
                        MiniportWebApp(content: content, publisher: publisher, networkAllowed: app.networkAllowed,
                                       widgetAllowed: app.widgetAllowed, snapshot: { widget in
                            guard library.apps.first(where: { $0.id == id })?.widgetAllowed == true else { return }
                            library.update(id, snapshot: widget)
                        }, failed: { webFailure = $0 })
                        .id("\(id)-\(app.networkAllowed)-\(webAttempt)")
                        .overlay {
                            if let webFailure {
                                ContentUnavailableView {
                                    Label("Could not open app", systemImage: "exclamationmark.triangle")
                                } description: {
                                    Text(webFailure)
                                } actions: {
                                    Button("Retry") { self.webFailure = nil; webAttempt += 1 }
                                }
                                .background(Color(.systemBackground))
                            }
                        }
                        .onChange(of: app.networkAllowed) { _, _ in webFailure = nil }
                    }
                case .crepus:
                    if let ir = try? JSONDecoder().decode(ViewIr.self, from: Data(content.document.utf8)) {
                        ScrollView {
                            Text("Crepus reference preview. App logic is not connected in this renderer.")
                                .font(.footnote).foregroundStyle(.secondary).padding()
                            ViewIrRootView(ir: ir)
                        }
                    }
                }
            }
        }
        .navigationTitle(content.name).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("App settings", systemImage: "ellipsis.circle") { permissions = true }
                    .accessibilityIdentifier("appSettings")
            }
        }
        .sheet(isPresented: $permissions) {
            NavigationStack {
                Form {
                    Section("Permissions for \(content.name)") {
                        Toggle("Share with widgets", isOn: Binding(
                            get: { app?.widgetAllowed == true },
                            set: { library.setPermission(id, widgets: $0) }))
                            .accessibilityIdentifier("widgetPermission")
                        if !(content.networkOrigins ?? []).isEmpty {
                            Toggle("Allow HTTPS data connections", isOn: Binding(
                                get: { app?.networkAllowed == true },
                                set: { library.setPermission(id, network: $0) }))
                                .accessibilityIdentifier("networkPermission")
                            ForEach(content.networkOrigins ?? [], id: \.self) { Text($0).font(.footnote).textSelection(.enabled) }
                        }
                        Text("These permissions apply only to this app. Camera, microphone, location, and other device APIs are not exposed to web content.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Section {
                        NavigationLink("Configure widgets") { MiniportWidgetGallery(library: library, initialID: id) }
                        LabeledContent("Version", value: String(content.release))
                        Text("Saved for offline use. Opening a saved app never needs a new download.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Section {
                        Button("Remove from library", role: .destructive) {
                            library.remove(id)
                            if !library.apps.contains(where: { $0.id == id }) { permissions = false; dismiss() }
                        }
                    } footer: { Text("Revoking widget sharing removes its shared data and requests a refresh. iOS may retain an earlier rendered widget until it refreshes.") }
                }
                .navigationTitle("App settings").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { permissions = false } } }
            }
        }
    }
}

/// This Swift code is linked into the host, not supplied by the downloaded package.
private struct PocketTallyModule: View {
    let count: Int
    let changed: (Int) -> Void

    var body: some View {
        List {
            Section {
                Text("Make the little things count.").font(.title2.weight(.semibold))
                Text(String(count)).font(.largeTitle.bold()).monospacedDigit()
                    .accessibilityIdentifier("tallyCount")
                HStack {
                    Button("Decrease", systemImage: "minus") { if count > Int.min { changed(count - 1) } }
                    Spacer()
                    Button("Increase", systemImage: "plus") { if count < Int.max { changed(count + 1) } }
                }.buttonStyle(.bordered).padding(.vertical, 8)
            } footer: { Text("This counter stays separate from your other apps.") }
            Section { Button("Reset count", role: .destructive) { changed(0) } }
        }
    }
}

private struct MiniportWebApp: UIViewRepresentable {
    let content: MPContent
    let publisher: MPCatalogEntry
    let networkAllowed: Bool
    let widgetAllowed: Bool
    let snapshot: (MPWidget) -> Void
    let failed: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier: MPContentVerifier.dataStoreID(appID: content.id, publicKey: publisher.publicKey))
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = .systemBackground
        do {
            let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Miniport/Web/\(MPContentVerifier.dataStoreID(appID: content.id, publicKey: publisher.publicKey))")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = directory.appendingPathComponent("index.html")
            try Data(MPContentVerifier.webDocument(content, networkAllowed: networkAllowed).utf8)
                .write(to: file, options: [.atomic, .completeFileProtection])
            web.loadFileURL(file, allowingReadAccessTo: file)
            context.coordinator.start(web)
        } catch { context.coordinator.fail(error.localizedDescription) }
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) { context.coordinator.parent = self }
    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        coordinator.active = false
        coordinator.poll?.cancel()
        web.navigationDelegate = nil
        web.uiDelegate = nil
        web.stopLoading()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: MiniportWebApp
        var poll: Task<Void, Never>?
        var active = true
        init(_ parent: MiniportWebApp) { self.parent = parent }

        @MainActor func fail(_ message: String) {
            poll?.cancel()
            Task { @MainActor [weak self] in
                guard let self, self.active else { return }
                self.parent.failed(message)
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { fail(error.localizedDescription) }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { fail(error.localizedDescription) }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            fail("The app's web process stopped. Retry to reopen its saved content.")
        }

        @MainActor func start(_ web: WKWebView) {
            poll = Task { [weak self, weak web] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled, let self, let web else { return }
                    guard self.parent.widgetAllowed else { continue }
                    do {
                        if let data = try await web.evaluateJavaScript("JSON.stringify(window.miniportWidget || null)") as? String,
                           data.utf8.count < 2048,
                           let object = try JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: String],
                           let value = object["value"], value.count <= 80 {
                            self.parent.snapshot(MPWidget(title: self.parent.content.name,
                                subtitle: String((object["subtitle"] ?? "").prefix(160)), value: value,
                                unit: String((object["unit"] ?? "").prefix(40))))
                        }
                    } catch { /* A page can be loading or have no widget data. */ }
                }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            // Content cannot navigate to another site's privileges or another app's local files.
            let sameFile = navigationAction.request.url?.deletingPathExtension() == webView.url?.deletingPathExtension()
            let initialFile = navigationAction.navigationType == .other && webView.url == nil && navigationAction.request.url?.isFileURL == true
            decisionHandler(sameFile || initialFile ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                     initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                     decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.deny) }

        func webView(_ webView: WKWebView, requestDeviceOrientationAndMotionPermissionFor origin: WKSecurityOrigin,
                     initiatedByFrame frame: WKFrameInfo, decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.deny) }
    }
}

private struct MiniportWidgetGallery: View {
    let library: MiniportLibrary
    let initialID: String
    @State private var appID = ""
    @State private var style = WidgetStyle.paper

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Add Miniport to your Home Screen or Lock Screen, then edit the widget to choose its app and style.")
                    .foregroundStyle(.secondary)
                Picker("App", selection: $appID) {
                    Text("Choose an allowed app").tag("")
                    ForEach(library.apps.filter(\.widgetAllowed)) { app in
                        Text((try? library.content(app).name) ?? app.id).tag(app.id)
                    }
                }.accessibilityIdentifier("widgetApp")
                Picker("Style", selection: $style) {
                    Text("Paper").tag(WidgetStyle.paper)
                    Text("Midnight").tag(WidgetStyle.midnight)
                    Text("App color").tag(WidgetStyle.appColor)
                }.pickerStyle(.segmented)
                face(.systemSmall, "Small", 160, 160)
                face(.systemMedium, "Medium", 320, 158)
                face(.systemLarge, "Large", 320, 320)
                face(.accessoryRectangular, "Lock Screen rectangular", 190, 84)
            }.padding()
        }
        .navigationTitle("Widgets").navigationBarTitleDisplayMode(.inline)
        .onAppear { appID = library.apps.first(where: { $0.id == initialID && $0.widgetAllowed })?.id ?? "" }
    }

    private func face(_ family: WidgetFamily, _ name: String, _ width: CGFloat, _ height: CGFloat) -> some View {
        let view = MiniportWidgetFace(record: WidgetData.load().first { $0.id == appID }, style: style, family: family)
        return VStack(alignment: .leading, spacing: 8) {
            Text(name).font(.headline)
            view.padding(16).frame(maxWidth: width, minHeight: height, maxHeight: height)
                .background(view.background).clipShape(RoundedRectangle(cornerRadius: 20))
        }
    }
}
