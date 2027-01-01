// SharedApp/SaveQueue.swift
import SwiftUI
import EarsonicsCore

extension View {
    /// Asks for a name, then saves the whole queue as a playlist on the
    /// server, in the order it's in now.
    func savesQueue(isPresented: Binding<Bool>) -> some View {
        modifier(SaveQueueAlert(isPresented: isPresented))
    }
}

private struct SaveQueueAlert: ViewModifier {
    @Binding var isPresented: Bool
    @State private var name = ""
    /// The queue when the question was asked: autoplay can add to it since.
    @State private var songIDs: [String] = []

    #if os(tvOS)
    private static let title = "Save queue as playlist"
    #else
    private static let title = "Save Queue as Playlist"
    #endif

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) {
                guard isPresented else { return }
                songIDs = AudioPlayerService.shared.playQueue.entries.map(\.song.id)
                // Filled in, as typing with a remote is slow.
                name = "Queue, " + Date.now.formatted(date: .abbreviated, time: .omitted)
            }
            .alert(Self.title, isPresented: $isPresented) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty, !songIDs.isEmpty else { return }
                    Task { _ = await PlaylistAdder.shared.create(name: name, songIDs: songIDs) }
                }
            } message: {
                Text(songIDs.count == 1 ? "The song in the queue is saved to a new playlist."
                                        : "All \(songIDs.count) songs are saved, including ones already played.")
            }
    }
}
