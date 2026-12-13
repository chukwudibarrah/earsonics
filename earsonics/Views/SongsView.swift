// Views/SongsView.swift
import SwiftUI
import os
import EarsonicsCore

struct SongsView: View {
    @Environment(AppState.self) var appState
    @State private var vm = SongsViewModel()
    private var playlists: [Playlist] { LibraryStore.shared.playlists }
    private let player = AudioPlayerService.shared

    var body: some View {
        NavigationStack {
            if vm.isLoading && vm.songs.isEmpty {
                // The whole library loads before it can be sorted (see `LibrarySongs`).
                FocusableProgressView(title: vm.loadedCount == 0 ? "Loading songs..."
                                                                  : "Loading songs... \(vm.loadedCount.formatted())")
            } else if vm.songs.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: vm.error == nil ? "music.note" : "wifi.exclamationmark")
                        .font(.system(size: 60))
                        .foregroundColor(.secondary)
                    Text(vm.error == nil ? "No songs" : "Couldn’t load songs").font(.title)
                    Text(vm.error ?? "No songs were found on the server.")
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    // Also keeps something focusable on screen, so Menu
                    // reaches the sidebar instead of exiting the app.
                    Button {
                        Task { await vm.reload() }
                    } label: {
                        Label("Reload", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(AccentPillButtonStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        TVPageHeader(title: "Tracks", subtitle: "Every track in your library")
                            .padding(.horizontal, AppLayout.horizontalPadding)
                            .padding(.bottom, 10)
                        HStack(spacing: 16) {
                            let isThisPlaying = PlaySource.shared.isPlaying(context: nil, source: "tracks")
                            Button {
                                if isThisPlaying {
                                    appState.player.togglePlayPause()
                                } else {
                                    appState.player.load(songs: LibrarySongs.queue(vm.songs, from: 0), startIndex: 0,
                                                         shuffle: false)
                                    PlaySource.shared.record("tracks")
                                }
                            } label: {
                                PlayToggleLabel(isThisPlaying: isThisPlaying)
                            }
                            Button {
                                Task { await vm.shuffleLibrary() }
                            } label: {
                                Label("Shuffle play", systemImage: "shuffle")
                            }
                        }
                        .buttonStyle(AccentPillButtonStyle())
                        .padding(.horizontal, AppLayout.horizontalPadding)

                        LazyVStack(spacing: 2) {
                            ForEach(Array(vm.songs.enumerated()), id: \.element.id) { idx, song in
                                SongRow(song: song, index: idx, contextSongs: vm.songs, playlists: playlists, showTrackNumber: false,
                                        source: "tracks", queueLimit: LibrarySongs.queueLimit)
                            }
                        }
                        .padding(.horizontal, AppLayout.horizontalPadding)
                        .padding(.bottom, 120)
                    }
                    .padding(.top, AppLayout.contentTopPadding)
                }
            }
        }
        .task {
            if vm.songs.isEmpty { await vm.reload() }
            await LibraryStore.shared.loadPlaylists()
        }
    }
}

@MainActor
@Observable
final class SongsViewModel {
    /// Every song, by title (see `LibrarySongs`).
    var songs: [Song] = []
    var isLoading = false
    /// Songs arrived so far, while loading.
    var loadedCount = 0
    /// Message from the last failed load, shown when there are no songs.
    var error: String?

    /// Loads the whole library again.
    func reload() async {
        guard !isLoading else { return }
        isLoading = true
        loadedCount = 0
        error = nil
        defer { isLoading = false }
        do {
            songs = try await LibrarySongs.loadAll { [weak self] count in self?.loadedCount = count }
        } catch {
            // Only the localized description: a URLError's full description
            // includes the request URL, which carries the auth token and salt.
            Logger(subsystem: "com.wonderworks.earsonics", category: "library")
                .error("Failed to fetch tracks: \(error.localizedDescription, privacy: .public)")
            self.error = error.localizedDescription
        }
    }

    /// From the whole library, not just the list's first songs.
    func shuffleLibrary() async {
        do {
            let picks = try await LibrarySongs.shuffled()
            guard !picks.isEmpty else { return }
            AudioPlayerService.shared.load(songs: picks, startIndex: 0, shuffle: true)
            PlaySource.shared.record("tracks")
        } catch {
            Messages.shared.showFailure("shuffle your music", error)
        }
    }
}
