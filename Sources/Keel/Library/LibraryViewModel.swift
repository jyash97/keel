// LibraryViewModel.swift
// Layer: Features (view model for the "Library" tab).
// Thin on purpose: it reads the Library state from AppModel, hands it to LibraryContentBuilder to
// turn into display models, and forwards button taps to AppModel intents. The only state it owns
// is which rows are open, and that lives in PanelUIState so it survives the panel closing.
//
// Memory: the display models are cached. The panel redraws every 2 s while it is open, and building the
// content walks the whole snapshot, so `content` and `globalSkills` are rebuilt only when something they
// read has changed (see `ContentKey`). This object is released with the panel, and so is the cache.
import Foundation
import Combine
import KeelCore

final class LibraryViewModel: ObservableObject {
    private let app: AppModel
    private var forwarder: ChangeForwarder?

    /// Everything `LibraryContentBuilder.build` reads, in a form that is cheap to compare. A snapshot is
    /// identified by its scan time (every scan stamps a new one) plus its sizes; the lockfile by its
    /// timestamp and size; the comparison by its counts (it is recomputed whenever either changes).
    /// `minute` keeps the relative times ("edited 3 d ago") fresh without a rebuild every 2 s.
    private struct ContentKey: Equatable {
        var hasSnapshot: Bool
        var scanning: Bool
        var scannedAt: Date
        var itemCount: Int
        var findingCount: Int
        var baselineStamp: String
        var comparison: [Int]
        var expanded: Set<String>
        var openSections: Set<String>
        var closedSections: Set<String>
        var skillCount: Int?
        var skillProblems: Int
        var minute: Int
    }
    private var contentKey: ContentKey?
    private var contentCache: LibraryContent?

    /// The same idea for the "Your skills" section: the state is `Equatable`, so it is its own key. `openDetails`
    /// is the set of skills whose Details are open (the technical lines are built only for those).
    private struct SharingKey: Equatable {
        var state: GlobalSkillsState
        var isReady: Bool
        var isBusy: Bool
        var showAll: Bool
        var openDetails: Set<String>
    }
    private var sharingKey: SharingKey?
    private var sharingCache: GlobalSkillsContent?

    /// Open groups ("group:…"), the nested skill files list ("section:…"), lists that show every row ("all:…"),
    /// findings ("find:…"), skill details ("skill:…") and the scan details. (Which sections are open is
    /// `librarySectionsOpen` and `librarySectionsClosed` in PanelUIState.)
    /// Each change tells SwiftUI to redraw.
    private var expanded: Set<String> {
        get { app.panelUI.libraryExpanded }
        set {
            objectWillChange.send()
            app.panelUI.libraryExpanded = newValue
        }
    }

    init(app: AppModel) {
        self.app = app
        self.forwarder = ChangeForwarder(from: app, to: objectWillChange)
        // Loading after a release is started by AppModel.panelDidOpen (never from here: this init can run
        // while SwiftUI draws, and publishing state during a draw is not allowed).
    }

    // MARK: - State

    /// Everything the screen draws, worked out from the current scan (cached, see above).
    var content: LibraryContent {
        let now = Date()
        // The Skills section counts skills by name and adds the skills that need a fix to "Needs a look".
        let skills = globalSkills
        let skillCount: Int? = skills.isReady ? skills.totalCount : nil
        let skillProblems = skills.attention.count + skills.attentionMore
        let baseline = app.libraryBaseline
        let comparison = app.libraryComparison
        let key = ContentKey(
            hasSnapshot: app.hasLibrarySnapshot,
            scanning: app.isScanningLibrary,
            scannedAt: app.librarySnapshot.scannedAt,
            itemCount: app.librarySnapshot.items.count,
            findingCount: app.librarySnapshot.findings.count,
            baselineStamp: baseline.map { $0.createdAt + "#" + String($0.items.count) } ?? "",
            comparison: comparison.map { [$0.sameCount, $0.changedCount, $0.newCount, $0.missingCount] } ?? [],
            expanded: app.panelUI.libraryExpanded,
            openSections: app.panelUI.librarySectionsOpen,
            closedSections: app.panelUI.librarySectionsClosed,
            skillCount: skillCount,
            skillProblems: skillProblems,
            minute: Int(now.timeIntervalSince1970 / 60))
        if let cached = contentCache, key == contentKey { return cached }
        let built = LibraryContentBuilder.build(snapshot: app.librarySnapshot,
                                                hasSnapshot: app.hasLibrarySnapshot,
                                                scanning: app.isScanningLibrary,
                                                baseline: baseline,
                                                comparison: comparison,
                                                expanded: app.panelUI.libraryExpanded,
                                                openSections: app.panelUI.librarySectionsOpen,
                                                closedSections: app.panelUI.librarySectionsClosed,
                                                skillCount: skillCount, skillProblems: skillProblems,
                                                now: now)
        contentKey = key
        contentCache = built
        return built
    }

    var isScanning: Bool { app.isScanningLibrary }

    /// The "Your skills" section and the skills in "Needs attention" (hidden until a scan has produced them).
    var globalSkills: GlobalSkillsContent {
        let key = SharingKey(state: app.globalSkills, isReady: app.hasGlobalSkills,
                             isBusy: app.isChangingGlobalSkills || app.isScanningLibrary,
                             showAll: app.globalSkillsShowAll,
                             openDetails: Set(app.panelUI.libraryExpanded.filter { $0.hasPrefix("skill:") }))
        if let cached = sharingCache, key == sharingKey { return cached }
        let built = GlobalSkillsContentBuilder.build(state: key.state, isReady: key.isReady, isBusy: key.isBusy,
                                                     showAll: key.showAll, openDetails: key.openDetails,
                                                     home: app.paths.home)
        sharingKey = key
        sharingCache = built
        return built
    }

    /// The "How skills work" box. Not cached: it is a few strings and one UserDefaults read.
    var explainer: SkillsExplainerModel {
        SkillsExplainerModel(title: SkillsScreenText.explainerTitle, lines: SkillsScreenText.explainerLines,
                             isCollapsed: app.skillsExplainerCollapsed,
                             learnMoreTitle: SkillsScreenText.learnMoreTitle,
                             learnLessTitle: SkillsScreenText.learnLessTitle, learnMore: SkillsScreenText.learnMore)
    }

    /// The "Use your skills everywhere" card (nil when closed). While the confirm card that follows it is up, the
    /// card steps aside, so the person sees one step at a time; Cancel there brings it back with the same ticks.
    var globalSkillsCard: GlobalSkillsCardModel? {
        guard let draft = app.globalSkillsDraft, app.confirm == nil else { return nil }
        return GlobalSkillsContentBuilder.card(draft: draft)
    }

    /// The card that shows how this Mac compares with a picked lockfile (nil when closed).
    var compareCard: LibraryCompareCardModel? {
        guard let result = app.libraryCompare else { return nil }
        return LibraryContentBuilder.compareCard(result, now: Date())
    }

    // MARK: - Intents

    func rescan() { app.scanLibrary() }
    func saveLockfile() { app.requestSaveLockfile() }
    func exportLockfile() { app.exportLockfile() }
    func compareWithFile() { app.compareLockfile() }

    // Using skills everywhere (links only; see AppModel+GlobalSkills.swift)
    func setKeepInSync(_ on: Bool) { app.setKeepGlobalSkillsInSync(on) }
    func makeAllGlobal() { app.requestMakeAllSkillsGlobal() }
    func toggleGlobalDraft(_ name: String) { app.toggleGlobalSkillsDraft(name: name) }
    func cancelGlobalDraft() { app.cancelGlobalSkillsDraft() }
    func confirmGlobalDraft() { app.confirmGlobalSkillsDraft() }
    func useVersion(name: String, path: String) { app.useSkillSource(name: name, path: path) }
    func showAllGlobal(_ on: Bool) { app.globalSkillsShowAll = on }

    /// The Use everywhere switch of a row. Both directions show their confirm card first.
    func setUseEverywhere(name: String, on: Bool) {
        globalSkillButton(name: name, kind: on ? .makeGlobal : .removeFromGlobal)
    }

    /// A button of a skill row: the Fix button or one inside its Details (or the switch, see above).
    func globalSkillButton(name: String, kind: GlobalSkillButton) {
        switch kind {
        case .makeGlobal: app.makeSkillGlobal(name: name)
        case .removeFromGlobal, .removeLink: app.removeSkillFromGlobal(name: name)
        case .findIt: app.findMovedSkill(name: name)
        case .linkIntoClaude: app.linkSkillIntoClaude(name: name)
        case .unlinkFromClaude: app.unlinkSkillFromClaude(name: name)
        }
    }

    /// "Details" on a skill row.
    func toggleSkillDetails(name: String) { toggle(GlobalSkillsContentBuilder.detailsKey(name)) }

    /// Fix on two versions: opens the skill's Details in the list, and the whole
    /// list when the row is past the first eight.
    func showSkill(name: String) {
        var copy = expanded
        copy.insert(GlobalSkillsContentBuilder.detailsKey(name))
        expanded = copy
        if !globalSkills.rows.contains(where: { (row: GlobalSkillRowModel) -> Bool in row.id == name }) {
            app.globalSkillsShowAll = true
        }
    }

    /// The "How skills work" box opens and closes; the choice is remembered (UserDefaults).
    func toggleExplainer() {
        app.setSkillsExplainerCollapsed(!app.skillsExplainerCollapsed)
        objectWillChange.send()
    }

    /// The tab went off screen: the "How skills work" box has been seen once, so it is collapsed from now on (it
    /// stays on screen until then). Only UserDefaults changes, so nothing is redrawn.
    func explainerWasSeen() {
        guard content.phase != .loading, !app.skillsExplainerCollapsed else { return }
        app.setSkillsExplainerCollapsed(true)
    }

    /// Shows an item in Finder. Rows carry "~/…" paths (so nothing shows a home path); the real
    /// path is worked out here.
    func reveal(path: String) {
        app.revealInFinder(LibraryPathRules.expand(path, home: app.paths.home))
    }

    func toggleGroup(_ groupId: String) { toggle(LibraryContentBuilder.groupKey(groupId)) }
    func toggleFinding(_ itemId: String) { toggle(LibraryContentBuilder.findingKey(itemId)) }
    /// The nested "Skill files by tool" list inside the Skills section.
    func toggleSection(_ sectionId: String) { toggle(LibraryContentBuilder.sectionKey(sectionId)) }
    /// A group or list shows every row, or only the first few again.
    func toggleShowAll(_ listId: String) { toggle(LibraryContentBuilder.allKey(listId)) }

    /// A section header was tapped. `isOpen` is how it looks now (a section with a problem is open without being
    /// in the open set), so the tap always flips what the person sees. The choice is remembered in PanelUIState.
    func toggleKindSection(_ id: String, isOpen: Bool) {
        objectWillChange.send()
        if isOpen {
            app.panelUI.librarySectionsOpen.remove(id)
            app.panelUI.librarySectionsClosed.insert(id)
        } else {
            app.panelUI.librarySectionsOpen.insert(id)
            app.panelUI.librarySectionsClosed.remove(id)
        }
    }

    /// "2 need a look" at the top: opens every section that has a problem and scrolls to the first one.
    func showProblems() {
        let sections = content.sections.filter { $0.problemCount > 0 }
        guard let first = sections.first else { return }
        objectWillChange.send()
        for section in sections {
            app.panelUI.librarySectionsOpen.insert(section.id)
            app.panelUI.librarySectionsClosed.remove(section.id)
        }
        app.scrollTarget = LibraryContentBuilder.scrollPrefix + first.id
    }
    func toggleSummaryDetails() { toggle(LibraryContentBuilder.detailsKey) }

    private func toggle(_ key: String) {
        var copy = expanded
        if copy.contains(key) { copy.remove(key) } else { copy.insert(key) }
        expanded = copy
    }
}
