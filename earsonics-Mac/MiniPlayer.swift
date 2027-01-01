// earsonics-Mac/MiniPlayer.swift
import SwiftUI
import EarsonicsCore

/// A small window that floats over other apps, in place of the main one:
/// opening either closes the other (see `MacNavigation`).
struct MiniPlayerWindow: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        CompactPlayer()
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .padding(.bottom, 14)
            .frame(width: 340)
            .overlay(alignment: .topTrailing) {
                // Up in the title bar's space, across from the window's buttons.
                Button("Show Main Window", systemImage: "macwindow") { openWindow(id: "main") }
                    .labelStyle(.iconOnly)
                    .symbolButton(size: 28)
                    .foregroundStyle(.secondary)
                    .help("Show Main Window")
                    .padding(.trailing, 10)
                    .offset(y: -30)
            }
            .background { FloatsEverywhere() }
            .macAppearance()
            .onAppear {
                MacNavigation.shared.isMiniPlayerOpen = true
                dismissWindow(id: "main")
            }
            .onDisappear { MacNavigation.shared.isMiniPlayerOpen = false }
    }
}

/// The menu bar icon's panel: the same player, with a way back to the app.
struct MenuBarPlayer: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 12) {
            CompactPlayer()
            Divider()
            HStack {
                Button("Open earsonics") {
                    openWindow(id: "main")
                    NSApp.activate()
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 340)
        .macAppearance()
    }

    /// Off until it's asked for: the menu bar is the user's.
    static let settingKey = "showsInMenuBar"
}

/// What's playing, with everything needed to control it.
private struct CompactPlayer: View {
    private let player = AudioPlayerService.shared

    var body: some View {
        let song = player.currentSong
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Artwork(id: song?.coverArt, pixels: 200, cornerRadius: 12)
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song?.title ?? "Nothing playing").font(.headline).lineLimit(1)
                    Text(song?.artist ?? "Choose some music in earsonics")
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if let song { FavouriteButton(song: song, font: .title3) }
            }
            HStack(spacing: 28) {
                Button("Previous", systemImage: "backward.fill") { player.skipPrevious() }
                Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill") {
                    player.togglePlayPause()
                }
                .font(.title)
                .contentTransition(.symbolEffect(.replace))
                Button("Next", systemImage: "forward.fill") { player.skipNext() }
            }
            .labelStyle(.iconOnly)
            .symbolButton(size: 36)
            .font(.title3)
            .disabled(song == nil)
            Scrubber().disabled(song == nil)
            VolumeSlider()
        }
    }
}

private struct MacAppearance: ViewModifier {
    @AppStorage(AppearanceChoice.key) private var appearance = AppearanceChoice.defaultValue

    func body(content: Content) -> some View {
        content
            .tint(AppState.shared.accentColor)
            .environment(\.appAccent, AppState.shared.accentColor)
            .preferredColorScheme(appearance.colorScheme)
    }
}

extension View {
    /// The app's theme and highlight colour, for its smaller windows.
    func macAppearance() -> some View { modifier(MacAppearance()) }
}

/// Keeps the window in view on every desktop, and over full-screen apps.
private struct FloatsEverywhere: NSViewRepresentable {
    final class View: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.collectionBehavior.formUnion([.canJoinAllSpaces, .fullScreenAuxiliary])
        }
    }

    func makeNSView(context: Context) -> View { View() }
    func updateNSView(_ view: View, context: Context) {}
}
