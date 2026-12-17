import CryptoKit
import Foundation
import MiniportContent
import XCTest

final class MPContentVerifierTests: XCTestCase {
    func testSignatureBindsPayloadPublisherAndAppIdentity() throws {
        let key = Curve25519.Signing.PrivateKey()
        let publisher = try catalogEntry(key: key)
        let original = try payload()
        let signature = try key.signature(for: original)
        let verified = try MPContentVerifier.verify(
            envelope(payload: original, signature: signature), publisher: publisher
        )
        XCTAssertEqual(verified.id, "com.example.notes")
        XCTAssertEqual(verified.name, "Notes")
        XCTAssertEqual(verified.release, 3)
        XCTAssertEqual(verified.format, .web)
        XCTAssertEqual(verified.document, "<p>Original notes</p>")

        XCTAssertThrowsError(try MPContentVerifier.verify(
            envelope(payload: payload(document: "<p>Tampered</p>"), signature: signature),
            publisher: publisher
        ))
        XCTAssertThrowsError(try MPContentVerifier.verify(
            envelope(payload: original, signature: signature),
            publisher: catalogEntry(key: Curve25519.Signing.PrivateKey())
        ))
        let wrongApp = try payload(id: "com.example.other")
        XCTAssertThrowsError(try MPContentVerifier.verify(
            envelope(payload: wrongApp, signature: key.signature(for: wrongApp)),
            publisher: publisher
        ))
    }

    func testUpdatesRejectRollbackAndSameReleaseMutationButAcceptHigherRelease() throws {
        let key = Curve25519.Signing.PrivateKey()
        let current = try verifiedContent(key: key)
        let rollback = try verifiedContent(key: key, release: 2)
        let replacement = try verifiedContent(key: key, document: "<p>Changed notes</p>")
        let upgrade = try verifiedContent(key: key, release: 4, document: "<p>Changed notes</p>")

        XCTAssertThrowsError(try MPContentVerifier.checkUpdate(from: current, to: rollback))
        XCTAssertThrowsError(try MPContentVerifier.checkUpdate(from: current, to: replacement))
        XCTAssertNoThrow(try MPContentVerifier.checkUpdate(from: current, to: current))
        XCTAssertNoThrow(try MPContentVerifier.checkUpdate(from: current, to: upgrade))
    }

    func testNetworkPermissionsRejectInjectionCredentialsAndNonOrigins() throws {
        let key = Curve25519.Signing.PrivateKey()
        let invalidOrigins = [
            "http://api.example.com",
            "https://*",
            "https://*.example.com",
            "https://%2A.example.com",
            "https://api.example.com;script-src *",
            "https://api.example.com 'unsafe-inline'",
            "https://api.example.com\"><script>alert(1)</script>",
            "https://user:password@api.example.com",
            "https://user@api.example.com",
            "https://api.example.com/private",
            "https://api.example.com/",
            "https://api.example.com?token=secret",
            "https://api.example.com#fragment",
        ]
        for origin in invalidOrigins {
            XCTAssertThrowsError(
                try verifiedContent(key: key, origins: ["https://safe.example.com", origin]),
                "Accepted invalid permission: \(origin)"
            )
        }
    }

    func testNetworkPermissionsAcceptExactHTTPSOriginsAndExplicitPorts() throws {
        let content = try verifiedContent(
            key: Curve25519.Signing.PrivateKey(),
            origins: ["https://api.example.com", "https://sync.example.com:8443"]
        )
        XCTAssertEqual(content.networkOrigins, ["https://api.example.com", "https://sync.example.com:8443"])
        let denied = MPContentVerifier.webDocument(content, networkAllowed: false)
        XCTAssertTrue(denied.contains("connect-src 'none'"))
        XCTAssertFalse(denied.contains("https://api.example.com"))
        let granted = MPContentVerifier.webDocument(content, networkAllowed: true)
        XCTAssertTrue(granted.contains("connect-src https://api.example.com https://sync.example.com:8443;"))
    }

    func testDataStoresAreStableAndIsolatedByAppAndPublisher() {
        let publisherKey = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
        let otherKey = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
        let notes = MPContentVerifier.dataStoreID(appID: "com.example.notes", publicKey: publisherKey)
        let repeated = MPContentVerifier.dataStoreID(appID: "com.example.notes", publicKey: publisherKey)
        let otherApp = MPContentVerifier.dataStoreID(appID: "com.example.tasks", publicKey: publisherKey)
        let otherPublisher = MPContentVerifier.dataStoreID(appID: "com.example.notes", publicKey: otherKey)

        XCTAssertEqual(notes, repeated)
        XCTAssertNotEqual(notes, otherApp)
        XCTAssertNotEqual(notes, otherPublisher)
        XCTAssertNotEqual(otherApp, otherPublisher)
    }

    private func catalogEntry(key: Curve25519.Signing.PrivateKey) throws -> MPCatalogEntry {
        MPCatalogEntry(
            id: "com.example.notes", code: "notes", name: "Notes", summary: "Test publisher",
            source: try XCTUnwrap(URL(string: "https://publisher.example.com/notes.json")),
            publicKey: key.publicKey.rawRepresentation
        )
    }

    private func payload(
        id: String = "com.example.notes", release: Int = 3,
        document: String = "<p>Original notes</p>", origins: [String] = []
    ) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "schema": 1, "id": id, "name": "Notes", "release": release,
            "format": "web", "document": document, "networkOrigins": origins,
        ], options: [.sortedKeys])
    }

    private func envelope(payload: Data, signature: Data) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "payload": payload.base64EncodedString(), "signature": signature.base64EncodedString(),
        ])
    }

    private func verifiedContent(
        key: Curve25519.Signing.PrivateKey, release: Int = 3,
        document: String = "<p>Original notes</p>", origins: [String] = []
    ) throws -> MPContent {
        let bytes = try payload(release: release, document: document, origins: origins)
        return try MPContentVerifier.verify(
            envelope(payload: bytes, signature: key.signature(for: bytes)),
            publisher: catalogEntry(key: key)
        )
    }
}
