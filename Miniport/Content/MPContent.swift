import CryptoKit
import Foundation
#if SWIFT_PACKAGE
import MiniportCore
#endif

public struct MPCatalogEntry: Codable, Identifiable, Sendable {
    public let id: String
    public let code: String
    public let name: String
    public let summary: String
    public let source: URL
    public let publicKey: Data

    public init(id: String, code: String, name: String, summary: String, source: URL, publicKey: Data) {
        self.id = id; self.code = code; self.name = name; self.summary = summary
        self.source = source; self.publicKey = publicKey
    }
}

/// Downloaded documents select only these already-compiled renderers.
public struct MPContent: Codable, Equatable, Sendable {
    public enum Format: String, Codable, Sendable { case native, web, crepus }
    public let schema: Int
    public let id: String
    public let name: String
    public let release: Int
    public let format: Format
    public let document: String
    public let networkOrigins: [String]?
    public let widget: MPWidget?
}

public enum MPContentError: LocalizedError {
    case rejected(String)
    public var errorDescription: String? {
        switch self { case .rejected(let reason): return reason }
    }
}

/// The signature covers the original payload bytes, never re-encoded JSON.
public enum MPContentVerifier {
    private struct Envelope: Decodable { let payload: Data; let signature: Data }

    public static func verify(_ envelope: Data, publisher: MPCatalogEntry) throws -> MPContent {
        guard envelope.count <= 1_048_576 else { throw MPContentError.rejected("Package exceeds 1 MiB.") }
        let signed = try JSONDecoder().decode(Envelope.self, from: envelope)
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: publisher.publicKey)
        guard key.isValidSignature(signed.signature, for: signed.payload) else {
            throw MPContentError.rejected("Package signature does not match this app's catalog publisher.")
        }
        let content = try JSONDecoder().decode(MPContent.self, from: signed.payload)
        guard content.schema == 1, content.id == publisher.id, content.release > 0,
              !content.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !content.document.isEmpty else {
            throw MPContentError.rejected("Package identity, version, or document is invalid.")
        }
        for origin in content.networkOrigins ?? [] {
            guard let url = URLComponents(string: origin), url.scheme == "https",
                  url.host?.isEmpty == false, url.user == nil, url.password == nil,
                  url.host?.contains("*") == false,
                  url.percentEncodedPath.isEmpty, url.query == nil, url.fragment == nil,
                  !origin.contains("'"), !origin.contains("\""),
                  !origin.contains(where: { $0.isWhitespace || $0 == ";" || $0 == "<" || $0 == ">" }) else {
                throw MPContentError.rejected("Network permissions must list exact HTTPS origins, without paths.")
            }
        }
        return content
    }

    public static func checkUpdate(from previous: MPContent, to next: MPContent) throws {
        guard previous.id == next.id, next.release >= previous.release,
              next.release != previous.release || next == previous else {
            throw MPContentError.rejected("This package would roll back or replace an immutable release. Publish a higher release number.")
        }
    }

    public static func dataStoreID(appID: String, publicKey: Data) -> UUID {
        let hash = Array(SHA256.hash(data: publicKey + Data(appID.utf8)))
        return UUID(uuid: (hash[0], hash[1], hash[2], hash[3], hash[4], hash[5], hash[6], hash[7],
                           hash[8], hash[9], hash[10], hash[11], hash[12], hash[13], hash[14], hash[15]))
    }

    /// A second CSP in app content can tighten this policy, but cannot relax it.
    public static func webDocument(_ content: MPContent, networkAllowed: Bool) -> String {
        let origins = networkAllowed ? (content.networkOrigins ?? []).joined(separator: " ") : ""
        let connect = origins.isEmpty ? "'none'" : origins
        let policy = "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; connect-src \(connect); frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'"
        return "<!doctype html><html><head><meta http-equiv=\"Content-Security-Policy\" content=\"\(policy)\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"></head><body>\(content.document)</body></html>"
    }
}
