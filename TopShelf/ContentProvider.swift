// TopShelf/ContentProvider.swift
import TVServices

/// What the Apple TV Home Screen shows above earsonics when it's in the top
/// row: recently played, newly added and favourite albums, from the snapshot
/// the app saves (see `ShelfStorage` and the app's `ShelfPublisher`). Selecting an
/// album opens its page in the app; Play plays it.
final class ContentProvider: TVTopShelfContentProvider {

    override func loadTopShelfContent() async -> (any TVTopShelfContent)? {
        // Nothing saved yet (no server, or the app hasn't run since being
        // installed): the system shows the app's static Top Shelf image.
        guard let snapshot = ShelfStorage.load() else { return nil }
        let sections = [
            Self.section("Recently Played", snapshot.recent, server: snapshot.serverID),
            Self.section("Newly Added", snapshot.newest, server: snapshot.serverID),
            Self.section("Favourites", snapshot.favourites, server: snapshot.serverID),
        ].compactMap(\.self)
        return sections.isEmpty ? nil : TVTopShelfSectionedContent(sections: sections)
    }

    private static func section(_ title: String, _ albums: [ShelfAlbum], server: UUID) -> TVTopShelfItemCollection<TVTopShelfSectionedItem>? {
        guard !albums.isEmpty else { return nil }
        let items = albums.map { album in
            // Unique per section: the same album can be in more than one.
            let item = TVTopShelfSectionedItem(identifier: "\(title)/\(album.id)")
            item.title = album.artist.map { "\(album.name) · \($0)" } ?? album.name
            item.imageShape = .square
            if let cover = ShelfStorage.coverURL(for: album) {
                item.setImageURL(cover, for: [.screenScale1x, .screenScale2x])
            }
            item.displayAction = TVTopShelfAction(url: ShelfLink.showAlbum(id: album.id, serverID: server).url)
            item.playAction = TVTopShelfAction(url: ShelfLink.playAlbum(id: album.id, serverID: server).url)
            return item
        }
        let collection = TVTopShelfItemCollection(items: items)
        collection.title = title
        return collection
    }
}
