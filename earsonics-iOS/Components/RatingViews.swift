// earsonics-iOS/Components/RatingViews.swift
import SwiftUI
import EarsonicsCore

/// Five stars for the playing song: press one to rate it, or the last filled
/// one again to take the rating away.
struct StarRating: View {
    let song: Song
    private var rating: Int { LibraryStore.shared.rating(of: song) }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(1...5, id: \.self) { star in
                Button { rate(star == rating ? 0 : star) } label: {
                    Image(systemName: star <= rating ? "star.fill" : "star")
                        .foregroundStyle(star <= rating ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .symbolButton(size: 30)
            }
        }
        .font(.subheadline)
        .sensoryFeedback(.selection, trigger: rating)
        // One control for VoiceOver, moved up and down like a slider.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rating")
        .accessibilityValue(Rating.title(rating))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: rate(min(rating + 1, 5))
            case .decrement: rate(max(rating - 1, 0))
            @unknown default: break
            }
        }
        .accessibilityIdentifier("starRating")
    }

    private func rate(_ rating: Int) {
        Task { await LibraryStore.shared.setRating(rating, for: song) }
    }
}

/// "Rating" submenu, with the song's own ticked.
struct RatingMenu: View {
    let song: Song

    var body: some View {
        Menu("Rating", systemImage: "star") {
            Picker("Rating", selection: Binding {
                LibraryStore.shared.rating(of: song)
            } set: { rating in
                Task { await LibraryStore.shared.setRating(rating, for: song) }
            }) {
                ForEach((0...5).reversed(), id: \.self) { Text(Rating.title($0)).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }
}

/// A rated song's stars in a list; nothing for the rest.
struct RatingBadge: View {
    let song: Song

    var body: some View {
        let rating = LibraryStore.shared.rating(of: song)
        if rating > 0 {
            HStack(spacing: 2) {
                Image(systemName: "star.fill")
                Text("\(rating)")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(Palette.secondaryText)
        }
    }
}
