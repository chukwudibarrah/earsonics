// earsonics-iOS/CarPlay/CarPlaySceneDelegate.swift
import CarPlay
import EarsonicsCore

/// The app on a car's screen. CarPlay audio apps are built from Apple's
/// templates: tabs of lists that lead to albums and playlists, and the
/// system Now Playing screen, which shows what the phone's player publishes
/// (artwork, the transport, shuffle and repeat). Playback is the phone's
/// own player and queue, so downloads play without signal.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private var library: CarPlayLibrary?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        // The car can start the app while the phone app isn't running: the
        // app state connects the active server, restores the queue and saves
        // it when the app goes to the background.
        let appState = AppState.shared
        if let server = appState.serverStore.activeServer {
            Task { await DownloadStore.shared.resumePending(server: server) }
        }
        let library = CarPlayLibrary(interfaceController: interfaceController)
        self.library = library
        interfaceController.setRootTemplate(library.rootTemplate(), animated: false, completion: nil)
        library.start()
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        library?.stop()
        library = nil
        self.interfaceController = nil
    }
}

/// Builds and fills the CarPlay templates.
@MainActor
final class CarPlayLibrary: NSObject, CPNowPlayingTemplateObserver, CPInterfaceControllerDelegate {
    private weak var interfaceController: CPInterfaceController?
    private let player = AudioPlayerService.shared
    private let home = CPListTemplate(title: "Home", sections: [])
    private let library = CPListTemplate(title: "Library", sections: [])
    private var loadTask: Task<Void, Never>?
    private var buttonsTask: Task<Void, Never>?
    /// When Home last loaded, and whether it reached the server.
    private var homeLoaded: (at: Date, server: UUID?, reachedServer: Bool)?

    init(interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
    }

    func rootTemplate() -> CPTemplate {
        home.tabTitle = "Home"
        home.tabImage = UIImage(systemName: "house.fill")
        home.emptyViewTitleVariants = ["Loading…"]
        library.tabTitle = "Library"
        library.tabImage = UIImage(systemName: "square.stack.fill")
        library.updateSections([librarySection()])
        return CPTabBarTemplate(templates: [home, library])
    }

    func start() {
        let nowPlaying = CPNowPlayingTemplate.shared
        nowPlaying.isUpNextButtonEnabled = true
        // "Queue", as on the iPhone's Now Playing screen.
        nowPlaying.upNextTitle = "Queue"
        nowPlaying.add(self)
        interfaceController?.delegate = self
        // Shuffle, repeat and a heart under the transport, kept in step with
        // the song playing and whether it's a favourite.
        buttonsTask = Task { [weak self] in
            guard let self else { return }
            for await _ in Observations({ [player] in
                (player.currentSong?.id, Self.isStarred(player.currentSong), player.isShuffled, player.repeatMode)
            }) {
                self.updateNowPlayingButtons()
            }
        }
        loadTask = Task { await loadHome() }
    }

    /// Home reloads when shown again if it couldn't reach the server, the
    /// active server changed, or it's been a while.
    nonisolated func templateWillAppear(_ aTemplate: CPTemplate, animated: Bool) {
        MainActor.assumeIsolated {
            guard aTemplate === home, let loaded = homeLoaded else { return }
            let stale = Date.now.timeIntervalSince(loaded.at) > 600
            if !loaded.reachedServer || loaded.server != SubsonicClient.shared.server?.id || stale {
                loadTask?.cancel()
                loadTask = Task { await loadHome() }
            }
        }
    }

    func stop() {
        loadTask?.cancel()
        buttonsTask?.cancel()
        CPNowPlayingTemplate.shared.remove(self)
    }

    // MARK: Home

    /// Recently played and added albums, and favourite songs. Offline (or
    /// with no server), it points to what can still play: downloads.
    private func loadHome() async {
        let client = SubsonicClient.shared
        let serverID = client.server?.id
        guard client.server != nil else {
            homeLoaded = (.now, nil, false)
            home.emptyViewTitleVariants = ["No server"]
            home.emptyViewSubtitleVariants = ["Add your music server in earsonics on your iPhone."]
            home.updateSections([])
            return
        }
        async let recent = client.getAlbumList(type: "recent", size: 12)
        async let newest = client.getAlbumList(type: "newest", size: 12)
        async let starred = client.getStarred()
        let recentAlbums = (try? await recent) ?? []
        let newestAlbums = (try? await newest) ?? []
        let favourites = (try? await starred)?.songs ?? []
        guard !Task.isCancelled else { return }
        homeLoaded = (.now, serverID, !(recentAlbums.isEmpty && newestAlbums.isEmpty && favourites.isEmpty))

        var sections: [CPListSection] = []
        if !favourites.isEmpty {
            let item = listItem("Favourite Songs", detail: favourites.count.counted("song"),
                                symbol: "heart.fill")
            item.accessoryType = .disclosureIndicator
            item.handler = { [weak self] _, done in
                self?.showSongs("Favourite Songs", subtitle: favourites.count.counted("song"), coverArt: nil,
                                songs: favourites, context: .mix)
                done()
            }
            sections.append(CPListSection(items: [item]))
        }
        if !recentAlbums.isEmpty {
            sections.append(CPListSection(items: recentAlbums.map(albumItem), header: "Recently Played", sectionIndexTitle: nil))
        }
        if !newestAlbums.isEmpty {
            sections.append(CPListSection(items: newestAlbums.map(albumItem), header: "Recently Added", sectionIndexTitle: nil))
        }
        if sections.isEmpty {
            // Nothing came back: most likely no connection.
            let downloads = listItem("Downloads", detail: "Music on this iPhone", symbol: "arrow.down.circle.fill")
            downloads.handler = { [weak self] _, done in self?.showDownloads(); done() }
            sections = [CPListSection(items: [downloads], header: "Can’t reach your server", sectionIndexTitle: nil)]
        }
        home.updateSections(sections)
    }

    // MARK: Library

    private func librarySection() -> CPListSection {
        let rows: [(String, String, () -> Void)] = [
            ("Playlists", "music.note.list", { [weak self] in self?.showPlaylists() }),
            ("Songs", "music.note", { [weak self] in self?.showAllSongs() }),
            ("Albums", "square.stack.fill", { [weak self] in self?.showAlbums() }),
            ("Artists", "music.mic", { [weak self] in self?.showArtists() }),
            ("Genres", "square.grid.2x2.fill", { [weak self] in self?.showGenres() }),
            ("Downloads", "arrow.down.circle.fill", { [weak self] in self?.showDownloads() }),
        ]
        return CPListSection(items: rows.map { title, symbol, open in
            let item = listItem(title, detail: nil, symbol: symbol)
            item.accessoryType = .disclosureIndicator
            item.handler = { _, done in open(); done() }
            return item
        })
    }

    private func showPlaylists() {
        push("Playlists") {
            let playlists = try await SubsonicClient.shared.getPlaylists()
            return CarPlayPage(sections: [CPListSection(items: playlists.prefix(CPListTemplate.maximumItemCount).map { playlist in
                let item = self.listItem(playlist.name, detail: playlist.songCount.map { $0.counted("song") },
                                         symbol: "music.note.list")
                self.loadImage(playlist.coverArt, into: item)
                item.accessoryType = .disclosureIndicator
                item.handler = { [weak self] _, done in self?.showPlaylist(playlist); done() }
                return item
            })])
        }
    }

    private func showAlbums() {
        push("Albums") {
            let albums = try await SubsonicClient.shared.getAlbumList(type: "alphabeticalByName", size: 200)
            return CarPlayPage(sections: [CPListSection(items: albums.prefix(CPListTemplate.maximumItemCount).map(self.albumItem))])
        }
    }

    private func showArtists() {
        push("Artists") {
            let artists = try await SubsonicClient.shared.getArtists()
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return CarPlayPage(sections: [CPListSection(items: artists.prefix(CPListTemplate.maximumItemCount).map { artist in
                let item = self.listItem(artist.name, detail: artist.albumCount.map { $0.counted("album") },
                                         symbol: "music.mic")
                self.loadImage(artist.coverArt, into: item)
                item.accessoryType = .disclosureIndicator
                item.handler = { [weak self] _, done in self?.showArtist(artist); done() }
                return item
            })])
        }
    }

    private func showArtist(_ artist: Artist) {
        push(artist.name) {
            let albums = try await SubsonicClient.shared.getArtistAlbums(artistId: artist.id)
                .sorted { ($0.year ?? 0) > ($1.year ?? 0) }
            return CarPlayPage(sections: [CPListSection(items: albums.prefix(CPListTemplate.maximumItemCount).map(self.albumItem))])
        }
    }

    private func showGenres() {
        push("Genres") {
            let genres = try await SubsonicClient.shared.getGenres()
                .filter { ($0.songCount ?? 0) > 0 }
                .sorted { ($0.songCount ?? 0) > ($1.songCount ?? 0) }
            return CarPlayPage(sections: [CPListSection(items: genres.prefix(CPListTemplate.maximumItemCount).map { genre in
                let item = self.listItem(genre.value, detail: genre.songCount.map { $0.counted("song") },
                                         symbol: "guitars")
                item.accessoryType = .disclosureIndicator
                item.handler = { [weak self] _, done in self?.showGenre(genre); done() }
                return item
            })])
        }
    }

    /// Play and Shuffle for the genre (a mix that carries on in it), then
    /// its albums, as on the iPhone's genre page.
    private func showGenre(_ genre: Genre) {
        push(genre.value) {
            let albums = try await SubsonicClient.shared.getAlbumsByGenre(genre: genre.value)
            let context = PlayContext.genre(name: genre.value)
            let header = self.header(title: genre.value, subtitle: genre.countsText, coverArt: albums.first?.coverArt,
                                     symbol: "guitars", play: { [weak self] in
                let songs = (try? await SubsonicClient.shared.getSongsByGenre(genre: genre.value, count: 200)) ?? []
                self?.play(songs, at: 0, context: context)
            }, shuffle: { [weak self] in
                let songs = (try? await SubsonicClient.shared.getRandomSongs(size: 200, genre: genre.value)) ?? []
                self?.play(songs, at: 0, shuffle: true, context: context)
            })
            let rows = albums.prefix(CPListTemplate.maximumItemCount).map(self.albumItem)
            return CarPlayPage(header: header,
                               sections: rows.isEmpty ? [] : [CPListSection(items: rows, header: "Albums", sectionIndexTitle: nil)])
        }
    }

    /// The library's songs, as many as a CarPlay list holds. Shuffle picks
    /// from the whole library, not just those listed.
    private func showAllSongs() {
        push("Songs") {
            let songs = try await SubsonicClient.shared.search(query: "", artistCount: 0, albumCount: 0,
                                                               songCount: CPListTemplate.maximumItemCount).songs
            return self.songPage(title: "Songs", subtitle: "Your whole library", coverArt: nil, symbol: "music.note",
                                 songs: songs, context: .mix) { [weak self] in
                let picks = (try? await SubsonicClient.shared.getRandomSongs(size: 200)) ?? songs.shuffled()
                self?.play(picks, at: 0, shuffle: true, context: .mix)
            }
        }
    }

    private func showDownloads() {
        push("Downloads") {
            guard let server = SubsonicClient.shared.server else { return CarPlayPage() }
            let store = DownloadStore.shared
            let index = store.index(for: server.id)
            let collections = index.collections.values
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            let songs = store.downloadedSongs(serverID: server.id)
            var sections: [CPListSection] = []
            if !songs.isEmpty {
                let all = self.listItem("All Downloaded Songs", detail: songs.count.counted("song"), symbol: "music.note")
                all.accessoryType = .disclosureIndicator
                all.handler = { [weak self] _, done in
                    self?.showSongs("Downloaded Songs", subtitle: "On this iPhone", coverArt: nil, songs: songs, context: .mix)
                    done()
                }
                sections.append(CPListSection(items: [all]))
            }
            let rows = collections.prefix(CPListTemplate.maximumItemCount).map { collection in
                let item = self.listItem(collection.name, detail: collection.artist ?? "Playlist",
                                         symbol: collection.kind == .album ? "square.stack" : "music.note.list")
                self.loadImage(collection.coverArt, into: item)
                item.accessoryType = .disclosureIndicator
                item.handler = { [weak self] _, done in
                    let entries = store.index(for: server.id).entries
                    let songs = collection.songIDs.compactMap { entries[$0] }.filter(\.isDownloaded).map(\.song)
                    let context: PlayContext = collection.kind == .album ? .album(id: collection.id) : .playlist(id: collection.id)
                    self?.showSongs(collection.name, subtitle: collection.artist, coverArt: collection.coverArt,
                                    songs: songs, context: context)
                    done()
                }
                return item
            }
            if !rows.isEmpty { sections.append(CPListSection(items: rows, header: "Albums & Playlists", sectionIndexTitle: nil)) }
            return CarPlayPage(sections: sections)
        }
    }

    // MARK: Albums, playlists and songs

    private func albumItem(_ album: Album) -> CPListItem {
        let item = listItem(album.name, detail: album.artist, symbol: "square.stack")
        loadImage(album.coverArt, into: item)
        item.accessoryType = .disclosureIndicator
        item.handler = { [weak self] _, done in self?.showAlbum(album); done() }
        return item
    }

    private func showAlbum(_ album: Album) {
        push(album.name) {
            let songs = try await SubsonicClient.shared.getAlbum(id: album.id).songs ?? []
            return self.songPage(title: album.name, subtitle: album.artist, coverArt: album.coverArt,
                                 symbol: "square.stack", songs: songs, context: .album(id: album.id))
        }
    }

    private func showPlaylist(_ playlist: Playlist) {
        push(playlist.name) {
            let songs = try await SubsonicClient.shared.getPlaylist(id: playlist.id).songs ?? []
            return self.songPage(title: playlist.name, subtitle: playlist.songCount.map { $0.counted("song") },
                                 coverArt: playlist.coverArt, symbol: "music.note.list",
                                 songs: songs, context: .playlist(id: playlist.id))
        }
    }

    /// Already-known songs (favourites, downloads): no loading.
    private func showSongs(_ title: String, subtitle: String?, coverArt: String?, songs: [Song], context: PlayContext) {
        let page = songPage(title: title, subtitle: subtitle, coverArt: coverArt, symbol: "music.note",
                            songs: songs, context: context)
        let template = CPListTemplate(title: title, listHeader: page.header, sections: page.sections,
                                      assistantCellConfiguration: nil)
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
    }

    /// A header with the cover, the full title and Play and Shuffle side by
    /// side, then the songs; choosing one plays the list from there.
    /// `shuffle` replaces shuffling the listed songs.
    private func songPage(title: String, subtitle: String?, coverArt: String?, symbol: String,
                          songs: [Song], context: PlayContext,
                          shuffle shuffleAll: (@MainActor () async -> Void)? = nil) -> CarPlayPage {
        guard !songs.isEmpty else { return CarPlayPage() }
        let header = header(title: title, subtitle: subtitle, coverArt: coverArt ?? songs.first?.coverArt, symbol: symbol,
                            play: { [weak self] in self?.play(songs, at: 0, context: context) },
                            shuffle: shuffleAll ?? { [weak self] in
                                self?.play(songs, at: Int.random(in: songs.indices), shuffle: true, context: context)
                            })
        let current = player.currentSong?.id
        let rows = songs.prefix(CPListTemplate.maximumItemCount).enumerated().map { index, song in
            let item = CPListItem(text: song.title, detailText: song.artist)
            item.isPlaying = song.id == current
            item.handler = { [weak self] _, done in self?.play(songs, at: index, context: context); done() }
            return item
        }
        return CarPlayPage(header: header, sections: [CPListSection(items: rows)])
    }

    /// The top of an album, playlist or genre page.
    private func header(title: String, subtitle: String?, coverArt: String?, symbol: String,
                        play: @escaping @MainActor () async -> Void,
                        shuffle: @escaping @MainActor () async -> Void) -> CPListTemplateDetailsHeader {
        let playButton = CPButton(image: UIImage(systemName: "play.fill") ?? UIImage()) { _ in Task { await play() } }
        playButton.title = "Play"
        let shuffleButton = CPButton(image: UIImage(systemName: "shuffle") ?? UIImage()) { _ in Task { await shuffle() } }
        shuffleButton.title = "Shuffle"
        let header = CPListTemplateDetailsHeader(thumbnail: CPThumbnailImage(image: UIImage(systemName: symbol) ?? UIImage()),
                                                 title: title, subtitle: subtitle,
                                                 actionButtons: [playButton, shuffleButton])
        coverImage(coverArt) { header.thumbnail = CPThumbnailImage(image: $0) }
        return header
    }

    // MARK: Playing

    private func play(_ songs: [Song], at index: Int, shuffle: Bool = false, context: PlayContext) {
        guard !songs.isEmpty else { return }
        player.load(songs: songs, startIndex: index, shuffle: shuffle, context: context)
        showNowPlaying()
    }

    private func showNowPlaying() {
        guard let interfaceController, interfaceController.topTemplate !== CPNowPlayingTemplate.shared else { return }
        interfaceController.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
    }

    private static func isStarred(_ song: Song?) -> Bool {
        guard let song else { return false }
        return LibraryStore.shared.isStarred(.song, id: song.id, fetched: song.starred)
    }

    private func updateNowPlayingButtons() {
        let shuffle = CPNowPlayingShuffleButton { [weak self] _ in self?.player.toggleShuffle() }
        let repeatButton = CPNowPlayingRepeatButton { [weak self] _ in self?.player.cycleRepeat() }
        let starred = Self.isStarred(player.currentSong)
        let heart = CPNowPlayingImageButton(image: UIImage(systemName: starred ? "heart.fill" : "heart") ?? UIImage()) {
            [weak self] _ in
            guard let song = self?.player.currentSong else { return }
            Task { await LibraryStore.shared.toggleStar(.song, id: song.id, isStarred: starred) }
        }
        CPNowPlayingTemplate.shared.updateNowPlayingButtons([shuffle, repeatButton, heart])
    }

    /// The Now Playing screen's Queue button: what plays after this song.
    nonisolated func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        MainActor.assumeIsolated { showUpNext() }
    }

    private func showUpNext() {
        let queue = player.playQueue
        let upNext = Array(queue.entries.indices.dropFirst(queue.currentIndex + 1))
        let rows = upNext.prefix(CPListTemplate.maximumItemCount).map { index in
            let entry = queue.entries[index]
            let item = CPListItem(text: entry.song.title, detailText: entry.song.artist)
            item.handler = { [weak self] _, done in
                self?.player.playFromQueue(index: index)
                self?.interfaceController?.popTemplate(animated: true, completion: nil)
                done()
            }
            return item
        }
        let template = CPListTemplate(title: "Queue",
                                      sections: [CPListSection(items: rows, header: "Up Next", sectionIndexTitle: nil)])
        template.emptyViewTitleVariants = ["Nothing up next"]
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
    }

    // MARK: Helpers

    /// Pushes a list straight away (CarPlay wants a quick response) and
    /// fills it when its contents arrive.
    private func push(_ title: String, load: @escaping () async throws -> CarPlayPage) {
        let template = CPListTemplate(title: title, sections: [])
        template.emptyViewTitleVariants = ["Loading…"]
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
        Task {
            do {
                let page = try await load()
                template.emptyViewTitleVariants = ["Nothing here"]
                template.listHeader = page.header
                template.updateSections(page.sections)
            } catch {
                template.emptyViewTitleVariants = ["Can’t reach your server"]
                template.emptyViewSubtitleVariants = ["Downloads still play."]
                template.updateSections([])
            }
        }
    }

    private func listItem(_ text: String, detail: String?, symbol: String) -> CPListItem {
        CPListItem(text: text, detailText: detail, image: UIImage(systemName: symbol))
    }

    private func loadImage(_ coverArt: String?, into item: CPListItem) {
        coverImage(coverArt) { item.setImage($0) }
    }

    /// A downloaded cover from the phone, otherwise the cached or fetched one.
    private func coverImage(_ coverArt: String?, pixels: Int = 300, apply: @escaping @MainActor (UIImage) -> Void) {
        guard let coverArt, let server = SubsonicClient.shared.server else { return }
        if let file = DownloadStore.shared.artworkFile(id: coverArt, serverID: server.id),
           let image = UIImage(contentsOfFile: file.path) {
            apply(image)
            return
        }
        guard let url = SubsonicClient.shared.coverArtURL(id: coverArt, size: pixels, server: server) else { return }
        Task {
            if let image = await ImageCache.shared.image(for: coverArt, size: pixels, serverID: server.id, url: url) {
                apply(image)
            }
        }
    }
}

/// What a pushed list shows once loaded: an optional details header (cover,
/// title, Play and Shuffle) above its sections.
struct CarPlayPage {
    var header: CPListTemplateDetailsHeader?
    var sections: [CPListSection] = []
}
