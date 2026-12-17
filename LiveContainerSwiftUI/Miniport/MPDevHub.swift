import SwiftUI

@available(iOS 17.0, *)
struct MPDevHub: View {
    @EnvironmentObject private var sharedModel: SharedModel
    @Environment(\.openURL) private var openURL
    @StateObject private var library = MPDevLibrary()
    @StateObject private var discovery = MPDiscovery()
    @AppStorage("MPRegistry") private var registry = ""
    @AppStorage("MPAllowLocalHTTP") private var allowLocalHTTP = false
    @State private var input = ""
    private struct ResolvedProject: Equatable {
        let manifest: MPManifest
        let source: URL
    }
    @State private var resolved: ResolvedProject?
    @State private var resolutionTask: Task<Void, Never>?
    @State private var resolutionID = UUID()
    @State private var resolving = false
    @State private var preview: URL?
    @State private var showPreview = false
    @State private var showWidgets = false
    @FocusState private var sourceFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in
                List {
                    Section {
                        Text("Build here. Run there.").font(.title2.weight(.semibold))
                        Text("Connect your projects to a native iPhone workspace.").foregroundStyle(
                            .secondary)
                        TextField("Code, github:owner/repo, or manifest URL", text: $input)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .keyboardType(.URL)
                            .focused($sourceFocused)
                            .accessibilityIdentifier("projectSource")
                        Button(resolving ? "Resolving…" : "Find project") { resolve() }
                            .disabled(
                                resolving
                                    || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            )
                            .accessibilityIdentifier("resolveProject")
                    }.id("source")
                    if let result = resolved {
                        let manifest = result.manifest
                        Section("Review project") {
                            Label(manifest.name, systemImage: "shippingbox").font(.headline)
                            Text("Runtime: \(manifest.runtime.rawValue)")
                            Text(result.source.absoluteString).font(.caption).textSelection(.enabled)
                            if let artifact = manifest.artifact {
                                Text(artifact.absoluteString).font(.caption).textSelection(.enabled)
                            }
                            if let url = manifest.devURL {
                                Text(url.absoluteString).font(.caption).textSelection(.enabled)
                            }
                            Text(
                                "Only add projects and IPAs you trust. Native guests share Miniport's permissions and can access other guest data."
                            )
                            .font(.footnote).foregroundStyle(.secondary)
                            Button("Save project") {
                                sourceFocused = false
                                library.save(manifest, source: result.source.absoluteString)
                                input = ""
                                resolved = nil
                            }
                            .accessibilityIdentifier("saveProject")
                        }
                    }
                    Section("Projects") {
                        if library.projects.isEmpty {
                            Text("Your saved projects will appear here. IPAs live in the Apps tab.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(library.projects) { project in
                            DisclosureGroup {
                                projectActions(project)
                            } label: {
                                Label {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(project.manifest.name).font(.headline)
                                        Text(project.manifest.runtime.rawValue.capitalized).font(
                                            .caption
                                        ).foregroundStyle(.secondary)
                                    }
                                } icon: {
                                    Image(systemName: "shippingbox")
                                }
                                .accessibilityIdentifier("project-\(project.id)")
                            }
                        }
                    }
                    Section("Development servers") {
                        Toggle("Allow local HTTP development", isOn: $allowLocalHTTP)
                            .accessibilityIdentifier("allowLocalHTTP")
                        Button("Find on local network") { discovery.start() }.disabled(
                            !allowLocalHTTP)
                        Text(discovery.status).font(.footnote).foregroundStyle(.secondary)
                        ForEach(discovery.servers) { server in
                            Button(server.name) {
                                input = server.url.absoluteString
                                resolve()
                            }
                        }
                        Text(
                            "Advertise _miniport._tcp or _crepus._tcp with a manifest path. For remote access, paste an HTTPS tunnel URL. Expo URLs need an installed Expo Go or compatible development-build IPA."
                        )
                        .font(.footnote).foregroundStyle(.secondary)
                    }
                    Section("Code registry") {
                        TextField("https://your-storage.example/apps", text: $registry)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .keyboardType(.URL)
                            .accessibilityIdentifier("registryURL")
                        Text(
                            "A code fetches {registry}/{code}.json. A GitHub source fetches miniport.json from its ref. Nothing installs until you choose it."
                        )
                        .font(.footnote).foregroundStyle(.secondary)
                    }
                    Section {
                        Button("Configure widgets") { showWidgets = true }
                        Text(
                            "Swift and native Crepus apps must first be built into an iPhone IPA on a Mac. Miniport does not compile repositories on your phone."
                        )
                        .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .onChange(of: resolved) { _, manifest in
                    if manifest != nil { withAnimation { scroll.scrollTo("source", anchor: .top) } }
                }
            }
            .navigationTitle("Miniport")
            .navigationDestination(isPresented: $showPreview) {
                if let preview { MPCrepusPreview(url: preview, autoRefresh: true) }
            }
            .navigationDestination(isPresented: $showWidgets) { MPWidgetGallery(library: library) }
            .alert(
                "Miniport",
                isPresented: Binding(
                    get: { library.error != nil }, set: { if !$0 { library.error = nil } })
            ) {
                Button("OK") { library.error = nil }
            } message: {
                Text(library.error ?? "")
            }
            .onDisappear { discovery.stop() }
            .onChange(of: allowLocalHTTP) { _, allowed in
                resolutionTask?.cancel()
                resolutionID = UUID()
                resolving = false
                resolved = nil
                if !allowed {
                    discovery.stop()
                    showPreview = false
                }
            }
            .task { handleDeepLink(sharedModel.deepLink) }
            .onChange(of: sharedModel.deepLink) { _, url in handleDeepLink(url) }
        }
    }

    @ViewBuilder
    private func projectActions(_ project: MPProject) -> some View {
        let manifest = project.manifest
        if let url = manifest.devURL, manifest.runtime.rawValue == "crepus" {
            Button("Open native Crepus preview") { openPreview(url) }
                .accessibilityIdentifier("preview-\(project.id)")
        }
        if let url = manifest.devURL, manifest.runtime.rawValue == "expo" {
            Button("Open in Expo runtime") { launch(manifest, devURL: url) }
        }
        if let url = manifest.devURL, manifest.runtime.rawValue == "web" {
            Button("Open web preview") { openWebPreview(url) }
        }
        if let artifact = manifest.artifact {
            Button("Import IPA into Apps") {
                do {
                    try MPResolver.validateArtifactURL(artifact, allowLocalHTTP: allowLocalHTTP)
                    route(
                        host: "install",
                        items: [URLQueryItem(name: "url", value: artifact.absoluteString)])
                } catch { library.error = error.localizedDescription }
            }
        }
        if manifest.bundleIdentifier != nil {
            Button("Launch installed native app") { launch(manifest, devURL: nil) }
        }
        Button("Refresh manifest") {
            input = project.source
            resolve()
        }
        if manifest.widget != nil {
            Toggle(
                "Share project data with widgets",
                isOn: Binding(
                    get: {
                        library.projects.first { $0.id == project.id }?.widgetAllowed ?? false
                    }, set: { library.setWidget(project.id, allowed: $0) })
            )
            .accessibilityIdentifier("widget-\(project.id)")
        }
        Text("\(project.id) · Manifest v\(manifest.version)").font(.caption).foregroundStyle(
            .secondary)
        Button("Remove saved project", role: .destructive) { library.remove(project.id) }
    }

    private func resolve() {
        sourceFocused = false
        resolutionTask?.cancel()
        let requestID = UUID()
        resolutionID = requestID
        resolved = nil
        resolving = true
        let sourceInput = input
        let sourceRegistry = registry.isEmpty ? nil : URL(string: registry)
        let localHTTP = allowLocalHTTP
        resolutionTask = Task {
            defer { if resolutionID == requestID { resolving = false } }
            do {
                let source = try MPResolver.sourceURL(
                    input: sourceInput, registry: sourceRegistry, allowLocalHTTP: localHTTP)
                let manifest = try await MPResolver.fetchManifest(
                    url: source, session: .shared, allowLocalHTTP: localHTTP)
                guard !Task.isCancelled, resolutionID == requestID else { return }
                resolved = ResolvedProject(manifest: manifest, source: source)
            } catch {
                guard !Task.isCancelled, resolutionID == requestID else { return }
                library.error = error.localizedDescription
            }
        }
    }

    private func handleDeepLink(_ url: URL?) {
        guard let url, url.scheme == "miniport", ["app", "source"].contains(url.host) else { return }
        sharedModel.deepLink = nil
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if url.host == "source", let source = components?.queryItems?.first(where: { $0.name == "url" })?.value {
            input = source
            resolve()
        } else if url.host == "app" {
            let id = components?.queryItems?.first(where: { $0.name == "id" })?.value ?? url.lastPathComponent
            guard let manifest = library.projects.first(where: { $0.id == id })?.manifest else { return }
            switch manifest.runtime {
            case .crepus:
                if let endpoint = manifest.devURL { openPreview(endpoint) }
            case .web:
                if let endpoint = manifest.devURL { openWebPreview(endpoint) }
            case .native:
                library.error = "Compiled modules run in the Miniport.xcodeproj host, not the legacy loader."
            case .ipa, .expo:
                launch(manifest, devURL: manifest.devURL)
            }
        }
    }

    private func openWebPreview(_ url: URL) {
        do {
            try MPResolver.validateDevURL(url, runtime: .web, allowLocalHTTP: allowLocalHTTP)
            openURL(url)
        } catch { library.error = error.localizedDescription }
    }

    private func openPreview(_ url: URL) {
        do {
            try MPResolver.validateDevURL(url, runtime: .crepus, allowLocalHTTP: allowLocalHTTP)
            preview = url
            showPreview = true
        } catch { library.error = error.localizedDescription }
    }

    private func launch(_ manifest: MPManifest, devURL: URL?) {
        do {
            if let devURL {
                try MPResolver.validateDevURL(
                    devURL, runtime: manifest.runtime, allowLocalHTTP: allowLocalHTTP)
            }
        } catch {
            library.error = error.localizedDescription
            return
        }
        guard let bundleID = manifest.bundleIdentifier,
            let app = sharedModel.apps.first(where: { $0.appInfo.bundleIdentifier() == bundleID })
        else {
            library.error =
                "Import this project's compatible iPhone IPA in Apps first. Expo needs Expo Go or a development build with this project's native modules."
            return
        }
        var items = [URLQueryItem(name: "bundle-name", value: app.appInfo.relativeBundlePath)]
        if let devURL {
            items.append(
                URLQueryItem(
                    name: "open-url", value: Data(devURL.absoluteString.utf8).base64EncodedString())
            )
        }
        route(host: "livecontainer-launch", items: items)
    }

    private func route(host: String, items: [URLQueryItem]) {
        var url = URLComponents()
        url.scheme = LCUtils.appUrlScheme() ?? "livecontainer"
        url.host = host
        url.queryItems = items
        sharedModel.selectedTab = .apps
        sharedModel.deepLink = url.url
    }
}
