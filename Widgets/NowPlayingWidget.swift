// Widgets/NowPlayingWidget.swift
import WidgetKit
import SwiftUI
import AppIntents

// The Now Playing widget and the Play/Pause control. Both show the snapshot
// the app saves as it plays (see `NowPlayingSnapshot` and the app's
// `NowPlayingPublisher`); their buttons are performed in the app.

struct NowPlayingEntry: TimelineEntry {
    let date: Date
    /// Nil before anything has played.
    let snapshot: NowPlayingSnapshot?
}

struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: .now, snapshot: NowPlayingSnapshot(
            serverID: UUID(), songID: "placeholder", title: "Song", artist: "Artist", album: "Album",
            coverFile: nil, isPlaying: false, isStarred: false, position: 60, duration: 200, savedAt: .now))
    }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        completion(NowPlayingEntry(date: .now, snapshot: ShelfStorage.loadNowPlaying()))
    }

    /// One entry: the app has the widget redrawn when the song or its state
    /// changes, and the progress bar moves by itself in between.
    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        completion(Timeline(entries: [NowPlayingEntry(date: .now, snapshot: ShelfStorage.loadNowPlaying())],
                            policy: .never))
    }
}

struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.nowPlaying, provider: NowPlayingProvider()) { entry in
            NowPlayingWidgetView(snapshot: entry.snapshot)
        }
        .configurationDisplayName("Now Playing")
        .description("What’s playing, with play and pause, previous, next and favourite.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct NowPlayingWidgetView: View {
    let snapshot: NowPlayingSnapshot?
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let snapshot {
                if family == .systemSmall {
                    small(snapshot)
                } else {
                    medium(snapshot)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Now Playing").font(.headline)
                    Text("Nothing’s playing. Open earsonics to choose some music.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
        // Anywhere but a button opens Now Playing in the app.
        .widgetURL(ShelfLink.nowPlaying.url)
    }

    private func small(_ snapshot: NowPlayingSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Cover(file: snapshot.coverFile)
                    .frame(width: 52, height: 52)
                Spacer(minLength: 4)
                FavouriteButton(snapshot: snapshot)
            }
            Spacer(minLength: 0)
            Titles(snapshot: snapshot, showsAlbum: false)
            Progress(snapshot: snapshot, showsTimes: false)
            Transport(snapshot: snapshot, spacing: 0)
        }
    }

    private func medium(_ snapshot: NowPlayingSnapshot) -> some View {
        HStack(spacing: 14) {
            Cover(file: snapshot.coverFile)
                .frame(maxHeight: .infinity)
                .aspectRatio(1, contentMode: .fit)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    Titles(snapshot: snapshot, showsAlbum: true)
                    Spacer(minLength: 4)
                    FavouriteButton(snapshot: snapshot)
                }
                Spacer(minLength: 0)
                Progress(snapshot: snapshot, showsTimes: true)
                HStack {
                    Transport(snapshot: snapshot, spacing: 14)
                    Spacer(minLength: 4)
                    Link(destination: ShelfLink.addToPlaylist(songID: snapshot.songID,
                                                              serverID: snapshot.serverID).url) {
                        Image(systemName: "text.badge.plus")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Add to Playlist")
                }
            }
        }
    }
}

private struct Cover: View {
    let file: String?

    var body: some View {
        Group {
            if let file, let url = ShelfStorage.coversDirectory?.appendingPathComponent(file),
               let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Rectangle().fill(.quaternary)
                    Image(systemName: "music.note").font(.title3).foregroundStyle(.secondary)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 8))
    }
}

private struct Titles: View {
    let snapshot: NowPlayingSnapshot
    let showsAlbum: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(snapshot.title).font(.subheadline.weight(.semibold)).lineLimit(1)
            if let artist = snapshot.artist {
                Text(artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if showsAlbum, let album = snapshot.album {
                Text(album).font(.caption).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
    }
}

/// Where the song has got to: moving by itself while it plays (the widget
/// isn't redrawn for that), still while it's paused.
private struct Progress: View {
    let snapshot: NowPlayingSnapshot
    let showsTimes: Bool

    var body: some View {
        VStack(spacing: 2) {
            if snapshot.isPlaying, snapshot.duration > 0, snapshot.endDate > .now {
                ProgressView(timerInterval: snapshot.startDate...snapshot.endDate, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
            } else {
                ProgressView(value: snapshot.duration > 0 ? min(snapshot.position, snapshot.duration) : 0,
                             total: max(snapshot.duration, 1))
            }
            if showsTimes {
                HStack {
                    if snapshot.isPlaying, snapshot.endDate > .now {
                        Text(timerInterval: snapshot.startDate...snapshot.endDate, countsDown: false)
                    } else {
                        Text(Duration.seconds(snapshot.position).formatted(.time(pattern: .minuteSecond)))
                    }
                    Spacer()
                    Text(Duration.seconds(snapshot.duration).formatted(.time(pattern: .minuteSecond)))
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
        .tint(.orange)
    }
}

/// Previous, play/pause and next.
private struct Transport: View {
    let snapshot: NowPlayingSnapshot
    let spacing: CGFloat

    var body: some View {
        HStack(spacing: spacing) {
            Button(intent: PreviousSongIntent()) {
                Image(systemName: "backward.fill").frame(maxWidth: spacing == 0 ? .infinity : nil)
            }
            .accessibilityLabel("Previous")
            Button(intent: TogglePlaybackIntent()) {
                Image(systemName: snapshot.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title2)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(maxWidth: spacing == 0 ? .infinity : nil)
            }
            .accessibilityLabel(snapshot.isPlaying ? "Pause" : "Play")
            Button(intent: NextSongIntent()) {
                Image(systemName: "forward.fill").frame(maxWidth: spacing == 0 ? .infinity : nil)
            }
            .accessibilityLabel("Next")
        }
        .font(.title3)
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
    }
}

private struct FavouriteButton: View {
    let snapshot: NowPlayingSnapshot

    var body: some View {
        Button(intent: SetFavouriteSongIntent(songID: snapshot.songID, serverID: snapshot.serverID,
                                              favourite: !snapshot.isStarred)) {
            Image(systemName: snapshot.isStarred ? "heart.fill" : "heart")
                .font(.title3)
                .foregroundStyle(snapshot.isStarred ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(snapshot.isStarred ? "Remove from Favourites" : "Add to Favourites")
    }
}

// MARK: - Control Center

/// Play/Pause for Control Center, the Lock Screen and the Action button.
struct PlayPauseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKinds.playPauseControl, provider: Provider()) { isPlaying in
            ControlWidgetToggle(isOn: isPlaying, action: SetPlayingIntent()) {
                Label("earsonics", systemImage: "music.note")
            } valueLabel: { isOn in
                Label(isOn ? "Playing" : "Paused", systemImage: isOn ? "pause.fill" : "play.fill")
            }
        }
        .displayName("Play/Pause")
        .description("Plays or pauses earsonics.")
    }

    struct Provider: ControlValueProvider {
        var previewValue: Bool { false }

        func currentValue() async throws -> Bool {
            ShelfStorage.loadNowPlaying()?.isPlaying ?? false
        }
    }
}

// MARK: - Previews

#Preview("Now Playing", as: .systemMedium) {
    NowPlayingWidget()
} timeline: {
    NowPlayingEntry(date: .now, snapshot: NowPlayingSnapshot(
        serverID: UUID(), songID: "1", title: "Daniel", artist: "Natasha Beller", album: "Fairytale",
        coverFile: nil, isPlaying: true, isStarred: true, position: 42, duration: 214, savedAt: .now))
    NowPlayingEntry(date: .now, snapshot: NowPlayingSnapshot(
        serverID: UUID(), songID: "1", title: "Daniel", artist: "Natasha Beller", album: "Fairytale",
        coverFile: nil, isPlaying: false, isStarred: false, position: 42, duration: 214, savedAt: .now))
    NowPlayingEntry(date: .now, snapshot: nil)
}

#Preview("Now Playing small", as: .systemSmall) {
    NowPlayingWidget()
} timeline: {
    NowPlayingEntry(date: .now, snapshot: NowPlayingSnapshot(
        serverID: UUID(), songID: "1", title: "Daniel", artist: "Natasha Beller", album: "Fairytale",
        coverFile: nil, isPlaying: true, isStarred: false, position: 42, duration: 214, savedAt: .now))
}
