//
//  ContentView.swift
//  earsonics
//
//  Created by MacDaddy on 02/05/2026.
//

import SwiftUI
import AppIntents
import EarsonicsCore

struct ContentView: View {
    private let appState = AppState.shared
    private let player = AudioPlayerService.shared
    private let playlistAdder = PlaylistAdder.shared
    private let messages = Messages.shared
    @State private var selectedTab: AppTab = .home
    @State private var showNowPlaying = false
    @Namespace private var contentFocus
    @Environment(\.resetFocus) private var resetFocus
    @Environment(\.scenePhase) private var scenePhase
    @State private var continueOffer: AudioPlayerService.ContinueOffer?
    /// Set while focus is on a page or the Now Playing pill; nil while it's
    /// in the sidebar (see the pill's `.disabled`).
    @FocusedValue(\.isOutsideSidebar) private var focusIsOutsideSidebar

    enum AppTab: Hashable {
        case home, artists, genres, songs, playlists, starred, search, settings
    }

    var body: some View {
        ZStack {
            // Sidebar navigation: collapses to an icon rail while browsing,
            // expands with labels when focus moves onto it
            // Library tabs are keyed to the active server: switching servers
            // recreates them, discarding the previous library's data and
            // navigation stacks so they reload from the new server. Settings
            // is deliberately not keyed — the switch happens from inside it.
            TabView(selection: $selectedTab) {
                Tab(value: AppTab.search, role: .search) {
                    SearchView(goHome: { selectedTab = .home })
                        .id(appState.activeServerID)
                        .marksPageForFocus()
                }

                Tab("Home", systemImage: "house", value: AppTab.home) {
                    HomeView(isSelectedTab: selectedTab == .home)
                        .id(appState.activeServerID)
                        .marksPageForFocus()
                }

                Tab("Artists", systemImage: "person", value: AppTab.artists) {
                    ArtistsView()
                        .id(appState.activeServerID)
                        .marksPageForFocus()
                }

                Tab("Genres", systemImage: "guitars", value: AppTab.genres) {
                    GenresView()
                        .id(appState.activeServerID)
                        .marksPageForFocus()
                }

                Tab("Tracks", systemImage: "music.note", value: AppTab.songs) {
                    SongsView()
                        .id(appState.activeServerID)
                        .marksPageForFocus()
                }

                Tab("Playlists", systemImage: "music.note.list", value: AppTab.playlists) {
                    PlaylistsView()
                        .id(appState.activeServerID)
                        .marksPageForFocus()
                }

                Tab("Favourites", systemImage: "bookmark", value: AppTab.starred) {
                    StarredView()
                        .id(appState.activeServerID)
                        .marksPageForFocus()
                }

                Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                    SettingsView()
                        .marksPageForFocus()
                }
            }
            .tabViewStyle(.sidebarAdaptable)
            // The midnight background shared with the iPhone app.
            .appBackground()
            .environment(appState)
            .environment(\.openSettings, OpenSettingsAction { selectedTab = .settings })
            // The now-playing pill below lives outside the tabs. Making the
            // tab area a focus section lets focus move from the pill into it
            // even when no button lines up with the pill (e.g. a sparse empty
            // state); the focus scope lets the pill hand focus back to it.
            .focusSection()
            .focusScope(contentFocus)
            // Fixed-height top strip hosting the now-playing pill so content
            // never jumps when playback starts or stops
            .safeAreaInset(edge: .top) {
                ZStack(alignment: .trailing) {
                    Color.clear
                    if player.currentSong != nil && !showNowPlaying {
                        MiniPlayerBar(onTap: {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                showNowPlaying = true
                            }
                        })
                        .environment(appState)
                        // Menu on the pill would otherwise reach the system
                        // and exit the app (the pill isn't inside a tab, so
                        // the sidebar never sees it). Return to the page
                        // instead; from there Menu opens the sidebar as usual.
                        .onExitCommand { resetFocus(in: contentFocus) }
                        // Out of reach while focus is in the sidebar (open at
                        // launch on tvOS 27.2, and after Menu): it sits level
                        // with the sidebar's first items, and tvOS disables the
                        // page while the sidebar is open, so Right went to the
                        // pill instead of into the page, and Down from it went
                        // back to the sidebar. Up reaches it from the page.
                        .focusedValue(\.isOutsideSidebar, true)
                        .disabled(focusIsOutsideSidebar == nil)
                        .padding(.trailing, AppLayout.horizontalPadding)
                        .transition(.opacity)
                    }
                }
                .frame(height: AppLayout.topStripHeight)
                // The whole strip is one focus target: Up from anywhere at
                // the top of a page reaches the pill, not only from the items
                // directly below it on the right (e.g. Tracks' Play button,
                // on the left, couldn't reach it at all).
                .focusSection()
            }
            .disabled(showNowPlaying)

            // Full-screen Now Playing overlay. It handles Menu itself,
            // stepping back through lyrics/queue before closing.
            if showNowPlaying {
                NowPlayingView(dismiss: {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        showNowPlaying = false
                    }
                })
                    .environment(appState)
                    .zIndex(20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Outcome of an action, or why it failed (see Messages). Not focusable
            // and ignores input, so it never takes focus from the screen below.
            if let banner = messages.banner {
                VStack {
                    Spacer()
                    Text(banner)
                        .font(.callout)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 16)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.bottom, 60)
                }
                .allowsHitTesting(false)
                .zIndex(30)
                .transition(.opacity)
            }
        }
        // The Siri Remote's play/pause button goes to whatever has focus, and
        // most focusable views ignore it, so handle it for the whole app
        // here. (The remote command center's toggle only covers presses that
        // reach the system, e.g. while the app is in the background.)
        .onPlayPauseCommand { player.togglePlayPause() }
        // "Go to artist" / "Go to album": the page opens on the Artists tab
        // (see `TVNavigator`), with Now Playing closed.
        .onChange(of: TVNavigator.shared.request?.id) { _, id in
            guard id != nil else { return }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { showNowPlaying = false }
            selectedTab = .artists
        }
        // The Top Shelf: an album's page, or Play (see `TVNavigator.open(_:)`).
        .onOpenURL { TVNavigator.shared.open($0) }
        .onChange(of: TVNavigator.shared.nowPlayingRequest) { _, id in
            guard id != nil else { return }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { showNowPlaying = true }
        }
        // Siri can name this server's playlists ("Play Road Trip in
        // earsonics"); without them it takes the nearest phrase it knows.
        .task(id: appState.activeServerID) {
            await LibraryStore.shared.loadPlaylists()
            TVShortcuts.updateAppShortcutParameters()
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: showNowPlaying)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: player.currentSong != nil)
        .animation(.easeInOut(duration: 0.25), value: messages.banner)
        // No global .tint(): buttons stay neutral while idle and only take
        // the accent when focused (AccentPillButtonStyle / accentFocusRing)
        .environment(\.appAccent, appState.accentColor)
        .playlistAddConfirmation()
        // Back in the app and not playing: offer what another device was
        // playing, if it's newer (see `AudioPlayerService.continueOffer`).
        // Also checks each minute while open and idle: an Apple TV app
        // usually stays open while the TV sleeps.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            try? await Task.sleep(for: .seconds(1.5))   // let a launch restore finish first
            while !Task.isCancelled {
                if continueOffer == nil, playlistAdder.pending == nil, !showNowPlaying,
                   let offer = await player.continueOffer() {
                    continueOffer = offer
                }
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .alert(
            "Continue listening?",
            isPresented: Binding(get: { continueOffer != nil }, set: { if !$0 { continueOffer = nil } }),
            presenting: continueOffer
        ) { offer in
            Button("Continue") { player.accept(offer) }
            Button("Not Now", role: .cancel) {}
        } message: { offer in
            Text("“\(offer.song.title)”\(offer.song.artist.map { " by \($0)" } ?? "") was playing on \(offer.deviceName).")
        }
        .onAppear {
            if appState.serverStore.servers.isEmpty {
                selectedTab = .settings
            }
        }
    }
}

extension FocusedValues {
    /// True while a page or the Now Playing pill has focus; nil (unset)
    /// while focus is in the sidebar, which isn't ours to mark.
    @Entry var isOutsideSidebar: Bool?
}

extension View {
    /// Marks a page, so focus on it counts as outside the sidebar (see the
    /// Now Playing pill's `.disabled` in ContentView). Needed on each tab and
    /// on every page a tab pushes: pushed pages don't see the tab's value,
    /// and without it Up couldn't reach Now Playing from them.
    func marksPageForFocus() -> some View {
        focusedValue(\.isOutsideSidebar, true)
    }
}

/// Switches to the Settings tab — for empty states (e.g. no server
/// configured) that need to send the user there.
struct OpenSettingsAction {
    let action: () -> Void
    func callAsFunction() { action() }
}

extension EnvironmentValues {
    @Entry var openSettings = OpenSettingsAction {}
}

#Preview {
    ContentView()
}
