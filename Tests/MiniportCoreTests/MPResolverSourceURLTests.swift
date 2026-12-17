import Foundation
import XCTest

@testable import MiniportCore

final class MPResolverSourceURLTests: XCTestCase {

    // MARK: - github:owner/repo

    func testGitHubShortFormDefaultRef() throws {
        let url = try MPResolver.sourceURL(input: "github:undivisible/miniport-app", registry: nil, allowLocalHTTP: false)
        XCTAssertEqual(url.absoluteString, "https://raw.githubusercontent.com/undivisible/miniport-app/HEAD/miniport.json")
    }

    func testGitHubShortFormPinnedRef() throws {
        let url = try MPResolver.sourceURL(input: "github:undivisible/miniport-app@v1.2.3", registry: nil, allowLocalHTTP: false)
        XCTAssertEqual(url.absoluteString, "https://raw.githubusercontent.com/undivisible/miniport-app/v1.2.3/miniport.json")
        let branch = try MPResolver.sourceURL(input: "github:undivisible/miniport-app@feature/dev", registry: nil, allowLocalHTTP: false)
        XCTAssertEqual(branch.absoluteString, "https://raw.githubusercontent.com/undivisible/miniport-app/feature/dev/miniport.json")
    }

    func testGitHubHTTPSForm() throws {
        let url = try MPResolver.sourceURL(input: "https://github.com/undivisible/miniport-app", registry: nil, allowLocalHTTP: false)
        XCTAssertEqual(url.absoluteString, "https://raw.githubusercontent.com/undivisible/miniport-app/HEAD/miniport.json")
    }

    func testGitHubRefsPreservePunctuationAndLongComponents() throws {
        for ref in ["hello+world", "hello!world", "release/#1%done", "feature/user@host", "feature/%2e%2e", String(repeating: "x", count: 101), String(repeating: "x", count: 255)] {
            let url = try MPResolver.sourceURL(input: "github:owner/repo@\(ref)", registry: nil, allowLocalHTTP: false)
            let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
            XCTAssertEqual(components.host, "raw.githubusercontent.com", ref)
            XCTAssertEqual(components.path, "/owner/repo/\(ref)/miniport.json", ref)
            XCTAssertNil(components.query, ref)
            XCTAssertNil(components.fragment, ref)
            XCTAssertNoThrow(try MPResolver.validateManifestURL(url, allowLocalHTTP: false), ref)
        }
    }

    func testInvalidGitHubRefsRejected() {
        for ref in [".", "..", "feature/../main", "feature/./main", "feature//main", "/main", "main/", ".hidden", "feature/.hidden", "main.lock", "feature/main.lock/x", "main.", "main..next", "main@{1}", "main~1", "main^", "main:other", "main?", "main*", "main[1]", "main\\x", "main x", "main\tx", "main\u{7f}", "-main", String(repeating: "x", count: 256)] {
            XCTAssertThrowsError(try MPResolver.sourceURL(input: "github:owner/repo@\(ref)", registry: nil, allowLocalHTTP: false), ref) { error in
                guard case MPResolverError.malformedGitHubInput = error else {
                    return XCTFail("\(ref): unexpected \(error)")
                }
            }
        }
        for spec in ["/owner/repo", "owner//repo", "owner/repo/"] {
            XCTAssertThrowsError(try MPResolver.sourceURL(input: "github:\(spec)", registry: nil, allowLocalHTTP: false), spec)
        }
    }

    func testGitHubMalformedRejected() {
        for bad in ["github:", "github:owner", "github:owner/repo/extra", "github:../etc", "github:own er/repo", "github:owner/repo@", "github:owner/repo@feature/../main", "github:owner/repo@feature//dev"] {
            XCTAssertThrowsError(try MPResolver.sourceURL(input: bad, registry: nil, allowLocalHTTP: false), bad) { error in
                guard case MPResolverError.malformedGitHubInput = error else {
                    return XCTFail("\(bad): unexpected \(error)")
                }
            }
        }
    }

    // MARK: - direct URLs

    func testDirectHTTPSURL() throws {
        let url = try MPResolver.sourceURL(
            input: "https://storage.example.com/apps/miniport.json",
            registry: nil,
            allowLocalHTTP: false
        )
        XCTAssertEqual(url.absoluteString, "https://storage.example.com/apps/miniport.json")
    }

    func testPublicHTTPRejected() {
        XCTAssertThrowsError(
            try MPResolver.sourceURL(input: "http://storage.example.com/apps/miniport.json", registry: nil, allowLocalHTTP: false)
        ) { error in
            guard case MPResolverError.publicHTTPNotAllowed = error else { return XCTFail("\(error)") }
        }
        // Even with the opt-in, public HTTP stays rejected.
        XCTAssertThrowsError(
            try MPResolver.sourceURL(input: "http://storage.example.com/apps/miniport.json", registry: nil, allowLocalHTTP: true)
        ) { error in
            guard case MPResolverError.publicHTTPNotAllowed = error else { return XCTFail("\(error)") }
        }
    }

    func testLocalHTTPRequiresOptIn() {
        XCTAssertThrowsError(
            try MPResolver.sourceURL(input: "http://127.0.0.1:8787/tally.json", registry: nil, allowLocalHTTP: false)
        ) { error in
            guard case MPResolverError.publicHTTPNotAllowed = error else { return XCTFail("\(error)") }
        }
        let url = try? MPResolver.sourceURL(input: "http://127.0.0.1:8787/tally.json", registry: nil, allowLocalHTTP: true)
        XCTAssertNotNil(url)
    }

    func testLocalhostAndPrivateLANHostsAcceptedWithOptIn() throws {
        for host in ["localhost", "127.0.0.1", "192.168.4.134", "10.1.2.3", "172.16.0.9"] {
            let url = try MPResolver.sourceURL(input: "http://\(host)/m.json", registry: nil, allowLocalHTTP: true)
            XCTAssertEqual(url.host, host)
        }
    }

    func testPublicIPHostsRejectedEvenWithOptIn() {
        for host in ["8.8.8.8", "172.32.0.1", "11.0.0.1", "example.com"] {
            XCTAssertThrowsError(
                try MPResolver.sourceURL(input: "http://\(host)/m.json", registry: nil, allowLocalHTTP: true),
                host
            ) { error in
                guard case MPResolverError.publicHTTPNotAllowed = error else {
                    return XCTFail("\(host): unexpected \(error)")
                }
            }
        }
    }

    func testMalformedIPv4AndNumericDNSHostsRejected() {
        for host in ["10.evil.1.2.3", "192.168.attacker.1.2", "10.1.2.3.example.com", "127.0.0.1.example.com", "127.999.1.2", "10.256.1.2", "10..1.2.3", ".10.1.2.3", "10.1.2.3..", "010.1.2.3", "127.0.0.01", "127.1"] {
            XCTAssertThrowsError(try MPResolver.sourceURL(input: "http://\(host)/m.json", registry: nil, allowLocalHTTP: true), host) { error in
                guard case MPResolverError.publicHTTPNotAllowed = error else {
                    return XCTFail("\(host): unexpected \(error)")
                }
            }
        }
    }

    func testLocalHostBoundariesAndTrailingDNSDot() throws {
        for host in ["localhost.", "studio.local.", "dev.localhost", "127.255.255.255", "10.0.0.0", "172.31.255.255", "192.168.255.255", "[::1]"] {
            XCTAssertNoThrow(try MPResolver.sourceURL(input: "http://\(host)/m.json", registry: nil, allowLocalHTTP: true), host)
            XCTAssertThrowsError(try MPResolver.sourceURL(input: "http://\(host)/m.json", registry: nil, allowLocalHTTP: false), host)
        }
        for host in ["172.15.255.255", "172.32.0.0", "192.169.0.1", "localhost.example.com", "studio.local.example.com"] {
            XCTAssertThrowsError(try MPResolver.sourceURL(input: "http://\(host)/m.json", registry: nil, allowLocalHTTP: true), host)
        }
    }

    func testCredentialsRejected() {
        XCTAssertThrowsError(
            try MPResolver.sourceURL(input: "https://user:pass@storage.example.com/miniport.json", registry: nil, allowLocalHTTP: false)
        ) { error in
            guard case MPResolverError.credentialsNotAllowed = error else { return XCTFail("\(error)") }
        }
    }

    func testPathTraversalRejected() {
        for bad in [
            "https://storage.example.com/../secrets.json",
            "https://storage.example.com/apps/%2e%2e/miniport.json",
        ] {
            XCTAssertThrowsError(try MPResolver.sourceURL(input: bad, registry: nil, allowLocalHTTP: false), bad) { error in
                guard case MPResolverError.pathTraversal = error else {
                    return XCTFail("\(bad): unexpected \(error)")
                }
            }
        }
    }

    func testUnsupportedSchemeRejected() {
        for bad in ["ftp://storage.example.com/m.json", "javascript:alert(1)", "file:///etc/passwd"] {
            XCTAssertThrowsError(try MPResolver.sourceURL(input: bad, registry: nil, allowLocalHTTP: false), bad)
        }
    }

    func testEmptyInputRejected() {
        XCTAssertThrowsError(try MPResolver.sourceURL(input: "   ", registry: nil, allowLocalHTTP: false)) { error in
            guard case MPResolverError.emptyInput = error else { return XCTFail("\(error)") }
        }
    }

    // MARK: - short codes

    func testShortCodeAgainstRegistry() throws {
        let registry = URL(string: "https://registry.example.com")!
        let url = try MPResolver.sourceURL(input: "TALLY42", registry: registry, allowLocalHTTP: false)
        XCTAssertEqual(url.absoluteString, "https://registry.example.com/TALLY42.json")
    }

    func testShortCodeAgainstRegistryWithPath() throws {
        let registry = URL(string: "https://registry.example.com/api/v1/")!
        let url = try MPResolver.sourceURL(input: "pack24", registry: registry, allowLocalHTTP: false)
        XCTAssertEqual(url.absoluteString, "https://registry.example.com/api/v1/pack24.json")
    }

    func testShortCodePreservesEncodedRegistryPath() throws {
        for path in ["/my%20apps", "/100%25/", "/a%2Fb", "/literal%252e%252e"] {
            let registry = URL(string: "https://registry.example.com\(path)")!
            let url = try MPResolver.sourceURL(input: "ABC", registry: registry, allowLocalHTTP: false)
            let expected = (path.hasSuffix("/") ? String(path.dropLast()) : path) + "/ABC.json"
            XCTAssertEqual(url.absoluteString, "https://registry.example.com\(expected)")
        }
    }

    func testShortCodeRequiresRegistry() {
        XCTAssertThrowsError(try MPResolver.sourceURL(input: "TALLY42", registry: nil, allowLocalHTTP: false)) { error in
            guard case MPResolverError.registryRequired = error else { return XCTFail("\(error)") }
        }
    }

    func testMalformedShortCodesRejected() {
        for bad in ["tal ly", "tally_42!", "../tally", "tally-42-", .init(repeating: "a", count: 33)] {
            XCTAssertThrowsError(
                try MPResolver.sourceURL(input: bad, registry: URL(string: "https://r.example.com")!, allowLocalHTTP: false),
                bad
            ) { error in
                guard case MPResolverError.malformedShortCode = error else {
                    return XCTFail("\(bad): unexpected \(error)")
                }
            }
        }
    }

    func testInsecureRegistryRejected() {
        XCTAssertThrowsError(
            try MPResolver.sourceURL(input: "TALLY42", registry: URL(string: "http://registry.example.com")!, allowLocalHTTP: false)
        ) { error in
            guard case MPResolverError.publicHTTPNotAllowed = error else { return XCTFail("\(error)") }
        }
    }
}
