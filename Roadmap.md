## Roadmap

Planned for upcoming versions. Order and contents may change; suggestions are welcome as GitHub issues.

### 3.0: Mac

- A native Mac app with the iPad layout, menu bar commands, keyboard shortcuts and media keys.
- AirPlay from the Mac.
- Handoff between iPhone, iPad and Mac: carry on with the same queue, song and moment. Built early, as it's also how the iPhone and iPad Handoff added in 2.4 gets tested between two real devices.

### 3.1

- Report a Problem in Settings: an email with the last errors and the app's settings, which you see before you send it. No crash-reporting service.
- Star ratings for songs, saved to your server.
- Save the queue as a playlist.
- On the Mac, a mini player that floats over other apps, and controls in the menu bar.

### Later

- Siri AI on the Mac, with the work done for iPhone and iPad in 2.5 (Apple offers its audio schemas there too).
- Siri AI on Apple TV, once Apple offers the schemas there (not as of the tvOS 27.3 SDK). Until then it keeps using the Siri requests added in 2.4.

### Known issues

- On Apple TV, Siri sends "Play music in earsonics" and "Play my favourites in earsonics" as the same request, so both play your favourites. While music is already playing, Siri may not pass "Play music" on at all. (Seen on the tvOS 27.4 beta.)
- After seeking far into a song that isn't cached, at an MP3 quality, each step back (Left on the Apple TV remote) restarts the song's conversion at the new position, so it takes a second or two to carry on, where stepping back within what's already downloaded used to be instant. Starting the new stream 20 seconds early, so the next steps back would already be there, was tried for 2.5 and made the first step slower.
- The app quit once while scrubbing on Apple TV during 2.2 testing. It couldn't be reproduced; the two possible causes found were fixed.
