// earsonics-iOS/EarsonicsPhoneApp.swift
import SwiftUI
import AppIntents
import EarsonicsCore

/// The iPhone and iPad app. Shares the core (EarsonicsCore) and app state
/// (SharedApp/) with the Apple TV app; its screens are its own.
@main
struct EarsonicsPhoneApp: App {
    /// Siri's music requests (see `SiriMediaHandler`).
    @UIApplicationDelegateAdaptor(SiriAppDelegate.self) private var appDelegate

    init() {
        // Registers the Siri phrases (and the playlists they can name).
        EarsonicsShortcuts.updateAppShortcutParameters()
        // Say when quiet actions worked ("Added to Favourites").
        Messages.shared.confirmsActions = true
        // The Now Playing widget and the Play/Pause control follow the player.
        NowPlayingPublisher.shared.start()
        WidgetThemePublisher.shared.start()
        HandoffPublisher.shared.start()
        // Frees what servers removed in earlier versions left behind.
        Task { AppState.shared.serverStore.removeDownloadsOfRemovedServers() }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(AppState.shared)
        }
        // Downloads finish while the app is closed; the system relaunches it
        // to hand them over.
        .backgroundTask(.urlSession(DownloadEngine.sessionIdentifier)) {
            await DownloadEngine.shared.backgroundEventsDelivered()
        }
    }
}
