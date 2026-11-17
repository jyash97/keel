// MemoryView.swift
// Layer: UI / Memory. The "Memory" tab, in the order a person needs it: a plain one-line subtitle (first visits),
// the state line ("Memory · Fine", "62.1 of 64 GB used"), the offer to pause agents when memory is tight (only while
// that is off), leak alerts, "Left running by agents" and "Quiet for a while" (with their stop buttons), then ONE
// closed row, "What's using memory", that holds the explorer: the by-owner bar, AI agents, AI apps, Other apps and
// Docker (all expandable). A section with nothing in it is not drawn. The row is remembered in PanelUIState and
// opens itself when a link targets something inside it (the Now tab's "Containers, doing nothing" line).
// Pure rendering from MemoryViewModel.
// Look (from the design spec): the memory overview sits flat on the panel (space, not a box);
// lists are raised row groups with the size at the end of each row; amber / red always come with a word.
import SwiftUI

struct MemoryView: View {
    @ObservedObject var vm: MemoryViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Sp.heading) {
            TabSubtitle(text: vm.subtitle)
            VStack(alignment: .leading, spacing: Sp.section) {
                stateLine
                pauseOffer
                ForEach(vm.leakCards) { card in
                    LeakCardView(model: card, onShowTerminal: { vm.showTerminal(pid: card.pid) })
                }
                leftoversSection
                idleSection
                explorer
            }
        }
    }

    // MARK: - What's using memory (the folded explorer)

    /// One closed row; open, it holds the by-owner bar, AI agents, AI apps, Other apps and Docker. The lists are
    /// not built while it is closed.
    private var explorer: some View {
        VStack(alignment: .leading, spacing: Sp.section) {
            RowGroup {
                DisclosureRow(title: "What\u{2019}s using memory", expanded: vm.explorerOpen) { vm.toggleExplorer() }
            }
            if vm.explorerOpen {
                ownerBreakdown
                agentsSection
                appsSection(title: "AI apps", groups: vm.aiAppGroups)
                appsSection(title: "Other apps", groups: vm.otherAppGroups)
                dockerSection
            }
        }
    }

    // MARK: - Offer: pause agents when memory is tight

    /// One quiet line at the top while "Pause agents when memory is tight" is Off. Not drawn once it is on.
    @ViewBuilder
    private var pauseOffer: some View {
        if let offer = vm.pauseOffer {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(offer.text)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\u{00B7}")
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
                TextButton(title: offer.buttonLabel, action: { vm.openPauseSettings() })
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - State line and by-owner bar

    /// "Memory · Fine" with the plain word in its colour, "62.1 of 64 GB used" at the end. Where the Now tab's
    /// "grew ... in 10 min" line scrolls to (the leak cards sit right below).
    private var stateLine: some View {
        let model = vm.overview
        return SectionHeader(title: "Memory", trailing: model.usedText,
                             word: model.pressureWord, wordTone: model.pressureTone)
            .id("overview")
    }

    /// The by-owner memory bar and its legend (the first thing inside "What's using memory").
    private var ownerBreakdown: some View {
        let model = vm.overview
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Sp.heading) {
                OwnerBar(segments: model.segments)
                OwnerLegend(segments: model.segments)
                // The technical split (wired, compressed, cached, swap) is one tap away, not on the screen.
                DetailsDisclosure {
                    Text(model.caption)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Left running by agents

    /// Not drawn at all when nothing was left running.
    @ViewBuilder
    private var leftoversSection: some View {
        let model = vm.leftovers
        if !model.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: model.title, trailing: model.trailing)
                Text(model.subtitle)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, Sp.heading)
                RowGroup(verticalPad: 4) {
                    VStack(spacing: 0) {
                        ForEach(model.groups) { group in
                            GroupRowView(model: group, isStopping: vm.isStopping,
                                         onToggle: { vm.toggleExpanded(group.id) },
                                         onStopProcess: { vm.requestStopProcess(pid: $0) },
                                         onAction: { vm.requestGroupAction(groupId: group.id) })
                        }
                        if let note = model.recentNote {
                            Hairline(inset: Sp.rowH)
                                .padding(.vertical, 4)
                            Text(note)
                                .font(Typo.meta)
                                .foregroundStyle(Tk.text3)
                                .padding(.horizontal, Sp.rowH)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                leftoverButtons(model).padding(.top, 12)
            }
            .id("leftovers")
        }
    }

    private func leftoverButtons(_ model: LeftoversModel) -> some View {
        VStack(spacing: 8) {
            if let label = model.cleanUpLabel {
                Button(label) { vm.requestCleanUpAll() }
                    .buttonStyle(KeelButtonStyle(kind: .primary, fullWidth: true))
                    .disabled(vm.isStopping)
            }
            // Say what will not happen (spec copy rule).
            Text("Nothing is stopped until you confirm.")
                .font(Typo.meta)
                .foregroundStyle(Tk.text3)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 2)
        }
    }

    // MARK: - Quiet for a while

    /// Things with a live parent that have done nothing for the idle threshold and hold a lot of
    /// memory. Only drawn when there are some. No "stop all": each row has its own stop icon.
    @ViewBuilder
    private var idleSection: some View {
        if let model = vm.idleSection {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: model.title, trailing: model.trailing)
                Text(model.subtitle)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, Sp.heading)
                RowGroup(verticalPad: 4) {
                    VStack(spacing: 0) {
                        ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                            if index > 0 { Hairline(inset: Sp.rowH) }
                            IdleRowView(model: row, isStopping: vm.isStopping,
                                        onStop: { vm.requestStopIdle(id: row.id) })
                        }
                    }
                }
                Text(model.note)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Sp.heading)
                DetailsDisclosure {
                    Text(model.noteDetail)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .id("idle")
        }
    }

    // MARK: - Agents and apps

    /// Not drawn while no agent runs (the Now tab says so; an empty list here would only repeat it).
    @ViewBuilder
    private var agentsSection: some View {
        let groups = vm.agentGroups
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "AI agents", trailing: vm.agentsTrailing)
                RowGroup(verticalPad: 4) {
                    groupList(groups)
                }
            }
        }
    }

    @ViewBuilder
    private func appsSection(title: String, groups: [GroupModel]) -> some View {
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: title)
                RowGroup(verticalPad: 4) { groupList(groups) }
            }
        }
    }

    // MARK: - Docker

    /// Only present while Docker is available. The VM row comes first, then one row per container.
    @ViewBuilder
    private var dockerSection: some View {
        if let model = vm.dockerSection {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: model.title, trailing: model.trailing)
                RowGroup(verticalPad: 4) {
                    VStack(spacing: 0) {
                        if let vmRow = model.vmRow { DockerVMRowView(model: vmRow) }
                        if model.rows.isEmpty {
                            if model.vmRow != nil { Hairline(inset: Sp.rowH) }
                            EmptyNote(icon: "shippingbox", title: "No containers", subtitle: model.emptyText)
                        }
                        ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                            if index > 0 || model.vmRow != nil { Hairline(inset: Sp.rowH) }
                            ContainerRowView(model: row, isStopping: vm.isStopping || model.isStale,
                                             onStop: { vm.requestStopContainer(id: row.id) })
                        }
                        if let more = model.moreText {
                            Text(more)
                                .font(Typo.caption)
                                .foregroundStyle(Tk.text3)
                                .padding(.horizontal, Sp.rowH)
                                .padding(.bottom, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                // Say what Keel reads and what stopping does (spec copy rule).
                Text(vm.dockerNote)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Sp.heading)
                DetailsDisclosure {
                    Text(vm.dockerNoteDetail)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // Where the Now tab's "Containers, doing nothing" line scrolls to.
            .id("docker")
        }
    }

    private func groupRow(_ group: GroupModel) -> GroupRowView {
        GroupRowView(model: group, isStopping: vm.isStopping,
                     onToggle: { vm.toggleExpanded(group.id) },
                     onStopProcess: { vm.requestStopProcess(pid: $0) },
                     onAction: { vm.requestGroupAction(groupId: group.id) },
                     onJump: { vm.jump(toGroup: group.id) },
                     onToggleTree: { vm.toggleExpanded($0) },
                     onStopTree: { vm.requestStopTree(id: $0) },
                     onBulk: { vm.requestStopIdleTrees() })
    }

    private func groupList(_ groups: [GroupModel]) -> some View {
        VStack(spacing: 0) {
            ForEach(groups) { group in
                groupRow(group)
            }
        }
    }
}

// MARK: - Subviews

/// "Claude Code in api grew 3.1 GB in 10 min": a soft amber card with the title, one calm
/// explanation and the action (spec: alert card, 10 radius, warn tint).
private struct LeakCardView: View {
    let model: LeakCardModel
    let onShowTerminal: () -> Void

    /// "Quit and run `claude --continue` to resume the same conversation." with the command in mono.
    private var instruction: some View {
        let before = Text(model.textBeforeCommand)
        let command = Text(model.command).font(Typo.mono)
        let after = Text(model.textAfterCommand)
        let combined: Text = before + command + after
        return combined
            .font(Typo.meta)
            .foregroundStyle(Tk.text2)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Tk.warnFill)
                    .frame(width: 16, height: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.title)
                        .font(Typo.name)
                        .foregroundStyle(Tk.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(model.detail)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                    instruction
                        .padding(.top, 2)
                }
            }
            Button("Show terminal", action: onShowTerminal)
                .buttonStyle(KeelButtonStyle(kind: .primary))
                .padding(.leading, 26)
        }
        .padding(Sp.rowH)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).fill(Tk.warnSoft))
    }
}
