## Roadmap

Planned for upcoming versions. Order and contents may change; suggestions are welcome as GitHub issues.

### 3.0: Mac

- A native Mac app with the iPad layout, menu bar commands, keyboard shortcuts and media keys.
- AirPlay from the Mac.

### Features for every platform, as they're ready

- "Go to artist" / "Go to album" from Now Playing and album pages.
- An artist's top songs, and song "radio".
- Correct timing for synced lyrics that include an offset.
- A Top Shelf extension on Apple TV showing recently played and newly added music.
- Siri requests for any album, artist or song ("Play Blue Lines by Massive Attack in earsonics"), and the same shortcuts on Apple TV.
- Home Screen widgets: recently played and favourites, with play buttons.
- Handoff: pick up the song from a nearby device without opening the app first.

### Known issues

- Rarely (about once per full UI-test batch, never on its own), Select on the first Home album right after launch does nothing, even with focus on it. One cause was fixed in 1.11. The UI tests now record a screenshot and the element tree when it happens.
- Seeking far ahead in a song that isn't cached yet, at an MP3 quality, waits until the download reaches that point (about 15 seconds on a home network). Original quality seeks straight away. Planned fix: restart the conversion at the new position (Subsonic's `timeOffset`).
