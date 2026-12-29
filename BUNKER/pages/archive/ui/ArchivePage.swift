import AppKit
import Carbon.HIToolbox
import DialogSearch
import SiloComponents
import SiloInteraction
import SwiftUI

struct ArchivePage: View {
    static func usesMetal(arguments: [String], canvas: Bool) -> Bool {
        !canvas && !arguments.contains("--swiftui")
    }

    private var preferences = DisplayPreferences()
    let lock: ArchiveLock
    @State private var model = ArchiveModel()
    @State private var started = false
    @State private var navigation = ArchiveNavigation()
    @State private var picker = SiloSelectState(options: [], selected: nil)
    @State private var opened: FilterMenuKind?
    @State private var menuPageSize = 1
    @State private var reading: ReadingCommand?
    @State private var readingIndex = 0
    @State private var inspector: ConversationInspector?
    @State private var visibleRows = 6
    @FocusState private var focused: ArchiveNavigation.Pane?
    private var typing: Bool { focused == .query }
    private var content: ArchiveNavigation.Content {
        guard model.inventory != nil else { return .empty }
        if model.searching || model.displayed != model.request { return .pending }
        guard model.selected != nil else { return .empty }
        return model.readError == nil ? .ready : .resultsOnly
    }
    @AppStorage("syncCheckout") private var syncCheckout = ""
    @AppStorage("archiveDirectory") private var saved = ""

    init(lock: ArchiveLock) {
        self.lock = lock
    }

    var body: some View {
        let metal = Self.usesMetal(arguments: ProcessInfo.processInfo.arguments, canvas: TerminalSurface.useCanvas)
        Group {
            if lock.phase != .open {
                if metal {
                    MetalLock(lock: lock).ignoresSafeArea(.container, edges: .top)
                } else {
                    LockPanel(lock: lock)
                }
            } else if metal {
                MetalSearch(model: model, choose: choose, reload: reload, synchronize: synchronize, lockArchive: lock.lock)
                    .ignoresSafeArea(.container, edges: .top)
            } else {
                console
            }
        }
            .environment(\.displayEffects, preferences.current)
            .task(id: lock.retrySeconds > 0) {
                while lock.retrySeconds > 0 {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    lock.refreshRetry()
                }
            }
            .onAppear { if lock.phase == .open { start() } }
            .onChange(of: lock.phase) { if lock.phase == .open { start() } }
            .onChange(of: model.transcript?.conversationId) {
                readingIndex = model.plan.flatMap { plan in plan.anchor.map { plan.blocks[$0].index } } ?? 0
                if navigation.inspectorOpen { prepareInspector() }
            }
            .onChange(of: content) {
                navigation.reconcile(content: content)
                if opened == nil && (content == .ready || content == .resultsOnly) { focused = navigation.pane }
            }
            .onChange(of: model.request) {
                if !model.request.hasFilters && navigation.filter == .reset { navigation.filter = .project }
                navigation.closeInspector(content: content, returnToReader: false)
                model.search(debounce: true)
            }
            .onChange(of: model.inventory != nil) {
                guard model.inventory != nil, let folder = model.folder else { return }
                focusSearch()
                if !ProcessInfo.processInfo.arguments.contains("--temporary") {
                    saved = folder.path
                }
            }
    }

    private var console: some View {
        VStack(spacing: 0) {
            Masthead(inventory: model.inventory, choose: choose, reload: reload)
            Rail()
            searchBar.padding(.top, 14).padding(.bottom, 10)
            FilterBar(model: model, cursor: navigation.pane == .filters ? navigation.filter : nil, opened: opened, open: openMenu)
                .focusable(interactions: .edit)
                .focusEffectDisabled()
                .focused($focused, equals: .filters)
                .disabled(model.inventory == nil)
                .padding(.bottom, 14)
            workspace.progressViewStyle(BeamActivityStyle())
            status
            Rail()
        }
        .padding(.horizontal, 15)
        .padding(.bottom, 11)
        .background(Panel.base.ignoresSafeArea())
        .ignoresSafeArea(.container, edges: .top)
        .tint(Panel.mint)
        .disabled(navigation.help)
        .allowsHitTesting(!navigation.help)
        .accessibilityHidden(navigation.help || opened != nil)
        .overlayPreferenceValue(FilterAnchor.self) { anchors in
            if let opened, let anchor = anchors[opened] {
                GeometryReader { proxy in
                    let layout = SiloSelectLayout(anchor: proxy[anchor], viewport: CGRect(origin: .zero, size: proxy.size),
                                                  count: picker.options.count)
                    Color.clear.contentShape(Rectangle()).onTapGesture { closeMenu() }
                    let trigger = proxy[anchor]
                    let compact = opened != .project
                    FilterMenu(kind: opened, state: $picker, layout: layout, accept: applyOption, cancel: { closeMenu() })
                        .frame(width: compact ? trigger.width : layout.frame.width, height: layout.frame.height)
                        .position(x: compact ? trigger.midX : layout.frame.midX, y: layout.frame.midY)
                        .onChange(of: layout.pageSize, initial: true) { menuPageSize = layout.pageSize }
                }
            }
        }
        .overlay {
            if navigation.help { KeyboardHelp { navigation.help = false } }
        }
        .background { WindowKeys(handle: handleKey).frame(width: 0, height: 0) }
        .onChange(of: navigation.pane) { if opened == nil { focused = navigation.pane } }
        .onChange(of: focused) {
            if focused == .query { navigation.focus(.query) }
            if focused == .inspector && navigation.inspectorOpen { navigation.focus(.inspector) }
        }
        .onChange(of: navigation.inspectorOpen) {
            if !navigation.inspectorOpen { inspector = nil }
        }
        .onChange(of: navigation.help) { if !navigation.help { focused = navigation.pane } }
    }

    private var searchBar: some View {
        @Bindable var model = model
        return HStack(spacing: 9) {
            HStack(spacing: 11) {
                Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .medium))
                    .foregroundStyle(typing ? Panel.mint : Panel.blue)
                TextField("ПОИСК ПО НАЗВАНИЯМ И СООБЩЕНИЯМ", text: $model.request.query)
                    .terminalContent(18)
                    .textFieldStyle(.plain).focusEffectDisabled()
                    .foregroundStyle(Panel.light)
                    .focused($focused, equals: .query)
                    .accessibilityIdentifier("query")
                    .onSubmit { submit() }
                if !model.request.query.isEmpty {
                    Tool(symbol: "xmark", label: "Очистить запрос") { model.request.query = ""; focusSearch() }
                } else {
                    Text("⌘ F").foregroundStyle(Panel.dim).terminalLabel()
                }
            }
            .padding(.horizontal, 14).frame(height: 46)
            .background(Panel.well)
            .overlay {
                Rectangle().strokeBorder(typing ? Panel.mint : Panel.blue.opacity(0.7), lineWidth: 1.2)
                    .terminalGlow(color: Panel.mint.opacity(typing ? 0.53 : 0.15), radius: 4)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onTapGesture { focusSearch() }
            .beamHighlight(typing)
            Button(action: { submit() }) {
                Instrument(glow: 0.28) {
                    TerminalButton(title: "НАЙТИ   ↵", id: "find", filled: true, size: 17)
                }
                .frame(width: 137, height: 46)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Найти")
            .buttonStyle(.plain)
            .terminalGlow(color: Panel.mint.opacity(0.32), radius: 5)
        }
        .disabled(model.inventory == nil)
    }

    @ViewBuilder private var workspace: some View {
        if model.loading {
            ProgressView("Открываю каталог…").id(model.activityID).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.error {
            VStack {
                Spacer()
                Notice(title: model.inventory == nil ? "Архив недоступен" : "Ошибка поиска", detail: error)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 16) {
                    if model.inventory != nil && model.request.mode != .exact {
                        Button { model.request.mode = .exact } label: { Text("Точный поиск").terminalLabel(13) }
                    }
                    Button(action: reload) { Text("Повторить").terminalLabel(13) }
                    Button(action: choose) { Text("Выбрать архив").terminalLabel(13) }
                }
                Spacer()
            }.frame(maxWidth: .infinity)
        } else if model.inventory == nil {
            VStack {
                Spacer()
                Notice(title: "Открыть ChatGPTDialogs", detail: "Выберите папку аккаунта с локальной копией переписок или папку dialogs.")
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: choose) { Text("Выбрать архив…").terminalLabel(13) }
                    .keyboardShortcut(.defaultAction)
                Spacer()
            }.frame(maxWidth: .infinity)
        } else if model.hits.isEmpty {
            if model.searching {
                ProgressView("Ищу…").id(model.activityID).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Notice(title: "Диалоги не найдены", detail: "Попробуйте другую фразу или измените фильтры.")
            }
        } else {
            GeometryReader { proxy in
                let columns = ArchiveColumns(width: proxy.size.width, inspecting: navigation.inspectorOpen)
                HStack(spacing: ArchiveColumns.gap) {
                    Results(hits: model.hits, selected: model.selected?.id, paneFocused: navigation.pane == .results,
                            term: model.displayed.term, select: { hit in
                        navigation.focus(.results)
                        model.select(hit)
                    }, visibleRows: $visibleRows)
                    .frame(width: columns.results)
                    .focusable(interactions: .edit)
                    .focusEffectDisabled()
                    .focused($focused, equals: .results)
                    .terminalFocus(navigation.pane == .results)
                    ZStack {
                        if let hit = model.selected, let transcript = model.transcript, let plan = model.plan {
                            Reader(hit: hit, transcript: transcript, plan: plan, term: model.displayed.term,
                                   command: reading, inspecting: navigation.inspectorOpen,
                                   compact: columns.reader < 480, toggleInspector: toggleInspector,
                                   focusReader: { navigation.focus(.reader) }, onMessage: followReader)
                                .id(hit.id.uuidString + ":" + model.displayed.term + ":" + String(plan.anchor ?? -1))
                        } else if let error = model.readError {
                            Notice(title: "Переписка недоступна", detail: error)
                        } else {
                            ProgressView("Открываю диалог…").id(model.readingID).frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(width: columns.reader)
                    .focusable(interactions: .edit)
                    .focusEffectDisabled()
                    .focused($focused, equals: .reader)
                    .terminalFocus(navigation.pane == .reader)
                    if navigation.inspectorOpen {
                        ZStack {
                            if let inspector, inspector.hit.id == model.transcript?.conversationId {
                                Inspector(state: inspector, focus: $focused, pane: .inspector,
                                          paneFocused: navigation.pane == .inspector, close: toggleInspector, visit: visit)
                                    .id(inspector.hit.id)
                            } else {
                                ProgressView("Инспектор…").id(model.readingID)
                            }
                        }
                        .frame(width: columns.inspector)
                        .frame(maxHeight: .infinity)
                        .overlay { InspectorBorder(focused: navigation.pane == .inspector) }
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
    }

    private var status: some View {
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                Rectangle().fill(model.inventory == nil ? Panel.amber : Panel.mint)
                    .frame(width: 7, height: 7).terminalGlow(color: Panel.mint, radius: 4)
                Text("ChatGPTDialogs").terminalLabel().foregroundStyle(Panel.mint)
            }
            Group {
                if let status = model.syncStatus {
                    HStack(spacing: 8) {
                        if model.syncing && !status.failed && status.fraction == nil {
                            DelayedActivity { ActivityBeam(size: 16) }.frame(width: 16, height: 16)
                        }
                        Text(status.title).lineLimit(1).foregroundStyle(status.failed ? Panel.amber : Panel.mint)
                    }
                } else if model.searching { Text("Поиск…").foregroundStyle(Panel.amber) }
                else if let elapsed = model.elapsed { Text("\(elapsed) мс") }
                else if model.inventory != nil { Text("Локальный архив") }
            }
            .terminalLabel()
            Spacer()
            if let fraction = model.syncStatus?.fraction {
                ProgressView(value: fraction).progressViewStyle(.linear).tint(Panel.mint).frame(width: 160)
            } else if model.inventory != nil && model.syncStatus == nil {
                Text(navigation.pane.label)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Panel.base).padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Panel.mint)
                    .accessibilityIdentifier("focus")
                ViewThatFits(in: .horizontal) {
                    Text(navigation.hint)
                    Text("Tab  Панели   ⌘K  Фильтры")
                }
                .lineLimit(1)
                .terminalLabel()
            }
            Button { navigation.help = true } label: { Text("⌘/ Справка").terminalLabel() }
                .buttonStyle(.plain)
                .foregroundStyle(Panel.blue)
                .accessibilityIdentifier("shortcuts")
        }
        .foregroundStyle(Panel.dim)
        .frame(height: 35)
    }

    private func start() {
        guard !started else { return }
        started = true
        let args = ProcessInfo.processInfo.arguments
        func argument(_ key: String) -> String? {
            guard let i = args.firstIndex(of: key), args.indices.contains(i + 1) else { return nil }
            return args[i + 1]
        }
        if let query = argument("--query") { model.request.query = query }
        let path = argument("--dialogs") ?? saved
        if !path.isEmpty { model.open(URL(filePath: path, directoryHint: .isDirectory)) }
    }

    private func synchronize() {
        guard !model.syncing else { return }
        guard model.inventory != nil else {
            model.reportSync(.init(title: "СНАЧАЛА ОТКРОЙТЕ АРХИВ · ⌘O", failed: true))
            return
        }
        guard !ProcessInfo.processInfo.arguments.contains("--temporary") else {
            model.reportSync(.init(title: "В ДЕМО СИНХРОНИЗАЦИЯ ОТКЛЮЧЕНА", failed: true))
            return
        }
        func valid(_ url: URL) -> Bool {
            ["Makefile", "scripts/cloud_backup.py"].allSatisfy {
                FileManager.default.isReadableFile(atPath: url.appending(path: $0).path)
            }
        }
        // Never run a Makefile discovered in a user-opened archive.
        if !syncCheckout.isEmpty, valid(URL(filePath: syncCheckout)) {
            model.synchronize(checkout: URL(filePath: syncCheckout))
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Development/GitHub/ChatGPTDialogs")
        panel.message = "Выберите доверенную папку исходников ChatGPTDialogs. BUNKER запомнит её и будет запускать в ней make sync-ui для обновления открытого архива."
        panel.prompt = "Доверять и обновить"
        guard panel.runModal() == .OK, let checkout = panel.url else { return }
        guard valid(checkout) else {
            model.reportSync(.init(title: "НУЖНА ПАПКА ИСХОДНИКОВ CHATGPTDIALOGS", failed: true))
            return
        }
        syncCheckout = checkout.path
        model.synchronize(checkout: checkout)
    }

    private func reload() {
        if let folder = model.folder { model.open(folder) }
        else { choose() }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Открыть"
        panel.message = "Выберите папку аккаунта ChatGPTDialogs или папку dialogs"
        if panel.runModal() == .OK, let url = panel.url {
            model.resetFilters()
            model.open(url)
        }
    }
}

private extension ArchivePage {
    func prepareInspector() {
        guard let hit = model.selected, let transcript = model.transcript else {
            inspector = nil
            return
        }
        inspector = ConversationInspector(hit: hit, transcript: transcript, message: readingIndex)
    }

    func toggleInspector() {
        if navigation.inspectorOpen {
            navigation.closeInspector(content: content)
        } else {
            focusInspector()
        }
    }

    func focusInspector() {
        guard content == .ready, model.transcript != nil else { return }
        if !navigation.inspectorOpen { prepareInspector() }
        navigation.openInspector()
        focused = .inspector
    }

    func followReader(_ message: Int) {
        readingIndex = message
        inspector?.follow(message: message)
    }

    func visit(_ location: Transcript.Location) {
        guard navigation.inspectorOpen, inspector?.hit.id == model.transcript?.conversationId,
              model.plan?.block(for: location) != nil else { return }
        navigation.didVisitMessage()
        reading = ReadingCommand(action: .inspect(location))
    }

    func focusSearch() {
        navigation.focus(.query)
        focused = .query
    }

    func submit() {
        if model.displayed != model.request || model.error != nil || model.searching {
            model.search()
        }
        if content.hasResults {
            navigation.focus(.results)
        }
    }

    func openMenu(_ kind: FilterMenuKind) {
        navigation.focus(.filters)
        navigation.filter = kind.filter
        picker = kind.selection(in: model)
        opened = kind
        if kind != .project { focused = .filters }
    }

    func closeMenu(step: Int = 0) {
        opened = nil
        if step != 0 { navigation.moveFilter(step, canReset: model.request.hasFilters) }
        focused = .filters
    }

    func applyOption(_ index: Int) {
        guard let opened else { return }
        opened.apply(index, from: picker, to: model)
        closeMenu()
    }

    func handleKey(_ event: NSEvent) -> Bool {
        if Int(event.keyCode) == kVK_ANSI_R,
           event.modifierFlags.intersection([.command, .shift, .control, .option]) == [.command, .shift] {
            if !navigation.help && !event.isARepeat {
                if opened != nil { closeMenu() }
                synchronize()
            }
            return true
        }
        if let opened {
            let code = Int(event.keyCode)
            if event.modifierFlags.contains(.command) {
                if [kVK_ANSI_K, kVK_ANSI_F, kVK_ANSI_R, kVK_ANSI_O].contains(code) {
                    closeMenu()
                    if code == kVK_ANSI_F { focusSearch(); return true }
                    return code == kVK_ANSI_K
                }
                return false
            }
            switch code {
            case kVK_Escape: closeMenu()
            case kVK_Tab: closeMenu(step: event.modifierFlags.contains(.shift) ? -1 : 1)
            case kVK_Space where opened == .project: return false
            case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space:
                if let index = picker.highlighted { applyOption(index) }
            case kVK_UpArrow: picker.move(by: -1)
            case kVK_DownArrow: picker.move(by: 1)
            case kVK_Home: picker.move(by: -picker.matches.count)
            case kVK_End: picker.move(by: picker.matches.count)
            case kVK_PageUp, kVK_PageDown:
                let step = menuPageSize
                picker.move(by: code == kVK_PageUp ? -step : step)
            default: return false
            }
            return true
        }
        let code = Int(event.keyCode)
        let key = ArchiveKey.resolve(code, modifiers: event.modifierFlags, in: navigation.pane)
        if navigation.help {
            if !event.isARepeat && (key == .help || code == kVK_Escape || code == kVK_Return || code == kVK_Space) {
                navigation.help = false
                return true
            }
            return !event.modifierFlags.contains(.command) || key != nil
        }
        guard let key else { return false }
        if event.isARepeat && !key.repeats { return true }
        if key == .help { navigation.help = true; return true }
        guard model.inventory != nil else {
            if !model.loading && code == kVK_Return {
                if model.error != nil { reload() } else { choose() }
                return true
            }
            return false
        }
        switch key {
        case .help: break
        case .toggleInspector: toggleInspector()
        case .findInConversation:
            if navigation.pane == .inspector, let editor = event.window?.firstResponder as? NSTextView,
               editor.isFieldEditor { editor.selectAll(nil) }
            focusInspector()
        case .preview(let direction): inspector?.step(direction)
        case .previewEdge(let direction):
            if let inspector { inspector.select(direction < 0 ? 0 : inspector.count - 1) }
        case .visit:
            if let target = inspector?.visit() { visit(target) }
        case .visitFollowing:
            if let inspector, let next = inspector.following {
                inspector.selectFollowing()
                visit(next)
            }
        case .search:
            if typing, let editor = event.window?.firstResponder as? NSTextView, editor.isFieldEditor {
                editor.selectAll(nil)
            }
            focusSearch()
        case .clear:
            model.request.query = ""
        case .submit:
            submit()
        case .enterReader:
            if content.hasReader { navigation.focus(.reader) }
        case .back:
            navigation.back(content: content)
        case .cycle(let direction):
            navigation.cycle(direction, content: content)
        case .filters:
            if navigation.pane == .filters {
                navigation.back(content: content)
            } else {
                navigation.filter = .project
                navigation.focus(.filters)
            }
        case .filter(let direction):
            navigation.moveFilter(direction, canReset: model.request.hasFilters)
        case .activateFilter:
            let filter = navigation.filter
            if let mode = filter.mode { model.request.mode = mode }
            else if let kind = FilterMenuKind(filter) { openMenu(kind) }
            else if filter == .reset { model.resetFilters() }
        case .selectMode(let mode):
            model.request.mode = mode
            if let item = ArchiveNavigation.Filter.allCases.first(where: { $0.mode == mode }) {
                navigation.filter = item
            }
        case .reset:
            model.resetFilters()
        case .select(let direction):
            moveSelection(direction)
        case .page(let direction):
            moveSelection(direction * max(1, visibleRows - 1))
        case .edge(let direction):
            moveSelection(direction * model.hits.count)
        case .read(let action):
            if content == .ready && model.plan != nil {
                navigation.focus(.reader)
                reading = ReadingCommand(action: action)
            }
        }
        return true
    }

    func moveSelection(_ distance: Int) {
        guard content.hasResults && content != .pending else {
            if navigation.pane == .query && model.searching { navigation.focus(.results) }
            return
        }
        if navigation.pane == .query { navigation.focus(.results) }
        model.step(distance)
    }
}
