import Foundation

/// Development documents stay bounded and never follow an unreviewed redirect.
enum MPHTTP {
    static func data(for request: URLRequest, session: URLSession = .shared) async throws -> Data {
        guard let url = request.url else { throw URLError(.badURL) }
        let (bytes, response) = try await session.bytes(for: request, delegate: NoRedirect())
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw MPResolverError.httpStatus((response as? HTTPURLResponse)?.statusCode ?? -1, url)
        }
        let limit = MPResolver.maxManifestBytes
        guard response.expectedContentLength <= limit else {
            throw MPResolverError.manifestTooLarge(url, Int(response.expectedContentLength))
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw MPResolverError.manifestTooLarge(url, data.count + 1) }
            data.append(byte)
        }
        return data
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
