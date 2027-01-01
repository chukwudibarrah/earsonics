// earsonics-Mac/MacNavigation.swift
import SwiftUI

/// The sidebar's pages.
enum MacPage: Hashable {
    case home, search
    case section(LibrarySection)
}

/// Where the window is. Shared, so the menu bar's commands can move it.
@MainActor @Observable
final class MacNavigation {
    static let shared = MacNavigation()

    var page: MacPage = .home
    var showsNowPlaying = false
    var searchQuery = ""
    var isSearchFocused = false
    /// The main window and the mini player take each other's place.
    var isWindowOpen = false
    var isMiniPlayerOpen = false
    /// Brings the window back if it was closed. Set by the app:
    /// only SwiftUI's side can ask for it.
    @ObservationIgnored var openWindow: () -> Void = {}
    /// Each page keeps its own place while another one is open.
    private var paths: [MacPage: [Route]] = [:]

    var path: [Route] {
        get { paths[page] ?? [] }
        set { paths[page] = newValue }
    }

    func show(_ page: MacPage) {
        showsNowPlaying = false
        // Choosing the page that's already open goes back to its start.
        if self.page == page { paths[page] = [] }
        self.page = page
    }

    /// Opens a page from Now Playing or the player card.
    func open(_ route: Route) {
        showsNowPlaying = false
        path.append(route)
    }

    func goBack() {
        if showsNowPlaying { showsNowPlaying = false } else if !path.isEmpty { path.removeLast() }
    }

    func search() {
        showsNowPlaying = false
        isSearchFocused = true
    }
}
