<p align="center">
  <img src="earsonics.png" alt="earsonics" width="180">
</p>

<h1 align="center">earsonics</h1>

<p align="center">
  A native Apple TV, iPhone, iPad and Mac client for Subsonic-compatible music servers (Navidrome, Airsonic, Subsonic, Gonic, etc.), built with SwiftUI.
</p>

<p align="center">
  <a href="https://apps.apple.com/app/id6766037499"><b>Get earsonics on the App Store</b></a><br>
  This repository is the app's full source.
</p>

<p align="center">
  <a href="https://buymeacoffee.com/cbarrah"><img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-cbarrah-FFDD00?logo=buymeacoffee&logoColor=black" alt="Buy me a coffee"></a>
</p>

## Features

- Browse by artist, album, genre, and playlist, with a Home screen of shelves (Just arrived, Keep spinning, Recently played, Discover)
- Search across your whole library
- Gapless-ish playback with configurable crossfade and ReplayGain volume normalisation
- A play queue that's saved and restored, and synced through your server so you can carry on in other Subsonic apps
- Autoplay when an album, playlist or mix ends — similar songs, the same artist, similar artists, same genre or random (or stop), set separately for albums and for playlists/mixes
- Scrobbling with the usual rules (half the track or four minutes), and the Siri Remote's play/pause button from anywhere
- Siri on Apple TV, iPhone and iPad (Siri AI too, on iPhone and iPad with iOS 27): "Play Blue Lines by Massive Attack in earsonics", a playlist by name, or "Play my favourites in earsonics"
- Handoff between iPhone, iPad and Mac, and Home Screen widgets in the app's colours on iPhone and iPad
- On the Mac: a Controls menu with keyboard shortcuts, media keys, AirPlay, its own volume, and music that keeps playing with the window closed. From version 3.1, a mini player that floats over other apps, and controls in the menu bar
- Edit the queue: play next, move and remove songs (on Apple TV, hold Select on a song)
- Star/unstar and playlist management (create, rename, delete, add and remove songs) synced back to your server
- Rate songs from one to five stars, and save the queue as a playlist, both on your server (from version 3.1)
- Selectable stream quality — original (lossless) or server-transcoded MP3 at 320/192 kbps
- On-device caching of played songs and cover art, with a configurable size cap and one-tap clearing
- Report a Problem in Settings: starts an email with recent errors and settings, which you see first (from version 3.1). No crash-reporting service
- Multiple servers, switchable from Settings; credentials are stored in the Keychain, never in plain text
- A focus-driven tvOS interface: marquee text for long titles, accent-colour focus rings, and a safe-area-aware now-playing bar

## Screenshots

<table>
  <tr>
    <td width="50%"><img src="screenshots/earsonics-1.jpeg" alt="Home screen with album shelves"><br><sub>Home — album shelves</sub></td>
    <td width="50%"><img src="screenshots/earsonics-3.jpeg" alt="Sidebar navigation open over the Home screen"><br><sub>Sidebar navigation</sub></td>
  </tr>
  <tr>
    <td><img src="screenshots/earsonics-5.jpg" alt="Keep spinning and Recently played shelves"><br><sub>Keep spinning &amp; Recently played</sub></td>
    <td><img src="screenshots/earsonics-2.jpeg" alt="Album detail with track list and actions"><br><sub>Album detail &amp; track list</sub></td>
  </tr>
  <tr>
    <td><img src="screenshots/earsonics-4.jpeg" alt="Full-screen Now Playing with scrubber and transport controls"><br><sub>Now Playing</sub></td>
    <td><img src="screenshots/earsonics-6.jpeg" alt="Settings screen showing server status and playback options"><br><sub>Settings</sub></td>
  </tr>
</table>

## Requirements

- Apple TV running tvOS 26.4 or later, an iPhone or iPad running iOS or iPadOS 26.4 or later, or a Mac running macOS 26.4 or later (from version 3.0)
- A running Subsonic-API-compatible server ([Navidrome](https://www.navidrome.org/), [Airsonic-Advanced](https://github.com/airsonic-advanced/airsonic-advanced), [Gonic](https://github.com/sentriz/gonic), etc.) reachable from the device
- To build from source: Xcode 26 or later (the apps target tvOS, iOS and macOS 26.4). To just use the app, [install it from the App Store](https://apps.apple.com/app/id6766037499) on your Apple TV, iPhone or iPad, or on your Mac from version 3.0.

## Building & running

1. Clone the repo and open `earsonics.xcodeproj` in Xcode.
2. Select a scheme: `earsonics` (Apple TV), `earsonics-iOS` (iPhone and iPad) or `earsonics-Mac`, and a simulator, device or your Mac to run it on.
3. Build and run (⌘R).
4. On first launch, add your server's URL, username, and password from the Servers screen.

No API keys, secrets, or backend configuration are required — the app talks directly to the Subsonic server you point it at.

## Architecture at a glance

Everything that isn't UI is in **`EarsonicsCore/`**, a local Swift package shared by all the apps. The apps' screens are in **`earsonics/`** (Apple TV), **`earsonics-iOS/`** (iPhone and iPad) and **`earsonics-Mac/`** (the Mac's window, menus and settings window, around the iPad app's pages). Swift 6 language mode throughout; state uses `@Observable`.

In `EarsonicsCore/Sources/EarsonicsCore/`:

- **`SubsonicClient.swift`** — the Subsonic REST API client. Requests are hedged: a slow/dead connection triggers a duplicate attempt on a fresh connection rather than a blind retry, so a stale pooled socket (e.g. after the app has been idle) can't silently stall a screen.
- **`PlayQueue.swift`** — the queue's rules (order, shuffle, repeat, autoplay songs) as a plain value type with unit tests; `AudioPlayerService.swift` turns its changes into playback (two-deck crossfade, Now Playing, interruptions).
- **`QueuePersistence.swift`** — saving and restoring the queue, on the device and (optionally) on the server.
- **`Loudness.swift`** — measures each song's loudness on the device (EBU R128) so "Normalise volume" works for untagged songs too, and picks each song's level from tags or measurements.
- **`Autoplay.swift`** / **`ScrobbleTracker.swift`** — what plays when a queue ends, and when a play counts as a scrobble.
- **`AudioCache.swift`** / **`CachingResourceLoaderDelegate.swift`** — an LRU on-disk cache that fills in the background as a track streams, so replays don't re-download.
- **`ImageCache.swift`** — memory + disk cover-art cache, keyed by cover-art id (not URL, since every request carries a fresh auth salt).
- **`LibraryStore.swift`** / **`Messages.swift`** — playlists and favourites shared by every screen, and the app-wide message banner.
- **`Server.swift`** / **`KeychainHelper.swift`** — saved servers, with passwords in the Keychain.

In `earsonics/`:

- **`ViewModels/`** — `AppState` (settings and wiring) and `@MainActor` view models that own network state per screen.
- **`Views/`** — SwiftUI views, tvOS-focus-first.

In `SharedApp/` (app state and theme for every app, and Siri for all but the Mac):

- **`SiriMediaHandler.swift`** — finds and plays what Siri is asked for. Apple TV doesn't support App Shortcuts, so there every request comes this way. Siri can only be tried on a real device; debug builds record each request in `Library/Caches/siri-requests.log`.

Tests: `earsonicsTests` (Swift Testing; offline, plus a few read-only requests to the public Navidrome demo) and `earsonicsUITests` (drive the Siri Remote against the demo).

## Built with AI

Most of earsonics' code, tests and documentation is written by [Claude](https://claude.com/claude-code), Anthropic's AI model. [Chukwudi Barrah](https://github.com/chukwudibarrah) decides what goes in, tries it on real devices and releases it. There is no AI model inside the app, and it sends nothing to Anthropic. More in [`about.md`](about.md#how-its-built).

## Roadmap

What's planned next is listed in the [`Roadmap.md`](Roadmap.md).

## Contributing

Contributions are welcome — bug fixes, server-compatibility fixes, and small features are all useful. To contribute:

1. Fork the repo and create a branch off `main` for your change.
2. Keep changes focused; a PR is much easier to review if it does one thing.
3. Make sure the app builds and runs before opening a PR:
   ```bash
   xcodebuild -project earsonics.xcodeproj -scheme earsonics \
     -destination 'generic/platform=tvOS Simulator' build
   ```
4. Test on the tvOS simulator (or a device) — this is a UI-heavy app, and most regressions only show up by actually navigating the screen you touched.
5. Open a PR describing what changed and why. Screenshots or a short screen recording are appreciated for UI changes.
6. Add an entry to [`Changelog.md`](Changelog.md) under an "Unreleased" heading if one doesn't already exist.

### Reporting bugs / requesting features

Please open a GitHub issue. For bugs, include: what you did, what you expected, what happened instead, your server software (Navidrome, Airsonic, etc.) and version if relevant, and screenshots if the bug is visual.

### Code style

- No forced abstractions — prefer straightforward SwiftUI over premature generalisation.
- Comments should explain _why_, not _what_ — the code should already say what it does.
- Match the existing formatting/structure of the file you're editing rather than introducing a new convention.

## License

MIT — see [`LICENSE`](LICENSE).

## Legal

See [`about.md`](about.md), [`terms-and-conditions.md`](terms-and-conditions.md) and [`privacy-policy.md`](privacy-policy.md). In short: earsonics is an independent, unofficial client. It is not affiliated with the Subsonic project, Navidrome, or any streaming service, and it does not host, provide, or distribute any music itself — it only connects to a server you already run and control. It collects no personal data or analytics, and talks to nothing but your own server.

## Support

If earsonics is useful to you, you can [buy me a coffee](https://buymeacoffee.com/cbarrah) (it's also in the app's Settings → About). Never required, always appreciated.
