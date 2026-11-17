// AwakeFooter.swift
// Layer: UI / Awake. The Agent Awake row at the bottom of the panel: icon, ONE short status line, and a
// switch. The line is built by AwakeRules (and, in lid-closed mode, LidModeRules) in KeelCore and names the
// feature itself ("Agent Awake is off", "Keeping your Mac awake while agents work · stops at 25% battery"),
// so there is no separate title above it. The lid and clamshell details are in the tooltip, not on the line.
// It sits on the panel colour under a hairline (a flat footer, not a raised box). The icon turns
// green only while the Mac is actually kept awake (the switch can be on while the line says the app is
// waiting or paused; then the icon stays grey).
// With lid-closed mode switched on but waiting, `subline` adds one quiet line with the reason. While Agent Awake is on and
// lid-closed mode is off (on a laptop), a second short line says closing the lid still sleeps the Mac, with a text
// button that opens Settings > Mac.
import SwiftUI
import KeelCore

struct AwakeFooter: View {
    let isOn: Bool
    /// True while the sleep-prevention assertion is held (the icon then turns green).
    let isHolding: Bool
    let line: String
    /// An extra quiet line under the status line (lid-closed mode waiting), or nil.
    let subline: String?
    /// "Closing the lid still sleeps the Mac" and its text button, or nil (see PanelViewModel.awakeLidNote).
    let lidNote: String?
    let lidButton: String
    let onChange: (Bool) -> Void
    let onLidMode: () -> Void

    init(isOn: Bool, isHolding: Bool, line: String, subline: String?,
         lidNote: String? = nil, lidButton: String = "", onChange: @escaping (Bool) -> Void,
         onLidMode: @escaping () -> Void = {}) {
        self.isOn = isOn
        self.isHolding = isHolding
        self.line = line
        self.subline = subline
        self.lidNote = lidNote
        self.lidButton = lidButton
        self.onChange = onChange
        self.onLidMode = onLidMode
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "laptopcomputer")
                .font(.system(size: 15))
                .foregroundStyle(isOn && isHolding ? Tk.goodFill : Tk.text2)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(line)
                    .font(Typo.meta)
                    .foregroundStyle(isOn && isHolding ? Tk.text : Tk.text2)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                if let subline = subline {
                    Text(subline)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let note = lidNote {
                    HStack(spacing: 6) {
                        Text(note)
                            .font(Typo.caption)
                            .foregroundStyle(Tk.text3)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        TextButton(title: lidButton, action: onLidMode)
                    }
                }
            }
            Spacer(minLength: 8)
            Switch(isOn: isOn, label: "Agent Awake", onChange: onChange)
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 14))
        .background(Tk.bg)
        .help(AwakeRules.footerHelp)
    }
}
