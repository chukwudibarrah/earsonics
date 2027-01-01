// Views/AlbumDetailView.swift
import SwiftUI
import EarsonicsCore

struct AlbumDetailView: View {
    let album: Album
    @Environment(AppState.self) var appState
    private let player = AudioPlayerService.shared
    @State private var loadedAlbum: Album? = nil
    @State private var isLoading = true
    private var playlists: [Playlist] { LibraryStore.shared.playlists }

    var songs: [Song] { loadedAlbum?.songs ?? [] }

    private var isStarred: Bool {
        LibraryStore.shared.isStarred(.album, id: album.id, fetched: loadedAlbum?.starred ?? album.starred)
    }

    /// True when tracks span more than one disc, so the list shows disc
    /// headers (track numbers restart on each disc).
    var isMultiDisc: Bool {
        Set(songs.map { $0.discNumber ?? 1 }).count > 1
    }

    var isThisAlbumPlaying: Bool {
        player.currentSong?.albumId == album.id
    }

    var body: some View {
        HStack(alignment: .top, spacing: 30) {
            // Left: Cover + info
            VStack(alignment: .leading, spacing: 16) {
                // Actions
                VStack(spacing: 7) {
                    Button {
                        if isThisAlbumPlaying {
                            player.togglePlayPause()
                        } else if !songs.isEmpty {
                            appState.player.load(songs: songs, startIndex: 0, context: .album(id: album.id))
                        }
                    } label: {
                        Label(isThisAlbumPlaying && player.isPlaying ? "Pause" : "Play", systemImage: isThisAlbumPlaying && player.isPlaying ? "pause.fill" : "play.fill")
                            .frame(maxWidth: .infinity)
                            .font(.caption2)
                    }
                    

                    Button {
                        // Turns shuffle on (rather than loading a pre-shuffled
                        // copy), so switching it off returns to album order.
                        if !songs.isEmpty {
                            appState.player.load(songs: songs, startIndex: Int.random(in: songs.indices),
                                                 shuffle: true, context: .album(id: album.id))
                        }
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                            .frame(maxWidth: .infinity)
                            .font(.caption2)
                    }

                    Button {
                        Task { await LibraryStore.shared.toggleStar(.album, id: album.id, isStarred: isStarred) }
                    } label: {
                        Label(isStarred ? "Unstar" : "Star", systemImage: isStarred ? "heart.fill" : "heart")
                            .frame(maxWidth: .infinity)
                            .foregroundColor(isStarred ? .red : .primary)
                            .font(.caption2)
                    }
                    
                    Button {
                        // The whole album, in order, straight after the
                        // current track (only the first track used to go next).
                        appState.player.addToQueueNext(songs)
                    } label: {
                        Label("Play next", systemImage: "text.insert")
                            .frame(maxWidth: .infinity)
                            .font(.caption2)
                    }
                    
                    Button {
                        appState.player.addToQueue(songs)
                    } label: {
                        Label("Add to queue", systemImage: "text.badge.plus")
                            .frame(maxWidth: .infinity)
                            .font(.caption2)
                    }

                    if !playlists.isEmpty {
                        Menu {
                            ForEach(playlists) { playlist in
                                Button {
                                    Task {
                                        await PlaylistAdder.shared.add(songIDs: songs.map(\.id), to: playlist)
                                    }
                                } label: {
                                    Label("Add to \(playlist.name)", systemImage: "music.note.list")
                                }
                            }
                        } label: {
                            Label("Add to playlist", systemImage: "text.badge.plus")
                                .frame(maxWidth: .infinity)
                                .font(.caption2)
                        }
                    }
                }
                .buttonStyle(AccentPillButtonStyle())
                .menuStyle(.button)

                CoverArtView(id: album.coverArt, size: 400)
                    .frame(width: 300, height: 300)
                    .cornerRadius(16)

                Text(album.name)
                    .font(.callout)
                    .lineLimit(3)
//                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
//                    .lineHeight(.tight)

                if let artist = album.artist {
                    Text(artist)
                        .font(.caption2)
                        .foregroundColor(.secondary)
//                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 2) {
                    if let year = album.year {
                        Text(String(format: "%d", year)).foregroundColor(.secondary)
                        if album.genre != nil || album.songCount != nil {
                            Text("•").foregroundColor(.secondary)
                        }
                    }
                    if let genre = album.genre {
                        Text(genre).foregroundColor(.secondary)
//                        if album.songCount != nil {
//                           Text("•").foregroundColor(.secondary)
//                        }
                    }
 //                   if let count = album.songCount {
 //                       Text("\(count) tracks").foregroundColor(.secondary)
 //                   }
                }
                .font(.caption2)

                Spacer()
            }
            .frame(width: 300)
            .padding(.top, AppLayout.detailTopPadding)

            // Right: Track list
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if songs.isEmpty {
                VStack(spacing: 20) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 50))
                        .foregroundColor(.secondary)
                    Text("Couldn't load tracks")
                        .font(.headline)
                    Button {
                        Task { await load() }
                    } label: {
                        Label("Retry", systemImage: "arrow.clockwise")
                            .padding(.horizontal, 8)
                    }
                    .buttonStyle(AccentPillButtonStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(Array(songs.enumerated()), id: \.element.id) { idx, song in
                            if isMultiDisc, idx == 0 || songs[idx - 1].discNumber != song.discNumber {
                                Text("Disc \(song.discNumber ?? 1)")
                                    .font(.caption).bold()
                                    .foregroundColor(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, idx == 0 ? 0 : 20)
                                    .padding(.bottom, 4)
                            }
                            Button {
                                appState.player.load(songs: songs, startIndex: idx, context: .album(id: album.id))
                            } label: {
                                SongRow(song: song, index: idx, playContext: .album(id: album.id), playlists: playlists)
                            }
                            .buttonStyle(CardlessButtonStyle())
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, AppLayout.detailTopPadding)
                    .padding(.bottom, 120)
                }
            }
        }
        .padding(.top, 20)
        .padding(.horizontal, AppLayout.horizontalPadding)
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        async let albumLoad = SubsonicClient.shared.getAlbum(id: album.id)
        async let playlistsLoaded: Void = LibraryStore.shared.loadPlaylists()
        if let detailed = try? await albumLoad {
            loadedAlbum = detailed
        }
        await playlistsLoaded
        isLoading = false
    }
}

// MARK: - Song Row
struct SongRow: View {
    @Environment(\.appAccent) private var appAccent
    let song: Song
    let index: Int
    var contextSongs: [Song] = []
    var playlists: [Playlist] = []
    var showTrackNumber: Bool = true
    var onRemove: (() -> Void)? = nil
    /// Where `contextSongs` came from; decides what happens when they run out.
    var playContext: PlayContext = .mix
    @Environment(AppState.self) var appState

    private var isStarred: Bool {
        LibraryStore.shared.isStarred(.song, id: song.id, fetched: song.starred)
    }

    private var rating: Int { LibraryStore.shared.rating(of: song) }

    /// For a mix page (Tracks, Favourites), its name: see `PlaySource`.
    var source: String? = nil
    /// Queues at most this many songs from this one (Tracks, the whole
    /// library; see `LibrarySongs.queue`). Nil queues all of `contextSongs`.
    var queueLimit: Int? = nil

    init(song: Song, index: Int, contextSongs: [Song] = [], playContext: PlayContext = .mix, playlists: [Playlist] = [], showTrackNumber: Bool = true, source: String? = nil, queueLimit: Int? = nil, onRemove: (() -> Void)? = nil) {
        self.source = source
        self.queueLimit = queueLimit
        self.song = song
        self.index = index
        self.contextSongs = contextSongs
        self.playContext = playContext
        self.playlists = playlists
        self.showTrackNumber = showTrackNumber
        self.onRemove = onRemove
    }

    var isCurrentSong: Bool {
        appState.player.currentSong?.id == song.id
    }

    var body: some View {
        if contextSongs.isEmpty {
            rowContent
                .contextMenu { contextMenuItems }
        } else {
            Button {
                if let queueLimit {
                    appState.player.load(songs: LibrarySongs.queue(contextSongs, from: index, limit: queueLimit),
                                         startIndex: 0, context: playContext)
                } else {
                    appState.player.load(songs: contextSongs, startIndex: index, context: playContext)
                }
                PlaySource.shared.record(source)
            } label: {
                rowContent
            }
            .buttonStyle(CardlessButtonStyle())
            .contextMenu { contextMenuItems }
        }
    }

    @ViewBuilder
    private var rowContent: some View {
        HStack(spacing: 16) {
            // Track number / playing indicator
            if isCurrentSong || showTrackNumber {
                ZStack {
                    if isCurrentSong {
                        Image(systemName: appState.player.isPlaying ? "waveform" : "pause.fill")
                            .foregroundColor(appAccent)
                            .font(.caption2)
                    } else if showTrackNumber {
                        Text(String(format: "%d", song.track ?? (index + 1)))
                            .font(.caption)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .frame(width: 32, alignment: .center)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.footnote)
                    .fontWeight(isCurrentSong ? .bold : .regular)
                    .foregroundColor(isCurrentSong ? appAccent : .primary)
                    .lineLimit(1)
                if let artist = song.artist {
                    Text(artist)
                        .font(.caption2)
                        .lineLimit(1)
                }
            }

            Spacer()

            // Vertical trailing alignment: heart button + duration in fixed width containers
            HStack(spacing: 20) {
                if rating > 0 {
                    Label("\(rating)", systemImage: "star.fill")
                        .font(.caption2.monospacedDigit())
                        .accessibilityLabel(Rating.title(rating))
                }

                Image(systemName: isStarred ? "heart.fill" : "heart")
                    .foregroundColor(isStarred ? .red : .primary.opacity(0.8))
                    .font(.callout)
                    .frame(width: 30, alignment: .center)

                Text(song.durationFormatted)
                    .font(.caption2.monospacedDigit())
                    .frame(width: 65, alignment: .trailing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .cardSurface(cornerRadius: 10)
    }

    @ViewBuilder
    private var contextMenuItems: some View {
        Button {
            Task { await LibraryStore.shared.toggleStar(.song, id: song.id, isStarred: isStarred) }
        } label: {
            Label(isStarred ? "Unstar" : "Star", systemImage: isStarred ? "heart.slash" : "heart")
        }
        Menu {
            RatingChoices(song: song)
        } label: {
            Label("Rate", systemImage: "star")
        }
        Button {
            appState.player.addToQueueNext(song)
        } label: {
            Label("Play next", systemImage: "text.insert")
        }
        Button {
            appState.player.addToQueue(song)
        } label: {
            Label("Add to queue", systemImage: "text.badge.plus")
        }
        Button {
            Task { await appState.player.startRadio(from: song) }
        } label: {
            Label("Start radio", systemImage: "dot.radiowaves.left.and.right")
        }
        // Not on the album's own page, where it would go nowhere.
        if let albumID = song.albumId, playContext != .album(id: albumID) {
            Button {
                Task { await TVNavigator.shared.goToAlbum(of: song) }
            } label: {
                Label("Go to album", systemImage: "square.stack")
            }
        }
        if song.artistId != nil {
            Button {
                Task { await TVNavigator.shared.goToArtist(of: song) }
            } label: {
                Label("Go to artist", systemImage: "music.mic")
            }
        }
        if let onRemove {
            Divider()
            Button(role: .destructive) {
                onRemove()
            } label: {
                Label("Remove from playlist", systemImage: "minus.circle")
            }
        }
        if !playlists.isEmpty {
            Divider()
            ForEach(playlists) { playlist in
                Button {
                    Task { await PlaylistAdder.shared.add(songIDs: [song.id], to: playlist) }
                } label: {
                    Label("Add to \(playlist.name)", systemImage: "music.note.list")
                }
            }
        }
    }
}
