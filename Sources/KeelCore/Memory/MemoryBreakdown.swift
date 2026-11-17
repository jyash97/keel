// MemoryBreakdown.swift
// Layer: KeelCore / Memory / rules (pure).
// Splits "used memory" by OWNER for the stacked bar on the Memory tab:
// up to 4 largest apps + AI agents + Leftovers + "Everything else".
import Foundation

public enum OwnerKind: Equatable {
    /// One of the largest app groups; `rank` 0...3 picks the legend colour.
    case app(rank: Int)
    case agents
    case leftovers
    case other
}

public struct OwnerSegment: Equatable {
    public var name: String
    public var bytes: UInt64
    public var kind: OwnerKind

    public init(name: String, bytes: UInt64, kind: OwnerKind) {
        self.name = name
        self.bytes = bytes
        self.kind = kind
    }
}

public enum MemoryBreakdown {
    public static let maxApps = 4
    private static let gb: UInt64 = 1_073_741_824

    /// - rankOrder: when given, these app names (in this order) are the legend apps, instead of
    ///   the biggest ones right now. The view model keeps this list steady while the panel is open,
    ///   so two apps of similar size do not swap colours and places on every refresh. Names that
    ///   are not among `apps` (or have no memory) are skipped.
    public static func segments(apps: [(name: String, bytes: UInt64)], agentBytes: UInt64,
                                leftoverBytes: UInt64, used: UInt64,
                                rankOrder: [String]? = nil) -> [OwnerSegment] {
        var result: [OwnerSegment] = []
        var top: [(name: String, bytes: UInt64)] = []
        if let order = rankOrder {
            for name in order where top.count < maxApps {
                if let app = apps.first(where: { $0.name == name && $0.bytes > 0 }) { top.append(app) }
            }
        } else {
            top = largest(apps)
        }
        for (rank, app) in top.enumerated() {
            result.append(OwnerSegment(name: app.name, bytes: app.bytes, kind: .app(rank: rank)))
        }
        if agentBytes > 0 { result.append(OwnerSegment(name: "AI agents", bytes: agentBytes, kind: .agents)) }
        if leftoverBytes > 0 { result.append(OwnerSegment(name: "Leftovers", bytes: leftoverBytes, kind: .leftovers)) }
        let named = result.reduce(UInt64(0)) { $0 + $1.bytes }
        if used > named {
            result.append(OwnerSegment(name: "Everything else", bytes: used - named, kind: .other))
        }
        return result
    }

    /// The `maxApps` biggest apps, biggest first; equal sizes are ordered by name so the result is steady.
    public static func largest(_ apps: [(name: String, bytes: UInt64)]) -> [(name: String, bytes: UInt64)] {
        let sorted = apps.filter { $0.bytes > 0 }.sorted { a, b in
            a.bytes != b.bytes ? a.bytes > b.bytes : a.name < b.name
        }
        return Array(sorted.prefix(maxApps))
    }

    /// Which legend rank (0...3) an app group has, nil when it is not among the largest 4.
    public static func rank(of name: String, apps: [(name: String, bytes: UInt64)]) -> Int? {
        let top = largest(apps)
        return top.firstIndex(where: { $0.name == name })
    }

    /// 0 = normal, 1 = warn (at least 2 GB), 2 = critical (at least 4 GB) for a single group.
    public static func sizeLevel(_ bytes: UInt64) -> Int {
        if bytes >= 4 * gb { return 2 }
        if bytes >= 2 * gb { return 1 }
        return 0
    }

    /// "App 6.7 · Wired 2.1 · Compressed 2.9 · Cached 5.5 GB · Swap 3.8 GB"
    public static func captionLine(app: UInt64, wired: UInt64, compressed: UInt64, cached: UInt64, swap: UInt64) -> String {
        func g(_ v: UInt64) -> String { Fmt.gigabytesNumber(v) }
        return "App \(g(app)) · Wired \(g(wired)) · Compressed \(g(compressed)) · Cached \(g(cached)) GB · Swap \(g(swap)) GB"
    }
}
