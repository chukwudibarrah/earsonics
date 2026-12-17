// Shared/TVNavigator.swift
import SwiftUI
import EarsonicsCore

/// Opens an artist's or an album's page from outside the tabs: Now Playing
/// covers the whole app, and a song's menu can be anywhere. The page opens on
/// the Artists tab, whose stack shows both; "Go to album" opens the album over
/// its artist, so Back leads there (see `ContentView` and `ArtistsView`).
@MainActor
@Observable
final class TVNavigator {
    static let shared = TVNavigator()

    enum Destination: Equatable {
        case artist(Artist)
        case album(Album, artist: Artist?)
    }

    /// One "go to": its own id, so the same page asked for twice is two
    /// requests, and `ContentView` and the Artists tab both see each one
    /// (neither clears it, so whichever reacts first can't hide it from the
    /// other).
    struct Request: Equatable {
        let id = UUID()
        let destination: Destination
    }

    /// The latest request.
    private(set) var request: Request?
    /// The last request the Artists tab opened, so a re-created tab (after a
    /// server switch) doesn't open it again.
    var handledID: UUID?

    private func open(_ destination: Destination) {
        request = Request(destination: destination)
    }

    /// Opens the song's artist. False, with a message, if it can't.
    @discardableResult
    func goToArtist(of song: Song) async -> Bool {
        guard let id = song.artistId else {
            Messages.shared.show("“\(song.title)” has no artist page on your server.")
            return false
        }
        do {
            open(.artist(try await SubsonicClient.shared.getArtist(id: id)))
            return true
        } catch {
            Messages.shared.showFailure("open \(song.artist ?? "the artist")", error)
            return false
        }
    }

    /// Opens the song's album, over its artist when the album has one.
    @discardableResult
    func goToAlbum(of song: Song) async -> Bool {
        guard let id = song.albumId else {
            Messages.shared.show("“\(song.title)” isn’t on an album on your server.")
            return false
        }
        return await goToAlbum(id: id, name: song.album)
    }

    @discardableResult
    private func goToAlbum(id: String, name: String?) async -> Bool {
        do {
            let album = try await SubsonicClient.shared.getAlbum(id: id)
            // Without its artist, the album still opens (Back then leads to Artists).
            var artist: Artist?
            if let artistID = album.artistId { artist = try? await SubsonicClient.shared.getArtist(id: artistID) }
            open(.album(album, artist: artist))
            return true
        } catch {
            Messages.shared.showFailure("open \(name ?? "the album")", error)
            return false
        }
    }

    // MARK: - Top Shelf

    /// Set when a Top Shelf item's Play starts an album, so `ContentView`
    /// shows Now Playing.
    private(set) var nowPlayingRequest: UUID?

    /// Opens or plays an album from the Top Shelf (see `ShelfLink`). False
    /// if the URL isn't one of those.
    @discardableResult
    func open(_ url: URL) -> Bool {
        guard let link = ShelfLink(url: url) else { return false }
        Task { await open(link) }
        return true
    }

    private func open(_ link: ShelfLink) async {
        let id: String, serverID: UUID, plays: Bool
        switch link {
        case let .showAlbum(album, server): (id, serverID, plays) = (album, server, false)
        case let .playAlbum(album, server): (id, serverID, plays) = (album, server, true)
        case .nowPlaying, .addToPlaylist: return   // the iPhone widgets' links
        }
        // The Top Shelf showed another server's albums (saved before a switch).
        guard AppState.shared.serverStore.activeServer?.id == serverID else {
            Messages.shared.show("That album is on another server.")
            ShelfPublisher.shared.refresh()
            return
        }
        guard plays else {
            await goToAlbum(id: id, name: nil)
            return
        }
        do {
            let songs = try await SubsonicClient.shared.getAlbum(id: id).songs ?? []
            guard !songs.isEmpty else {
                Messages.shared.show("There’s nothing to play on that album.")
                return
            }
            AudioPlayerService.shared.load(songs: songs, startIndex: 0, shuffle: false, context: .album(id: id))
            PlaySource.shared.record(nil)
            nowPlayingRequest = UUID()
        } catch {
            Messages.shared.showFailure("play the album", error)
        }
    }
}
