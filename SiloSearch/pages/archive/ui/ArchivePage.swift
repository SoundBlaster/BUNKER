import AppKit
import DialogSearch
import SiloComponents
import SwiftUI

struct ArchivePage: View {
    @State private var model = ArchiveModel()
    @State private var started = false
    @FocusState private var typing: Bool
    @AppStorage("archiveDirectory") private var saved = ""

    var body: some View {
        VStack(spacing: 0) {
            Masthead(inventory: model.inventory, choose: choose, reload: reload)
            Rail()
            searchBar.padding(.top, 14).padding(.bottom, 10)
            FilterBar(model: model)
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
        .onAppear(perform: start)
        .onChange(of: model.request) { model.search(debounce: true) }
        .onChange(of: model.inventory != nil) {
            guard model.inventory != nil, let folder = model.folder else { return }
            typing = true
            if !ProcessInfo.processInfo.arguments.contains("--temporary") {
                saved = folder.path
            }
        }
        .background {
            Button("Поиск") { typing = true }.keyboardShortcut("f").hidden()
        }
    }

    private var searchBar: some View {
        @Bindable var model = model
        return HStack(spacing: 9) {
            HStack(spacing: 11) {
                Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .medium))
                    .foregroundStyle(typing ? Panel.mint : Panel.blue)
                TextField("Поиск по названиям и сообщениям", text: $model.request.query)
                    .font(.system(size: 18, weight: .medium, design: .monospaced))
                    .textFieldStyle(.plain).focusEffectDisabled()
                    .foregroundStyle(Panel.light)
                    .focused($typing)
                    .accessibilityIdentifier("query")
                    .onSubmit { model.search() }
                    .onExitCommand { model.request.query = "" }
                    .onKeyPress(.upArrow) { model.step(-1); return .handled }
                    .onKeyPress(.downArrow) { model.step(1); return .handled }
                if !model.request.query.isEmpty {
                    Tool(symbol: "xmark", label: "Очистить запрос") { model.request.query = ""; typing = true }
                } else {
                    Text("⌘ F").foregroundStyle(Panel.dim).font(Panel.mono)
                }
            }
            .padding(.horizontal, 14).frame(height: 46)
            .background(Panel.well)
            .overlay {
                Rectangle().strokeBorder(typing ? Panel.mint : Panel.blue.opacity(0.7), lineWidth: 1.2)
                    .shadow(color: Panel.mint.opacity(typing ? 0.53 : 0.15), radius: 4)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onTapGesture { typing = true }
            Button(action: { model.search() }) {
                Instrument(glow: 0.28) {
                    SiloButton("НАЙТИ   ↵", id: "find", style: .filled, size: 17)
                }
                .frame(width: 137, height: 46)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Найти")
            .buttonStyle(.plain)
            .shadow(color: Panel.mint.opacity(0.32), radius: 5)
        }
        .disabled(model.inventory == nil)
    }

    @ViewBuilder private var workspace: some View {
        if model.loading {
            ProgressView("Открываю каталог…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.error {
            VStack {
                Spacer()
                Notice(title: model.inventory == nil ? "Архив недоступен" : "Ошибка поиска", detail: error)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 16) {
                    if model.inventory != nil && model.request.mode != .exact {
                        Button("Точный поиск") { model.request.mode = .exact }
                    }
                    Button("Повторить") { reload() }
                    Button("Выбрать архив", action: choose)
                }
                Spacer()
            }.frame(maxWidth: .infinity)
        } else if model.inventory == nil {
            VStack {
                Spacer()
                Notice(title: "Открыть ChatGPTDialogs", detail: "Выберите папку аккаунта с локальной копией переписок или папку dialogs.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Выбрать архив…", action: choose).keyboardShortcut(.defaultAction)
                Spacer()
            }.frame(maxWidth: .infinity)
        } else if model.hits.isEmpty {
            if model.searching {
                ProgressView("Ищу…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Notice(title: "Диалоги не найдены", detail: "Попробуйте другую фразу или измените фильтры.")
            }
        } else {
            GeometryReader { proxy in
                HStack(spacing: 10) {
                    Results(hits: model.hits, selected: model.selected?.id, term: model.displayed.term, select: model.select)
                        .frame(width: min(max(345, proxy.size.width * 0.355), 565))
                    if let hit = model.selected, let transcript = model.transcript, let plan = model.plan {
                        Reader(hit: hit, transcript: transcript, plan: plan, term: model.displayed.term)
                            .id(hit.id.uuidString + ":" + model.displayed.term + ":" + String(plan.anchor ?? -1))
                    } else if let error = model.readError {
                        Notice(title: "Переписка недоступна", detail: error)
                    } else {
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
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
                    .frame(width: 7, height: 7).shadow(color: Panel.mint, radius: 4)
                Text("ChatGPTDialogs").foregroundStyle(Panel.mint)
            }
            if model.searching { Text("Поиск…").foregroundStyle(Panel.amber) }
            else if let elapsed = model.elapsed { Text("\(elapsed) мс") }
            else if model.inventory != nil { Text("Локальный архив") }
            Spacer()
            Text("⌘F  Поиск     ↑ ↓  Диалоги     ⌘G  Фрагмент     ⌘↵  Оригинал")
        }
        .font(Panel.mono)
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
