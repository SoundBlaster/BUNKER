import AppKit
import Carbon.HIToolbox
import Testing
@testable import BUNKER

@Test func tabReachesEachPaneInBothDirections() {
    var nav = ArchiveNavigation()
    for pane in [ArchiveNavigation.Pane.filters, .results, .reader, .query] {
        nav.cycle(1, content: .ready)
        #expect(nav.pane == pane)
    }
    for pane in [ArchiveNavigation.Pane.reader, .results, .filters, .query] {
        nav.cycle(-1, content: .ready)
        #expect(nav.pane == pane)
    }
    nav.cycle(1, content: .empty)
    #expect(nav.pane == .filters)
    nav.cycle(-1, content: .empty)
    #expect(nav.pane == .query)
    nav.cycle(1, content: .resultsOnly)
    nav.cycle(1, content: .resultsOnly)
    #expect(nav.pane == .results)
}

@Test func filterDismissalWaitsForTheLatestResults() {
    var nav = ArchiveNavigation()
    nav.focus(.reader)
    nav.focus(.filters)
    nav.back(content: .pending)
    #expect(nav.pane == .reader)
    nav.reconcile(content: .ready)
    #expect(nav.pane == .reader)
    nav.focus(.filters)
    nav.back(content: .resultsOnly)
    #expect(nav.pane == .results)
    nav.reconcile(content: .empty)
    #expect(nav.pane == .query)
}

@Test func disabledResetIsSkippedAndEscWalksBack() {
    var nav = ArchiveNavigation()
    nav.filter = .period
    nav.moveFilter(1, canReset: false)
    #expect(nav.filter == .exact)
    nav.moveFilter(-1, canReset: true)
    #expect(nav.filter == .reset)
    nav.focus(.reader)
    nav.back(content: .ready)
    #expect(nav.pane == .results)
    nav.back(content: .ready)
    #expect(nav.pane == .query)
}

@Test func nativeEditingAndSystemShortcutsRemainAvailable() {
    for key in [kVK_ANSI_H, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_G, kVK_ANSI_N,
                kVK_ANSI_LeftBracket, kVK_ANSI_RightBracket, kVK_ANSI_Slash, kVK_LeftArrow,
                kVK_RightArrow, kVK_Home, kVK_End, kVK_Space, kVK_Delete] {
        #expect(ArchiveKey.resolve(key, modifiers: [], in: .query) == nil)
        #expect(ArchiveKey.resolve(key, modifiers: [.shift], in: .query) == nil)
    }
    for key in [kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_Z, kVK_ANSI_Q, kVK_ANSI_W] {
        #expect(ArchiveKey.resolve(key, modifiers: .command, in: .query) == nil)
    }
    #expect(ArchiveKey.resolve(kVK_DownArrow, modifiers: .option, in: .query) == nil)
    #expect(ArchiveKey.resolve(kVK_DownArrow, modifiers: [.option, .control], in: .reader) == nil)
}

@Test func keyBindingsDependOnTheActivePane() {
    #expect(ArchiveKey.resolve(kVK_Tab, modifiers: .shift, in: .query) == .cycle(-1))
    #expect(ArchiveKey.resolve(kVK_Return, modifiers: [], in: .query) == .submit)
    #expect(ArchiveKey.resolve(kVK_Return, modifiers: [], in: .results) == .enterReader)
    #expect(ArchiveKey.resolve(kVK_Return, modifiers: [], in: .filters) == .activateFilter)
    #expect(ArchiveKey.resolve(kVK_Escape, modifiers: [], in: .reader) == .back)
    #expect(ArchiveKey.resolve(kVK_Escape, modifiers: [], in: .query) == .clear)
    #expect(ArchiveKey.resolve(kVK_ANSI_J, modifiers: [.capsLock], in: .results) == .select(1))
    #expect(ArchiveKey.resolve(kVK_ANSI_J, modifiers: [], in: .reader) == .read(.line(1)))
    #expect(ArchiveKey.resolve(kVK_ANSI_K, modifiers: [.command], in: .reader) == .filters)
    #expect(ArchiveKey.resolve(kVK_ANSI_3, modifiers: [.command], in: .filters) == .selectMode(.hybrid))
    #expect(ArchiveKey.resolve(kVK_ANSI_N, modifiers: .shift, in: .reader) == .read(.match(-1)))
    #expect(ArchiveKey.resolve(kVK_DownArrow, modifiers: [.option, .numericPad], in: .reader) == .read(.message(1)))
    #expect(ArchiveKey.resolve(kVK_ANSI_Slash, modifiers: [], in: .reader) == .search)
    #expect(ArchiveKey.resolve(kVK_ANSI_Slash, modifiers: [.command], in: .query) == .help)
    #expect(ArchiveKey.resolve(kVK_Space, modifiers: .shift, in: .reader) == .read(.page(-1)))
    #expect(ArchiveKey.resolve(kVK_ANSI_G, modifiers: .shift, in: .results) == .edge(1))
    #expect(!ArchiveKey.submit.repeats && !ArchiveKey.back.repeats)
    #expect(ArchiveKey.read(.line(1)).repeats)
}

@MainActor
@Test func filterMenusKeepPreviewSeparateAndRestoreCommittedSelection() {
    let model = ArchiveModel()
    model.request.query = "тест"
    let role = FilterMenuKind.role
    var authors = role.selection(in: model)
    authors.move(by: 2)
    #expect(model.request.role == .any)
    #expect(authors.highlighted == 2)
    role.apply(2, from: authors, to: model)
    #expect(model.request.role == .assistant)
    #expect(role.selection(in: model).selected == 2)

    let period = FilterMenuKind.period
    for (index, days) in [0, 7, 30, 90, 365, 0].enumerated() {
        let choice = index == 5 ? 0 : index
        period.apply(choice, from: period.selection(in: model), to: model)
        #expect(model.days == days)
        #expect((model.request.since == nil) == (days == 0))
        #expect(period.selection(in: model).selected == choice)
        #expect(model.request.role == .assistant)
    }
    model.resetFilters()
    #expect(role.selection(in: model).selected == 0)
    #expect(model.request.query == "тест")
}

@Test func legacyPreferencesMigrateOnceWithoutOverwritingNewChoices() throws {
    let old = UUID().uuidString
    let current = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: current))
    defer {
        defaults.removePersistentDomain(forName: old)
        defaults.removePersistentDomain(forName: current)
    }
    defaults.setPersistentDomain(["archiveDirectory": "/demo", "display.beam": false,
                                  "display.glow": 0.0, "display.lines": 0.7, "other": "skip"],
                                 forName: old)
    defaults.set(0.3, forKey: "display.lines")
    LegacyPreferences.migrate(into: defaults, from: old)
    #expect(defaults.string(forKey: "archiveDirectory") == "/demo")
    #expect(defaults.object(forKey: "display.beam") as? Bool == false)
    #expect(defaults.object(forKey: "display.glow") as? Double == 0)
    #expect(defaults.double(forKey: "display.lines") == 0.3)
    #expect(defaults.object(forKey: "other") == nil)
    defaults.removeObject(forKey: "archiveDirectory")
    LegacyPreferences.migrate(into: defaults, from: old)
    #expect(defaults.string(forKey: "archiveDirectory") == nil)
    #expect(defaults.persistentDomain(forName: old)?["archiveDirectory"] as? String == "/demo")
}
