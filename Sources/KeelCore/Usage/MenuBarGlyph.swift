// MenuBarGlyph.swift
// Layer: KeelCore / Usage / rules (pure).
// Which picture the menu bar item shows. The drawing is in the App layer (MenuBarIcon); this is only
// the choice, so it can be tested.
//
//   limits mode, at least one tool has a known limit  -> the badges with their percentages ([C] 45%  [X] 69%)
//   limits mode, nothing known yet                    -> the Keel mark (before v0.9.0: an empty two-ring glyph)
//   memory mode                                       -> the three memory blocks, always
import Foundation

public enum MenuBarGlyph: Equatable {
    case usage
    case keelMark
    case memory
}

public enum MenuBarGlyphRules {
    public static func glyph(mode: MenuBarMode, usageCount: Int) -> MenuBarGlyph {
        switch mode {
        case .memory:
            return .memory
        case .limits:
            return usageCount > 0 ? .usage : .keelMark
        }
    }
}
