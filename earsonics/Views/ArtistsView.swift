// Views/ArtistsView.swift
import SwiftUI
import EarsonicsCore

struct ArtistsView: View {
    @Environment(AppState.self) var appState
    @State private var vm = LibraryViewModel()
    @State private var searchText: String = ""
    @State private var navPath = NavigationPath()

    var filtered: [Artist] {
        searchText.isEmpty ? vm.artists : vm.artists.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
        }
    }

    // Pages open by value (NavigationLink(value:) + navigationDestination).
    // `NavigationLink { destination }` left the page on screen after
    // switching tabs from the sidebar. The Album destination serves the
    // album links inside ArtistDetailView.
    var body: some View {
        NavigationStack(path: $navPath) {
            Group {
                if vm.isLoading && vm.artists.isEmpty {
                    FocusableProgressView(title: "Loading artists...")
                } else if vm.artists.isEmpty {
                    // Failed or empty load: say so, and keep a focusable control
                    // on screen so Menu reaches the sidebar.
                    VStack(spacing: 16) {
                        Image(systemName: vm.error == nil ? "person" : "wifi.exclamationmark")
                            .font(.system(size: 60))
                            .foregroundColor(.secondary)
                        Text(vm.error == nil ? "No artists" : "Couldn’t load artists").font(.title)
                        Text(vm.error ?? "No artists were found on the server.")
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                        Button {
                            Task { await vm.loadArtists() }
                        } label: {
                            Label("Reload", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(AccentPillButtonStyle())
                    }
                    .padding(60)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    // A search field like the Search tab's, which opens the
                    // full-screen keyboard. `.searchable` drew tvOS's inline
                    // keyboard across the very top of the screen, under the
                    // page title and the Now Playing button.
                    VStack(spacing: 0) {
                        TVPageHeader(title: "Artists", subtitle: "Artist pages and discographies",
                                     count: vm.artists.count.tvCounted("artist"))
                            .padding(.horizontal, AppLayout.horizontalPadding)
                            .padding(.top, AppLayout.contentTopPadding)
                            .padding(.bottom, 24)
                        HStack {
                            Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                            TextField("Search artists", text: $searchText)
                                .font(.title3)
                                .autocapitalization(.none)
                            if !searchText.isEmpty {
                                Button { searchText = "" } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                                }
                                .buttonStyle(AccentIconButtonStyle())
                                .accessibilityLabel("Clear search")
                            }
                        }
                        .padding(16)
                        .background(Color.cardFill)
                        .cornerRadius(12)
                        .padding(.horizontal, AppLayout.horizontalPadding)

                        if filtered.isEmpty {
                            Text("No artists match “\(searchText)”")
                                .font(.title3)
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            ScrollView {
                                LazyVStack(spacing: 2) {
                                    ForEach(filtered) { artist in
                                        NavigationLink(value: artist) {
                                            ArtistRow(artist: artist)
                                        }
                                        .buttonStyle(CardlessButtonStyle())
                                    }
                                }
                                .padding(.top, 20)
                                .padding(.horizontal, AppLayout.horizontalPadding)
                                .padding(.bottom, 100)
                            }
                        }
                    }
                }
            }
            .navigationDestination(for: Artist.self) { artist in
                ArtistDetailView(artist: artist)
                    .marksPageForFocus()
            }
            .navigationDestination(for: Album.self) { album in
                AlbumDetailView(album: album)
                    .marksPageForFocus()
            }
        }
        .task { if vm.artists.isEmpty { await vm.loadArtists() } }
        // "Go to artist" / "Go to album" from Now Playing or a song's menu.
        .onChange(of: TVNavigator.shared.request?.id, initial: true) {
            let navigator = TVNavigator.shared
            guard let request = navigator.request, request.id != navigator.handledID else { return }
            navigator.handledID = request.id
            switch request.destination {
            case .artist(let artist):
                navPath = NavigationPath([artist])
            case .album(let album, let artist):
                guard let artist else {
                    navPath = NavigationPath([album])
                    return
                }
                // The artist first, so Back leads there, then the album once
                // the artist's page is in. Both pushed at once left the
                // artist's page drawn behind the album's (pages here have no
                // background of their own; tvOS 27.2).
                navPath = NavigationPath([artist])
                Task {
                    try? await Task.sleep(for: .milliseconds(600))
                    // Unless another request or Back changed the page meanwhile.
                    guard TVNavigator.shared.handledID == request.id, navPath.count == 1 else { return }
                    navPath.append(album)
                }
            }
        }
    }
}

struct ArtistRow: View {
    let artist: Artist
    
    var body: some View {
        HStack(spacing: 20) {
            CoverArtView(id: artist.coverArt, size: 100)
                .frame(width: 60, height: 60)
                .cornerRadius(6)
            VStack(alignment: .leading, spacing: 10) {
                Text(artist.name)
                    .font(.caption2).bold(true)
                if let count = artist.albumCount {
                    Text("\(count) albums")
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.callout)
        }
        .padding()
        .cardSurface()
    }
}

// MARK: - Artist Detail
struct ArtistDetailView: View {
    let artist: Artist
    @Environment(AppState.self) var appState
    private let player = AudioPlayerService.shared
    @Environment(\.appAccent) private var appAccent
    @State private var albums: [Album] = []
    @State private var isLoading = true
    /// The albums didn't load: there may be some, so it doesn't say none.
    @State private var loadFailed = false
    @State private var isFetchingTracks = false
    @State private var fetchErrorOccurred = false
    /// The artist's most popular songs, from the server (Last.fm data; not
    /// every server has it).
    @State private var topSongs: [Song] = []
    /// Loaded, but not shown yet: see `showTopSongs`.
    @State private var waitingTopSongs: [Song] = []

    private enum Field: Hashable { case play, shuffle, star, album(String) }
    @FocusState private var focus: Field?

    init(artist: Artist) {
        self.artist = artist
    }
    
    var isThisArtistPlaying: Bool {
        player.currentSong?.artistId == artist.id
    }
    
    var body: some View {
        ZStack(alignment: .top) {
            // Background artist name watermark
            Text(artist.name)
                .font(.system(size: 200, weight: .black))
                .foregroundColor(.white.opacity(0.05))
                .lineLimit(2)
                .minimumScaleFactor(0.5)
                .ignoresSafeArea()
            
            ScrollView {
                VStack(alignment: .leading, spacing: 40) {
                    // Header
                    HStack(spacing: 50) {
                        CoverArtView(id: artist.coverArt, size: 400)
                            .frame(width: 200, height: 200)
                            .cornerRadius(100)
                        
                        VStack(alignment: .leading, spacing: 12) {
                            Text(artist.name).font(.largeTitle).bold()
                                .accessibilityIdentifier("artist.name")
                            if let count = artist.albumCount {
                                Text("\(count) albums").foregroundColor(.secondary)
                            }
                            HStack(spacing: 20) {
                                let isThisPlaying = PlaySource.shared.isPlaying(context: .artist(id: artist.id))
                                Button {
                                    if isThisPlaying {
                                        appState.player.togglePlayPause()
                                    } else {
                                        playOrShuffleArtistDiscography(shuffle: false)
                                    }
                                } label: {
                                    if isFetchingTracks {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        PlayToggleLabel(isThisPlaying: isThisPlaying, title: "Play all")
                                    }
                                }
                                .disabled(isFetchingTracks)
                                .focused($focus, equals: .play)
                                
                                Button {
                                    playOrShuffleArtistDiscography(shuffle: true)
                                } label: {
                                    if isFetchingTracks {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Label("Shuffle", systemImage: "shuffle")
                                    }
                                }
                                .disabled(isFetchingTracks)
                                .focused($focus, equals: .shuffle)

                                StarButton(kind: .artist, id: artist.id, fetched: artist.starred)
                                    .focused($focus, equals: .star)
                            }
                            .buttonStyle(AccentPillButtonStyle())
                        }
                        Spacer()
                    }
                    
                    if !topSongs.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Top songs").font(.title2).fontWeight(.medium)
                                .foregroundColor(.primary.opacity(0.28))
                                .accessibilityIdentifier("artist.topSongsHeading")
                            LazyVStack(spacing: 2) {
                                ForEach(Array(topSongs.enumerated()), id: \.element.id) { index, song in
                                    SongRow(song: song, index: index, contextSongs: topSongs,
                                            playlists: LibraryStore.shared.playlists, showTrackNumber: false)
                                }
                            }
                        }
                        Text("Albums").font(.title2).fontWeight(.medium)
                            .foregroundColor(.primary.opacity(0.28))
                            .accessibilityIdentifier("artist.albumsHeading")
                    }

                    // Albums grid
                    if isLoading {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if albums.isEmpty {
                        Text(loadFailed ? "Couldn’t load the albums." : "No albums by this artist on your server.")
                            .foregroundColor(.secondary)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 350), spacing: 10)], spacing: 50) {
                            ForEach(albums) { album in
                                // By value: resolved by the Album destination of
                                // whichever tab's stack this page is in
                                // (Artists, Search or Favourites).
                                NavigationLink(value: album) {
                                    AlbumCard(album: album)
                                }
                                .buttonStyle(CardlessButtonStyle())
                                .focused($focus, equals: .album(album.id))
                            }
                        }
                    }
                }
                .padding(.top, AppLayout.detailTopPadding)
                .padding(.horizontal, AppLayout.horizontalPadding)
                .padding(.bottom, 30)
            }
            .task {
                isLoading = true
                do {
                    albums = try await SubsonicClient.shared.getArtistAlbums(artistId: artist.id)
                    loadFailed = false
                } catch {
                    albums = []
                    loadFailed = true
                    Messages.shared.showFailure("load \(artist.name)’s albums", error)
                }
                isLoading = false
                // Optional: shown if the server has them.
                waitingTopSongs = Array(((try? await SubsonicClient.shared.getTopSongs(artist: artist.name, count: 5)) ?? []).prefix(5))
                showTopSongs()
            }
        }
        // Otherwise it starts on whichever album is nearest the row that
        // opened the page.
        .defaultFocus($focus, .play)
        .onChange(of: focus) { showTopSongs() }
        .alert("Connection issue", isPresented: $fetchErrorOccurred) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Could not load the full artist discography. Please check your server connection and try again.")
        }
    }
    
    /// The songs go in above the albums and push them down, off screen, where
    /// the grid drops them: a focused album took the focus with it, and the
    /// remote then did nothing. So they wait until focus is on the buttons.
    private func showTopSongs() {
        guard !waitingTopSongs.isEmpty else { return }
        switch focus {
        case .play, .shuffle, .star:
            topSongs = waitingTopSongs
            waitingTopSongs = []
        case .album, nil:
            break
        }
    }

    // MARK: - Lazy-fetch discography then play/shuffle
    private func playOrShuffleArtistDiscography(shuffle: Bool) {
        guard !albums.isEmpty else { return }
        isFetchingTracks = true
        fetchErrorOccurred = false
        
        Task {
            var allTracks: [Song] = []
            var successfulFetches = 0
            
            let chunks = stride(from: 0, to: albums.count, by: 5).map {
                Array(albums[$0..<min($0 + 5, albums.count)])
            }
            
            for chunk in chunks {
                await withTaskGroup(of: [Song]?.self) { group in
                    for album in chunk {
                        group.addTask {
                            (try? await SubsonicClient.shared.getAlbum(id: album.id))?.songs
                        }
                    }
                    for await songs in group {
                        if let songs = songs {
                            allTracks.append(contentsOf: songs)
                            successfulFetches += 1
                        }
                    }
                }
            }
            
            let successRate = Double(successfulFetches) / Double(albums.count)
            
            await MainActor.run {
                isFetchingTracks = false
                guard successRate >= 0.5 && !allTracks.isEmpty else {
                    fetchErrorOccurred = true
                    return
                }
                
                // Chronological by album, keeping each album's tracks together
                // in disc/track order. (Year + track alone interleaved albums
                // released in the same year.)
                let sorted = allTracks.sorted {
                    ($0.year ?? 0, $0.album ?? "", $0.albumId ?? "", $0.discNumber ?? 1, $0.track ?? 0)
                        < ($1.year ?? 0, $1.album ?? "", $1.albumId ?? "", $1.discNumber ?? 1, $1.track ?? 0)
                }
                
                appState.player.load(songs: sorted,
                                     startIndex: shuffle ? Int.random(in: sorted.indices) : 0,
                                     shuffle: shuffle, context: .artist(id: artist.id))
            }
        }
    }
}

