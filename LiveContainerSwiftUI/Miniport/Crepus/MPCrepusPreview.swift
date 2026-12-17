//
//  MPCrepusPreview.swift
//  LiveContainerSwiftUI
//
//  Live preview of a Crepus View IR document fetched from an HTTP(S) endpoint.
//
//  This file is original to this fork. It embeds the ported Crepus renderer
//  (CrepusViewIrModels.swift / CrepusViewIrTreeView.swift) and adds:
//    - HTTP(S) IR loading capped at 1 MiB
//    - visible loading / error / content states with manual refresh
//    - optional auto-refresh every 2 s while the view is visible (single
//      cancellable task, requests never overlap)
//
//  The view is fully native SwiftUI — no WKWebView, no JavaScript, no
//  .swift source execution. Only JSON View IR is fetched and decoded with
//  the ported Crepus model. Button actions are reported through
//  `onAction`; there is no Rust callback execution here.
//

import Foundation
import SwiftUI
import CryptoKit

public enum MPCrepusIRError: LocalizedError {
    case tooLarge(limit: Int)
    case badStatus(code: Int)
    case decode(Error)

    public var errorDescription: String? {
        switch self {
        case .tooLarge(let limit):
            return "IR document exceeds \(limit / 1024) KiB limit"
        case .badStatus(let code):
            return "Server returned HTTP \(code)"
        case .decode(let error):
            return "Invalid View IR: \(error.localizedDescription)"
        }
    }
}

/// Fetches and decodes a Crepus View IR document from an HTTP(S) endpoint.
///
/// The endpoint must answer with a JSON View IR document
/// (`{"version": N, "root": [...]}` per the Crepus View IR contract).
/// Responses larger than 1 MiB are rejected before decoding.
public enum MPCrepusIRLoader {
    public static let maxBytes = 1 * 1024 * 1024
    /// IR schema version the ported reference renderer decodes (fixture `version` field).
    public static let supportedIRVersion = 3

    public static func load(from url: URL, session: URLSession = .shared) async throws -> ViewIr {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let data = try await MPHTTP.data(for: request, session: session)
        let ir = try decode(data)
        let file = cacheURL(url)
        // An optional offline cache must not discard a valid live response.
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic, .completeFileProtection])
        return ir
    }

    static func cached(_ url: URL) throws -> ViewIr {
        try decode(Data(contentsOf: cacheURL(url)))
    }

    private static func cacheURL(_ url: URL) -> URL {
        let key = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MiniportIR").appendingPathComponent(key + ".json")
    }

    private static func decode(_ data: Data) throws -> ViewIr {
        do {
            let ir = try JSONDecoder().decode(ViewIr.self, from: data)
            guard ir.version == supportedIRVersion else { throw URLError(.cannotDecodeContentData) }
            return ir
        } catch {
            throw MPCrepusIRError.decode(error)
        }
    }
}

/// Native live preview of a Crepus View IR document.
///
/// Fetches JSON View IR from `url`, decodes it with the ported Crepus
/// model, and renders `ViewIrRootView`. Shows a loading indicator, an
/// error state with retry, and keeps the last good render during
/// background refreshes. With `autoRefresh: true` it re-fetches every 2 s
/// while visible; the whole loop lives in one `.task(id:)` cancelled on
/// disappear, and a poll tick that lands while a load is in flight is
/// dropped, so requests never overlap.
///
/// - Parameters:
///   - url: IR endpoint (LAN http or https).
///   - autoRefresh: poll every 2 s while visible. Default `false`.
///   - onAction: called with a button's `onClick` identifier from the IR.
///     The reference renderer only carries these opaque strings — there is
///     no callback dispatch into Rust or any other runtime here.
public struct MPCrepusPreview: View {
    public enum Phase {
        case idle
        case loading
        case loaded(ViewIr)
        case failed(String)
    }

    private let url: URL
    private let autoRefresh: Bool
    private let onAction: ((String) -> Void)?
    @State private var phase: Phase = .idle
    @State private var isFetching = false
    @State private var cached = false

    public init(url: URL, autoRefresh: Bool = false, onAction: ((String) -> Void)? = nil) {
        self.url = url
        self.autoRefresh = autoRefresh
        self.onAction = onAction
    }

    public var body: some View {
        Group {
            switch phase {
            case .idle, .loading:
                ProgressView("Loading preview…")
            case .loaded(let ir):
                VStack(alignment: .leading, spacing: 8) {
                    if cached { Text("Using last saved preview").font(.caption).foregroundStyle(.secondary) }
                    Text("Native IR preview · interactive app logic requires a compiled runtime")
                        .font(.caption).foregroundStyle(.secondary)
                    ViewIrRootView(ir: ir, onAction: onAction)
                }
            case .failed(let message):
                errorView(message)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .toolbar { Button("Refresh") { Task { await load() } } }
        .task(id: url) {
            await load()
            guard autoRefresh else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { break }
                await load()
            }
        }
    }

    private func errorView(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Preview unavailable", systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Button {
                Task { await load() }
            } label: {
                Label("Retry", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    private func load() async {
        guard !isFetching else { return }
        isFetching = true
        defer { isFetching = false }
        if isAbsent { phase = .loading }
        do {
            let ir = try await MPCrepusIRLoader.load(from: url)
            guard !Task.isCancelled else { return }
            cached = false
            phase = .loaded(ir)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            if let ir = try? MPCrepusIRLoader.cached(url) {
                cached = true
                phase = .loaded(ir)
            } else { phase = .failed(error.localizedDescription) }
        }
    }

    private var isAbsent: Bool {
        if case .loaded = phase { return false }
        return true
    }
}

@available(iOS 17.0, macCatalyst 17.0, *)
#Preview("Crepus Preview") {
    MPCrepusPreview(
        url: URL(string: "http://127.0.0.1:8787/tally/ir.json")!,
        autoRefresh: true
    )
}
