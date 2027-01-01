// earsonics-Mac/MacCommands.swift
import SwiftUI
import EarsonicsCore

/// The menu bar. Media keys and headphone buttons reach the player through
/// the system's Now Playing controls, not through here.
struct MacCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        SidebarCommands()
        // One window, so no New Window.
        CommandGroup(replacing: .newItem) {}
        CommandGroup(after: .textEditing) {
            Button("Search Library") {
                openWindow(id: "main")
                MacNavigation.shared.search()
            }
                .keyboardShortcut("f")
        }
        CommandGroup(before: .sidebar) { MacGoCommands() }
        CommandMenu("Controls") { MacControlsCommands() }
        CommandGroup(replacing: .help) {
            Button("Report a Problem…") { openWindow(id: "report") }
            Divider()
            Link("earsonics on GitHub", destination: URL(string: "https://github.com/chukwudibarrah/earsonics")!)
            Link("Privacy Policy", destination: URL(string: "https://github.com/chukwudibarrah/earsonics/blob/main/privacy-policy.md")!)
        }
    }
}

/// View menu: the pages, Now Playing and Back.
private struct MacGoCommands: View {
    @Environment(\.openWindow) private var openWindow
    @AppStorage(MenuBarPlayer.settingKey) private var showsInMenuBar = false
    private let navigation = MacNavigation.shared
    private let player = AudioPlayerService.shared

    var body: some View {
        Button("Back") { navigation.goBack() }
            .keyboardShortcut("[")
            .disabled(navigation.path.isEmpty && !navigation.showsNowPlaying)
        Button(navigation.showsNowPlaying ? "Hide Now Playing" : "Show Now Playing") {
            openWindow(id: "main")
            navigation.showsNowPlaying.toggle()
        }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(player.currentSong == nil)
        Button(navigation.isMiniPlayerOpen ? "Show Main Window" : "Mini Player") {
            openWindow(id: navigation.isMiniPlayerOpen ? "main" : "mini")
        }
            .keyboardShortcut("m", modifiers: [.command, .shift])
        Toggle("Show in Menu Bar", isOn: $showsInMenuBar)
        Divider()
        Button("Home") { show(.home) }.keyboardShortcut("1")
        ForEach(Array(Self.sections.enumerated()), id: \.element) { index, section in
            Button(section.title) { show(.section(section)) }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 2)")))
        }
        Divider()
    }

    /// Shows a page, bringing the window back if it was closed.
    private func show(_ page: MacPage) {
        openWindow(id: "main")
        navigation.show(page)
    }

    /// The sections with a shortcut, ⌘2 to ⌘8.
    private static let sections: [LibrarySection] = [.favourites, .songs, .albums, .artists, .genres, .playlists, .downloads]
}

/// Controls menu: everything the player does.
private struct MacControlsCommands: View {
    @Environment(\.openWindow) private var openWindow
    private let player = AudioPlayerService.shared
    private let navigation = MacNavigation.shared

    var body: some View {
        let song = player.currentSong
        Group {
            Button(player.isPlaying ? "Pause" : "Play") { player.togglePlayPause() }
                .keyboardShortcut(.space, modifiers: [])
            Button("Next") { player.skipNext() }
                .keyboardShortcut(.rightArrow)
            Button("Previous") { player.skipPrevious() }
                .keyboardShortcut(.leftArrow)
            Button("Skip Forward 10 Seconds") { skip(10) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            Button("Skip Back 10 Seconds") { skip(-10) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
        }
        .disabled(song == nil)
        Divider()
        Button("Increase Volume") { player.outputVolume = min(player.outputVolume + 0.1, 1) }
            .keyboardShortcut(.upArrow)
        Button("Decrease Volume") { player.outputVolume = max(player.outputVolume - 0.1, 0) }
            .keyboardShortcut(.downArrow)
        Button(player.outputVolume > 0 ? "Mute" : "Unmute") { player.toggleMute() }
            .keyboardShortcut(.downArrow, modifiers: [.command, .option])
        Divider()
        Toggle("Shuffle", isOn: Binding(get: { player.isShuffled }, set: { if $0 != player.isShuffled { player.toggleShuffle() } }))
            .keyboardShortcut("s", modifiers: [.command, .option])
        Picker("Repeat", selection: Binding(get: { player.repeatMode }, set: setRepeat)) {
            Text("Off").tag(RepeatMode.off)
            Text("All").tag(RepeatMode.all)
            Text("One").tag(RepeatMode.one)
        }
        Menu("Sleep Timer") { SleepTimerMenuItems() }
        Divider()
        if let song {
            let isStarred = LibraryStore.shared.isStarred(.song, id: song.id, fetched: song.starred)
            Button(isStarred ? "Remove from Favourites" : "Add to Favourites") {
                Task { await LibraryStore.shared.toggleStar(.song, id: song.id, isStarred: isStarred) }
            }
            .keyboardShortcut("l")
            RatingMenu(song: song)
            AddToPlaylistMenu(songIDs: [song.id])
            Button("Start Radio") { Task { await player.startRadio(from: song) } }
            Button("Go to Album") {
                if let id = song.albumId { open(.albumID(id: id, name: song.album ?? "")) }
            }
            .disabled(song.albumId == nil)
            Button("Go to Artist") {
                if let id = song.artistId { open(.artistID(id: id, name: song.artist ?? "")) }
            }
            .disabled(song.artistId == nil)
        }
    }

    private func open(_ route: Route) {
        openWindow(id: "main")
        navigation.open(route)
    }

    private func skip(_ seconds: Double) {
        player.seek(to: min(max(player.currentTime + seconds, 0), max(player.duration - 1, 0)))
    }

    /// The player steps through its modes; step to the one asked for.
    private func setRepeat(_ mode: RepeatMode) {
        for _ in 0..<RepeatMode.allCases.count where player.repeatMode != mode { player.cycleRepeat() }
    }
}
