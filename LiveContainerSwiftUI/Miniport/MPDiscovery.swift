import Foundation
import Combine

struct MPDevServer: Identifiable, Hashable {
    let id: String
    let name: String
    let url: URL
}

/// Discovery is opt-in and limited to developer services, rather than scanning LAN ports.
@MainActor
final class MPDiscovery: NSObject, ObservableObject, @MainActor NetServiceBrowserDelegate, @MainActor NetServiceDelegate {
    @Published var servers: [MPDevServer] = []
    @Published var status = "Search your network when you're ready."
    private var browsers: [NetServiceBrowser] = []
    private var services: [NetService] = []

    func start() {
        stop()
        servers = []
        status = "Looking for Miniport, Crepus, and Expo development servers…"
        for type in ["_miniport._tcp.", "_crepus._tcp.", "_expo._tcp."] {
            let browser = NetServiceBrowser()
            browser.delegate = self
            browsers.append(browser)
            browser.searchForServices(ofType: type, inDomain: "local.")
        }
    }

    func stop() {
        browsers.forEach { $0.stop() }
        services.forEach { $0.stop() }
        browsers = []
        services = []
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout: 5)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        services.removeAll { $0.name == service.name && $0.type == service.type && $0.domain == service.domain }
        servers.removeAll { $0.id == service.name + service.type + service.domain }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        status = "Discovery could not start. Allow Local Network in Settings, or paste a server URL."
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard let host = sender.hostName, sender.port > 0 else { return }
        let txt = sender.txtRecordData().map(NetService.dictionary(fromTXTRecord:)) ?? [:]
        let path = txt["path"].flatMap { String(data: $0, encoding: .utf8) } ?? "/miniport.json"
        var components = URLComponents()
        components.scheme = "http"
        components.host = host
        components.port = sender.port
        components.path = path.hasPrefix("/") ? path : "/" + path
        guard let url = components.url else { return }
        let id = sender.name + sender.type + sender.domain
        servers.removeAll { $0.id == id }
        servers.append(MPDevServer(id: id, name: sender.name, url: url))
        status = "Found \(servers.count) development server(s). Select one to review its manifest."
    }
}
