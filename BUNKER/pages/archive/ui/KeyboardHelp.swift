import SwiftUI

extension ArchiveNavigation {
    var hint: String {
        switch pane {
        case .query: "↵ Список   ⇧Tab Фильтры   ⌘1–3 Режим   Esc Очистить"
        case .results: "↑↓ Выбор   ↵ Читать   / Поиск   ⌘K Фильтры"
        case .reader: "↑↓ Строки   ⌥↑↓ Сообщения   N Фрагмент   ⌘I Инспектор"
        case .inspector: "↑↓ Выбор   ↵ Перейти   ⇧⌘C Цитата   Esc Закрыть"
        case .filters: "←→ Выбор   ↵ Открыть   ⌘0 Сброс   Esc Назад"
        }
    }
}

struct KeyboardHelp: View {
    let close: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.68).ignoresSafeArea().onTapGesture(perform: close)
            VStack(spacing: 0) {
                HStack {
                    Text("КЛАВИАТУРА").font(.system(size: 18, weight: .semibold, design: .monospaced))
                    Spacer()
                    Button("ESC   ЗАКРЫТЬ", action: close).buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                }
                .foregroundStyle(Panel.base)
                .padding(.horizontal, 18).frame(height: 40).background(Panel.mint)
                HStack(alignment: .top, spacing: 26) {
                    VStack(alignment: .leading, spacing: 9) {
                        heading("НАВИГАЦИЯ")
                        line("Tab  ⇧Tab", "Между панелями")
                        line("↵", "Поиск → список → текст")
                        line("Esc", "Назад, в поиске — очистить")
                        line("⌘F   /", "К строке поиска")
                        line("← →   H L", "Назад и вперёд")
                        heading("ПОИСК И ФИЛЬТРЫ")
                        line("⌘1 ⌘2 ⌘3", "Точный, по смыслу, гибридный")
                        line("⌘K", "К фильтрам и обратно")
                        line("← →   ↵", "Выбрать и открыть фильтр")
                        line("↑ ↓   ↵", "Выбрать пункт и применить")
                        line("⌘0", "Сбросить фильтры")
                        heading("ИНСПЕКТОР")
                        line("⌘I   ⇧⌘F", "Вкл./выкл. или поиск в беседе")
                        line("↑ ↓   ↵", "Выбрать и перейти к реплике")
                        line("⇧⌘C  Esc", "Цитата или закрытие панели")
                    }
                    Divider().overlay(Panel.rule)
                    VStack(alignment: .leading, spacing: 9) {
                        heading("СПИСОК И ПЕРЕПИСКА")
                        line("↑ ↓   K J", "По диалогам или строкам")
                        line("⌥↑ ⌥↓", "По сообщениям")
                        line("PgUp PgDn", "По страницам")
                        line("Space ⇧Space", "На страницу вниз и вверх")
                        line("Home End", "Начало и конец")
                        line("G   ⇧G", "Начало и конец без Fn")
                        line("[   ]", "Сменить диалог при чтении")
                        line("N   ⇧N", "По фрагментам вперёд и назад")
                        line("⌘G   ⇧⌘G", "По совпадениям в панели")
                        line("⌘↵", "Оригинал в ChatGPT")
                        line("⌥↓", "Из инспектора к строке следом")
                        heading("АРХИВ")
                        line("⌘O   ⌘R", "Выбор папки и обновление")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 21).padding(.vertical, 14)
                Panel.rule.frame(height: 1)
                Text("Буквы и / работают вне полей ввода.   ⌘/   Справка")
                    .terminalLabel().foregroundStyle(Panel.dim).frame(height: 34)
            }
            .frame(width: 816)
            .background(Panel.well)
            .overlay { Rectangle().strokeBorder(Panel.mint).allowsHitTesting(false) }
            .terminalGlow(color: Panel.mint.opacity(0.14), radius: 18)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private func heading(_ text: String) -> some View {
        Text(text).terminalLabel(14, weight: .semibold).tracking(1.2).foregroundStyle(Panel.mint).padding(.top, 6)
    }

    private func line(_ key: String, _ action: String) -> some View {
        HStack(spacing: 12) {
            Text(key).terminalLabel().foregroundStyle(Panel.amber).frame(width: 95, alignment: .leading)
            Text(action).terminalLabel(13).foregroundStyle(Panel.light)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
