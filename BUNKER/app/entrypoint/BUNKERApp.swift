import SwiftUI

@main
struct BUNKERApp: App {
    @State private var lock = ArchiveLock()

    init() {
        let process = ProcessInfo.processInfo
        guard process.environment["XCTestConfigurationFilePath"] == nil,
              !process.arguments.contains("--temporary") else { return }
        LegacyPreferences.migrate(into: .standard)
    }

    var body: some Scene {
        Window("BUNKER", id: "archive") {
            if !ProcessInfo.processInfo.environment.keys.contains("XCTestConfigurationFilePath") {
                ArchivePage(lock: lock)
                    .frame(minWidth: 890, minHeight: 550)
                    .preferredColorScheme(.dark)
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1220, height: 815)
        .restorationBehavior(.disabled)
        .commands {
            LockCommands(lock: lock)
            if ArchivePage.usesMetal(arguments: ProcessInfo.processInfo.arguments, canvas: TerminalSurface.useCanvas) {
                DisplayCommands()
            }
        }
        Settings { DisplaySettings() }
    }
}

private struct LockCommands: Commands {
    let lock: ArchiveLock

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Заблокировать архив") { lock.lock() }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(lock.phase != .open)
        }
    }
}

private struct DisplayCommands: Commands {
    @FocusedValue(\.displayCommand) private var command

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Настройки…") { command?.open() }
                .keyboardShortcut(",", modifiers: .command)
                .disabled(command == nil)
        }
    }
}

// Import only BUNKER preferences. Leave the previous app's domain intact.
enum LegacyPreferences {
    static func migrate(into defaults: UserDefaults, from domain: String = "ru.egormerkushev.SiloSearch") {
        let marker = "migration.legacyPreferences.v1"
        guard !defaults.bool(forKey: marker) else { return }
        let previous = defaults.persistentDomain(forName: domain) ?? [:]
        for key in ["archiveDirectory", "display.beam", "display.lines", "display.glow"] {
            if defaults.object(forKey: key) == nil, let value = previous[key] {
                defaults.set(value, forKey: key)
            }
        }
        defaults.set(true, forKey: marker)
    }
}
