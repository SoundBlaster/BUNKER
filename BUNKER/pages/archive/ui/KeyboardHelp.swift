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

enum KeyboardGuide {
    static let left = [
        ("", "НАВИГАЦИЯ"),
        ("Tab  ⇧Tab", "Между панелями"),
        ("↵", "Поиск → список → текст"),
        ("Esc", "Назад, в поиске — очистить"),
        ("⌘F   /", "К строке поиска"),
        ("← →   H L", "Назад и вперёд"),
        ("", "ПОИСК И ФИЛЬТРЫ"),
        ("⌘1 ⌘2 ⌘3", "Точный, по смыслу, гибридный"),
        ("⌘K", "К фильтрам и обратно"),
        ("← →   ↵", "Выбрать и открыть фильтр"),
        ("↑ ↓   ↵", "Выбрать пункт и применить"),
        ("⌘0", "Сбросить фильтры"),
        ("", "ИНСПЕКТОР"),
        ("⌘I   ⇧⌘F", "Вкл./выкл. или поиск в беседе"),
        ("↑ ↓   ↵", "Выбрать и перейти к реплике"),
        ("⇧⌘C  Esc", "Цитата или закрытие панели"),
    ]
    static let right = [
        ("", "СПИСОК И ПЕРЕПИСКА"),
        ("↑ ↓   K J", "По диалогам или строкам"),
        ("⌥↑ ⌥↓", "По сообщениям"),
        ("PgUp PgDn", "По страницам"),
        ("Space ⇧Space", "На страницу вниз и вверх"),
        ("Home End", "Начало и конец"),
        ("G   ⇧G", "Начало и конец без Fn"),
        ("[   ]", "Сменить диалог при чтении"),
        ("N   ⇧N", "По фрагментам вперёд и назад"),
        ("⌘G   ⇧⌘G", "По совпадениям в панели"),
        ("⌘↵", "Оригинал в ChatGPT"),
        ("⌥↓", "Из инспектора к строке следом"),
        ("", "АРХИВ"),
        ("⌘O   ⌘R", "Выбор папки и перечитывание"),
        ("⌘L", "Заблокировать архив"),
        ("⇧⌘R", "Синхронизация с ChatGPT"),
    ]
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
                        ForEach(KeyboardGuide.left.indices, id: \.self) { index in
                            let row = KeyboardGuide.left[index]
                            if row.0.isEmpty { heading(row.1) }
                            else { line(row.0, row.1) }
                        }
                    }
                    Divider().overlay(Panel.rule)
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(KeyboardGuide.right.indices, id: \.self) { index in
                            let row = KeyboardGuide.right[index]
                            if row.0.isEmpty { heading(row.1) }
                            else { line(row.0, row.1) }
                        }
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
