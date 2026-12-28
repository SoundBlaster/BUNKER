import SwiftUI

@main
struct BUNKERApp: App {
    init() {
        let process = ProcessInfo.processInfo
        guard process.environment["XCTestConfigurationFilePath"] == nil,
              !process.arguments.contains("--temporary") else { return }
        LegacyPreferences.migrate(into: .standard)
    }

    var body: some Scene {
        Window("BUNKER", id: "archive") {
            if !ProcessInfo.processInfo.environment.keys.contains("XCTestConfigurationFilePath") {
                ArchivePage()
                    .frame(minWidth: 890, minHeight: 550)
                    .preferredColorScheme(.dark)
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1220, height: 815)
        .restorationBehavior(.disabled)
        Settings { DisplaySettings() }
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
