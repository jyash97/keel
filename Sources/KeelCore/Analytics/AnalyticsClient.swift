// AnalyticsClient.swift
// Layer: KeelCore / Analytics / service (network, through HTTPTransport).
// The in-memory queue and the PostHog batch request. Everything runs on ONE serial queue that the caller
// gives it (AppModel.analyticsQueue); no method blocks the caller except `flushAndWait`, which is only for
// quit and never waits longer than its timeout.
//
// The state decides everything:
//   .off          nothing is kept and nothing is sent; the queue is emptied
//   .holding      events wait in memory (never on disk, never sent) until the user decides
//   .sending(id)  events wait and are sent: when 30 are waiting, every 30 minutes (`tick`) and on quit
// The queue holds at most 500 events; the oldest are dropped. A failed send keeps the events and waits
// 5 minutes before the next try, so there is never a retry loop. No network object is created until the
// first real send (so a Mac that never opts in never builds a URLSession).
import Foundation

public enum AnalyticsState: Equatable {
    case off
    case holding
    case sending(id: String)
}

public final class AnalyticsClient {
    public static let maxQueued = 500
    public static let flushAt = 30
    public static let batchSize = 100
    public static let flushInterval: TimeInterval = 30 * 60
    public static let retryDelay: TimeInterval = 5 * 60

    private let key: String
    private let endpoint: URL
    private let queue: DispatchQueue
    private let makeTransport: () -> HTTPTransport

    // Touched only on `queue`.
    private var transport: HTTPTransport?
    private var events: [QueuedAnalyticsEvent] = []
    private var state: AnalyticsState = .off
    // Now, not distantPast: a launch waits the normal 30 minutes (or 30 events) before its first send.
    private var lastFlush = Date()
    /// Set at once (not on the queue) when stats are switched off, so a send loop that is already
    /// running stops before its next chunk instead of finishing up to 500 events under the old id.
    private let haltLock = NSLock()
    private var halted = false

    private func isHalted() -> Bool {
        haltLock.lock()
        defer { haltLock.unlock() }
        return halted
    }
    private var retryNotBefore = Date.distantPast

    /// Nil when the host cannot make a batch address.
    public init?(key: String, host: URL, queue: DispatchQueue,
                 makeTransport: @escaping () -> HTTPTransport = { URLSessionTransport() }) {
        guard let endpoint = AnalyticsRules.batchURL(host: host) else { return nil }
        self.key = key
        self.endpoint = endpoint
        self.queue = queue
        self.makeTransport = makeTransport
    }

    // MARK: - Called from any thread (each hops to the queue)

    /// Sets what is allowed. `.off` empties the queue; `.sending` keeps what is waiting (events held before
    /// the user said yes go out with the next flush).
    public func setState(_ newState: AnalyticsState) {
        haltLock.lock()
        halted = (newState == .off)
        haltLock.unlock()
        queue.async { [weak self] in
            guard let self = self else { return }
            self.state = newState
            if newState == .off { self.events.removeAll() }
        }
    }

    /// Queues one event (or holds it, or drops it, depending on the state).
    public func record(_ event: QueuedAnalyticsEvent, now: Date = Date()) {
        queue.async { [weak self] in
            guard let self = self else { return }
            switch self.state {
            case .off:
                return
            case .holding:
                self.events = AnalyticsRules.appending(event, to: self.events, limit: AnalyticsClient.maxQueued)
            case .sending:
                self.events = AnalyticsRules.appending(event, to: self.events, limit: AnalyticsClient.maxQueued)
                if self.events.count >= AnalyticsClient.flushAt { self.sendWaiting(now: now, ignoreBackoff: false) }
            }
        }
    }

    /// Called from the tick: sends what waits when the last flush was 30 minutes ago.
    public func tick(now: Date = Date()) {
        queue.async { [weak self] in
            guard let self = self, case .sending = self.state, !self.events.isEmpty else { return }
            if AnalyticsRules.isDue(last: self.lastFlush, interval: AnalyticsClient.flushInterval, now: now) {
                self.sendWaiting(now: now, ignoreBackoff: false)
            }
        }
    }

    /// Sends what waits now (right after the user opts in).
    public func flush(now: Date = Date()) {
        queue.async { [weak self] in self?.sendWaiting(now: now, ignoreBackoff: true) }
    }

    /// For quit: sends what waits and waits for the answer, but never longer than `timeout` seconds.
    public func flushAndWait(timeout: TimeInterval, now: Date = Date()) {
        let done = DispatchSemaphore(value: 0)
        queue.async { [weak self] in
            self?.sendWaiting(now: now, ignoreBackoff: true)
            done.signal()
        }
        _ = done.wait(timeout: .now() + timeout)
    }

    /// Waits until everything queued so far has run (tests).
    public func drain() {
        queue.sync {}
    }

    /// How many events wait (tests).
    public var queuedCount: Int {
        queue.sync { events.count }
    }

    /// The events that wait (tests).
    public var queuedEvents: [QueuedAnalyticsEvent] {
        queue.sync { events }
    }

    // MARK: - On the queue

    /// Sends the waiting events in chunks of up to 100, oldest first. Stops at the first failure and keeps
    /// what was not accepted. Blocks the queue (not the caller) until the answers come or time out.
    private func sendWaiting(now: Date, ignoreBackoff: Bool) {
        guard case .sending(let id) = state, !events.isEmpty else { return }
        if !ignoreBackoff && now < retryNotBefore { return }
        lastFlush = now
        let transport = self.transport ?? makeTransport()
        self.transport = transport
        while !events.isEmpty {
            if isHalted() { return }
            let chunk = Array(events.prefix(AnalyticsClient.batchSize))
            guard let body = AnalyticsRules.payload(key: key, distinctId: id, events: chunk) else {
                events.removeFirst(chunk.count)   // cannot be written as JSON: drop it rather than loop
                continue
            }
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.httpBody = body
            request.timeoutInterval = 15
            request.httpShouldHandleCookies = false
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            switch transport.perform(request) {
            case .success(let response) where (200..<300).contains(response.status):
                events.removeFirst(chunk.count)
            default:
                retryNotBefore = now.addingTimeInterval(AnalyticsClient.retryDelay)
                return
            }
        }
        retryNotBefore = Date.distantPast
    }
}
