// earsonics-iOS/NowPlaying/PlaylistPickerSheet.swift
import SwiftUI
import EarsonicsCore

/// A song to add to a playlist, asked for from outside the app's screens
/// (the Now Playing widget's button). Shown by `PlaylistPickerSheet`.
struct PlaylistPick: Identifiable, Equatable {
    let id = UUID()
    let songID: String
    let songTitle: String?
}

/// The pick waiting to be shown, by whichever screen is in front (see
/// `playlistPicker(isActive:)`).
@MainActor @Observable
final class PlaylistPickRequest {
    static let shared = PlaylistPickRequest()
    var pick: PlaylistPick?
}

extension View {
    /// Shows the playlist picker when one is asked for, while `isActive`
    /// (a screen covered by Now Playing can't show it).
    func playlistPicker(isActive: Bool = true) -> some View {
        modifier(PlaylistPickerPresenter(isActive: isActive))
    }
}

private struct PlaylistPickerPresenter: ViewModifier {
    let isActive: Bool
    @Bindable private var request = PlaylistPickRequest.shared

    func body(content: Content) -> some View {
        content.sheet(item: isActive ? $request.pick : .constant(nil)) { pick in
            PlaylistPickerSheet(pick: pick)
        }
    }
}

/// Lists the playlists to add a song to, and offers a new one: the menu the
/// app's own Add to Playlist buttons open, as a sheet that a link can show.
struct PlaylistPickerSheet: View {
    let pick: PlaylistPick
    @Environment(\.dismiss) private var dismiss
    @State private var asksForName = false
    @State private var newName = ""
    @State private var isLoading = true
    private var playlists: [Playlist] { LibraryStore.shared.playlists }

    var body: some View {
        NavigationStack {
            List {
                if let title = pick.songTitle {
                    Section { Text("“\(title)”").foregroundStyle(.secondary) }
                }
                Section {
                    ForEach(playlists) { playlist in
                        Button(playlist.name, systemImage: "music.note.list") {
                            dismiss()
                            Task { await PlaylistAdder.shared.add(songIDs: [pick.songID], to: playlist) }
                        }
                    }
                    Button("New Playlist…", systemImage: "plus") { asksForName = true }
                } footer: {
                    if !isLoading, playlists.isEmpty {
                        Text("You don’t have any playlists yet.")
                    }
                }
            }
            .navigationTitle("Add to Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
            .overlay { if isLoading, playlists.isEmpty { ProgressView() } }
            .task {
                await LibraryStore.shared.loadPlaylists()
                isLoading = false
            }
            .alert("New Playlist", isPresented: $asksForName) {
                TextField("Name", text: $newName)
                Button("Create") {
                    let name = newName.trimmingCharacters(in: .whitespaces)
                    newName = ""
                    guard !name.isEmpty else { return }
                    dismiss()
                    Task {
                        _ = await PlaylistAdder.shared.create(name: name, songIDs: [pick.songID])
                        await LibraryStore.shared.loadPlaylists(force: true)
                    }
                }
                Button("Cancel", role: .cancel) { newName = "" }
            } message: {
                Text(pick.songTitle.map { "“\($0)” is added to it." } ?? "The song is added to it.")
            }
        }
        .presentationDetents([.medium, .large])
    }
}
