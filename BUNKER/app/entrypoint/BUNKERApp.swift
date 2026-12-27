import SwiftUI

@main
struct BUNKERApp: App {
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
