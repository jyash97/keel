// AwakeFooter.swift
// Layer: UI / Awake. The Agent Awake row at the bottom of the panel: icon, ONE short status line, and a
// switch. The line is built by AwakeRules (and, in lid-closed mode, LidModeRules) in KeelCore and names the
// feature itself ("Agent Awake is off", "Keeping your Mac awake while agents work · stops at 25% battery",
// "Lid-closed mode is on · start it when an agent works"), so there is no separate title above it. The lid and clamshell
// details are the row's tooltip (`help`), not a second line.
// It sits on the panel colour under a hairline (a flat footer, not a raised box). The icon turns
// green only while the Mac is actually kept awake (the switch can be on while the line says the app is
// waiting or paused; then the icon stays grey).
// While lid-closed mode waits for something other than an agent (heat, a low battery), `subline` adds one quiet
// line with the reason. While a lid-closed run could start, `actionTitle` adds the one button that opens the macOS
// password prompt ("Start lid-closed mode"): the prompt never opens by itself.
import SwiftUI
import KeelCore

struct AwakeFooter: View {
    let isOn: Bool
    /// True while the sleep-prevention assertion is held (the icon then turns green).
    let isHolding: Bool
    let line: String
    /// An extra quiet line under the status line (lid-closed mode waiting for heat or power), or nil.
    let subline: String?
    /// The tooltip of the whole row (what Agent Awake does, and the lid).
    let help: String
    let onChange: (Bool) -> Void
    /// A quiet button under the lines ("Start lid-closed mode"), or nil. Declared after `onChange` with defaults,
    /// so a call that does not pass it stays as it is.
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: Sp.tileGap) {
            Image(systemName: "laptopcomputer")
                .font(.system(size: 15))
                .foregroundStyle(isOn && isHolding ? Tk.goodFill : Tk.text2)
                .frame(width: 18)
                .accessibilityHidden(true)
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
                if let title = actionTitle, let action = onAction {
                    TextButton(title: title, action: action)
                }
            }
            Spacer(minLength: 8)
            Switch(isOn: isOn, label: "Agent Awake", onChange: onChange)
        }
        // The panel's 16 pt edges on both sides, so the switch ends where the content above it ends.
        .padding(EdgeInsets(top: Sp.rowH, leading: Sp.pad, bottom: Sp.rowH, trailing: Sp.pad))
        .background(Tk.bg)
        .help(help)
    }
}
