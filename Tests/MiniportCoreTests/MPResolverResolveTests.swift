import Foundation
import XCTest

@testable import MiniportCore

/// Stub URLProtocol returning canned responses, for fetch/decode tests.
final class StubProtocol: URLProtocol {
    /// key: absolute URL string → (status, headers, body)
    nonisolated(unsafe) static var responses: [String: (Int, [String: String], Data)] = [:]
    nonisolated(unsafe) static var receivedRequests: [URLRequest] = []

    static func reset() {
        responses = [:]
        receivedRequests = []
    }

    static func register(_ session: URLSession) -> URLSession {
        let config = session.configuration
        config.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.receivedRequests.append(request)
        guard let url = request.url,
              let (status, headers, body) = Self.responses[url.absoluteString] else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class MPResolverResolveTests: XCTestCase {

    override func setUp() {
        super.setUp()
        StubProtocol.reset()
    }

    private func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: config)
    }

    // MARK: - full resolution over the stub

    func testResolveFullManifestFields() async throws {
        let manifestURL = "https://storage.example.com/apps/tally.json"
        let body = """
        {
          "version": 1,
          "id": "pocket-tally",
          "name": "Pocket Tally",
          "runtime": "crepus",
          "devURL": "ir.json",
          "sha256": "abc123",
          "widget": {"title": "Pocket Tally", "subtitle": "Every little thing counts", "value": 42, "unit": "count"}
        }
        """.data(using: .utf8)!
        StubProtocol.responses[manifestURL] = (200, ["Content-Type": "application/json"], body)

        let manifest = try await MPResolver.resolve(
            input: manifestURL,
            registry: nil,
            allowLocalHTTP: false,
            session: makeSession()
        )
        XCTAssertEqual(manifest.id, "pocket-tally")
        XCTAssertEqual(manifest.name, "Pocket Tally")
        XCTAssertEqual(manifest.runtime, .crepus)
        XCTAssertEqual(manifest.version, 1)
        XCTAssertEqual(manifest.sha256, "abc123")
        XCTAssertEqual(manifest.widget?.title, "Pocket Tally")
        XCTAssertEqual(manifest.widget?.value, "42")
        XCTAssertEqual(manifest.widget?.unit, "count")
        // Relative devURL normalized against the manifest URL.
        XCTAssertEqual(manifest.devURL?.absoluteString, "https://storage.example.com/apps/ir.json")
    }

    func testResolveRelativeArtifactAndGitHubInput() async throws {
        let manifestURL = "https://raw.githubusercontent.com/undivisible/miniport-app/HEAD/miniport.json"
        let body = """
        {
          "version": 1,
          "id": "note-app",
          "name": "Note App",
          "runtime": "ipa",
          "artifact": "build/NoteApp.ipa",
          "bundleIdentifier": "com.example.notes",
          "sha256": "deadbeef"
        }
        """.data(using: .utf8)!
        StubProtocol.responses[manifestURL] = (200, [:], body)

        let manifest = try await MPResolver.resolve(
            input: "github:undivisible/miniport-app",
            registry: nil,
            allowLocalHTTP: false,
            session: makeSession()
        )
        XCTAssertEqual(manifest.artifact?.absoluteString, "https://raw.githubusercontent.com/undivisible/miniport-app/HEAD/build/NoteApp.ipa")
        XCTAssertEqual(manifest.bundleIdentifier, "com.example.notes")
    }

    func testResolveShortCodeViaRegistry() async throws {
        let registry = URL(string: "https://registry.example.com")!
        let manifestURL = "https://registry.example.com/TALLY42.json"
        let body = """
        {"version": 1, "id": "pocket-tally", "name": "Pocket Tally", "runtime": "web"}
        """.data(using: .utf8)!
        StubProtocol.responses[manifestURL] = (200, [:], body)

        let manifest = try await MPResolver.resolve(
            input: "TALLY42",
            registry: registry,
            allowLocalHTTP: false,
            session: makeSession()
        )
        XCTAssertEqual(manifest.id, "pocket-tally")
        XCTAssertEqual(manifest.runtime, .web)
    }

    func testResolveExpoManifestWithExpDevURL() async throws {
        let manifestURL = "https://storage.example.com/expo-notes.json"
        let body = """
        {
          "version": 1,
          "id": "expo-notes",
          "name": "Expo Notes",
          "runtime": "expo",
          "devURL": "exp://192.168.4.134:8081",
          "bundleIdentifier": "dev.miniport.expo-notes"
        }
        """.data(using: .utf8)!
        StubProtocol.responses[manifestURL] = (200, [:], body)

        let manifest = try await MPResolver.resolve(
            input: manifestURL,
            registry: nil,
            allowLocalHTTP: false,
            session: makeSession()
        )
        XCTAssertEqual(manifest.devURL?.absoluteString, "exp://192.168.4.134:8081")
    }

    // MARK: - HTTP boundary behaviors

    func testNon200Rejected() async {
        let manifestURL = "https://storage.example.com/missing.json"
        StubProtocol.responses[manifestURL] = (404, [:], Data("nope".utf8))
        do {
            _ = try await MPResolver.resolve(input: manifestURL, registry: nil, allowLocalHTTP: false, session: makeSession())
            XCTFail("expected httpStatus error")
        } catch {
            guard case MPResolverError.httpStatus(404, _) = error else { return XCTFail("\(error)") }
        }
    }

    func testOversizedManifestRejected() async {
        let manifestURL = "https://storage.example.com/big.json"
        let body = Data(repeating: 0x41, count: MPResolver.maxManifestBytes + 1)
        StubProtocol.responses[manifestURL] = (200, [:], body)
        do {
            _ = try await MPResolver.resolve(input: manifestURL, registry: nil, allowLocalHTTP: false, session: makeSession())
            XCTFail("expected manifestTooLarge error")
        } catch {
            guard case MPResolverError.manifestTooLarge = error else { return XCTFail("\(error)") }
        }
    }

    func testLocalHTTPFetchWorksWhenOptedIn() async throws {
        let manifestURL = "http://127.0.0.1:8787/tally.json"
        let body = """
        {"version": 1, "id": "local", "name": "Local Dev", "runtime": "web", "devURL": "ir.json"}
        """.data(using: .utf8)!
        StubProtocol.responses[manifestURL] = (200, [:], body)

        let manifest = try await MPResolver.resolve(
            input: manifestURL,
            registry: nil,
            allowLocalHTTP: true,
            session: makeSession()
        )
        XCTAssertEqual(manifest.devURL?.absoluteString, "http://127.0.0.1:8787/ir.json")
    }

    func testPublicHTTPResolveRejectedEvenWhenOptedIn() async {
        do {
            _ = try await MPResolver.resolve(
                input: "http://public.example.com/m.json",
                registry: nil,
                allowLocalHTTP: true,
                session: makeSession()
            )
            XCTFail("expected publicHTTPNotAllowed")
        } catch {
            guard case MPResolverError.publicHTTPNotAllowed = error else { return XCTFail("\(error)") }
        }
    }

    // MARK: - decode-level behaviors

    func testManifestVersionMismatchRejected() {
        let data = Data("""
        {"version": 2, "id": "x", "name": "X", "runtime": "web"}
        """.utf8)
        XCTAssertThrowsError(try MPResolver.decodeManifest(data: data, fetchedFrom: URL(string: "https://a.example.com/m.json")!)) { error in
            guard case MPResolverError.manifestVersionUnsupported = error else { return XCTFail("\(error)") }
        }
    }

    func testWidgetValueDecodesFromNumber() throws {
        let data = Data("""
        {"version": 1, "id": "x", "name": "X", "runtime": "web", "widget": {"value": 7.5}}
        """.utf8)
        let m = try MPResolver.decodeManifest(data: data, fetchedFrom: URL(string: "https://a.example.com/m.json")!)
        XCTAssertEqual(m.widget?.value, "7.5")
    }

    func testWidgetMissingFieldsTolerated() throws {
        let data = Data("""
        {"version": 1, "id": "x", "name": "X", "runtime": "web", "widget": {}}
        """.utf8)
        let m = try MPResolver.decodeManifest(data: data, fetchedFrom: URL(string: "https://a.example.com/m.json")!)
        XCTAssertNil(m.widget?.title)
        XCTAssertNil(m.widget?.value)
    }

    func testUnknownRuntimeRejected() {
        let data = Data("""
        {"version": 1, "id": "x", "name": "X", "runtime": "neovim"}
        """.utf8)
        XCTAssertThrowsError(try MPResolver.decodeManifest(data: data, fetchedFrom: URL(string: "https://a.example.com/m.json")!))
    }

    func testIpaArtifactExtensionEnforced() {
        let data = Data("""
        {"version": 1, "id": "x", "name": "X", "runtime": "ipa", "artifact": "https://cdn.example.com/app.zip"}
        """.utf8)
        XCTAssertThrowsError(try MPResolver.decodeManifest(data: data, fetchedFrom: URL(string: "https://a.example.com/m.json")!)) { error in
            guard case MPResolverError.artifactNotAllowed = error else { return XCTFail("\(error)") }
        }
    }

    func testExpDevURLRejectedForNonExpoRuntime() {
        let data = Data("""
        {"version": 1, "id": "x", "name": "X", "runtime": "web", "devURL": "exp://192.168.4.134:8081"}
        """.utf8)
        XCTAssertThrowsError(try MPResolver.decodeManifest(data: data, fetchedFrom: URL(string: "https://a.example.com/m.json")!)) { error in
            guard case MPResolverError.devURLNotAllowed = error else { return XCTFail("\(error)") }
        }
    }

    func testExpsDevURLAcceptedForExpoRuntime() throws {
        let data = Data("""
        {"version": 1, "id": "x", "name": "X", "runtime": "expo", "devURL": "exps://secure.example.com:4443"}
        """.utf8)
        let m = try MPResolver.decodeManifest(data: data, fetchedFrom: URL(string: "https://a.example.com/m.json")!)
        XCTAssertEqual(m.devURL?.scheme, "exps")
    }

    func testJavaScriptAndFileDevURLRejected() {
        for bad in ["javascript:alert(1)", "file:///tmp/shell.json"] {
            let data = Data("""
            {"version": 1, "id": "x", "name": "X", "runtime": "web", "devURL": "\(bad)"}
            """.utf8)
            XCTAssertThrowsError(try MPResolver.decodeManifest(data: data, fetchedFrom: URL(string: "https://a.example.com/m.json")!), bad) { error in
                guard case MPResolverError.devURLNotAllowed = error else {
                    return XCTFail("\(bad): unexpected \(error)")
                }
            }
        }
    }

    func testRelativeDevURLResolvesAgainstManifestURL() throws {
        let data = Data("""
        {"version": 1, "id": "tally", "name": "Tally", "runtime": "crepus", "devURL": "ir.json"}
        """.utf8)
        let m = try MPResolver.decodeManifest(data: data, fetchedFrom: URL(string: "https://dev.example.com/tally/manifest.json")!)
        XCTAssertEqual(m.devURL?.absoluteString, "https://dev.example.com/tally/ir.json")
    }

    func testSignedContentArtifactsAreNotRequiredToBeIPAs() throws {
        for runtime in ["native", "web", "crepus"] {
            let data = Data("""
            {"version":1,"id":"x","name":"X","runtime":"\(runtime)","artifact":"releases/content.package.json"}
            """.utf8)
            let manifest = try MPResolver.decodeManifest(data: data, fetchedFrom: URL(string: "https://storage.example/apps/app.json")!)
            XCTAssertEqual(manifest.artifact?.absoluteString, "https://storage.example/apps/releases/content.package.json")
            let insecure = Data("""
            {"version":1,"id":"x","name":"X","runtime":"\(runtime)","artifact":"http://studio.local/content.json"}
            """.utf8)
            XCTAssertThrowsError(try MPResolver.decodeManifest(data: insecure, fetchedFrom: URL(string: "https://storage.example/app.json")!))
        }
    }

    func testRelativeDevURLTraversalRejected() {
        let data = Data("""
        {"version": 1, "id": "tally", "name": "Tally", "runtime": "crepus", "devURL": "../etc/passwd.json"}
        """.utf8)
        XCTAssertThrowsError(try MPResolver.decodeManifest(data: data, fetchedFrom: URL(string: "https://dev.example.com/tally/m.json")!))
    }

    func testInvalidJSONGivesDescriptiveError() {
        let data = Data("not json at all".utf8)
        XCTAssertThrowsError(try MPResolver.decodeManifest(data: data, fetchedFrom: URL(string: "https://a.example.com/m.json")!)) { error in
            guard case MPResolverError.invalidManifestJSON = error else { return XCTFail("\(error)") }
        }
    }

    func testLocalHTTPOptInAppliesToEmbeddedEndpoints() throws {
        for field in ["artifact", "devURL"] {
            let data = Data("""
            {"version":1,"id":"x","name":"X","runtime":"ipa","\(field)":"http://studio.local:8787/app.ipa"}
            """.utf8)
            let source = URL(string: "https://storage.example/miniport.json")!
            XCTAssertThrowsError(try MPResolver.decodeManifest(data: data, fetchedFrom: source))
            let allowed = try MPResolver.decodeManifest(data: data, fetchedFrom: source, allowLocalHTTP: true)
            XCTAssertEqual(field == "artifact" ? allowed.artifact?.host : allowed.devURL?.host, "studio.local")
        }
    }

    func testExpoCredentialsAreRejected() {
        let data = Data("""
        {"version":1,"id":"x","name":"X","runtime":"expo","devURL":"exp://secret@192.168.1.8:8081"}
        """.utf8)
        XCTAssertThrowsError(try MPResolver.decodeManifest(data: data, fetchedFrom: URL(string: "https://storage.example/app.json")!))
    }

    func testNumericDNSHostCannotBypassEmbeddedEndpointHTTPPolicy() throws {
        let source = URL(string: "https://storage.example/app.json")!
        for host in ["10.1.2.3.example.com", "192.168.attacker.1.2", "127.999.1.2", "010.1.2.3"] {
            for field in ["artifact", "devURL"] {
                let data = Data("""
                {"version":1,"id":"x","name":"X","runtime":"ipa","\(field)":"http://\(host)/app.ipa"}
                """.utf8)
                XCTAssertThrowsError(try MPResolver.decodeManifest(data: data, fetchedFrom: source, allowLocalHTTP: true), "\(field): \(host)")
            }
            let endpoint = "http://\(host):8081"
            var client = URLComponents(string: "exp+notes://expo-development-client/")!
            client.queryItems = [URLQueryItem(name: "url", value: endpoint)]
            let data = try JSONSerialization.data(withJSONObject: ["version": 1, "id": "x", "name": "X", "runtime": "expo", "devURL": client.string!])
            XCTAssertThrowsError(try MPResolver.decodeManifest(data: data, fetchedFrom: source, allowLocalHTTP: true), host)
        }
    }

    func testExpoDevelopmentClientPreservesURLAndRequiresLANOptIn() throws {
        let endpoint = "exp+notes://expo-development-client/?url=http%3A%2F%2Fstudio.local.%3A8081"
        let data = Data("""
        {"version":1,"id":"notes","name":"Notes","runtime":"expo","devURL":"\(endpoint)"}
        """.utf8)
        let source = URL(string: "https://storage.example/app.json")!
        XCTAssertThrowsError(try MPResolver.decodeManifest(data: data, fetchedFrom: source))
        let app = try MPResolver.decodeManifest(data: data, fetchedFrom: source, allowLocalHTTP: true)
        XCTAssertEqual(app.devURL?.absoluteString, endpoint)
    }

    func testErrorMessagesNonEmpty() {
        let errors: [MPResolverError] = [
            .emptyInput,
            .unsupportedScheme("ftp"),
            .publicHTTPNotAllowed(URL(string: "http://a.b/c")!),
            .credentialsNotAllowed(URL(string: "https://a@b/c")!),
            .pathTraversal(URL(string: "https://a.b/../c")!),
            .malformedGitHubInput("github:x"),
            .malformedShortCode("!"),
            .registryRequired,
            .registryInsecure(URL(string: "http://a.b")!),
            .devURLNotAllowed(URL(string: "javascript:1")!, "bad scheme"),
            .artifactNotAllowed(URL(string: "https://a.b/c.zip")!, "extension"),
            .invalidManifestURL(URL(string: "https://a.b")!, "why"),
            .manifestTooLarge(URL(string: "https://a.b")!, 2),
            .httpStatus(500, URL(string: "https://a.b")!),
            .invalidManifestJSON(URL(string: "https://a.b")!, "why"),
            .manifestVersionUnsupported(9),
            .runtimeFieldMismatch(MPManifest(id: "x", name: "X", runtime: .web)),
        ]
        for e in errors {
            XCTAssertFalse(e.description.isEmpty)
        }
    }
}
