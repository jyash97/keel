// UpdateClient.swift
// Layer: KeelCore / Updates / services (network, through HTTPTransport).
// Fetches the version file once. The request is a plain GET with no body and nothing in it but the
// address: no identifier, no version, no cookies. Blocks until the answer; call it from a background queue.
import Foundation

public enum UpdateFetchResult: Equatable {
    /// The file was read.
    case info(UpdateInfo)
    /// The server answered but the file is not a usable version file.
    case invalid
    /// No answer, or an error status.
    case unreachable
}

public final class UpdateClient {
    private let transport: HTTPTransport

    public init(transport: HTTPTransport = URLSessionTransport()) {
        self.transport = transport
    }

    public func fetch(_ url: URL) -> UpdateFetchResult {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.httpShouldHandleCookies = false
        switch transport.perform(request) {
        case .failure:
            return .unreachable
        case .success(let response):
            guard response.status == 200 else { return .unreachable }
            if let info = UpdateRules.parse(response.body),
               UpdateRules.isAllowedDownload(info.url, updateURL: url) { return .info(info) }
            return .invalid
        }
    }
}
