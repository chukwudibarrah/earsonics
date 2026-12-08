// SharedApp/PlaylistAddConfirmation.swift
import SwiftUI
import EarsonicsCore

extension View {
    /// Asks before adding songs a playlist already holds (see
    /// `PlaylistAdder.pending`). Attach it where it can be seen: an alert
    /// can't show from a view that has something presented over it, so the
    /// iPhone app attaches it at the root and in Now Playing, active in only
    /// one of them at a time.
    func playlistAddConfirmation(isActive: Bool = true) -> some View {
        modifier(PlaylistAddConfirmation(isActive: isActive))
    }
}

private struct PlaylistAddConfirmation: ViewModifier {
    let isActive: Bool
    private let adder = PlaylistAdder.shared

    func body(content: Content) -> some View {
        content.alert(
            adder.pending?.title ?? "",
            isPresented: Binding(
                get: { isActive && adder.pending != nil },
                set: { if !$0 { adder.pending = nil } }
            ),
            presenting: adder.pending
        ) { add in
            if add.newSongIDs.isEmpty {
                Button("Add Anyway") { adder.confirm(add, includeDuplicates: true) }
            } else {
                Button("Add \(add.newSongIDs.count) New Only") { adder.confirm(add, includeDuplicates: false) }
                Button("Add All \(add.songIDs.count)") { adder.confirm(add, includeDuplicates: true) }
            }
            Button("Cancel", role: .cancel) { adder.pending = nil }
        } message: { add in
            Text(add.message)
        }
    }
}
