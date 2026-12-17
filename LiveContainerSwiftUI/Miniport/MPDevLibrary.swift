import Foundation
import SwiftUI
import WidgetKit

struct MPProject: Codable, Identifiable {
    var id: String { manifest.id }
    var source: String
    var manifest: MPManifest
    var widgetAllowed: Bool
}

@MainActor
final class MPDevLibrary: ObservableObject {
    @Published private(set) var projects: [MPProject] = []
    @Published var error: String?
    private let file: URL
    #if DEBUG
    private static var didReset = false
    #endif

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        file = support.appendingPathComponent("miniport-projects.json")
        #if DEBUG
        if !Self.didReset && ProcessInfo.processInfo.arguments.contains("--miniport-ui-reset") {
            Self.didReset = true
            try? FileManager.default.removeItem(at: file)
            try? WidgetData.save([])
            UserDefaults.standard.removeObject(forKey: "MPAllowLocalHTTP")
            UserDefaults.standard.removeObject(forKey: "MPRegistry")
        }
        #endif
        do {
            if FileManager.default.fileExists(atPath: file.path) {
                projects = try JSONDecoder().decode([MPProject].self, from: Data(contentsOf: file))
                for index in projects.indices where !Self.isConcreteSource(projects[index].source) {
                    projects[index].widgetAllowed = false
                }
            }
        } catch { self.error = "Could not read saved projects: \(error.localizedDescription)" }
        do {
            try WidgetData.save(widgetRecords(for: projects))
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            self.error = [self.error, "Could not reconcile widgets: \(error.localizedDescription)"]
                .compactMap { $0 }.joined(separator: "\n")
        }
    }

    func save(_ manifest: MPManifest, source: String) {
        guard Self.isConcreteSource(source) else {
            error = "Resolve this project to its manifest URL before saving."
            return
        }
        let old = projects.first { $0.id == manifest.id }
        let project = MPProject(source: source, manifest: manifest,
                                widgetAllowed: old?.source == source && old?.widgetAllowed == true)
        var updated = projects.filter { $0.id != project.id }
        updated.append(project)
        persist(updated)
    }

    func setWidget(_ id: String, allowed: Bool) {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return }
        guard !allowed || Self.isConcreteSource(projects[index].source) else {
            error = "Refresh and save this project's manifest URL before enabling widgets."
            return
        }
        var updated = projects
        updated[index].widgetAllowed = allowed
        persist(updated)
    }

    func remove(_ id: String) {
        persist(projects.filter { $0.id != id })
    }

    private static func isConcreteSource(_ source: String) -> Bool {
        guard let url = URL(string: source),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else { return false }
        return true
    }

    private func widgetRecords(for projects: [MPProject]) -> [WidgetRecord] {
        projects.compactMap { project in
            guard project.widgetAllowed, let widget = project.manifest.widget else { return nil }
            return WidgetRecord(id: project.id, title: widget.title ?? project.manifest.name,
                                subtitle: widget.subtitle ?? "", symbol: "shippingbox",
                                value: widget.value ?? "", unit: widget.unit ?? "")
        }
    }

    private func persist(_ updated: [MPProject]) {
        do {
            let records = widgetRecords(for: updated)
            let allowedIDs = Set(records.map(\.id))
            // Remove revoked exports before committing the library; never publish new grants early.
            try WidgetData.save(WidgetData.load().filter { allowedIDs.contains($0.id) })
            WidgetCenter.shared.reloadAllTimelines()
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(updated).write(to: file, options: [.atomic, .completeFileProtection])
            projects = updated
            try WidgetData.save(records)
            WidgetCenter.shared.reloadAllTimelines()
        } catch { self.error = "Could not save projects or widgets: \(error.localizedDescription)" }
    }
}
