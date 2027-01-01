// Views/Shared/RatingChoices.swift
import SwiftUI
import EarsonicsCore

/// Five stars down to one, and taking the rating away: for a song's menu and
/// Now Playing's "Rate" sheet.
struct RatingChoices: View {
    let song: Song

    var body: some View {
        ForEach((1...5).reversed(), id: \.self) { stars in
            Button(Rating.stars(stars)) { rate(stars) }
                .accessibilityLabel(Rating.title(stars))
        }
        if LibraryStore.shared.rating(of: song) > 0 {
            Button("Remove rating", role: .destructive) { rate(0) }
        }
    }

    private func rate(_ rating: Int) {
        Task { await LibraryStore.shared.setRating(rating, for: song) }
    }
}
