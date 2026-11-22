// SharedApp/SleepTimerMenu.swift
import SwiftUI
import EarsonicsCore

/// The sleep timer's choices, for a menu on either app.
struct SleepTimerMenuItems: View {
    private let player = AudioPlayerService.shared

    var body: some View {
        if player.sleepTimer != nil {
            Button("Turn Off Sleep Timer", systemImage: "moon.zzz") { player.setSleepTimer(nil) }
            Divider()
        }
        Button("End of Song", systemImage: player.sleepTimer == .endOfSong ? "checkmark" : "music.note") {
            player.setSleepTimer(.endOfSong)
        }
        ForEach([15, 30, 45, 60], id: \.self) { minutes in
            Button(minutes == 60 ? "1 Hour" : "\(minutes) Minutes",
                   systemImage: player.sleepTimer == .minutes(minutes) ? "checkmark" : "timer") {
                player.setSleepTimer(.minutes(minutes))
            }
        }
    }
}

/// "23 min left" or "End of song" while a sleep timer runs, updating each
/// minute; nothing otherwise.
struct SleepTimerStatus: View {
    private let player = AudioPlayerService.shared

    var body: some View {
        if let timer = player.sleepTimer {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Label(text(timer, now: context.date), systemImage: "moon.fill")
            }
            .accessibilityLabel("Sleep timer: \(text(timer, now: .now))")
        }
    }

    private func text(_ timer: AudioPlayerService.SleepTimer, now: Date) -> String {
        switch timer {
        case .endOfSong: return "End of song"
        case .minutes:
            let left = max(0, (player.sleepTimerEnds ?? now).timeIntervalSince(now))
            return "\(max(1, Int((left / 60).rounded(.up)))) min left"
        }
    }
}
