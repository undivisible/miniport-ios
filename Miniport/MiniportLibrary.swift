import Foundation
import Observation
import WidgetKit

struct MPSavedApp: Codable, Identifiable {
    let id: String
    var source: URL
    var envelope: Data
    var widgetAllowed = false
    var networkAllowed = false
    var state: [String: Int] = [:]
    var snapshot: MPWidget?
}

@MainActor @Observable
final class MiniportLibrary {
    private(set) var apps: [MPSavedApp] = []
    private(set) var catalog: [MPCatalogEntry] = []
    var error: String?
    private let file: URL

    init() {
        file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Miniport/library.json")
        do {
            guard let catalogURL = Bundle.main.url(forResource: "catalog", withExtension: "json") else {
                throw MPContentError.rejected("The reviewed catalog is missing from this build.")
            }
            catalog = try JSONDecoder().decode([MPCatalogEntry].self, from: Data(contentsOf: catalogURL))
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--minimal-ui-reset") {
                try? FileManager.default.removeItem(at: file)
                UserDefaults.standard.removeObject(forKey: "MiniportRegistry")
                UserDefaults.standard.removeObject(forKey: "MiniportLocalHTTP")
            }
            #endif
            if FileManager.default.fileExists(atPath: file.path) {
                let records = try JSONDecoder().decode([MPSavedApp].self, from: Data(contentsOf: file))
                for record in records {
                    do { _ = try content(record); apps.append(record) }
                    catch { self.error = "A saved package failed verification: \(error.localizedDescription)" }
                }
            }
            try exportWidgets()
        } catch {
            let startupError = error.localizedDescription
            do {
                try WidgetData.save([])
                self.error = startupError
            } catch {
                self.error = "\(startupError) Widget data could not be cleared: \(error.localizedDescription)"
            }
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func content(_ app: MPSavedApp) throws -> MPContent {
        guard let publisher = catalog.first(where: { $0.id == app.id }) else {
            throw MPContentError.rejected("This app is not in the reviewed catalog.")
        }
        return try MPContentVerifier.verify(app.envelope, publisher: publisher)
    }

    func resolve(_ input: String, registry: String, localHTTP: Bool) async throws -> MPSavedApp {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let registered = catalog.first { $0.code.caseInsensitiveCompare(text) == .orderedSame }
        let registryURL = registry.isEmpty ? nil : URL(string: registry)
        if !registry.isEmpty && registryURL == nil { throw URLError(.badURL) }
        let source = try MPResolver.sourceURL(input: registry.isEmpty ? (registered?.source.absoluteString ?? text) : text,
                                             registry: registryURL, allowLocalHTTP: localHTTP)
        let manifest = try await MPResolver.fetchManifest(url: source, session: .shared, allowLocalHTTP: localHTTP)
        guard [.native, .web, .crepus].contains(manifest.runtime) else {
            throw MPContentError.rejected("This host does not import IPAs or include a native Expo runtime. Use web output or a module compiled into Miniport.")
        }
        guard let publisher = catalog.first(where: { $0.id == manifest.id }), let packageURL = manifest.artifact else {
            throw MPContentError.rejected("A catalog publisher and signed content artifact are required. Adding a new publisher requires a reviewed host build.")
        }
        var request = URLRequest(url: packageURL)
        request.timeoutInterval = 15
        let envelope = try await MPHTTP.data(for: request)
        let decoded = try MPContentVerifier.verify(envelope, publisher: publisher)
        guard decoded.format.rawValue == manifest.runtime.rawValue else {
            throw MPContentError.rejected("Package format does not match its manifest runtime.")
        }
        try validateRenderer(decoded)
        return MPSavedApp(id: decoded.id, source: source, envelope: envelope)
    }

    private func validateRenderer(_ content: MPContent) throws {
        switch content.format {
        case .native:
            guard content.document == "pocket-tally" else {
                throw MPContentError.rejected("This native module is not compiled into Miniport.")
            }
        case .crepus:
            let ir = try JSONDecoder().decode(ViewIr.self, from: Data(content.document.utf8))
            guard ir.version == 3 else { throw MPContentError.rejected("This build supports Crepus reference View IR v3 only.") }
        case .web: break
        }
    }

    func save(_ incoming: MPSavedApp) -> Bool {
        do {
            let next = try content(incoming)
            try validateRenderer(next)
            var record = incoming
            if let old = apps.first(where: { $0.id == record.id }) {
                let previous = try content(old)
                try MPContentVerifier.checkUpdate(from: previous, to: next)
                record.widgetAllowed = old.widgetAllowed
                record.networkAllowed = previous.networkOrigins == next.networkOrigins && old.networkAllowed
                record.state = old.state
                record.snapshot = next.release == previous.release ? old.snapshot : next.widget
            } else { record.snapshot = next.widget }
            try persist(apps.filter { $0.id != record.id } + [record])
            return true
        } catch { self.error = error.localizedDescription; return false }
    }

    func setPermission(_ id: String, widgets: Bool? = nil, network: Bool? = nil) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        var updated = apps
        if let widgets { updated[index].widgetAllowed = widgets }
        if let network { updated[index].networkAllowed = network }
        do { try persist(updated) } catch { self.error = error.localizedDescription }
    }

    func update(_ id: String, state: [String: Int]? = nil, snapshot: MPWidget? = nil) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        var updated = apps
        if let state { updated[index].state = state }
        if let snapshot { updated[index].snapshot = snapshot }
        guard updated[index].state != apps[index].state || updated[index].snapshot != apps[index].snapshot else { return }
        do { try persist(updated) } catch { self.error = error.localizedDescription }
    }

    func remove(_ id: String) {
        do { try persist(apps.filter { $0.id != id }) } catch { self.error = error.localizedDescription }
    }

    private func persist(_ updated: [MPSavedApp]) throws {
        // Revoke exports before committing grants; a failed write never publishes a new permission.
        let allowed = Set(updated.filter(\.widgetAllowed).map(\.id))
        try WidgetData.save(WidgetData.load().filter { allowed.contains($0.id) })
        WidgetCenter.shared.reloadAllTimelines()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: file, options: [.atomic, .completeFileProtection])
        apps = updated
        try exportWidgets()
    }

    private func exportWidgets() throws {
        let records = apps.compactMap { app -> WidgetRecord? in
            guard app.widgetAllowed, let content = try? content(app), let widget = app.snapshot ?? content.widget else { return nil }
            return WidgetRecord(id: app.id, title: widget.title ?? content.name, subtitle: widget.subtitle ?? "",
                                symbol: content.format == .native ? "plusminus" : "checklist",
                                value: widget.value ?? "", unit: widget.unit ?? "")
        }
        try WidgetData.save(records)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
