import SwiftUI

@main
struct MeridianApp: App {
    @State private var updater = UpdateService()

    var body: some Scene {
        Window("Meridian", id: "update") {
            ContentView(service: updater)
                .onAppear {
                    NSApp.activate(ignoringOtherApps: true)
                    updater.start()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    updater.stop()
                }
        }
        .defaultSize(width: 1110, height: 728)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unifiedCompact)
    }
}
