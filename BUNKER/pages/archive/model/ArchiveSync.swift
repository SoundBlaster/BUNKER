import Foundation

/// Only consume the versioned events. CLI diagnostics may contain private paths or titles.
enum ArchiveSync {
    struct Status: Equatable, Sendable {
        var title: String
        var fraction: Double?
        var failed = false
    }

    private struct Event: Decodable {
        let phase: String
        let saved: Int?
        let failed: Int?
        let total: Int?
        let seconds: Int?
        let fragments: Int?
        let checked: Int?
        let updated: Int?
        let reused: Int?
    }

    struct Report {
        private var saved = 0
        private var failures = 0
        private var phase = ""
        private var indexSummary: String?

        mutating func consume(_ line: String) -> Status? {
            let prefix = "sync-v1 "
            guard line.hasPrefix(prefix),
                  let event = try? JSONDecoder().decode(Event.self, from: Data(line.dropFirst(prefix.count).utf8))
            else { return nil }
            phase = event.phase
            switch phase {
            case "checking": return Status(title: "ПРОВЕРКА АРХИВА…")
            case "catalog":
                return Status(title: event.total.map { "КАТАЛОГ CHATGPT · НАЙДЕНО \($0)" } ?? "КАТАЛОГ CHATGPT · ЗАГРУЗКА…")
            case "compare":
                guard let total = event.total, total > 0, let checked = event.checked,
                      (0...total).contains(checked) else { return nil }
                return Status(title: "СВЕРКА АРХИВА  \(checked) / \(total)", fraction: Double(checked) / Double(total))
            case "waiting": return Status(title: "ЛИМИТ CHATGPT · ПАУЗА  \(event.seconds ?? 60) С")
            case "rag": return Status(title: "ИНДЕКС RAG · ФРАГМЕНТОВ  \(event.fragments ?? 0)")
            case "download":
                guard let count = event.saved, let errors = event.failed, let total = event.total,
                      total >= 0, count >= 0, count <= total, errors >= 0, errors <= total - count else { return nil }
                saved = count
                failures = errors
                if total == 0 { return Status(title: "ИЗМЕНЕНИЙ НЕТ") }
                let completed = count + errors
                let suffix = errors > 0 ? "   ОШИБОК \(errors)" : ""
                return Status(title: "ЗАГРУЗКА  \(completed) / \(total) НОВЫХ И ИЗМЕНЁННЫХ\(suffix)", fraction: Double(completed) / Double(total))
            case "snapshot": return Status(title: "СОХРАНЯЮ КОПИЮ…")
            case "index":
                guard let total = event.total, let updated = event.updated, let reused = event.reused else {
                    return Status(title: "ОБНОВЛЯЮ ИНДЕКС…")
                }
                guard updated >= 0, updated <= total, reused >= 0, reused <= total - updated else { return nil }
                let processed = updated + reused
                if processed < total {
                    return Status(title: "ИНДЕКС  \(processed) / \(total)", fraction: Double(processed) / Double(total))
                }
                let summary = "ИНДЕКС · \(updated) ОБНОВЛЕНО · \(reused) БЕЗ ИЗМЕНЕНИЙ"
                indexSummary = summary
                return Status(title: summary, fraction: 1)
            default: return nil
            }
        }

        func result(exit: Int32) -> Status {
            if exit == 0 && phase == "done" {
                let title = saved == 0 ? "АРХИВ АКТУАЛЕН" : "СОХРАНЕНО ДИАЛОГОВ \(saved)"
                return Status(title: title + (indexSummary.map { "   ·   " + $0 } ?? ""))
            }
            let title = switch phase {
            case "mismatch": "ОТКРЫТ ДРУГОЙ АРХИВ · ПРОВЕРЬТЕ АККАУНТ И ПАПКУ"
            case "busy": "АРХИВ УЖЕ ОБНОВЛЯЕТСЯ"
            case "login": "ТРЕБУЕТСЯ ВХОД · CODEX LOGIN"
            case "limited": "ЛИМИТ CHATGPT · ПОВТОРИТЕ ПОЗЖЕ"
            case "partial": "СОХРАНЕНО \(saved) · ОШИБОК \(failures) · ПОВТОРИТЕ ⇧⌘R"
            case "indexError": "ДИАЛОГИ СОХРАНЕНЫ · ОШИБКА ИНДЕКСА"
            case "": "ПРОВЕРЬТЕ ДИСК И КОМАНДУ MAKE SYNC-UI В CHATGPTDIALOGS"
            default: "СБОЙ СИНХРОНИЗАЦИИ · ПРОВЕРЬТЕ СЕТЬ И АРХИВ"
            }
            return Status(title: title, failed: true)
        }
    }

    @concurrent static func run(checkout: URL, folder: URL,
                                update: @MainActor @Sendable (Status) -> Void) async -> Status {
        let command = Process()
        command.executableURL = URL(filePath: "/usr/bin/make")
        command.arguments = ["-s", "sync-ui"]
        command.currentDirectoryURL = checkout
        var environment = ProcessInfo.processInfo.environment
        environment["CHATGPTDIALOGS_EXPECTED_FOLDER"] = folder.path
        command.environment = environment
        let pipe = Pipe()
        command.standardOutput = pipe
        command.standardError = FileHandle.nullDevice
        command.standardInput = FileHandle.nullDevice
        var report = Report()
        do {
            try command.run()
            for try await line in pipe.fileHandleForReading.bytes.lines {
                if let status = report.consume(line) { await update(status) }
            }
            command.waitUntilExit()
            return report.result(exit: command.terminationStatus)
        } catch {
            if command.isRunning { command.terminate() }
            return Status(title: "НЕ УДАЛОСЬ ЗАПУСТИТЬ CHATGPTDIALOGS", failed: true)
        }
    }
}
