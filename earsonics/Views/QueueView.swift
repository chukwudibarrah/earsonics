// Views/QueueView.swift
import SwiftUI
import EarsonicsCore

struct QueueView: View {
    @Environment(AppState.self) var appState
    let onDismiss: () -> Void

    // Observed directly: changes inside the player don't propagate through appState.
    private let player = AudioPlayerService.shared

    /// By queue entry, not position: focus stays on a song as it moves.
    @FocusState private var focusedRow: UUID?

    /// The song picked up with Move, and how far it's gone, to put it back.
    @State private var moving: (entryID: UUID, places: Int)?
    @FocusState private var moverHasFocus: Bool
    /// Where focus goes when the row that had it is removed. Without it,
    /// focus would jump to the song that's playing.
    @State private var landing: UUID?
    @State private var asksToSave = false

    // A plain header rather than a NavigationStack toolbar: this screen is an
    // overlay, not a navigation destination, and a stack here would be nested
    // inside the tab's own. Menu is handled by NowPlayingView.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button(action: onDismiss) {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.left")
                            .font(.title2)
                        Text("Back")
                            .font(.headline)
                    }
                }
                .buttonStyle(AccentIconButtonStyle())

                VStack(alignment: .leading, spacing: 4) {
                    Text("Queue")
                        .font(.largeTitle).bold()
                    Text(moving == nil ? "Hold Select on a song to move or remove it"
                                       : "Up or Down to move it, Select when it’s in place, Back to cancel")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .accessibilityIdentifier("queue.hint")
                }
                .padding(.leading, 30)
                Spacer()

                Button { asksToSave = true } label: {
                    Label("Save as playlist", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(AccentIconButtonStyle())
                .savesQueue(isPresented: $asksToSave)

                Button {
                    // Stops playback too — emptying the array alone left the
                    // track playing with no way to control it. Now Playing
                    // closes itself once the queue is empty.
                    player.clearQueue()
                } label: {
                    Label("Clear", systemImage: "trash")
                        .foregroundColor(.red)
                }
                .buttonStyle(AccentIconButtonStyle())
            }
            .padding(.horizontal, AppLayout.horizontalPadding)
            .padding(.vertical, 30)
            .disabled(moving != nil)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        // Keyed by queue entry: the same song can be queued more
                        // than once, and each copy has its own entry.
                        ForEach(Array(player.playQueue.entries.enumerated()), id: \.element.id) { idx, entry in
                            row(entry, at: idx)
                        }
                    }
                    .padding(.vertical, 20)
                    .padding(.horizontal, AppLayout.horizontalPadding)
                }
                .overlay { if moving != nil { mover } }
                // Open on the playing track rather than the top of the queue.
                .defaultFocus($focusedRow, landing ?? player.playQueue.current?.id)
                .onChange(of: moving?.places) {
                    guard let id = moving?.entryID else { return }
                    withAnimation { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
        // The song being moved started playing: it isn't up next any more.
        .onChange(of: player.playQueue.current?.id) { _, current in
            if current == moving?.entryID { putDown() }
        }
    }

    private func row(_ entry: QueueEntry, at idx: Int) -> some View {
        let isMoving = moving?.entryID == entry.id
        return Button {
            player.playFromQueue(index: idx)
        } label: {
            QueueRow(song: entry.song, index: idx, isCurrent: idx == player.currentIndex,
                     isAutoplay: entry.isAutoplay, isMoving: isMoving)
        }
        .buttonStyle(CardlessButtonStyle())
        .focused($focusedRow, equals: entry.id)
        .accessibilityIdentifier("queue.row")
        .contextMenu { menu(for: entry, at: idx) }
        .disabled(moving != nil)
    }

    /// Has focus while a song is being moved, in place of the song's row:
    /// the list makes a new row when it moves, which would lose focus.
    private var mover: some View {
        Button(action: putDown) { Color.clear.contentShape(Rectangle()) }
            .buttonStyle(CardlessButtonStyle())
            .focused($moverHasFocus)
            .onMoveCommand(perform: move)
            .onExitCommand(perform: putBack)
            .onAppear { moverHasFocus = true }
            .accessibilityIdentifier("queue.mover")
            .accessibilityLabel(movingLabel)
    }

    /// "Moving Song, 3 of 12".
    private var movingLabel: String {
        let entries = player.playQueue.entries
        guard let index = entries.firstIndex(where: { $0.id == moving?.entryID }) else { return "Moving" }
        return "Moving \(entries[index].song.title), \(index + 1) of \(entries.count)"
    }

    /// Nothing for the song that's playing.
    @ViewBuilder
    private func menu(for entry: QueueEntry, at idx: Int) -> some View {
        let current = player.currentIndex
        if idx > current + 1 {
            Button { player.playNext(entryAt: idx) } label: {
                Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
        }
        if idx > current, player.playQueue.upNextOffsets.count > 1 {
            Button { moving = (entry.id, 0) } label: { Label("Move", systemImage: "arrow.up.arrow.down") }
        }
        if idx != current {
            Button(role: .destructive) { remove(entry) } label: {
                Label("Remove from queue", systemImage: "minus.circle")
            }
        }
    }

    private func move(_ direction: MoveCommandDirection) {
        guard let entryID = moving?.entryID, direction == .up || direction == .down else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            moving?.places += player.moveUpNext(entryID: entryID, by: direction == .up ? -1 : 1)
        }
    }

    private func putBack() {
        guard let (entryID, places) = moving else { return }
        withAnimation { _ = player.moveUpNext(entryID: entryID, by: -places) }
        putDown()
    }

    private func putDown() {
        guard let entryID = moving?.entryID else { return }
        moving = nil
        // Once the rows can take focus again.
        Task { focusedRow = entryID }
    }

    private func remove(_ entry: QueueEntry) {
        let entries = player.playQueue.entries
        guard let idx = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        // Focus goes to the song that takes its place, or the one above.
        let neighbour = entries.indices.contains(idx + 1) ? entries[idx + 1] : entries[max(idx - 1, 0)]
        landing = neighbour.id
        withAnimation { player.removeFromQueue(at: [idx]) }
        Task { focusedRow = neighbour.id }
    }
}

struct QueueRow: View {
    let song: Song
    let index: Int
    let isCurrent: Bool
    /// Added by autoplay when the queue ran out.
    var isAutoplay = false
    /// Picked up, to be put somewhere else in the queue.
    var isMoving = false
    @Environment(AppState.self) var appState
    @Environment(\.appAccent) private var appAccent

    var body: some View {
        HStack(spacing: 16) {
            if isMoving {
                Image(systemName: "arrow.up.arrow.down")
                    .foregroundColor(appAccent)
                    .frame(width: 44)
            } else if isCurrent {
                Image(systemName: appState.player.isPlaying ? "waveform" : "play.fill")
                    .foregroundColor(appAccent)
                    .frame(width: 32)
            } else {
                Text("\(index + 1)")
                    .font(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundColor(.secondary)
                    .frame(width: 44, alignment: .center)
            }

            CoverArtView(id: song.coverArt, size: 80)
                .frame(width: 50, height: 50)
                .cornerRadius(6)

            VStack(alignment: .leading, spacing: 5) {
                Text(song.title)
                    .font(.callout)
                    .fontWeight(isCurrent ? .bold : .regular)
                    .foregroundColor(isCurrent ? appAccent : .primary)
                Text(song.artist ?? "").font(.caption).foregroundColor(.secondary)
            }

            Spacer()

            if isAutoplay {
                Label("Autoplay", systemImage: "sparkles")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            FormatBadge(song: song)

            Text(song.durationFormatted).font(.callout).foregroundColor(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .cardSurface(cornerRadius: 10)
        .overlay {
            if isMoving { RoundedRectangle(cornerRadius: 10).strokeBorder(appAccent, lineWidth: 4) }
        }
    }
}
