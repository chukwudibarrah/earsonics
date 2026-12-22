## Roadmap

Planned for upcoming versions. Order and contents may change; suggestions are welcome as GitHub issues.

### 2.5: Siri AI on iPhone and iPad

- Ask Siri AI for your music, through Apple's audio schemas for App Intents (`.audio.playAudio`, with a query that searches your server). Siri requests keep working as they do now on devices without Siri AI.
- Before the Mac app, which can use the same work: Apple offers these schemas on iPhone, iPad and Mac.
- Apple TV to follow once Apple offers them there (not as of the tvOS 27.3 release notes). Until then it keeps using the Siri requests added in 2.4.

### 3.0: Mac

- A native Mac app with the iPad layout, menu bar commands, keyboard shortcuts and media keys.
- AirPlay from the Mac.

### Known issues

- On Apple TV, Siri sends "Play music in earsonics" and "Play my favourites in earsonics" as the same request, so both play your favourites. While music is already playing, Siri may not pass "Play music" on at all. (Seen on the tvOS 27.4 beta.)
- After seeking far into a song that isn't cached, at an MP3 quality, each step back (Left on the Apple TV remote) restarts the song's conversion at the new position, so it takes a second or two to carry on, where stepping back within what's already downloaded used to be instant.
- The app quit once while scrubbing on Apple TV during 2.2 testing. It couldn't be reproduced; the two possible causes found were fixed.
