// Views/Shared/SectionHeader.swift
import SwiftUI

/// A section's title with a line under it saying what's there, as on the
/// iPhone app, sized for the TV.
struct TVSectionHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.title2.bold())
                // Explicit: Form section headers are dimmed otherwise.
                .foregroundStyle(Color(uiColor: .label))
            if let subtitle {
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(Palette.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The top of a library page: what it holds, and how many, as on the
/// iPhone's Library. The sidebar already names the page, so the title here
/// is the subtitle's companion rather than a large heading.
struct TVPageHeader: View {
    let title: String
    let subtitle: String
    var count: String? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.title2.bold())
                Text(subtitle).font(.callout).foregroundStyle(Palette.secondaryText)
            }
            Spacer(minLength: 20)
            if let count {
                CountPill(text: count, font: .callout.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Int {
    /// "1 artist", "26 artists".
    func tvCounted(_ singular: String) -> String {
        "\(formatted()) \(self == 1 ? singular : singular + "s")"
    }
}
