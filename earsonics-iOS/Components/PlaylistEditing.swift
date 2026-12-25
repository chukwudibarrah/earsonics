// earsonics-iOS/Components/PlaylistEditing.swift
import SwiftUI
import EarsonicsCore

/// Rename and Delete, for a playlist's page and its card. The view showing
/// it also needs `playlistEditing`, which asks for the name and confirms.
struct PlaylistEditMenu: View {
    @Binding var isRenaming: Bool
    @Binding var confirmsDelete: Bool

    var body: some View {
        Button("Rename", systemImage: "pencil") { isRenaming = true }
        Button("Delete Playlist", systemImage: "trash", role: .destructive) { confirmsDelete = true }
    }
}

extension View {
    func playlistEditing(_ playlist: Playlist, isRenaming: Binding<Bool>, confirmsDelete: Binding<Bool>,
                         onRename: @escaping (String) -> Void = { _ in }, onDelete: @escaping () -> Void = {}) -> some View {
        modifier(PlaylistEditing(playlist: playlist, isRenaming: isRenaming, confirmsDelete: confirmsDelete,
                                 onRename: onRename, onDelete: onDelete))
    }
}

private struct PlaylistEditing: ViewModifier {
    let playlist: Playlist
    @Binding var isRenaming: Bool
    @Binding var confirmsDelete: Bool
    let onRename: (String) -> Void
    let onDelete: () -> Void
    @State private var name = ""

    private var isDownloaded: Bool {
        SubsonicClient.shared.server.map {
            DownloadStore.shared.collection(.playlist, id: playlist.id, serverID: $0.id) != nil
        } ?? false
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: isRenaming) { if isRenaming { name = playlist.name } }
            .alert("Rename Playlist", isPresented: $isRenaming) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    let name = name
                    Task { if let renamed = await LibraryStore.shared.renamePlaylist(playlist, to: name) { onRename(renamed) } }
                }
            }
            // An alert rather than a confirmation dialog, which would point at
            // the card or button and has gone when its menu closes.
            .alert("Delete “\(playlist.name)”?", isPresented: $confirmsDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    Task { if await LibraryStore.shared.deletePlaylist(playlist) { onDelete() } }
                }
            } message: {
                Text(isDownloaded
                     ? "It’s deleted from your server, and its download from this device. The songs stay in your library."
                     : "It’s deleted from your server. The songs stay in your library.")
            }
    }
}
