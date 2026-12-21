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
    /// Siri's "Play music in earsonics" (see Intents/TVSiri).
    @UIApplicationDelegateAdaptor(TVSiriAppDelegate.self) private var appDelegate
    @AppStorage(AppearanceChoice.key) private var appearance = AppearanceChoice.defaultValue

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(appearance.colorScheme)
        }
    }
}
