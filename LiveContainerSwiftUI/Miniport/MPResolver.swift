// MPResolver.swift — Miniport source resolution.
//
// Foundation-only. Resolves a pasted source input (direct manifest URL,
// github:owner/repo[@ref], https://github.com/owner/repo, or a short code
// against a user-configured registry) to an `MPManifest` fetched as JSON.
//
// Security posture:
// - HTTPS only; plain HTTP is accepted solely for loopback/private-LAN
//   addresses AND only when the caller opted in with `allowLocalHTTP: true`.
// - Never public-HTTP: any non-loopback, non-private-IP http URL is rejected.
// - Userinfo (credentials) in URLs is rejected outright.
// - Path traversal ("..", percent-encoded variants) is rejected.
// - GitHub repos resolve to raw.githubusercontent.com pinned at the ref root.
// - Response bodies larger than 1 MiB are rejected.
// - Relative URLs inside a manifest are normalized against the URL the
//   manifest was actually fetched from, then re-validated by the same rules.
// - Resolution never executes, installs, or launches anything.

import Foundation

/// Widget presentation fields advertised by a miniport.
public struct MPWidget: Codable, Equatable, Hashable, Sendable {
    public var title: String?
    public var subtitle: String?
    public var value: String?
    public var unit: String?

    public init(title: String? = nil, subtitle: String? = nil, value: String? = nil, unit: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.value = value
        self.unit = unit
    }

    enum CodingKeys: String, CodingKey {
        case title, subtitle, value, unit
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // `value` may be encoded as a number or a string in the wild.
        if let s = try? c.decode(String.self, forKey: .value) {
            value = s
        } else if let n = try? c.decode(Double.self, forKey: .value) {
            if n == n.rounded() && abs(n) < 1e15 {
                value = String(Int64(n))
            } else {
                value = String(n)
            }
        } else {
            value = nil
        }
        title = try c.decodeIfPresent(String.self, forKey: .title)
        subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle)
        unit = try c.decodeIfPresent(String.self, forKey: .unit)
    }
}

/// Runtime family a miniport ships for.
public enum MPRuntime: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case native
    case ipa
    case expo
    case crepus
    case web
}

/// A resolved miniport manifest.
public struct MPManifest: Codable, Equatable, Sendable {
    public var version: Int
    public var id: String
    public var name: String
    public var runtime: MPRuntime
    public var artifact: URL?
    public var devURL: URL?
    public var bundleIdentifier: String?
    public var sha256: String?
    public var widget: MPWidget?

    public init(
        version: Int = 1,
        id: String,
        name: String,
        runtime: MPRuntime,
        artifact: URL? = nil,
        devURL: URL? = nil,
        bundleIdentifier: String? = nil,
        sha256: String? = nil,
        widget: MPWidget? = nil
    ) {
        self.version = version
        self.id = id
        self.name = name
        self.runtime = runtime
        self.artifact = artifact
        self.devURL = devURL
        self.bundleIdentifier = bundleIdentifier
        self.sha256 = sha256
        self.widget = widget
    }

    enum CodingKeys: String, CodingKey {
        case version, id, name, runtime, artifact, devURL, bundleIdentifier, sha256, widget
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Manifest version: required and must be 1. `= 1` in the task refers
        // to the expected schema version; malformed manifests still throw.
        let rawVersion = try c.decode(Int.self, forKey: .version)
        guard rawVersion == 1 else {
            throw MPResolverError.manifestVersionUnsupported(rawVersion)
        }
        version = rawVersion
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        runtime = try c.decode(MPRuntime.self, forKey: .runtime)
        artifact = try MPResolver.decodeURLFieldIfPresent(c, forKey: .artifact)
        devURL = try MPResolver.decodeURLFieldIfPresent(c, forKey: .devURL)
        bundleIdentifier = try c.decodeIfPresent(String.self, forKey: .bundleIdentifier)
        sha256 = try c.decodeIfPresent(String.self, forKey: .sha256)
        widget = try c.decodeIfPresent(MPWidget.self, forKey: .widget)
    }
}

/// Descriptive resolution failures.
public enum MPResolverError: LocalizedError, Equatable, CustomStringConvertible, Sendable {
    case emptyInput
    case unsupportedScheme(String)
    case publicHTTPNotAllowed(URL)
    case credentialsNotAllowed(URL)
    case pathTraversal(URL)
    case malformedGitHubInput(String)
    case malformedShortCode(String)
    case registryRequired
    case registryInsecure(URL)
    case devURLNotAllowed(URL, String)
    case artifactNotAllowed(URL, String)
    case invalidManifestURL(URL, String)
    case manifestTooLarge(URL, Int)
    case httpStatus(Int, URL)
    case invalidManifestJSON(URL, String)
    case manifestVersionUnsupported(Int)
    case runtimeFieldMismatch(MPManifest)

    public var errorDescription: String? { description }

    public var description: String {
        switch self {
        case .emptyInput:
            return "Source input is empty."
        case .unsupportedScheme(let scheme):
            return "Unsupported URL scheme '\(scheme)'. Use https, or github:owner/repo."
        case .publicHTTPNotAllowed(let url):
            return "Plain HTTP is only allowed for localhost or private-LAN addresses in developer mode: \(url.absoluteString)"
        case .credentialsNotAllowed(let url):
            return "URLs with embedded credentials are not allowed: \(url.absoluteString)"
        case .pathTraversal(let url):
            return "URL path contains traversal segments: \(url.absoluteString)"
        case .malformedGitHubInput(let s):
            return "Malformed GitHub source. Expected github:owner/repo[@ref] or https://github.com/owner/repo, got: \(s)"
        case .malformedShortCode(let s):
            return "Malformed short code: \(s). Use letters and digits, 1-32 characters."
        case .registryRequired:
            return "A short code requires a registry base URL."
        case .registryInsecure(let url):
            return "Registry base must be HTTPS (or opt-in local HTTP): \(url.absoluteString)"
        case .devURLNotAllowed(let url, let why):
            return "devURL not allowed for this manifest (\(why)): \(url.absoluteString)"
        case .artifactNotAllowed(let url, let why):
            return "artifact URL not allowed (\(why)): \(url.absoluteString)"
        case .invalidManifestURL(let url, let why):
            return "Invalid manifest URL (\(why)): \(url.absoluteString)"
        case .manifestTooLarge(let url, let bytes):
            return "Manifest exceeds the 1 MiB limit (\(bytes) bytes): \(url.absoluteString)"
        case .httpStatus(let status, let url):
            return "Unexpected HTTP status \(status) fetching \(url.absoluteString)"
        case .invalidManifestJSON(let url, let why):
            return "Manifest at \(url.absoluteString) is not valid miniport JSON: \(why)"
        case .manifestVersionUnsupported(let v):
            return "Manifest version \(v) is not supported; expected 1."
        case .runtimeFieldMismatch(let m):
            return "Manifest '\(m.id)' fields do not match runtime '\(m.runtime.rawValue)'."
        }
    }
}

/// Resolves Miniport source inputs to manifests. Foundation-only; sessions
/// are injectable so URLProtocol-based tests can intercept traffic.
public enum MPResolver {

    public static let manifestFileName = "miniport.json"
    public static let maxManifestBytes = 1_048_576 // 1 MiB

    /// Maps a pasted source input to the concrete manifest URL.
    ///
    /// - Parameters:
    ///   - input: direct https URL to a miniport.json, `github:owner/repo`
    ///     (optional `@ref`, default repository `HEAD`), `https://github.com/owner/repo`,
    ///     or a short code (letters/digits, 1-32 chars).
    ///   - registry: user-configured HTTPS registry base for short codes;
    ///     the code is appended as `/{code}.json`.
    ///   - allowLocalHTTP: developer-mode opt-in permitting plain HTTP for
    ///     loopback (localhost/127.0.0.1/::1) and private-LAN addresses only.
    public static func sourceURL(
        input: String,
        registry: URL?,
        allowLocalHTTP: Bool
    ) throws -> URL {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw MPResolverError.emptyInput }

        if trimmed.lowercased().hasPrefix("github:") {
            return try githubRawURL(fromGitHub: String(trimmed.dropFirst(7)))
        }
        if looksLikeURL(trimmed), let url = URL(string: trimmed) {
            try validateManifestURL(url, allowLocalHTTP: allowLocalHTTP)
            if let repoSpec = githubRepoSpec(fromWebURL: url) {
                return try githubRawURL(fromGitHub: repoSpec)
            }
            return url
        }
        return try registryURL(code: trimmed, registry: registry, allowLocalHTTP: allowLocalHTTP)
    }

    /// Fetches and validates the manifest for a pasted source input.
    public static func resolve(
        input: String,
        registry: URL?,
        allowLocalHTTP: Bool,
        session: URLSession = .shared
    ) async throws -> MPManifest {

        let url = try sourceURL(input: input, registry: registry, allowLocalHTTP: allowLocalHTTP)
        return try await fetchManifest(url: url, session: session, allowLocalHTTP: allowLocalHTTP)
    }

    /// Decodes an optional URL field; absent stays nil, malformed throws.
    static func decodeURLFieldIfPresent(_ c: KeyedDecodingContainer<MPManifest.CodingKeys>, forKey key: MPManifest.CodingKeys) throws -> URL? {
        guard let s = try c.decodeIfPresent(String.self, forKey: key) else { return nil }
        guard let url = URL(string: s) else {
            throw MPResolverError.invalidManifestURL(URL(fileURLWithPath: "/dev/null"), "malformed URL string '\(s)'")
        }
        return url
    }
    // MARK: - Fetch

    /// Fetches, size-checks and decodes a manifest from `url`.
    public static func fetchManifest(
        url: URL,
        session: URLSession,
        allowLocalHTTP: Bool = false
    ) async throws -> MPManifest {
        try validateManifestURL(url, allowLocalHTTP: allowLocalHTTP)

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data = try await MPHTTP.data(for: request, session: session)
        return try decodeManifest(data: data, fetchedFrom: url, allowLocalHTTP: allowLocalHTTP)
    }

    /// Decodes manifest bytes, normalizing relative URLs against
    /// `fetchedFrom` and re-validating them.
    public static func decodeManifest(
        data: Data,
        fetchedFrom: URL,
        allowLocalHTTP: Bool = false
    ) throws -> MPManifest {
        try validateManifestURL(fetchedFrom, allowLocalHTTP: allowLocalHTTP)
        guard data.count <= maxManifestBytes else { throw MPResolverError.manifestTooLarge(fetchedFrom, data.count) }
        let decoder = JSONDecoder()
        let raw: MPManifest
        do {
            raw = try decoder.decode(MPManifest.self, from: data)
        } catch let e as MPResolverError {
            throw e
        } catch {
            throw MPResolverError.invalidManifestJSON(fetchedFrom, String(describing: error))
        }
        var manifest = raw

        // Relative URLs are normalized against where the manifest actually
        // came from, then re-validated with the same URL rules.
        if let a = manifest.artifact {
            manifest.artifact = try normalizeAndValidate(a, base: fetchedFrom)
        }
        if let d = manifest.devURL {
            let resolved: URL
            if d.scheme != nil {
                resolved = d
            } else {
                resolved = try normalizeAndValidate(d, base: fetchedFrom)
            }
            try validateDevURL(resolved, runtime: manifest.runtime, allowLocalHTTP: allowLocalHTTP)
            manifest.devURL = resolved
        }
        if let artifact = manifest.artifact {
            if manifest.runtime == .ipa {
                try validateArtifactURL(artifact, allowLocalHTTP: allowLocalHTTP)
            } else {
                try validateManifestURL(artifact, allowLocalHTTP: allowLocalHTTP)
            }
        }
        try validateRuntimeFields(manifest)
        return manifest
    }

    // MARK: - URL validation

    static func validateManifestURL(_ url: URL, allowLocalHTTP: Bool) throws {
        guard let scheme = url.scheme?.lowercased() else {
            throw MPResolverError.unsupportedScheme("(none)")
        }
        guard scheme == "https" || scheme == "http" else {
            throw MPResolverError.unsupportedScheme(scheme)
        }
        guard let host = url.host, !host.isEmpty else { throw URLError(.badURL) }
        if url.user != nil || url.password != nil {
            throw MPResolverError.credentialsNotAllowed(url)
        }
        try rejectTraversal(url)
        if scheme == "http" {
            guard allowLocalHTTP, isLoopbackOrPrivateHost(url.host) else {
                throw MPResolverError.publicHTTPNotAllowed(url)
            }
        }
    }

    /// Validates a devURL: exp:// and exps:// accepted only for expo runtime;
    /// http(s) accepted under the manifest-URL rules; javascript:/file: and
    /// everything else rejected.
    static func validateDevURL(_ url: URL, runtime: MPRuntime, allowLocalHTTP: Bool) throws {
        if url.user != nil || url.password != nil { throw MPResolverError.credentialsNotAllowed(url) }
        try rejectTraversal(url)
        guard let scheme = url.scheme?.lowercased() else {
            throw MPResolverError.devURLNotAllowed(url, "no scheme")
        }
        if ["http", "https", "exp", "exps"].contains(scheme), url.host?.isEmpty != false {
            throw URLError(.badURL)
        }
        switch scheme {
        case let scheme where scheme.hasPrefix("exp+"):
            guard runtime == .expo, url.host == "expo-development-client",
                  let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value,
                  let endpoint = URL(string: value) else {
                throw MPResolverError.devURLNotAllowed(url, "expected an Expo development-client URL with a server endpoint")
            }
            try validateManifestURL(endpoint, allowLocalHTTP: allowLocalHTTP)
        case "exp", "exps":
            guard runtime == .expo else {
                throw MPResolverError.devURLNotAllowed(url, "exp:// scheme requires expo runtime")
            }
        case "https", "http":
            // http(s) dev URLs follow the manifest-URL rules.
            if scheme == "http" {
                guard allowLocalHTTP, isLoopbackOrPrivateHost(url.host) else {
                    throw MPResolverError.publicHTTPNotAllowed(url)
                }
            }
        default:
            throw MPResolverError.devURLNotAllowed(url, "scheme '\(scheme)' is not allowed")
        }
    }

    /// Validates an artifact URL: IPA files over https, or explicitly
    /// opted-in plain HTTP on loopback/private LAN.
    static func validateArtifactURL(_ url: URL, allowLocalHTTP: Bool) throws {
        guard let scheme = url.scheme?.lowercased() else {
            throw MPResolverError.artifactNotAllowed(url, "no scheme")
        }
        switch scheme {
        case "https":
            break
        case "http":
            guard allowLocalHTTP, isLoopbackOrPrivateHost(url.host) else {
                throw MPResolverError.publicHTTPNotAllowed(url)
            }
        default:
            throw MPResolverError.artifactNotAllowed(url, "scheme '\(scheme)' is not allowed")
        }
        if url.user != nil || url.password != nil {
            throw MPResolverError.credentialsNotAllowed(url)
        }
        try rejectTraversal(url)
        let ext = url.pathExtension.lowercased()
        guard ext == "ipa" else {
            throw MPResolverError.artifactNotAllowed(url, "file extension must be .ipa")
        }
    }

    // MARK: - GitHub

    /// `owner/repo[@ref]` → https://raw.githubusercontent.com/owner/repo/ref/miniport.json
    static func githubRawURL(fromGitHub spec: String) throws -> URL {
        let trimmed = spec.trimmingCharacters(in: .whitespaces)
        let parts = trimmed.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
        let ownerRepo = parts.first.map(String.init) ?? ""
        let ref = parts.count > 1 ? String(parts[1]) : "HEAD"

        let comps = ownerRepo.split(separator: "/", omittingEmptySubsequences: false)
        guard comps.count == 2 else {
            throw MPResolverError.malformedGitHubInput("github:\(trimmed)")
        }
        let owner = String(comps[0])
        let repo = String(comps[1])
        for label in [owner, repo] {
            guard isValidGitHubSegment(label) else {
                throw MPResolverError.malformedGitHubInput("github:\(trimmed)")
            }
        }
        guard isValidGitHubRef(ref) else {
            throw MPResolverError.malformedGitHubInput("github:\(trimmed)")
        }
        // Preserve ref slashes, but escape literal %, # and other URL syntax.
        var url = URLComponents()
        url.scheme = "https"
        url.host = "raw.githubusercontent.com"
        url.path = "/\(owner)/\(repo)/\(ref)/\(manifestFileName)"
        guard let result = url.url else {
            throw MPResolverError.malformedGitHubInput("github:\(trimmed)")
        }
        return result
    }

    /// Maps https://github.com/owner/repo[/...] to "owner/repo" when the
    /// URL is a plain repo page; nil otherwise (fall through to fetch).
    static func githubRepoSpec(fromWebURL url: URL) -> String? {
        guard url.host?.lowercased() == "github.com" else { return nil }
        let segments = url.path.split(separator: "/", omittingEmptySubsequences: true)
        guard segments.count == 2 else { return nil }
        let owner = String(segments[0])
        let repo = String(segments[1])
        guard isValidGitHubSegment(owner), isValidGitHubSegment(repo) else { return nil }
        return "\(owner)/\(repo)"
    }

    static func isValidGitHubSegment(_ s: String) -> Bool {
        guard !s.isEmpty, s.count <= 100 else { return false }
        // No dot-only segments: ".." must never parse as owner/repo/ref.
        guard s != ".", s != ".." else { return false }
        // GitHub owner/repo names: alphanumerics, hyphen, underscore, period;
        // no traversal, no whitespace, no "@"/":" which could smuggle a ref/host.
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._")
        return s.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    static func isValidGitHubRef(_ ref: String) -> Bool {
        guard !ref.isEmpty, ref.utf8.count <= 255,
              !ref.hasPrefix("-"), !ref.hasSuffix("."),
              !ref.contains(".."), !ref.contains("@{") else { return false }
        let forbidden = CharacterSet(charactersIn: " ~^:?*[\\")
        guard ref.unicodeScalars.allSatisfy({
            $0.value > 0x20 && $0.value != 0x7f && !forbidden.contains($0)
        }) else { return false }
        return ref.split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
            !$0.isEmpty && !$0.hasPrefix(".") && !$0.hasSuffix(".lock")
        }
    }

    // MARK: - Short codes

    static func registryURL(
        code: String,
        registry: URL?,
        allowLocalHTTP: Bool
    ) throws -> URL {
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        guard !code.isEmpty, code.count <= 32,
              code.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw MPResolverError.malformedShortCode(code)
        }
        guard let registry else { throw MPResolverError.registryRequired }
        try validateManifestURL(registry, allowLocalHTTP: allowLocalHTTP)
        guard var comps = URLComponents(url: registry, resolvingAgainstBaseURL: false) else {
            throw MPResolverError.registryInsecure(registry)
        }
        let path = comps.percentEncodedPath
        comps.percentEncodedPath = (path.hasSuffix("/") ? String(path.dropLast()) : path)
            + "/\(code).json"
        guard let url = comps.url else {
            throw MPResolverError.registryInsecure(registry)
        }
        try rejectTraversal(url)
        return url
    }


    static func looksLikeURL(_ s: String) -> Bool {
        let lower = s.lowercased()
        return lower.hasPrefix("https://") || lower.hasPrefix("http://")
    }

    static func rejectTraversal(_ url: URL) throws {
        // URL.path normalizes ".." segments away; parse the literal string
        // instead so traversal cannot hide behind CFURL resolution.
        let raw = url.absoluteString
        guard let comps = URLComponents(string: raw) else { return }
        for path in [comps.path, comps.percentEncodedPath.removingPercentEncoding ?? comps.percentEncodedPath] {
            for segment in path.split(separator: "/") {
                if segment == ".." || segment == "." {
                    throw MPResolverError.pathTraversal(url)
                }
            }
        }
    }

    static func isLoopbackOrPrivateHost(_ host: String?) -> Bool {
        guard var host = host?.lowercased() else { return false }
        if host.hasSuffix(".") { host.removeLast() }
        if host == "localhost" || host == "::1" || host.hasSuffix(".localhost") || host.hasSuffix(".local") {
            return true
        }
        // Require a complete canonical IPv4 literal, not numeric labels in
        // a DNS name or an ambiguous octal/short-form address.
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, parts.allSatisfy({
            guard let octet = UInt8($0) else { return false }
            return String(octet) == $0
        }), let a = UInt8(parts[0]), let b = UInt8(parts[1]) else { return false }
        if a == 127 || a == 10 { return true }
        if a == 172, (16...31).contains(b) { return true }
        if a == 192, b == 168 { return true }
        return false
    }

    static func normalizeAndValidate(_ url: URL, base fetchedFrom: URL) throws -> URL {
        if url.scheme != nil {
            try validateManifestURL(url, allowLocalHTTP: true)
            return url
        }
        // Relative refs must stay inside the manifest directory: reject
        // dot segments before RFC 3986 resolution folds them away.
        for segment in url.path.split(separator: "/") {
            if segment == ".." || segment == "." {
                throw MPResolverError.pathTraversal(url)
            }
        }
        guard let resolved = URL(string: url.absoluteString, relativeTo: fetchedFrom),
              let absolute = resolved.absoluteURL as URL? else {
            throw MPResolverError.invalidManifestURL(url, "cannot resolve relative URL")
        }
        try validateManifestURL(absolute, allowLocalHTTP: true)
        return absolute
    }

    /// Cross-field checks between runtime and typed fields.
    static func validateRuntimeFields(_ manifest: MPManifest) throws {
        switch manifest.runtime {
        case .ipa:
            if let a = manifest.artifact {
                try validateArtifactURL(a, allowLocalHTTP: true)
            }
        case .expo:
            if let d = manifest.devURL {
                try validateDevURL(d, runtime: .expo, allowLocalHTTP: true)
            }
        case .native, .crepus, .web:
            break
        }
    }

    // Keep the shared session configurable for URLProtocol tests.
    static func makeSession(protocolClasses: [AnyClass]? = nil) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        if let protocolClasses {
            config.protocolClasses = protocolClasses
        }
        return URLSession(configuration: config)
    }
}
