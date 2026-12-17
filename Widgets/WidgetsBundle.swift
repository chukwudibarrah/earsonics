// Widgets/WidgetsBundle.swift
import WidgetKit
import SwiftUI

@main
struct WidgetsBundle: WidgetBundle {
    var body: some Widget {
        RecentlyPlayedWidget()
        FavouritesWidget()
    }
}
