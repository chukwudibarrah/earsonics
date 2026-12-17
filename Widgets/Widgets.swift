// Widgets/Widgets.swift
import WidgetKit
import SwiftUI
import AppIntents

// Home Screen widgets: recently played albums, and favourites. They show the
// snapshot the app saves (see `ShelfStorage` and the app's `ShelfPublisher`); each
// cover is a button that plays its album, through the app.

/// Which of the snapshot's lists a widget shows.
enum ShelfList: Sendable {
    case recent, favourites

    var title: LocalizedStringResource {
        switch self {
        case .recent: "Recently Played"
        case .favourites: "Favourites"
        }
    }

    var emptyMessage: LocalizedStringResource {
        switch self {
        case .recent: "Albums you play appear here."
        case .favourites: "Albums you star appear here."
        }
    }
}

struct ShelfEntry: TimelineEntry {
    let date: Date
    /// Nil before the app has saved anything (no server yet).
    let serverID: UUID?
    let albums: [ShelfAlbum]
}

struct ShelfProvider: TimelineProvider {
    let list: ShelfList

    func placeholder(in context: Context) -> ShelfEntry {
        ShelfEntry(date: .now, serverID: nil, albums: (0..<8).map {
            ShelfAlbum(id: "placeholder\($0)", name: "Album", artist: "Artist", coverFile: nil)
        })
    }

    func getSnapshot(in context: Context, completion: @escaping (ShelfEntry) -> Void) {
        completion(entry())
    }

    /// One entry: the app asks for a new timeline whenever it saves a new
    /// snapshot, so there's nothing to schedule.
    func getTimeline(in context: Context, completion: @escaping (Timeline<ShelfEntry>) -> Void) {
        completion(Timeline(entries: [entry()], policy: .never))
    }

    private func entry() -> ShelfEntry {
        guard let snapshot = ShelfStorage.load() else { return ShelfEntry(date: .now, serverID: nil, albums: []) }
        let albums = switch list {
        case .recent: snapshot.recent
        case .favourites: snapshot.favourites
        }
        return ShelfEntry(date: .now, serverID: snapshot.serverID, albums: albums)
    }
}

struct RecentlyPlayedWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.recentlyPlayed, provider: ShelfProvider(list: .recent)) { entry in
            ShelfWidgetView(list: .recent, entry: entry)
        }
        .configurationDisplayName("Recently Played")
        .description("Albums you’ve played lately. Tap one to play it.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct FavouritesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.favourites, provider: ShelfProvider(list: .favourites)) { entry in
            ShelfWidgetView(list: .favourites, entry: entry)
        }
        .configurationDisplayName("Favourites")
        .description("Your starred albums, and a button to shuffle your starred songs.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Views

struct ShelfWidgetView: View {
    let list: ShelfList
    let entry: ShelfEntry
    @Environment(\.widgetFamily) private var family

    /// Covers per row, and rows, for each size.
    private var layout: (columns: Int, rows: Int) {
        switch family {
        case .systemSmall: (1, 1)
        case .systemLarge: (3, 2)
        default: (4, 1)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if entry.serverID == nil {
                message("Open earsonics and add your music server.")
            } else if entry.albums.isEmpty {
                message(list.emptyMessage)
            } else {
                grid
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private var header: some View {
        HStack {
            Text(list.title)
                .font(.headline)
                .lineLimit(1)
            Spacer(minLength: 4)
            if list == .favourites, entry.serverID != nil {
                Button(intent: PlayFavouritesIntent()) {
                    Image(systemName: "shuffle")
                        .font(.subheadline.weight(.semibold))
                }
                .tint(.orange)
                .accessibilityLabel("Shuffle favourite songs")
            }
        }
    }

    private func message(_ text: LocalizedStringResource) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var grid: some View {
        let (columns, rows) = layout
        let albums = Array(entry.albums.prefix(columns * rows))
        return Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(0..<rows, id: \.self) { row in
                GridRow {
                    ForEach(0..<columns, id: \.self) { column in
                        let index = row * columns + column
                        if index < albums.count {
                            AlbumButton(album: albums[index], serverID: entry.serverID,
                                        showsTitle: family != .systemMedium)
                        } else {
                            Color.clear
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}

/// An album's cover, which plays the album.
private struct AlbumButton: View {
    let album: ShelfAlbum
    let serverID: UUID?
    let showsTitle: Bool

    var body: some View {
        Button(intent: PlayAlbumIntent(albumID: album.id, serverID: serverID ?? UUID())) {
            VStack(alignment: .leading, spacing: 4) {
                cover
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 8))
                if showsTitle {
                    Text(album.name)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play \(album.name)\(album.artist.map { " by \($0)" } ?? "")")
    }

    @ViewBuilder private var cover: some View {
        if let url = ShelfStorage.coverURL(for: album), let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                Rectangle().fill(.quaternary)
                Image(systemName: "music.note")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Previews

private let previewAlbums = ["Fairytale", "8-bit lagerfeuer", "Infinity", "Between two worlds", "Ghosts I", "The Slip"]
    .enumerated().map { ShelfAlbum(id: "\($0.offset)", name: $0.element, artist: "Artist", coverFile: nil) }

#Preview("Recently Played", as: .systemMedium) {
    RecentlyPlayedWidget()
} timeline: {
    ShelfEntry(date: .now, serverID: UUID(), albums: previewAlbums)
}

#Preview("Favourites", as: .systemLarge) {
    FavouritesWidget()
} timeline: {
    ShelfEntry(date: .now, serverID: UUID(), albums: previewAlbums)
    ShelfEntry(date: .now, serverID: UUID(), albums: [])
    ShelfEntry(date: .now, serverID: nil, albums: [])
}
