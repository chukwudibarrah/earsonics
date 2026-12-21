// earsonics-iOS/ContentView.swift
import SwiftUI
import AppIntents
import EarsonicsCore

/// The app's tabs. Library is always a tab (its hub page lists the
/// sections); with room for a sidebar (iPad, an unfolded iPhone Duo) the
/// sidebar also lists the sections themselves as shortcuts.
enum AppTab: Hashable {
    case home, search, library, settings
    case section(LibrarySection)
}

struct ContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage(AppearanceChoice.key) private var appearance = AppearanceChoice.defaultValue

    var body: some View {
        Group {
            if appState.serverStore.servers.isEmpty {
                NavigationStack { ServerEditView(isFirstRun: true) }
            } else {
                MainTabs()
            }
        }
        .tint(appState.accentColor)
        .environment(\.appAccent, appState.accentColor)
        .preferredColorScheme(appearance.colorScheme)
        .overlay(alignment: .top) { MessageBanner() }
        // Handoff from the user's other iPhone or iPad (see Handoff.swift).
        .onContinueUserActivity(HandoffState.activityType) { HandoffReceiver.continue($0) }
    }
}

private struct MainTabs: View {
    @Environment(AppState.self) private var appState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private let player = AudioPlayerService.shared

    @State private var selection: AppTab = .home
    @State private var homePath = NavigationPath()
    @State private var searchPath = NavigationPath()
    @State private var libraryPath: [Route] = []
    @State private var settingsPath = NavigationPath()
    @State private var showsNowPlaying = false
    @State private var cardHeight: CGFloat = 0
    @State private var continueOffer: AudioPlayerService.ContinueOffer?
    @Environment(\.scenePhase) private var scenePhase
    @State private var searchQuery = ""
    @Namespace private var nowPlayingZoom

    private var isWide: Bool { horizontalSizeClass == .regular }
    /// Whether the tabs show as a sidebar right now (iPad can switch between
    /// a sidebar and a bar along the top). Read from inside the tabs.
    @State private var showsSidebar = false
    /// The library's sections are shortcuts for the sidebar. Along the top
    /// they'd sit beside the Library tab as a second "library".
    private var showsSections: Bool { isWide && showsSidebar }

    var body: some View {
        TabView(selection: $selection) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                NavigationStack(path: $homePath) { HomeView().routeDestinations() }
                    .reportsSidebar($showsSidebar)
            }

            Tab("Library", systemImage: "square.stack.fill", value: AppTab.library) {
                NavigationStack(path: $libraryPath) { LibraryHubView().routeDestinations() }
                    .reportsSidebar($showsSidebar)
            }

            TabSection("Your Library") {
                ForEach(LibrarySection.allCases) { section in
                    Tab(section.title, systemImage: section.systemImage, value: AppTab.section(section)) {
                        NavigationStack { LibrarySectionView(section: section).routeDestinations() }
                            .reportsSidebar($showsSidebar)
                    }
                    .tabPlacement(.sidebarOnly)
                }
            }
            // Sidebar only: the Library tab already covers it in the tab bar.
            .defaultVisibility(.hidden, for: .tabBar)
            .hidden(!showsSections)

            Tab("Settings", systemImage: "gearshape.fill", value: AppTab.settings) {
                NavigationStack(path: $settingsPath) { SettingsView().routeDestinations() }
                    .reportsSidebar($showsSidebar)
            }

            Tab(value: AppTab.search, role: .search) {
                NavigationStack(path: $searchPath) { SearchView(query: $searchQuery).routeDestinations() }
                    .reportsSidebar($showsSidebar)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        // "Go to Album" and the like from the mini player's menu.
        .environment(\.openRoute) { route in open(route) }
        // On the tab view, so the field belongs to the Search tab: in the
        // tab bar on iPhone, at the top on iPad. (Inside the tab's own
        // stack it hid under the navigation bar until pulled down.)
        .searchable(text: $searchQuery, prompt: "Albums, artists, songs")
        // Choosing Search opens the field, ready to type.
        .tabViewSearchActivation(.searchTabSelection)
        .tabBarMinimizeBehavior(.onScrollDown)
        // A narrow window has the system mini player above the tab bar; a
        // wide one a floating card in the corner, rather than a bar across
        // the whole width.
        .tabViewBottomAccessory(isEnabled: player.currentSong != nil && !isWide) {
            MiniPlayer { showsNowPlaying = true }
                .matchedTransitionSource(id: "nowPlaying", in: nowPlayingZoom)
        }
        .overlay(alignment: .bottomTrailing) {
            if isWide, player.currentSong != nil {
                PlayerCard { showsNowPlaying = true }
                    .matchedTransitionSource(id: "nowPlaying", in: nowPlayingZoom)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
                    .padding(24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        // Lets the end of every page scroll clear of the card.
        .contentMargins(.bottom, isWide && player.currentSong != nil ? cardHeight + 32 : 0, for: .scrollContent)
        .fullScreenCover(isPresented: $showsNowPlaying) {
            NowPlayingView()
                .environment(\.openRoute) { route in open(route) }
                .navigationTransition(.zoom(sourceID: "nowPlaying", in: nowPlayingZoom))
                // Now Playing covers the app's own banner and can't show an
                // alert from behind, so it has its own: "Added to …" and
                // "Already in playlist" from its Add to Playlist menu.
                .overlay(alignment: .top) { MessageBanner(identifier: "nowPlaying.message") }
                .playlistAddConfirmation()
                .playlistPicker()
        }
        // Asks before adding duplicates to a playlist (it never did on
        // iPhone and iPad: the add silently waited for an answer). Now
        // Playing asks while it's open.
        .playlistAddConfirmation(isActive: !showsNowPlaying)
        .playlistPicker(isActive: !showsNowPlaying)
        // The widgets' links (see `ShelfLink`).
        .onOpenURL { url in
            if let link = ShelfLink(url: url) { open(link) }
        }
        // Back in the app and not playing: offer what another device was
        // playing, if it's newer (see `AudioPlayerService.continueOffer`).
        // Also checks each minute while open and idle, since the app may
        // never leave the foreground.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            try? await Task.sleep(for: .seconds(1.5))   // let a launch restore finish first
            while !Task.isCancelled {
                if continueOffer == nil, let offer = await player.continueOffer() {
                    withAnimation(.snappy) { continueOffer = offer }
                }
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .overlay(alignment: .top) {
            if let offer = continueOffer {
                ContinueBanner(offer: offer) {
                    player.accept(offer)
                    withAnimation(.snappy) { continueOffer = nil }
                } dismiss: {
                    withAnimation(.snappy) { continueOffer = nil }
                }
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: player.isPlaying) { _, playing in
            if playing { withAnimation(.snappy) { continueOffer = nil } }
        }
        // Picks up downloads left unfinished when the app was last closed.
        .task(id: appState.activeServerID) {
            if let server = appState.serverStore.activeServer { await DownloadStore.shared.resumePending(server: server) }
            // Siri can name this server's playlists.
            await LibraryStore.shared.loadPlaylists()
            EarsonicsShortcuts.updateAppShortcutParameters()
        }
        // Folding an iPhone Duo, narrowing an iPad window or switching the
        // iPad's tabs from the sidebar to the top bar removes the section
        // shortcuts: keep the person on the same part of the library by
        // opening it inside the Library tab.
        .onChange(of: showsSections) { _, shows in
            if !shows, case .section(let section) = selection {
                libraryPath = [.section(section)]
                selection = .library
            }
        }
    }
}

extension MainTabs {
    /// Follows a widget's link: Now Playing, or Add to Playlist for the song
    /// it showed (over whatever is on screen).
    func open(_ link: ShelfLink) {
        let activeServer = appState.serverStore.activeServer?.id
        switch link {
        case .nowPlaying:
            Task {
                // Opened from the widget, the app may still be bringing its queue back.
                for _ in 0..<30 where player.currentSong == nil {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                if player.currentSong != nil { showsNowPlaying = true }
            }
        case let .addToPlaylist(songID, serverID):
            guard serverID == activeServer else {
                return Messages.shared.show("That song is on another server.")
            }
            let title = player.currentSong?.id == songID ? player.currentSong?.title
                : ShelfStorage.loadNowPlaying().flatMap { $0.songID == songID ? $0.title : nil }
            PlaylistPickRequest.shared.pick = PlaylistPick(songID: songID, songTitle: title)
        case let .showAlbum(id, serverID):
            guard serverID == activeServer else { return }
            open(.albumID(id: id, name: ""))
        case let .playAlbum(id, serverID):
            guard serverID == activeServer else { return }
            Task { await Playback.playAlbum(id, shuffle: false) }
        }
    }

    /// Opens a page from Now Playing: closes it, then pushes the page in the
    /// current tab (the Library tab from Settings or a sidebar section).
    func open(_ route: Route) {
        showsNowPlaying = false
        switch selection {
        case .home:    homePath.append(route)
        case .search:  searchPath.append(route)
        case .library: libraryPath.append(route)
        case .settings, .section:
            selection = .library
            libraryPath = [route]
        }
    }
}

/// The floating pill above the tab bar while something is playing. Tap it
/// to open Now Playing; its buttons work on their own.
struct MiniPlayer: View {
    let open: () -> Void
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    private let player = AudioPlayerService.shared

    var body: some View {
        if let song = player.currentSong {
            HStack(spacing: 12) {
                Artwork(id: song.coverArt, pixels: 120, cornerRadius: 8)
                    .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 0) {
                    Text(song.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if placement != .inline {
                        Text(song.artist ?? "").font(.caption).foregroundStyle(Palette.secondaryText).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                // Compact (the tab bar minimised by scrolling), Previous
                // leaves too little room for the title; Next still fits.
                if placement != .inline {
                    // Restarts the song, or goes back one if it's just begun.
                    Button("Previous", systemImage: "backward.fill") { player.skipPrevious() }
                        .font(.title3)
                }
                Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill") {
                    player.togglePlayPause()
                }
                .font(.title3)
                Button("Next", systemImage: "forward.fill") { player.skipNext() }
                    .font(.title3)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .contentShape(Rectangle())
            .onTapGesture(perform: open)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Now playing: \(song.title), \(song.artist ?? "")")
            .accessibilityAction(named: "Open Now Playing", open)
            // Touch and hold for the rest: favourite, playlists, shuffle, repeat.
            .contextMenu { NowPlayingMenu(song: song) }
        }
    }
}

/// The app-wide message (an action's outcome, or why it failed).
private struct MessageBanner: View {
    /// Tells the UI tests which banner they see (the app's own stays in the
    /// element tree, hidden, while Now Playing covers it).
    var identifier = "message"
    private let messages = Messages.shared

    var body: some View {
        if let banner = messages.banner {
            Text(banner)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .glassEffect()
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
                .accessibilityIdentifier(identifier)
        }
    }
}

#Preview {
    ContentView().environment(AppState.shared)
}

private extension View {
    /// Reports whether the tab view shows as a sidebar (only readable from
    /// inside a tab).
    func reportsSidebar(_ showsSidebar: Binding<Bool>) -> some View {
        modifier(SidebarReporter(showsSidebar: showsSidebar))
    }
}

private struct SidebarReporter: ViewModifier {
    @Binding var showsSidebar: Bool
    @Environment(\.tabBarPlacement) private var placement

    func body(content: Content) -> some View {
        content.onChange(of: placement == .sidebar, initial: true) { _, sidebar in
            if showsSidebar != sidebar { showsSidebar = sidebar }
        }
    }
}
