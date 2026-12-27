// earsonics-Mac/EarsonicsMacApp.swift
import SwiftUI
import EarsonicsCore

/// The Mac app. Shares the core (EarsonicsCore), the app state (SharedApp/)
/// and the iPad app's pages (earsonics-iOS/); its window, sidebar, menus and
/// settings window are its own.
@main
struct EarsonicsMacApp: App {
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate

    init() {
        // Say when quiet actions worked ("Added to Favourites").
        Messages.shared.confirmsActions = true
        HandoffPublisher.shared.start()
        Task { AppState.shared.serverStore.removeDownloadsOfRemovedServers() }
    }

    var body: some Scene {
        // One window: there's one player.
        Window("earsonics", id: "main") {
            MacContentView()
                .environment(AppState.shared)
                .frame(minWidth: 860, minHeight: 680)
        }
        .defaultSize(width: 1240, height: 820)
        .commands { MacCommands() }

        Settings {
            MacSettingsView()
                .environment(AppState.shared)
        }
    }
}

/// The music carries on when the window is closed; the Dock icon brings the
/// window back. Also takes Handoff from the user's iPhone or iPad.
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// The song's icon in the Dock was clicked. Handled here because
    /// SwiftUI's `onContinueUserActivity` is never called in a `Window`
    /// scene: the song was dropped and the app just came to the front.
    func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        guard userActivity.activityType == HandoffState.activityType else { return false }
        MacNavigation.shared.openWindow()
        HandoffReceiver.continue(userActivity)
        return true
    }
}
