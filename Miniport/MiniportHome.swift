import SwiftUI

struct MiniportHome: View {
    @Bindable var library: MiniportLibrary
    @State private var adding = false
    @State private var path: [String] = []
    @State private var initialSource = ""

    private var suggestions: [MPCatalogEntry] {
        library.catalog.filter { candidate in !library.apps.contains(where: { $0.id == candidate.id }) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if library.apps.isEmpty {
                    ContentUnavailableView("Your apps, in one place", systemImage: "square.stack",
                                           description: Text("Add an app with its code or repository. It opens here, inside Miniport."))
                        .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(library.apps) { app in
                            if let content = try? library.content(app) {
                                NavigationLink(value: app.id) {
                                    Label {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(content.name)
                                            Text("Version \(content.release)").font(.caption).foregroundStyle(.secondary)
                                        }
                                    } icon: { Image(systemName: content.format == .native ? "plusminus" : "checklist") }
                                }.accessibilityIdentifier("open-\(app.id)")
                            }
                        }
                    } header: { Text("Library") }
                }
                if !suggestions.isEmpty {
                    Section("Try an app") {
                        ForEach(suggestions) { entry in
                            Button { initialSource = entry.code; adding = true } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.name).foregroundStyle(Color.primary)
                                    Text(entry.summary).font(.subheadline).foregroundStyle(Color.secondary)
                                }.padding(.vertical, 4)
                            }.accessibilityIdentifier("catalog-\(entry.id)")
                        }
                    }
                }
            }
            .navigationTitle("Miniport")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add app", systemImage: "plus") { initialSource = ""; adding = true }
                        .accessibilityIdentifier("addApp")
                }
            }
            .navigationDestination(for: String.self) { id in
                if let app = library.apps.first(where: { $0.id == id }), let content = try? library.content(app) {
                    MiniportRunner(library: library, id: id, content: content)
                } else { ContentUnavailableView("App unavailable", systemImage: "exclamationmark.triangle") }
            }
            .sheet(isPresented: $adding) {
                MiniportAdd(library: library, initialSource: initialSource) { id in path = [id] }
            }
            .alert("Could not complete that action", isPresented: Binding(get: { library.error != nil }, set: { if !$0 { library.error = nil } })) {
                Button("OK") { library.error = nil }
            } message: { Text(library.error ?? "") }
            .onOpenURL { url in
                guard url.scheme == "miniport", url.host == "app",
                      let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value,
                      library.apps.contains(where: { $0.id == id }) else { return }
                path = [id]
            }
        }
    }
}

private struct MiniportAdd: View {
    let library: MiniportLibrary
    let initialSource: String
    let opened: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("MiniportRegistry") private var registry = ""
    @AppStorage("MiniportLocalHTTP") private var localHTTP = false
    @State private var source = ""
    @State private var resolved: MPSavedApp?
    @State private var busy = false
    @State private var error: String?
    #if DEBUG
    @StateObject private var discovery = MPDiscovery()
    #endif

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Code, manifest URL, or github:owner/repo", text: $source)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("appSource")
                    Button { Task { await resolve() } } label: {
                        if busy { ProgressView("Finding app…") } else { Text("Find app") }
                    }.disabled(busy || source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("findApp")
                } footer: { Text("Only apps signed by a publisher in this build's catalog can run. No IPA installation or signing setup.") }
                if let resolved, let content = try? library.content(resolved) {
                    Section("Verified app") {
                        LabeledContent("App", value: content.name)
                        LabeledContent("Version", value: String(content.release))
                        LabeledContent("Runs as", value: content.format == .native ? "Compiled native module" : content.format == .web ? "Web mini-app" : "Crepus reference preview")
                        Text("Network and widget sharing start off. You can allow them per app.").font(.footnote).foregroundStyle(.secondary)
                        Button("Add and open") {
                            if library.save(resolved) { dismiss(); opened(resolved.id) }
                        }.accessibilityIdentifier("saveApp")
                    }
                }
                if let error { Section { Text(error).foregroundStyle(.red).accessibilityIdentifier("resolveError") } }
                #if DEBUG
                Section {
                    DisclosureGroup("Developer connection") {
                        TextField("HTTPS code registry", text: $registry)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .accessibilityIdentifier("codeRegistry")
                        Toggle("Allow local HTTP", isOn: $localHTTP).accessibilityIdentifier("localHTTP")
                        Button("Find local servers") { discovery.start() }
                        ForEach(discovery.servers) { server in
                            Button(server.name) { source = server.url.absoluteString; discovery.stop() }
                        }
                        Text(discovery.status).font(.footnote).foregroundStyle(.secondary)
                        Text("Serve a signed package manifest over your LAN, or paste a remote HTTPS endpoint. Bonjour requires Local Network permission.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                #endif
            }
            .navigationTitle("Add app").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { source = initialSource }
            .onChange(of: source) { _, _ in resolved = nil; error = nil }
            #if DEBUG
            .onDisappear { discovery.stop() }
            #endif
        }
    }

    private func resolve() async {
        let input = source
        busy = true; resolved = nil; error = nil
        defer { busy = false }
        do {
            #if DEBUG
            let app = try await library.resolve(input, registry: registry, localHTTP: localHTTP)
            #else
            let app = try await library.resolve(input, registry: "", localHTTP: false)
            #endif
            guard source == input else { return }
            resolved = app
        } catch {
            guard source == input else { return }
            self.error = error.localizedDescription
        }
    }
}
