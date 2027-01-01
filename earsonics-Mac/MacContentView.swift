// earsonics-Mac/MacContentView.swift
import SwiftUI
import EarsonicsCore

/// The window: the iPad app's layout, with the library in the sidebar, the
/// same pages beside it and the player card in the corner.
struct MacContentView: View {
    @Environment(AppState.self) private var appState
    @AppStorage(AppearanceChoice.key) private var appearance = AppearanceChoice.defaultValue
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Group {
            if appState.serverStore.servers.isEmpty {
                ServerEditView(isFirstRun: true)
                    .scrollContentBackground(.hidden)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .appBackground()
            } else {
                MacLibraryWindow()
            }
        }
        .tint(appState.accentColor)
        .environment(\.appAccent, appState.accentColor)
        .preferredColorScheme(appearance.colorScheme)
        .overlay(alignment: .top) { MessageBanner() }
        .onAppear {
            MacNavigation.shared.isWindowOpen = true
            // Only if it's open: closing a window that has never been opened
            // creates it, and the mini player then closed this one at launch.
            if MacNavigation.shared.isMiniPlayerOpen { dismissWindow(id: "mini") }
        }
        .onDisappear { MacNavigation.shared.isWindowOpen = false }
    }
}

private struct MacLibraryWindow: View {
    @Environment(AppState.self) private var appState
    @Bindable private var navigation = MacNavigation.shared
    @FocusState private var isSearchFocused: Bool
    @State private var cardHeight: CGFloat = 0
    private let player = AudioPlayerService.shared

    var body: some View {
        // Read here, not in the split view's own closures: it runs those
        // apart from this body, and didn't notice a song starting.
        let isPlayerShown = player.currentSong != nil
        let bottomMargin = isPlayerShown ? cardHeight + 32 : 0
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 300)
        } detail: {
            NavigationStack(path: $navigation.path) {
                page.routeDestinations()
            }
            // A stack per page, so each keeps its own place.
            .id(navigation.page)
            // Lets the end of every page scroll clear of the card.
            .contentMargins(.bottom, bottomMargin, for: .scrollContent)
        }
        .overlay(alignment: .bottomTrailing) {
            if isPlayerShown {
                PlayerCard { showNowPlaying(true) }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
                    .padding(24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: isPlayerShown)
        .background { ToolbarHider(isHidden: navigation.showsNowPlaying) }
        // Covered by Now Playing, so out of VoiceOver's way too.
        .accessibilityHidden(navigation.showsNowPlaying)
        .overlay {
            if navigation.showsNowPlaying {
                NowPlayingView { showNowPlaying(false) }
                    .environment(\.colorScheme, .dark)
                    .transition(.move(edge: .bottom))
            }
        }
        .animation(.snappy, value: navigation.showsNowPlaying)
        .environment(\.openRoute) { navigation.open($0) }
        .playlistAddConfirmation()
        .playlistPicker()
        .offersToContinue()
        .task(id: appState.activeServerID) {
            // Picks up downloads left unfinished when the app was last closed.
            if let server = appState.serverStore.activeServer { await DownloadStore.shared.resumePending(server: server) }
            await LibraryStore.shared.loadPlaylists()
        }
    }

    private func showNowPlaying(_ shows: Bool) { navigation.showsNowPlaying = shows }

    private var sidebar: some View {
        List(selection: Binding(get: { navigation.page }, set: { if let page = $0 { navigation.show(page) } })) {
            Label("Home", systemImage: "house.fill").tag(MacPage.home)
            Label("Search", systemImage: "magnifyingglass").tag(MacPage.search)
            ForEach(LibrarySection.groups, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.sections) { section in
                        Label(section.title, systemImage: section.systemImage).tag(MacPage.section(section))
                    }
                }
            }
        }
        .searchable(text: $navigation.searchQuery, placement: .sidebar, prompt: "Search")
        .searchFocused($isSearchFocused)
        .onChange(of: navigation.isSearchFocused, initial: true) { _, wanted in
            guard wanted else { return }
            isSearchFocused = true
            navigation.isSearchFocused = false
        }
        // Typing in the field shows what it finds.
        .onChange(of: navigation.searchQuery) { _, query in
            if !query.isEmpty, navigation.page != .search { navigation.show(.search) }
        }
    }

    @ViewBuilder private var page: some View {
        switch navigation.page {
        case .home:                 HomeView()
        case .search:               SearchView(query: $navigation.searchQuery)
        case .section(let section): LibrarySectionView(section: section)
        }
    }
}

/// Hides the window's toolbar and title under Now Playing, but not its close,
/// minimise and zoom buttons (SwiftUI's own way of hiding it takes those too).
private struct ToolbarHider: NSViewRepresentable {
    let isHidden: Bool

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let isHidden = isHidden
        // Not during the view update: it changes the window's layout.
        Task {
            guard let window = view.window, window.toolbar?.isVisible == isHidden else { return }
            window.toolbar?.isVisible = !isHidden
            window.titleVisibility = isHidden ? .hidden : .visible
        }
    }
}

/// Puts Back beside the title. (A settings window's own style puts it alone,
/// centred on a second bar, and ignores `windowToolbarStyle`.)
private struct UnifiedToolbar: NSViewRepresentable {
    final class View: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.toolbarStyle = .unified
        }
    }

    func makeNSView(context: Context) -> View { View() }
    func updateNSView(_ view: View, context: Context) { view.window?.toolbarStyle = .unified }
}

/// The Settings window (⌘,): the iPad app's settings page.
struct MacSettingsView: View {
    @Environment(AppState.self) private var appState
    @AppStorage(AppearanceChoice.key) private var appearance = AppearanceChoice.defaultValue

    var body: some View {
        NavigationStack { SettingsView().routeDestinations() }
            .frame(width: 600, height: 640)
            .background { UnifiedToolbar() }
            .tint(appState.accentColor)
            .environment(\.appAccent, appState.accentColor)
            .preferredColorScheme(appearance.colorScheme)
    }
}
