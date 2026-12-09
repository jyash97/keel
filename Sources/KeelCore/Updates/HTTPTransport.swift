// HTTPTransport.swift
// Layer: KeelCore / Updates / services (network).
// The one way Keel talks to the network, kept behind a tiny protocol so tests can fake it. It has two
// callers: the update check (a GET) and, only after the user opts in, the usage stats client (a POST with a
// JSON body; see Analytics/AnalyticsClient.swift). The only other connection is "Update now", after that click: it
// downloads the release's two files from GitHub with its own session (the app's Updates/UpdateInstaller.swift).
//
// The real transport (`URLSessionTransport`) is deliberately plain:
//   - an ephemeral session: no cookies, no disk cache, no credentials stored
//   - 15 seconds for the whole request
//   - redirects: only to the same host over https, and only for a GET (a POST that is answered with a
//     redirect gets the 3xx answer as it is, which the stats client counts as a failed send)
//   - an answer larger than 256 KB (declared or received) is stopped while it arrives and counts as no answer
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

/// What one task has received so far. Touched only under `TransportDelegate.lock`.
private final class Collected {
    var response: HTTPURLResponse?
    var body = Data()
    var tooLarge = false
    let finish: (Result<HTTPResponse, Error>) -> Void

    init(finish: @escaping (Result<HTTPResponse, Error>) -> Void) {
        self.finish = finish
    }
}

/// The session's delegate:
///   - allows a redirect only for a GET, to the same host, over https. Anything else gets the 3xx answer as
///     it is, and the update check treats it as "could not ask";
///   - collects each answer and stops it as soon as it is larger than `maxBytes` (declared or received), so
///     a server that sends far more than a small JSON file can never fill the memory.
private final class TransportDelegate: NSObject, URLSessionDataDelegate {
    let maxBytes: Int
    private let lock = NSLock()
    private var tasks: [Int: Collected] = [:]

    init(maxBytes: Int) {
        self.maxBytes = maxBytes
    }

    func register(_ task: URLSessionTask, finish: @escaping (Result<HTTPResponse, Error>) -> Void) {
        lock.lock()
        tasks[task.taskIdentifier] = Collected(finish: finish)
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        let original = task.originalRequest
        let ok = request.url?.scheme?.lowercased() == "https"
            && request.url?.host?.lowercased() == original?.url?.host?.lowercased()
            && (original?.httpMethod ?? "GET") == "GET"
        completionHandler(ok ? request : nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        lock.lock()
        let entry = tasks[dataTask.taskIdentifier]
        entry?.response = response as? HTTPURLResponse
        if response.expectedContentLength > Int64(maxBytes) { entry?.tooLarge = true }
        let stop = entry?.tooLarge ?? true
        lock.unlock()
        completionHandler(stop ? .cancel : .allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        var stop = true
        if let entry = tasks[dataTask.taskIdentifier], !entry.tooLarge {
            if entry.body.count + data.count > maxBytes {
                entry.tooLarge = true
            } else {
                entry.body.append(data)
                stop = false
            }
        }
        lock.unlock()
        if stop { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let entry = tasks.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
        guard let done = entry else { return }
        if done.tooLarge {
            done.finish(.failure(URLError(.dataLengthExceedsMaximum)))
        } else if error == nil, let http = done.response {
            done.finish(.success(HTTPResponse(status: http.statusCode, body: done.body,
                                              contentType: http.value(forHTTPHeaderField: "Content-Type"))))
        } else if let http = done.response, (300..<400).contains(http.statusCode) {
            // A refused redirect: the 3xx answer as it is.
            done.finish(.success(HTTPResponse(status: http.statusCode, body: done.body,
                                              contentType: http.value(forHTTPHeaderField: "Content-Type"))))
        } else {
            done.finish(.failure(error ?? URLError(.badServerResponse)))
        }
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
    /// No answer Keel expects is anywhere near this: the version file is at most 64 KB, a stats answer a
    /// few bytes. A larger answer is stopped while it arrives and counts as no answer.
    public static let defaultMaxResponseBytes = 256 * 1024

    private let session: URLSession
    private let delegate: TransportDelegate
    private let timeout: TimeInterval

    public init(timeout: TimeInterval = 15, maxResponseBytes: Int = URLSessionTransport.defaultMaxResponseBytes) {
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
        let sessionDelegate = TransportDelegate(maxBytes: max(1, maxResponseBytes))
        delegate = sessionDelegate
        session = URLSession(configuration: configuration, delegate: sessionDelegate, delegateQueue: nil)
    }

    deinit {
        // A URLSession keeps its delegate and the network stack alive until it is invalidated.
        session.finishTasksAndInvalidate()
    }

    public func perform(_ request: URLRequest) -> Result<HTTPResponse, Error> {
        let box = ResultBox()
        let done = DispatchSemaphore(value: 0)
        // No completion handler: the delegate collects the answer (and stops one that is too large).
        let task = session.dataTask(with: request)
        delegate.register(task) { result in
            box.set(result)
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
