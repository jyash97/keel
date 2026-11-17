// HTTPTransport.swift
// Layer: KeelCore / Updates / services (network).
// The one way Keel talks to the network, kept behind a tiny protocol so tests can fake it. It has two
// callers: the update check (a GET) and, only after the user opts in, the usage stats client (a POST with a
// JSON body; see Analytics/AnalyticsClient.swift). Nothing else in Keel opens a connection.
//
// The real transport (`URLSessionTransport`) is deliberately plain:
//   - an ephemeral session: no cookies, no disk cache, no credentials stored
//   - 15 seconds for the whole request
//   - redirects: only to the same host over https, and only for a GET (a POST that is answered with a
//     redirect gets the 3xx answer as it is, which the stats client counts as a failed send)
//   - two headers set by Keel: `User-Agent: Keel` and `Accept-Language: en` (so the app's version and the
//     Mac's language are not sent); URLSession adds its standard `Accept` and `Accept-Encoding`
// `perform` blocks until the answer or the timeout, so call it from a background queue, never main.
import Foundation

public struct HTTPResponse: Equatable {
    public var status: Int
    public var body: Data
    /// The `Content-Type` header of the answer, if any.
    public var contentType: String?

    public init(status: Int, body: Data, contentType: String? = nil) {
        self.status = status
        self.body = body
        self.contentType = contentType
    }
}

public protocol HTTPTransport {
    /// Sends the request and waits. A failure means no answer came (offline, timeout, TLS ...);
    /// an answer with an error status is a success here and is judged by the caller.
    func perform(_ request: URLRequest) -> Result<HTTPResponse, Error>
}

/// Allows a redirect only for a GET, to the same host, over https. Anything else gets the 3xx answer as it
/// is, and the update check treats it as "could not ask".
private final class RestrictedRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        let original = task.originalRequest
        let ok = request.url?.scheme?.lowercased() == "https"
            && request.url?.host?.lowercased() == original?.url?.host?.lowercased()
            && (original?.httpMethod ?? "GET") == "GET"
        completionHandler(ok ? request : nil)
    }
}

/// Holds the answer between the URLSession callback queue and the waiting caller.
private final class ResultBox {
    private let lock = NSLock()
    private var value: Result<HTTPResponse, Error>?

    func set(_ result: Result<HTTPResponse, Error>) {
        lock.lock()
        if value == nil { value = result }
        lock.unlock()
    }

    func get() -> Result<HTTPResponse, Error>? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

public final class URLSessionTransport: HTTPTransport {
    private let session: URLSession
    private let redirectGuard: RestrictedRedirects
    private let timeout: TimeInterval

    public init(timeout: TimeInterval = 15) {
        self.timeout = timeout
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        configuration.httpAdditionalHeaders = ["User-Agent": "Keel", "Accept-Language": "en"]
        let redirects = RestrictedRedirects()
        redirectGuard = redirects
        session = URLSession(configuration: configuration, delegate: redirects, delegateQueue: nil)
    }

    deinit {
        // A URLSession keeps its delegate and the network stack alive until it is invalidated.
        session.finishTasksAndInvalidate()
    }

    public func perform(_ request: URLRequest) -> Result<HTTPResponse, Error> {
        let box = ResultBox()
        let done = DispatchSemaphore(value: 0)
        let task = session.dataTask(with: request) { data, response, error in
            if let http = response as? HTTPURLResponse {
                box.set(.success(HTTPResponse(status: http.statusCode, body: data ?? Data(),
                                              contentType: http.value(forHTTPHeaderField: "Content-Type"))))
            } else {
                box.set(.failure(error ?? URLError(.badServerResponse)))
            }
            done.signal()
        }
        task.resume()
        if done.wait(timeout: .now() + timeout + 5) == .timedOut {
            task.cancel()
            box.set(.failure(URLError(.timedOut)))
        }
        return box.get() ?? .failure(URLError(.unknown))
    }
}
