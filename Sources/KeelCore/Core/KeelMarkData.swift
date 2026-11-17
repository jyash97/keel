// KeelMarkData.swift
// Layer: KeelCore / Core / rules (pure data, no drawing framework).
// The Keel mark ("Fin": a sailing hull seen from the side, the keel fin and bulb below it, a small
// rudder) as four SVG paths in a 64 x 64 box, y pointing down. It is stored once, as the same path
// text the design files use, and turned into drawing steps here. The SwiftUI shape (KeelMark, in
// DesignSystem) and the menu bar drawing (MenuBarIcon.keelMark) both read these steps, so the two can
// never drift apart.
//
// Only the commands the four paths use are understood: M (move), H (horizontal line), L (line),
// Q (quadratic curve) and Z (close), all absolute.
import Foundation

public enum KeelMarkData {
    /// The side of the square the paths are drawn in.
    public static let viewBox: Double = 64

    public static let hull = "M5 22.5 H60 Q57.6 29.6 51 32.8 Q46.6 34.6 40 34.6 H17.5 Q10.4 34 7.6 28.6 Z"
    public static let fin = "M31.5 34.2 H40 L35 47.6 H29.6 Z"
    public static let bulb = "M23.5 49.6 Q23.5 47 26.6 47 H37.8 Q41.6 47 42.2 49.4 Q41.6 52.2 37.8 52.2 H26.6 Q23.5 52.2 23.5 49.6 Z"
    public static let rudder = "M11.6 32.6 H15.4 L14.4 40.2 Q13.4 41.4 12.4 40.2 Z"

    /// The four parts, in drawing order.
    public static let pathStrings: [String] = [hull, fin, bulb, rudder]

    public enum Segment: Equatable {
        case move(x: Double, y: Double)
        case line(x: Double, y: Double)
        case quad(cx: Double, cy: Double, x: Double, y: Double)
        case close
    }

    /// The parts as drawing steps (parsed once).
    public static let parts: [[Segment]] = KeelMarkData.pathStrings.map { KeelMarkData.parse($0) }

    /// Reads one path. An unknown command or a missing number ends the path at that point (the mark's
    /// own four strings are checked by a test, so this never happens for them).
    public static func parse(_ text: String) -> [Segment] {
        // "M5 22.5 H60" -> ["M", "5", "22.5", "H", "60"]: a command letter is a token of its own, so it
        // does not matter whether the file glues it to the number after it.
        var tokens: [String] = []
        var word = ""
        for character in text {
            if character == " " || character == "," {
                if !word.isEmpty { tokens.append(word); word = "" }
            } else if character.isLetter {
                if !word.isEmpty { tokens.append(word); word = "" }
                tokens.append(String(character))
            } else {
                word.append(character)
            }
        }
        if !word.isEmpty { tokens.append(word) }
        var segments: [Segment] = []
        var index = 0
        var current = (x: 0.0, y: 0.0)
        var start = (x: 0.0, y: 0.0)   // where the current sub-path began: Z returns the pen there

        func number() -> Double? {
            guard index < tokens.count, let value = Double(tokens[index]) else { return nil }
            index += 1
            return value
        }

        while index < tokens.count {
            let command = tokens[index]
            index += 1
            switch command {
            case "M":
                guard let x = number(), let y = number() else { return segments }
                segments.append(.move(x: x, y: y))
                current = (x, y)
                start = (x, y)
            case "L":
                guard let x = number(), let y = number() else { return segments }
                segments.append(.line(x: x, y: y))
                current = (x, y)
            case "H":
                guard let x = number() else { return segments }
                segments.append(.line(x: x, y: current.y))
                current.x = x
            case "Q":
                guard let cx = number(), let cy = number(), let x = number(), let y = number() else { return segments }
                segments.append(.quad(cx: cx, cy: cy, x: x, y: y))
                current = (x, y)
            case "Z":
                segments.append(.close)
                current = start
            default:
                return segments
            }
        }
        return segments
    }
}
