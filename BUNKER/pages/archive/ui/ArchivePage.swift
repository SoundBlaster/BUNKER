import AppKit
import Carbon.HIToolbox
import DialogSearch
import SiloComponents
import SwiftUI

struct ArchivePage: View {
    private var preferences = DisplayPreferences()
    @State private var model = ArchiveModel()
    @State private var started = false
    @State private var navigation = ArchiveNavigation()
    @State private var menus = [ArchiveNavigation.Filter: UUID]()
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
    @AppStorage("archiveDirectory") private var saved = ""

    var body: some View {
        console
            .environment(\.displayEffects, preferences.current)
            .onAppear(perform: start)
            .onChange(of: model.transcript?.conversationId) {
                readingIndex = model.plan.flatMap { plan in plan.anchor.map { plan.blocks[$0].index } } ?? 0
                if navigation.inspectorOpen { prepareInspector() }
            }
            .onChange(of: content) {
                navigation.reconcile(content: content)
                if content == .ready || content == .resultsOnly { focused = navigation.pane }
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
            FilterBar(model: model, cursor: navigation.pane == .filters ? navigation.filter : nil, activation: menus)
                .focusable(interactions: .edit)
                .focusEffectDisabled()
                .focused($focused, equals: .filters)
                .disabled(model.inventory == nil)
                .padding(.bottom, 14)
            workspace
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
        .accessibilityHidden(navigation.help)
        .overlay {
            if navigation.help { KeyboardHelp { navigation.help = false } }
        }
        .background { WindowKeys(handle: handleKey).frame(width: 0, height: 0) }
        .onChange(of: navigation.pane) { focused = navigation.pane }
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
            ProgressView { Text("Открываю каталог…").terminalLabel(14) }.frame(maxWidth: .infinity, maxHeight: .infinity)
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
                ProgressView { Text("Ищу…").terminalLabel(14) }.frame(maxWidth: .infinity, maxHeight: .infinity)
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
                            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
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
                                ProgressView()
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
                if model.searching { Text("Поиск…").foregroundStyle(Panel.amber) }
                else if let elapsed = model.elapsed { Text("\(elapsed) мс") }
                else if model.inventory != nil { Text("Локальный архив") }
            }
            .terminalLabel()
            Spacer()
            if model.inventory != nil {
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
            Button { navigation.help = true } label: { Text("⌘/ Клавиши").terminalLabel() }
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

    func handleKey(_ event: NSEvent) -> Bool {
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
            else if filter == .reset { model.resetFilters() }
            else { menus[filter] = UUID() }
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
