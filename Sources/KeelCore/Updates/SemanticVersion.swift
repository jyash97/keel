// SemanticVersion.swift
// Layer: KeelCore / Updates / models + rules (pure).
// A version number like "0.8.1" that can be compared. Accepts a leading "v", one to three numbers
// ("0.9" means 0.9.0), an optional "-beta.1" part (a pre-release is older than the same version
// without one) and an optional "+build" part (ignored). Anything else is not a version.
import Foundation

public struct SemanticVersion: Equatable, Comparable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    /// "beta.1" for "1.0.0-beta.1"; nil for a release.
    public let prerelease: String?

    public init(major: Int, minor: Int, patch: Int, prerelease: String? = nil) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    /// Nil when the text is not a version.
    public init?(_ text: String) {
        var rest = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if rest.hasPrefix("v") || rest.hasPrefix("V") { rest.removeFirst() }
        if let plus = rest.firstIndex(of: "+") { rest = String(rest[rest.startIndex..<plus]) }
        var pre: String?
        if let dash = rest.firstIndex(of: "-") {
            let tail = String(rest[rest.index(after: dash)...])
            rest = String(rest[rest.startIndex..<dash])
            guard !tail.isEmpty, tail.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) else {
                return nil
            }
            // Every identifier must be filled in ("rc..1" is not a version), and numbers lose their leading
            // zeros ("rc.01" is "rc.1"), so two spellings of one version are equal and compare equal.
            let ids = tail.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard !ids.contains(where: { $0.isEmpty }) else { return nil }
            pre = ids.map { id -> String in
                guard id.allSatisfy({ $0.isASCII && $0.isNumber }) else { return id }
                let trimmed = String(id.drop(while: { $0 == "0" }))
                return trimmed.isEmpty ? "0" : trimmed
            }.joined(separator: ".")
        }
        let parts = rest.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.count <= 9, part.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let value = Int(part) else { return nil }
            numbers.append(value)
        }
        while numbers.count < 3 { numbers.append(0) }
        self.init(major: numbers[0], minor: numbers[1], patch: numbers[2], prerelease: pre)
    }

    public var description: String {
        let core = "\(major).\(minor).\(patch)"
        if let pre = prerelease { return core + "-" + pre }
        return core
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil): return false
        case (nil, .some): return false          // a release is newer than its own pre-release
        case (.some, nil): return true
        case (.some(let a), .some(let b)): return comparePrerelease(a, b) < 0
        }
    }

    /// Dot-separated identifiers: numbers compare as numbers and sort before words; words compare as text;
    /// a shorter list that matches so far is older.
    private static func comparePrerelease(_ a: String, _ b: String) -> Int {
        let left = a.split(separator: ".").map(String.init)
        let right = b.split(separator: ".").map(String.init)
        for index in 0..<min(left.count, right.count) {
            let x = left[index]
            let y = right[index]
            if x == y { continue }
            switch (Int(x), Int(y)) {
            case (.some(let nx), .some(let ny)): return nx < ny ? -1 : 1
            case (.some, nil): return -1
            case (nil, .some): return 1
            case (nil, nil): return x < y ? -1 : 1
            }
        }
        if left.count == right.count { return 0 }
        return left.count < right.count ? -1 : 1
    }
}
