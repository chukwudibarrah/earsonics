// Views/PlaylistsView.swift
import SwiftUI
import EarsonicsCore

struct PlaylistsView: View {
    @Environment(AppState.self) var appState
    private var playlists: [Playlist] { LibraryStore.shared.playlists }
    @State private var isLoading = true
    @State private var showCreate = false
    @State private var newPlaylistName = ""
    @State private var navPath = NavigationPath()
    private let player = AudioPlayerService.shared

    // Same structure as HomeView: a path-based stack whose root is one stable
    // container, destinations registered with navigationDestination, and the
    // navigation bar hidden. The previous version — a conditional directly
    // as the stack's root, pushing via NavigationLink, with modifiers on the
    // stack itself — could leave a playlist on screen over other tabs.
    var body: some View {
        NavigationStack(path: $navPath) {
            Group {
                if isLoading && playlists.isEmpty {
                    FocusableProgressView(title: "Loading Playlists...")
                } else if playlists.isEmpty {
                    VStack(spacing: 20) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 60)).foregroundColor(.secondary)
                        Text("No Playlists").font(.title)
                        Text("Create a playlist to get started").foregroundColor(.secondary)
                        newPlaylistButton
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            TVPageHeader(title: "Playlists", subtitle: "Saved sets from your server",
                                         count: playlists.count.tvCounted("playlist"))
                                .padding(.bottom, 16)
                            newPlaylistButton
                                .padding(.bottom, 12)
                            ForEach(playlists) { playlist in
                                Button {
                                    navPath.append(playlist)
                                } label: {
                                    PlaylistRow(playlist: playlist) {
                                        Task { await loadPlaylists() }
                                    }
                                }
                                .buttonStyle(CardlessButtonStyle())
                                .contextMenu {
                                    Button(role: .destructive) {
                                        Task {
                                            do {
                                                try await SubsonicClient.shared.deletePlaylist(id: playlist.id)
                                                Messages.shared.show("Deleted “\(playlist.name)”")
                                            } catch {
                                                Messages.shared.showFailure("delete “\(playlist.name)”", error)
                                            }
                                            await loadPlaylists()
                                        }
                                    } label: { Label("Delete Playlist", systemImage: "trash") }
                                }
                            }
                        }
                        .padding(.top, AppLayout.contentTopPadding)
                        .padding(.horizontal, AppLayout.horizontalPadding)
                        .padding(.bottom, 120)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Playlist.self) { playlist in
                PlaylistDetailView(playlist: playlist)
                    .marksPageForFocus()
            }
            // Re-runs when returning from a playlist, picking up renames and
            // track-count changes.
            .task { await loadPlaylists() }
            .alert("New playlist", isPresented: $showCreate) {
                TextField("Name", text: $newPlaylistName)
                Button("Create") {
                    Task {
                        if !newPlaylistName.isEmpty {
                            _ = await PlaylistAdder.shared.create(name: newPlaylistName, songIDs: [])
                            newPlaylistName = ""
                            await loadPlaylists()
                        }
                    }
                }
                Button("Cancel", role: .cancel) { newPlaylistName = "" }
            }
        }
    }

    // In the content rather than a toolbar item: the screen has no visible
    // navigation bar, so a toolbar button never appeared.
    private var newPlaylistButton: some View {
        Button { showCreate = true } label: {
            Label("New playlist", systemImage: "plus")
        }
        .buttonStyle(AccentPillButtonStyle())
    }

    /// Always fresh here: this screen shows names and track counts that
    /// other screens may have changed.
    private func loadPlaylists() async {
        isLoading = true
        await LibraryStore.shared.loadPlaylists(force: true)
        isLoading = false
    }
}

// MARK: - Playlist Row
struct PlaylistRow: View {
    let playlist: Playlist
    let onRefresh: () -> Void

    var body: some View {
        HStack(spacing: 24) {
            CoverArtView(id: playlist.coverArt, size: 100)
                .frame(width: 80, height: 80)
                .cornerRadius(10)

            VStack(alignment: .leading, spacing: 6) {
                Text(playlist.name)
                    .font(.title3).bold()
                HStack(spacing: 12) {
                    if let count = playlist.songCount {
                        Label("\(count) tracks", systemImage: "music.note")
                            .font(.callout)
                    }
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.callout)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .cardSurface(cornerRadius: 10)
    }
}

// MARK: - Playlist Detail
struct PlaylistDetailView: View {
    let playlist: Playlist
    @Environment(AppState.self) var appState
    private let player = AudioPlayerService.shared
    @Environment(\.appAccent) private var appAccent
    @State private var loadedPlaylist: Playlist? = nil
    @State private var isLoading = true
    @State private var isEditing = false
    @State private var editName = ""
    private var playlists: [Playlist] { LibraryStore.shared.playlists }

    var songs: [Song] { loadedPlaylist?.songs ?? [] }

    var isThisPlaylistPlaying: Bool {
        guard let current = player.currentSong else { return false }
        return songs.contains { $0.id == current.id }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 50) {
            // Left panel
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 10) {
                    Button {
                        if isThisPlaylistPlaying {
                            player.togglePlayPause()
                        } else if !songs.isEmpty {
                            appState.player.load(songs: songs, startIndex: 0, shuffle: false,
                                                 context: .playlist(id: playlist.id))
                        }
                    } label: {
                        Label(isThisPlaylistPlaying && player.isPlaying ? "Pause" : "Play",
                              systemImage: isThisPlaylistPlaying && player.isPlaying ? "pause.fill" : "play.fill")
                            .frame(maxWidth: .infinity)
                            .font(.caption2)
                    }

                    Button {
                        if isThisPlaylistPlaying {
                            player.toggleShuffle()
                        } else if !songs.isEmpty {
                            appState.player.load(songs: songs, startIndex: Int.random(in: songs.indices),
                                                 shuffle: true, context: .playlist(id: playlist.id))
                        }
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                            .frame(maxWidth: .infinity)
                            .font(.caption2)
                    }

                    Button {
                        editName = loadedPlaylist?.name ?? playlist.name
                        isEditing = true
                    } label: {
                        Label("Rename", systemImage: "pencil")
                            .frame(maxWidth: .infinity)
                            .font(.caption2)
                    }
                }
                .buttonStyle(AccentPillButtonStyle())

                CoverArtView(id: playlist.coverArt, size: 400)
                    .frame(width: 250, height: 250)
                    .cornerRadius(16)

                Text(loadedPlaylist?.name ?? playlist.name)
                    .font(.headline)
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)

                if let comment = playlist.comment {
                    Text(comment).foregroundColor(.secondary).font(.caption2)
                }

                if let count = loadedPlaylist?.songCount ?? playlist.songCount {
                    Text("\(count) tracks")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                Spacer()
            }
            .frame(width: 250)

            // Right panel: track list
            if isLoading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        // Keyed by position because a playlist can hold the same
                        // song twice; the inner `.id` recreates a row (and its
                        // star state) when a removal shifts a different song
                        // into that position.
                        ForEach(Array(songs.enumerated()), id: \.offset) { idx, song in
                            SongRow(
                                song: song,
                                index: idx,
                                contextSongs: songs,
                                playContext: .playlist(id: playlist.id),
                                playlists: playlists,
                                showTrackNumber: false
                            ) {
                                Task {
                                    do {
                                        try await SubsonicClient.shared.updatePlaylist(
                                            id: playlist.id, indexesToRemove: [idx])
                                    } catch {
                                        Messages.shared.showFailure("remove “\(song.title)”", error)
                                    }
                                    await reload()
                                }
                            }
                            .id(song.id)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 120)
                }
            }
        }
        .padding(.top, AppLayout.detailTopPadding)
        .padding(.horizontal, AppLayout.horizontalPadding)
        .task {
            async let playlistsLoaded: Void = LibraryStore.shared.loadPlaylists()
            await reload()
            await playlistsLoaded
        }
        .alert("Rename Playlist", isPresented: $isEditing) {
            TextField("Name", text: $editName)
            Button("Save") {
                Task {
                    do {
                        try await SubsonicClient.shared.updatePlaylist(id: playlist.id, name: editName)
                        await LibraryStore.shared.loadPlaylists(force: true)
                    } catch {
                        Messages.shared.showFailure("rename the playlist", error)
                    }
                    await reload()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func reload() async {
        isLoading = true
        do {
            loadedPlaylist = try await SubsonicClient.shared.getPlaylist(id: playlist.id)
        } catch {
            Messages.shared.showFailure("load “\(playlist.name)”", error)
        }
        isLoading = false
    }
}
