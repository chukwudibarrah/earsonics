# earsonics privacy policy

Last updated: 31 December 2026

## Overview

earsonics is an app for Apple TV, iPhone, iPad and Mac for listening to your own music through a Navidrome or other Subsonic-compatible server that you run. This policy covers the app on all of them. It explains what earsonics stores, what it sends and where, and what it never does.

In short: earsonics has no account system, no backend of its own, and no analytics. The only place it ever sends your data is the server you add to it. Apple features you use with it, such as Siri and Handoff, are described below.

## What earsonics does not collect

earsonics does not collect, store or share any of the following, with us or with anyone else:

- Personal information (name, email address, phone number)
- Location data
- Device identifiers or advertising identifiers
- Usage analytics or automatic crash reports
- Behavioural or tracking data of any kind
- Payment information

earsonics contains no third-party SDKs, analytics frameworks, advertising networks or tracking libraries. The source code is public, so you can check this yourself.

## What is stored on your device

earsonics keeps the following on the device you use it on: your Apple TV, iPhone, iPad or Mac.

**Server details.** The name, address and username of each server you add are kept in the app's settings storage. Passwords are kept separately in the device's Keychain. They are encrypted by the system and never written to the app's settings. On Apple TV, iPhone and iPad they are never moved to other devices, whether by syncing or from a backup. On a Mac they are kept in your login keychain, which is encrypted and which iCloud doesn't sync, but which is part of your own backups of your Mac, such as Time Machine.

**Preferences.** Your playback and display choices. These include stream quality, crossfade, volume normalisation, theme and highlight colour, cache size, and what happens when a queue ends or the app opens. On Apple TV they include screen-saver behaviour; on iPhone, iPad and Mac, download quality; on iPhone and iPad, whether to download over mobile data; and on Mac, the app's own volume.

**Caches.** To make the app faster and to replay music without streaming it again, earsonics keeps:

- copies of songs you've played
- cover art
- how loud songs are, measured on the device to even out their volume
- a copy of your current play queue (the songs in it and how far into the current song you were), saved separately for each server

Caches are kept in the system's cache storage, which the system may clear when space runs low. You can empty the song and artwork caches at any time in Settings.

**Downloads (iPhone, iPad and Mac).** Albums, playlists and songs you choose to download are kept so you can play them offline, along with their titles, artists and other details. They aren't included in backups. You can remove them at any time in the app.

**Top Shelf and widgets.** So the Apple TV Home Screen, and the widgets and controls on iPhone and iPad, can show your music, earsonics saves a short list of your recently played, newly added and favourite albums, with their covers. On iPhone and iPad it also saves the song that's playing and your theme. Only earsonics and its own Top Shelf, widgets and controls can read these. They never contain your password. The Mac app has no widgets and doesn't save this list.

**Recent errors.** From version 3.1, earsonics keeps a short list of the last things that went wrong, such as "Playback failed" with an error code and the time, for "Report a Problem" (below). It never holds your server's address, your username or password, or what you play. It stays on your device, in the cache storage, unless you send it.

**Removing it.** Removing a server deletes its password, its saved queue and, on iPhone, iPad and Mac, the music you downloaded from it. On Apple TV, iPhone and iPad, deleting the app deletes its settings, caches and downloads. On a Mac, these can stay in your user Library folder after you delete the app, so remove your servers and empty the caches in Settings first. The system may keep a Keychain password after an app is deleted, so remove your servers in earsonics before you delete it if you want to be sure their passwords are gone.

Your own backups can include the app's settings, such as your server's address and username. Backups of an iPhone or iPad (iCloud or a computer) don't include passwords in a form another device can use. Backups of a Mac include your login keychain, as described above.

## What is sent to your server

earsonics talks directly to the server address you enter, and to nothing else. It sends:

- **Sign-in details.** Your username, and a one-time token made from your password and a random value. Your password itself is never sent.
- **Library requests.** Requests to browse and search your library (artists, albums, songs, playlists, favourites, genres and lyrics), and to stream or download audio and cover art.
- **Changes you make.** Starring and un-starring, rating songs (from version 3.1), and creating, renaming, editing or deleting playlists.
- **Listening activity, sent as scrobbles:**
  - When a song starts, earsonics tells your server what's playing.
  - Once you've listened to half a song (or four minutes, if that comes first), it records the song as played.
- **Your play queue, if "Sync queue with server" is on (it is by default).** The songs in your queue, your position and whether music is playing are saved to your server, so you can pick up where you left off in other Subsonic apps or on another device. While music plays, earsonics also asks your server what is being played, so that it can pause when you carry on from another device. If other people use your server, its answer can include what they're playing; earsonics ignores that and doesn't keep it. Turn the setting off in Settings → Queue to keep your queue on this device only and stop these checks.
- **Autoplay requests, if you turn autoplay on.** When a queue ends and you've chosen to keep the music going, earsonics asks your server for songs to play next: similar songs, more by the same artist, similar artists, the same genre, or random songs.
- **The app's name.** Every request identifies the app as "earsonics", so your server may list it as the player you're using.

What your server does with this information is up to the server and how you've set it up. Some servers, for example, use services such as Last.fm to suggest similar songs or to share your listening history. earsonics never contacts those services itself.

We never see any of this data. earsonics is only a client: it talks to your server, not ours.

## Reporting a problem

earsonics never sends crash or error reports by itself. If you choose "Report a Problem" in Settings (from version 3.1), earsonics starts an email to us in your own email app, with the app's version, your device model and system version, your server's software and version, your playback settings, how many songs are in your queue, and the list of recent errors described above. On Apple TV it shows a QR code that starts the email on your phone. You see all of it first, and nothing is sent unless you send the email. We then have your email address and what you wrote, and use them only to look into the problem and reply.

## Apple features

**Now playing.** Like other music apps, earsonics gives the system the current song's title, artist, album and cover art. This shows what's playing in Control Center, on the Lock Screen and in CarPlay, and lets remotes, headphones, keyboards and your car control playback.

**Siri and Shortcuts (Apple TV, iPhone and iPad).** If you ask Siri to play something in earsonics, Apple handles your voice under its own privacy policy; earsonics never receives a recording. Siri gives earsonics the words it needs, such as the name of an album, artist or playlist. earsonics looks those up on your server, and tells Siri the title and artist of what it found. On iPhone and iPad, Siri only does this if you allow it, and earsonics also gives Siri and the Shortcuts app the names of your playlists, so you can ask for one by name.

**Handoff (iPhone, iPad and Mac).** While music plays, earsonics offers it to your other devices signed in to the same Apple Account, so you can carry on there. Apple's Handoff passes on your server's address, your username, the song and how far into it you were. It never includes your password: the other device needs the same server already added. You can turn Handoff off in the device's settings.

**Local network (iPhone, iPad and Mac).** The system asks before letting earsonics reach devices on your home network. earsonics uses this only to connect to the server you add.

## Third-party services

earsonics has no third-party services built in. Settings includes optional links to rate the app on the App Store and to "Buy Me a Coffee". On Apple TV these are QR codes to scan with your phone; on iPhone, iPad and Mac they open outside the app. earsonics sends those sites nothing about you and never handles payments. Once you open one, that site's own privacy policy applies.

## Children's privacy

earsonics doesn't collect personal information from anyone, including children.

## Security

Use an `https://` address for your server wherever you can, especially if you connect over the internet. Over plain `http://`, your music and the sign-in token in each request travel unencrypted, and someone on the same network path could reuse the token to access your server.

To help with this:

- tvOS, iOS, iPadOS and macOS block plain `http://` connections to most internet domain names.
- earsonics shows a warning when you add a server that would connect without encryption.
- Plain `http://` is generally fine for servers on your home network, such as a local IP address or a `.local` name.

earsonics never writes your password or sign-in tokens to logs.

## Changes to this policy

If this policy changes, the updated version will be published here with a new "Last updated" date. The project's full change history is public on GitHub.

## Contact

Questions about this policy or earsonics: earsonics@willproseforfood.com
