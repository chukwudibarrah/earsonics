//
//  earsonicsApp.swift
//  earsonics
//
//  Created by MacDaddy on 02/05/2026.
//

import SwiftUI
import EarsonicsCore

@main
struct earsonicsApp: App {
    @AppStorage(AppearanceChoice.key) private var appearance = AppearanceChoice.defaultValue

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(appearance.colorScheme)
        }
    }
}
