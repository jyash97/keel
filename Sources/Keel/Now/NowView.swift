// NowView.swift
// Layer: UI / Now. The "Now" tab: what needs you, one card per account, other sessions, a question card and
// at most two "Worth a look" lines. A plain one-line subtitle sits above the first block. Blocks with nothing
// to say are left out.
// Pure rendering: all text comes from NowViewModel; taps call its intent methods. This file is the tab's order of
// blocks; one account card is in NowAccountCard.swift, the rows and small cards in NowRows.swift.
// Order: what keeps Keel from telling you (notifications off, a folder Keel can't hear from, a missing question
// entry), then what needs you ("Waiting for you": every session that needs you, from every account, and the
// permission requests; paused for memory; then ONE notice slot: the lid check wins over "your Mac slept"), then
// "Your accounts" ("Limits and sessions" with one account; one card each: meters, pause level and budget, daily usage,
// the account's working and idle sessions and a count of the ones waiting above), "Other sessions" (no known
// account), at most one question card (the usage stats question), and "Worth a look" (memory and cleanup, amount
// first).
// Look (from the design spec): every block is a heading over one raised row group; numbers lead each row; bars
// are neutral until 70 % / 90 %; a state colour always has a word next to it; no GeometryReader.
// Motion (DesignSystem/Motion.swift): only when the rows themselves change (a session starts, ends or changes
// list, a question arrives or is answered) does the tab animate: rows arrive with a 4 pt drop and fade, and leave
// with a quick fade and shrink. A session's state word and dot crossfade when the state changes, and so does its
// "using tokens fast" line when it arrives, turns red or leaves. The numbers that
// change on every refresh never animate (the bars glide on their own, see MiniBar). Reduce Motion: fades only.
import SwiftUI
import KeelCore

struct NowView: View {
    @ObservedObject var vm: NowViewModel
    // Not private: a private property could make the memberwise init private.
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        let accounts = vm.accounts
        let asks = vm.askRows
        VStack(alignment: .leading, spacing: Sp.heading) {
            TabSubtitle(text: vm.subtitle)
            VStack(alignment: .leading, spacing: Sp.section) {
                // What needs you now comes first. One Group (its children are still separate rows of this
                // stack) keeps the builder small.
                Group {
                    noticeLinesSection
                    waitingSection(asks: asks, sessions: accounts.waiting)
                    memoryPauseSection
                    noticeSection
                }
                accountsSection(accounts)
                otherSessionsSection(accounts)
                leftBehindSection(accounts.leftBehind)
                // At most one question card: the usage stats question (it hides itself once decided).
                AnalyticsAskCard(vm: vm.analytics)
                worthALookSection
            }
        }
        // Animate a refresh only when the rows change (see `rowKey`), never for the numbers of an ordinary refresh.
        .animation(Motion.opening(reduceMotion: reduceMotion), value: rowKey(accounts, asks: asks))
    }

    /// The questions, the memory hold and the session rows on the tab, in order, each tagged with its list ("a" active, "i" idle). It
    /// changes when a row arrives, leaves or moves to another list, and not when only a number or a word changes.
    private func rowKey(_ accounts: NowAccountsModel, asks: [AskRowModel]) -> [String] {
        var key = asks.map { "ask:" + $0.id }
        key += accounts.waiting.map { row -> String in "w:\(row.id)" }
        // The memory hold block arrives and leaves like the other blocks.
        if vm.memoryPauseRow != nil { key.append("pause") }
        for card in accounts.cards {
            key.append("card:" + card.id)
            key += card.activeRows.map { row -> String in "a:\(row.id)" }
            key += card.idleRows.map { row -> String in "i:\(row.id)" }
        }
        key += accounts.otherActive.map { row -> String in "a:\(row.id)" }
        key += accounts.otherIdle.map { row -> String in "i:\(row.id)" }
        key += accounts.leftBehind.map { line -> String in "lb:" + line.id }
        return key
    }

    // MARK: - Notices (one slot)

    /// One card at most: the lid check (passed, didn't hold, couldn't tell) wins over "your Mac slept while an agent
    /// was working", which would only repeat it.
    @ViewBuilder
    private var noticeSection: some View {
        if let card = vm.lidCheckCard {
            LidCheckCard(model: card, onDismiss: { vm.dismissLidCheck() }, onSettings: { vm.openLidSettings() })
        } else if let notice = vm.sleepNotice {
            SleepNoticeCard(model: notice, onDismiss: { vm.dismissSleepNotice() }, onLidMode: { vm.openLidSettings() })
        }
    }

    // MARK: - What keeps Keel from telling you

    /// One line each, above everything else: they are why a "needs you" may never reach the person.
    @ViewBuilder
    private var noticeLinesSection: some View {
        let lines = vm.noticeLines
        if !lines.isEmpty {
            RowGroup {
                DividedList(items: lines) { line in
                    NoticeLineView(model: line, onAction: { vm.performNoticeLine(line) },
                                   onDismiss: { vm.dismissNoticeLine(line) })
                }
            }
            .keelTransition(.reveal)
        }
    }

    // MARK: - Waiting for you

    /// Everything that waits for the person, from every account (owner's decision 4): one row per permission request
    /// (only with "Answer permission prompts in Keel"; Allow is the one primary button there, nothing answers by itself
    /// and no key is bound to it), then every session that needs them (a question, a permission prompt in the terminal,
    /// a subagent that may be stuck), each with Jump. The block arrives with a small drop and fade; an answered row
    /// fades out (the body's row animation).
    @ViewBuilder
    private func waitingSection(asks: [AskRowModel], sessions: [SessionRowModel]) -> some View {
        if !asks.isEmpty || !sessions.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: vm.askHeading)
                RowGroup {
                    VStack(spacing: 0) {
                        DividedList(items: asks) { row in
                            AskRowView(model: row,
                                       onAllow: { vm.allowAsk(id: row.id) },
                                       onDeny: { vm.denyAsk(id: row.id) },
                                       onTerminal: { vm.answerAskInTerminal(id: row.id) })
                                .keelTransition(.listItem)
                        }
                        if !asks.isEmpty && !sessions.isEmpty { Hairline() }
                        DividedList(items: sessions) { row in
                            SessionRowView(model: row, vm: vm)
                                .keelTransition(.listItem)
                        }
                    }
                }
                if !asks.isEmpty {
                    Text(vm.askHint)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Sp.heading)
                }
            }
            .keelTransition(.reveal)
        }
    }

    // MARK: - Paused for memory

    /// One row while Keel holds the working agents because memory is tight, only then. Resume now lets them
    /// go at once. They carry on by themselves when memory frees up, so the line under the block says how
    /// many are on hold and what a hold cannot do.
    @ViewBuilder
    private var memoryPauseSection: some View {
        if let row = vm.memoryPauseRow {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: vm.memoryPauseHeading)
                RowGroup {
                    LimitPauseRowView(model: row, onResume: { vm.resumeMemoryPause() })
                }
                Text(vm.memoryPauseHint)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Sp.heading)
            }
            .keelTransition(.reveal)
        }
    }

    // MARK: - Your accounts

    /// One card per account. With no card and no session at all the first-run guidance shows instead; with only
    /// sessions that belong to no account, the "Other sessions" block alone is drawn.
    @ViewBuilder
    private func accountsSection(_ accounts: NowAccountsModel) -> some View {
        if !accounts.cards.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: accounts.heading, trailing: accounts.summary)
                VStack(alignment: .leading, spacing: Sp.heading) {
                    ForEach(accounts.cards) { card in
                        AccountCardView(model: card, vm: vm)
                            .keelTransition(.listItem)
                    }
                    // The accounts not in use: one quiet line each (switch with the pill to see one in full). What
                    // needs you there is already in "Waiting for you" above.
                    if !accounts.otherAccounts.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Other accounts")
                                .font(Typo.label)
                                .foregroundStyle(Tk.text2)
                            ForEach(accounts.otherAccounts, id: \.self) { line in
                                Text(line)
                                    .font(Typo.caption)
                                    .foregroundStyle(Tk.text3)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.horizontal, Sp.rowH)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        } else if !accounts.hasSessions {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Agents")
                RowGroup {
                    EmptyNote(icon: "terminal", title: "No agents running",
                              subtitle: "Start Claude Code or Codex in a terminal and it shows up here.")
                }
            }
        }
    }

    // MARK: - Other sessions

    @ViewBuilder
    private func otherSessionsSection(_ accounts: NowAccountsModel) -> some View {
        if !accounts.otherActive.isEmpty || !accounts.otherIdle.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Other sessions", trailing: accounts.cards.isEmpty ? accounts.summary : nil)
                RowGroup {
                    SessionList(active: accounts.otherActive, idle: accounts.otherIdle, idleKey: "other",
                                idleOpen: accounts.otherIdleOpen, idleTitle: accounts.otherIdleTitle, vm: vm)
                }
            }
            .keelTransition(.reveal)
        }
    }

    // MARK: - Left behind by an editor

    /// One quiet line per editor that left chats behind ("49 chats left behind by Cursor · 9.8 GB"), in place of a
    /// session row each. The whole line opens the Memory tab at "Left running by agents"; nothing is stopped from here.
    @ViewBuilder
    private func leftBehindSection(_ lines: [NowLeftBehindLineModel]) -> some View {
        if !lines.isEmpty {
            RowGroup {
                DividedList(items: lines) { line in
                    Button(action: { vm.reviewLeftBehind() }) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(line.text)
                                .font(Typo.meta)
                                .foregroundStyle(Tk.text2)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Text(line.button)
                                .font(Typo.label)
                                .foregroundStyle(Tk.text2)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, Sp.rowH)
                        .padding(.vertical, 10)
                        // Hit area rule: the whole line is clickable.
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(line.help)
                    .accessibilityLabel(Text(line.text))
                    .accessibilityHint(Text("Opens the Memory tab"))
                }
            }
            .keelTransition(.reveal)
        }
    }

    // MARK: - Worth a look

    /// At most two lines, amount first, each opening the tab that explains it (Memory or Cleanup).
    @ViewBuilder
    private var worthALookSection: some View {
        let rows = vm.worthALookRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Worth a look")
                RowGroup {
                    DividedList(items: rows) { row in
                        WorthLookRowView(model: row, action: { vm.open(row) })
                    }
                }
            }
        }
    }
}
