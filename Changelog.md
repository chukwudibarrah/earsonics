## 3.1 (unreleased)

- **Rate songs from one to five stars,** on every device. On iPhone, iPad and Mac the stars are in Now Playing (press the last filled one again to take the rating away) and in each song's menu; the Mac's Controls menu has them too. On Apple TV, choose Rate from Now Playing's More, or hold Select on a song. Ratings are saved to your server, so other Subsonic apps see them, and rated songs show their stars in lists.
- **Save the queue as a playlist,** from the top of the queue on every device. It keeps every song in the queue, including ones already played, and suggests a name with the date.
- **Mac: a mini player** that floats over your other apps, on every desktop, in place of the main window. Shift-Command-M, or the View menu, switches between them.
- **Mac: earsonics in the menu bar,** with what's playing, the controls and the volume. Turn it on in Settings › Mini Player and Menu Bar, or in the View menu.
- **Mac: the app always opens with its window.** If it was closed when you quit, it could stay closed the next time.
- **Apple TV: Queue and More can always be reached in Now Playing.** When a song had no lyrics, pressing Down from the play controls could go nowhere.
- **Report a Problem,** in Settings › About on every device (and the Mac's Help menu). It starts an email with the app version, device, server software, playback settings and the last errors, so a fault can be found without guessing. You see all of it first, and nothing is sent until you send the email. On Apple TV it's a QR code to scan with your phone. Your server's address, your username and password, and what you play are never in it.
- **How earsonics is made** is now in Settings › About, the README and the about page: Claude, Anthropic's AI model, writes most of the code, and Chukwudi Barrah plans, tests and releases it. There's no AI model inside the app.

## 3.0: earsonics for Mac (unreleased)

- **A native Mac app**, with the iPad app's layout: your library in the sidebar, the same pages beside it, and the player in the corner. It streams, caches and downloads music, and has its own Settings window.
- **Menus and shortcuts.** Space plays and pauses, Command with the left and right arrows changes song, Option-Command with them skips ten seconds, and Command with up and down changes the volume. Command-1 to Command-8 open the pages, Command-F searches and Shift-Command-N shows Now Playing. The Controls menu also has shuffle, repeat, the sleep timer and favourites.
- **Music keeps playing with the window closed.** The media keys work, and any page in the View menu brings the window back.
- **The queue with a mouse:** drag songs to reorder them, or Control-click one to play it next or remove it.
- **Its own volume,** with a mute button, in the player card and Now Playing. Option-Command-Down mutes. AirPlay is in Now Playing.
- **Handoff between iPhone, iPad and Mac:** carry on with the same queue, song and moment. The device you came from now pauses.
- **"Continue from…" picks up where the song is now,** on every device. It used to go back to where the song was when the other device last saved it, often the start, and both devices then played. Now the other one pauses within about ten seconds (up to a minute on mobile data, and it needs version 3.0 too).
- **The privacy policy, terms and about page cover the Mac,** and say that earsonics checks with your server whether you've carried on from another device.
- **iPhone, iPad and Mac: search no longer says "No Results" for a moment** before it has finished looking.

## 2.6: Edit the queue on Apple TV, edit playlists on iPhone and iPad

- **Apple TV: edit the queue.** Hold Select on a song in the queue for Play next, Move and Remove from queue. Move picks the song up: Up and Down carry it, Select puts it down, and Back returns it to where it was.
- **iPhone and iPad: rename and delete playlists,** from the playlist's More button or by holding its card. Deleting asks first; the songs stay in your library.
- **iPhone and iPad: take a song out of a playlist.** Hold the song, then Remove from Playlist. If the playlist has changed on the server since it was opened, nothing is removed and the page updates, so the wrong song can't go. Apple TV now checks the same way.
- **Downloaded playlists keep up:** renaming one renames its download, taking a song out removes that song's file (unless something else needs it), and deleting the playlist deletes its download.
- **Apple TV: songs and albums no longer stay slightly dimmed** after you use their menu.
- **Apple TV: artist pages open on Play all,** and the remote no longer stops responding there. The page could start on an album that Top songs then pushed off the screen, leaving nothing selected.
- **Paused stays paused.** If a song couldn't be played and you paused while it was loading, the app skipped to the next song and started playing it. Now the next song waits. On every device.
- **Playlists that hold a song twice** show and update both copies properly on iPhone and iPad.
- **Tests:** moving songs through the queue and what a download keeps; editing the queue with the Apple TV remote; and renaming, deleting and removing from a playlist on iPhone, checked on the demo server.

## 2.5: Siri AI on iPhone and iPad

- **Ask Siri AI for your music** on iPhone and iPad with iOS 27: "Play Blue Lines by Massive Attack in earsonics", "some reggae", "my road trip playlist", "something by Masego". It can shuffle, repeat, play next or add to the queue. Uses Apple's audio schemas; other devices, Apple TV included, keep asking the way they did.
- **Songs with "favourite" in the title** can be asked for by name. "Play Favorite Crime" used to play your favourites. On every device.
- **Common titles find the right artist.** "Intro by J. Cole" looks through more of the songs called Intro.
- **A genre's exact name plays the genre** rather than an album with the word in its title.
- **Tests:** how phrases are read, what they find on the demo server, and, with Apple's App Intents testing framework, Siri AI's search and play running in the iPhone app.

## 2.4: Widgets in the app's colours, Siri on Apple TV & Handoff

- **Widgets match the app.** The Home Screen widgets and the Control Center control use the app's Settings › Appearance: its theme (Dark, Light, or System to follow the phone), the midnight palette and your highlight colour. They used to follow the phone's light or dark mode, with a fixed orange.
- **Siri on Apple TV.** Ask for any album, artist, song, playlist or genre on your server, as on iPhone and iPad ("Play Blue Lines by Massive Attack in earsonics"), or "Play my favourites in earsonics". "Play music in earsonics" plays your favourites too, or carries on with your queue if you have none. Playlists and genres are found even if Siri slightly mishears the name or spells it another way. earsonics appears in Settings › General › Use with Ask Siri.
- **Siri on iPhone and iPad** also finds a playlist whose name it slightly misheard, plays an artist when that's all you name (it used to shuffle your whole library), and asks your server for less, so it answers sooner.
- **The Apple TV Top Shelf shows your albums.** Added in 2.3, it stayed empty on a real Apple TV: the app saved the albums somewhere only the simulator allows.
- **Handoff between iPhone and iPad.** What's playing shows in the app switcher of your other iPhone or iPad (signed in to the same Apple Account); open it there to carry on with the same queue, song and moment, on the same server.
- **Deleting a server deletes its downloads** on iPhone and iPad, after asking and saying how much music goes. It used to leave them on the device, out of reach; any left by servers you deleted before are cleared when the app opens.
- **The privacy policy covers iPhone and iPad** as well as Apple TV: downloads, widgets, Handoff, Siri and CarPlay.
- **Tests:** the widgets follow the app's theme (read from the screen), Siri's requests find the right music on the demo server, and Handoff picks the right queue, song, server and moment.

## 2.3: Top Shelf, widgets, Go to album & song radio

- **Apple TV Top Shelf.** With earsonics in the top row of the Home Screen, the Top Shelf shows your Recently Played, Newly Added and Favourite albums. Select one to open it in the app, or press Play to start it straight away.
- **Home Screen widgets on iPhone and iPad.** Recently Played and Favourites, in three sizes: tap a cover to play that album, or shuffle your favourites. Now Playing, in two sizes, shows the song with its cover and a moving progress bar, with Previous, Play/Pause, Next and Favourite; the larger size adds Add to Playlist. Tap anywhere else to open Now Playing. The widgets play in the background without opening the app, and carry on with your saved queue if nothing's loaded.
- **Play/Pause in Control Center,** on the Lock Screen and on the Action button.
- **Apple TV: Go to album and Go to artist,** from Now Playing's new More button and from a song's menu. The album opens over its artist's page, so Back goes there.
- **Apple TV: Top songs** on artist pages, above the albums, as on iPhone and iPad.
- **Start Radio from any song,** on every device: the song, then songs like it, carrying on until you stop it. In a song's menu and in Now Playing.
- **CarPlay and the Lock Screen show the right time after a song change.** With crossfade on, they kept counting from the previous song's length for the whole of the next song.
- **Tests:** the Top Shelf opening and playing an album; widgets added to the Home Screen playing an album, and the Now Playing widget's Pause, Play and Next working the player; Go to album and artist, Top songs and Start Radio on both apps, and radio's picking (including against the demo server).

## 2.2.2: Songs by title, a real shuffle & no more blank pages

- **Songs (Tracks on Apple TV) is in title order.** It showed songs in the server's own order, which for Navidrome is by artist. The whole list now loads first (with a count while it does), then shows A to Z by title, numbers in order ("Track 2" before "Track 10").
- **Shuffle picks from your whole library.** On Songs and Tracks it only mixed the songs loaded so far, often just artists from A to about B. It now draws from every artist and album, and carries on when they run out.
- **Playing from Songs or Tracks** queues that song and the next few hundred, rather than the whole library.
- **Empty pages say so.** Favourites' Songs, Albums and Artists, Artists, Genres, Recently Played, an artist or genre with no albums, and Home with an empty library now explain what's missing and how to add it, instead of showing a blank page. If a page couldn't load, it says that instead.
- **Tests:** for the title order and the whole-library shuffle (including against the demo server), and that Songs and Tracks open in title order.

## 2.2.1: Clearer feedback on iPhone and iPad

- **Adding a song that's already in a playlist asks first.** On iPhone and iPad nothing happened: the question was only ever shown on Apple TV. It now asks whether to add it anyway (or, for several songs, just the new ones).
- **You can see that it worked.** "Added to …", "Couldn't add …" and the like now show over Now Playing too (they were hidden behind it), and favouriting and downloading say so: "Added to Favourites", "Downloading …", "Removed … from Downloads".
- **Favourite from the Lock Screen** and Control Center, for the song that's playing.
- **Next in the small player.** When the tab bar shrinks as you scroll, the player beside it now has Next as well as Play/Pause.
- **Tests:** iPhone and iPad tests for each of these, including that adding a song twice asks (using a playlist of their own, deleted afterwards).

## 2.2: Faster seeking, synced lyrics & Apple TV navigation

- **Seeking far ahead no longer waits.** At an MP3 quality, jumping far into a song that hasn't downloaded that far used to wait until the download got there (about 15 seconds on a home network). The server now starts the song again from the new position, so it carries on in a couple of seconds. The same goes for picking up a saved queue partway through a song. Needs a server that supports it (Navidrome does); others work as before. Original quality, downloads and songs already on the device were already instant.
- **Synced lyrics now show.** Lyrics that follow the song never appeared: the app misread how servers send them and fell back to plain lyrics. Synced lyrics now follow the song on Apple TV, iPhone and iPad (tap a line to jump to it), timed with any offset the lyrics carry.
- **Apple TV: Right from the sidebar goes into the page.** With the sidebar open (when the app starts, and after pressing Menu), Right went to the Now Playing button at the top, and Down from there went back to the sidebar. It now goes into the page; Up still reaches Now Playing from every page.
- **Apple TV: steadier scrubbing.** Two ways the app could quit while scrubbing are fixed.
- **iPhone and iPad: named "earsonics" on the Home Screen.** Since 2.1 it was "earsonics Dev", the name meant only for development builds.
- **Tests:** the Apple TV UI tests work with tvOS 27.2, which opens the sidebar when the app starts, and cover Right from the sidebar and Up to Now Playing from every kind of page. New tests for seeking (when to restart and where), servers that ignore the new position, and lyrics, including against the demo server.

## 2.1.1: Crash fix

- **No more crashes when playing or changing servers.** On the latest Apple TV software (tvOS 27.2), the app could quit while starting a song or switching to another server. The app's colours could only be worked out on the main thread, and the system now sometimes works them out in the background while it draws the screen. They now work out safely either way. The same fix is in the iPhone and iPad app.

## 2.1: iPhone, iPad and CarPlay

- **earsonics on iPhone and iPad**, on the same App Store listing as the Apple TV app. Music keeps playing when the phone locks or is set to silent, and opening the app doesn't stop whatever else is playing.
- **Home:** a summary card, Quick Picks (Favourites, Recently Played) and shelves for Recently Added, Recently Played, On Repeat, Playlists, Genres and Discover.
- **Library:** Favourites, Recently Played, Recently Added, Songs, Albums (sortable), Artists, Genres and Playlists (with New Playlist). Album, artist, playlist and genre pages have Play and Shuffle; long-press a song or album for Play Next, Add to Queue, Favourite, Add to Playlist and links to the album or artist.
- **The player:** on iPhone, a mini player above the tab bar with Previous (which restarts the song first), Play/Pause and Next; touch and hold it for Favourite, Add to Playlist, Download, Shuffle, Repeat, the sleep timer and Go to Album or Artist. On iPad and an unfolded iPhone Duo, a floating card in the corner instead of a bar across the screen: cover, title, favourite, add to playlist, shuffle, previous, play/pause, next, repeat and the position, collapsing to a small pill.
- **Now Playing:** tap the player for the full screen: artwork, scrubbing, shuffle and repeat, favourite and Add to Playlist beside the title, Go to Album or Artist, the AirPlay picker (AirPlay 2 speakers, HomePod, Bluetooth) and the volume slider, with lyrics (synced ones follow the song; tap a line to jump to it) and the queue. Side by side on iPad and an unfolded iPhone Duo, with the queue showing beside the controls; on short screens (a folded iPhone Duo, the smallest iPhones) the controls shrink to one strip while the queue or lyrics are open. Lock Screen and Control Center show the song with its artwork and controls.
- **Edit what's up next:** in the queue, swipe left to remove a song, swipe right to play it next, drag (or tap Edit) to reorder, or clear Up Next. The song that's playing keeps going.
- **Downloads for offline listening:** download an album or playlist from its page, or a song from its menu. Downloads carry on when you leave the app, and play without a connection (and without using data). Library › Downloads lists them, and Home points there when you're offline. Covers are saved with them. A song in two downloaded albums or playlists is stored once.
- **Mobile data:** a separate streaming quality for mobile data and Low Data Mode (MP3 320 kbps unless you choose otherwise, or Same as Wi-Fi), a download quality, and Download over mobile data (off by default, so downloads wait for Wi-Fi). Songs already cached or downloaded play from the device instead of streaming again.
- **Play becomes Pause** on a page while what it plays is playing (albums, artists, playlists, genres, Songs, Favourites and Downloads), and Resume once paused.
- **Servers:** switch, edit (the pencil) or add servers from Settings › Servers.
- **Apple TV, one look with the iPhone:** the midnight palette, now with Light and System themes (Settings › Appearance › Theme), bold section titles with a line saying what's there, and page headings with counts on Artists, Genres, Tracks, Playlists and Favourites. Focus, the floating Now Playing pill and the simple screens are unchanged.
- **Songs follow on in the background:** with the phone locked or in CarPlay, the next song now starts when one ends (it could start silently and stay on the old song).
- **Apple TV:** the app now declares background audio, so music keeps playing when you switch to another app.
- **Buy Me a Coffee** in Settings › About on iPhone and iPad. On Apple TV, the About QR code now opens the same page instead of PayPal.
- **CarPlay:** Home (Favourite Songs, Recently Played, Recently Added) and Library (Playlists, Songs, Albums, Artists, Genres, Downloads), with a header on album, playlist and genre pages (cover, full title, and Play and Shuffle side by side), the system Now Playing screen with shuffle, repeat, a favourite button and its Queue. Downloads play without signal.
- **Sleep timer:** stop at the end of the song (with the next one ready), or after 15, 30 or 45 minutes or an hour, fading out. In Now Playing's menu on iPhone and iPad, and on Apple TV's Now Playing screen.
- **Continue where you left off on another device:** after listening on your Apple TV (or iPhone, or another Subsonic app), earsonics on your other device offers to carry on with that song from the same point: when you open it, or within a minute if it's already open and paused. Uses "Sync queue with server", on by default.
- **Siri:** ask for any album, artist, song, playlist or genre on your server ("Play Blue Lines by Massive Attack in earsonics", "Play my Road Trip playlist in earsonics"), or "Play my favourites", "Play my downloads", "Shuffle my music" and "Resume" in earsonics. The music starts without opening the app, also in CarPlay. Turn it on once in Settings › Siri. The same actions are in the Shortcuts app.
- **Even volume from the first play:** the next song is fetched and measured while the current one plays, so each song starts at its level. Before, only songs played before (and cached) were evened out; first plays all used the same guess.
- **Apple TV: Play becomes Pause** on Tracks, Favourites, genre and artist pages too, while what they play is playing.
- **Apple TV Now Playing:** Queue, Lyrics, Sleep timer and Add to Playlist are now four matching buttons in one row, with the sleep timer and playlists chosen from a list.
- **Search** opens its field as soon as you choose it, with quick starts from your genres and playlists, and recent searches.
- **Settings:** servers, playback (quality, crossfade, even volume), queue, appearance (System, Dark or Light, and the highlight colour), downloads, storage and About.
- **Layouts for every screen size:** a tab bar on iPhone, and a sidebar with the library's sections on iPad. Pages lay out side by side when there's room, and it adapts as you fold or unfold an iPhone Duo or resize an iPad window.

## 1.11: Genres, even volume & easier navigation

- **Genres.** A new Genres tab in the sidebar shows every genre on your server, largest first, each with one of its album covers and its song and album counts. Each genre has Play, Shuffle (a random pick from the whole genre) and its albums. When a genre mix ends it carries on with more from the same genre, unless "When a playlist or mix ends" is set to Stop.
- **Volume is now actually even between songs.** "Normalise volume" only used Replay Gain tags, and most libraries are only partly tagged (one test library: 2.5% of songs). Untagged songs played at full volume, and tags could only turn songs down, never up. Songs are now measured on the Apple TV as they download, using the same loudness standard Replay Gain uses (EBU R128), and the measurements are remembered. Tags are still used when present. Everything plays 4 dB quieter, to leave room to turn quiet songs up, and songs not yet measured play at a typical level instead of full volume. A new "Balance volume" setting chooses song by song (best for shuffles) or by album (keeps an album's own loud and quiet moments, using album tags). Changes apply straight away, not from the next song.
- **Up reaches Now Playing from anywhere.** Pressing Up from the top of any page now reaches the Now Playing button in the corner. It used to work only from items directly below it, on the right; from Tracks' Play and Shuffle buttons it couldn't be reached at all.
- **Artists search no longer covers the top of the screen.** Its search used tvOS's inline keyboard, which was drawn across the very top of the page, under the page title and the Now Playing button. It's now a search field at the top of the list, like the Search tab's, which opens the full-screen keyboard. A search with no matches says so.
- **Select works on Home straight after launch.** Occasionally, especially just after listening to something, Select on an album right after opening the app did nothing. Home asked for focus on the first album before its shelves had replaced the loading screen, so the request was ignored and the hidden sidebar kept focus. Focus is now placed once the shelves are on screen.

## 1.10: Code health, a shared core & rating

- **Favourites stay in step everywhere.** Starring or unstarring a song, album or artist updates its heart on every screen at once (it used to update only where you pressed it, until that screen reloaded). Playlists are fetched once and shared, instead of separately by each screen that lists them.
- **Failures are no longer silent.** If starring, deleting or renaming a playlist, removing a song from a playlist, searching, or loading Favourites, a playlist or an artist's albums fails, a short message says what couldn't be done. Cancelled requests (for example, typing on in Search) don't show one.
- **Rate earsonics.** Settings → About has a "Rate earsonics" item with a QR code that opens the App Store review page on your phone (Apple TV apps can't show the usual rating prompt).
- **Tidier Settings.** Explanations are now small notes under the setting they describe, instead of sitting in their own menu-style rows. The connection status sits next to the server name instead of in a row of its own. The selected row is no longer cut off at both ends.
- **Server changes are no longer lost.** In the server editor, "Set as active server" only switched servers and dropped any changes you'd made to the details. It's now "Save and set as active": it saves your changes, switches to the server and goes back to the list. It's also offered when adding a server.
- **Accessibility:** VoiceOver labels for the icon-only buttons (play/pause, previous, next, shuffle, repeat, hearts, close), the progress bar (adjustable with up/down swipes) and the steppers in Settings, and the mini player reads out the track and any playback error.
- **Under the hood:** Swift 6 language mode with full data-race checking, `@Observable` state instead of `ObservableObject`/Combine, and everything that isn't UI (server client, player, queue, caches, sync, scrobbling, autoplay) moved into a shared Swift package, `EarsonicsCore`, which also builds for iOS ahead of the iPhone and iPad app.
- **Tests:** more unit tests for server URL checks, decoding replies from Navidrome, gonic and Airsonic, the password migration to the Keychain, the shared library store and the queue's editing helpers (130 in total), and a UI test for "Rate earsonics". The UI tests now skip, rather than fail, when another user of the public Navidrome demo changes its saved queue mid-test.

## 1.09: Remote, Now Playing, synced queue & autoplay

- **The remote's play/pause button works everywhere.** It used to work only while a song row in an album had focus; now it plays and pauses from any screen.
- **Now Playing shows the right state and artwork.** The system's Now Playing display showed "paused" while music played and had no cover; both are fixed, and a new track no longer briefly shows the previous track's elapsed time.
- **Interruptions are handled.** Playback pauses when another app or Siri takes the audio and resumes afterwards if it was playing and the system says to. Disconnecting Bluetooth headphones or an AirPlay speaker pauses instead of switching to the TV speakers mid-song.
- **Your queue is saved and restored.** The queue and position are saved as you play and come back when you open the app (Settings → Queue → On launch: restore paused, keep playing, or start empty). With "Sync queue with server" (on by default) the queue is also saved on your server, so you can carry on in another Subsonic app or on another Apple TV — and pick up here what you started there. Each server keeps its own queue.
- **Autoplay when a queue ends.** Choose what happens after an album and after a playlist or mix: stop, similar songs, more from the same artist, similar artists, same genre, or random. Defaults: albums stop, playlists and mixes continue with similar songs. If a source has nothing (similar songs need your server to have Last.fm or similar set up), it falls back to similar songs, then the same artist, then random. Songs added this way are marked "Autoplay" in the queue, and your own queued songs always play before them.
- **Scrobbling follows the usual rules.** Your server now shows what's playing as soon as it starts, and a play is only counted after half the track or four minutes of actual listening — skipping a song after a few seconds no longer counts it. The last song of a queue and each Repeat One loop now count too.
- **Replaying cached songs works again.** Since 1.06, songs cached at Original quality (the default) were saved without a file extension, so replaying them from the cache failed — playback stopped (1.06–1.07) or skipped the song (1.08). Cached songs now keep their format's extension, and the old unplayable files are cleared out automatically.
- **Queue fixes:** turning shuffle on no longer removes other copies of the playing song from the queue; turning it off returns to the right copy of a duplicated song; an album's "Play next" queues the whole album after the current song (it used to queue only the first track next and the rest at the end); an album's Shuffle now turns shuffle on, so switching it off returns to album order.
- **Smaller fixes:** Next and Previous work during a crossfade (they were ignored for the whole fade); "Disable screen saver while playing" applies immediately; server passwords are updated in the Keychain in place rather than deleted and re-added.
- **Tests:** unit tests (Swift Testing) for the queue, scrobbling, queue saving/restoring, autoplay, interruptions and the Keychain, plus UI tests for the remote's play/pause button, scrobbling and queue restore against the Navidrome demo.

## 1.08: Navigation, playback & reliability fixes

- **The remote works straight after launch.** tvOS was parking focus on the hidden sidebar for the first ~8 seconds, so Select seemed to do nothing and Menu exited the app. Home now takes focus as soon as its first shelf appears. Also fixed a brief "Couldn't load your library" flash on every launch.
- **Faster, steadier loading.** Cover art now downloads four at a time instead of all at once. Servers resize artwork on request, and a full burst was slowing every other request to 6–11 seconds; this stalled "Keep spinning" and occasionally left Favourites stuck on its loading spinner. API calls now stay well under a second while artwork loads, and the artwork itself arrives sooner.
- **Switching tabs from an opened page now works everywhere.** Opening an album, artist or the server editor from Favourites, Artists, Search or Settings and then choosing another tab in the sidebar used to leave the page on screen (the new tab only appeared after pressing Menu). Pages now open through each tab's navigation path, as Home and Playlists already did.
- **No more dead ends.** Empty and loading screens always have something to focus, so Menu reaches the sidebar instead of exiting the app; Menu on the now-playing pill returns to the page; the no-server screen has an "Open Settings" button.
- **Lyrics and Queue are navigable.** Lyrics scroll line by line with the remote, synced lyrics follow the song (select a line to jump to it), and Menu steps back from Lyrics/Queue to the player. Fixed a layout bug that pushed their headers off the top of the screen.
- **Duplicate warning when adding to a playlist**, with "add new only" / "add all" choices, plus a confirmation banner for every add.
- **Library fixes:** multi-disc albums show "Disc N" headers; an artist's "Play all" plays album by album in disc/track order (it used to interleave albums from the same year); "Play" in a Home album's menu now fetches the tracks (it stopped playback, and crashed with shuffle on); Playlists has a working "New playlist" button; Rename shows the playlist's current name; Tracks and Artists explain when loading failed; switching servers reloads every tab.
- **Playback fixes:** Repeat One with crossfade, gaps between tracks at 0s crossfade, queue edits (play next, remove, reorder, clear) keeping the right track playing, server switches stopping the old server's queue, and failed tracks being skipped with a message instead of stalling silently.
- **Caching fixes:** music and artwork caches are now per server (servers sharing ids no longer get each other's songs or covers), error responses are never cached as audio, and the artwork cache is capped at 500 MB.
- **Security:** server URLs are validated, with warnings for unencrypted connections; auth tokens are no longer written to logs; clearer messages for common server errors.
- **UI tests** (`earsonicsUITests`) drive the Siri Remote against the public Navidrome demo to check tab switching from every opened page.

## 1.07: Clearer Home errors & rebuilt server editor

- When the library can't be loaded — for example the active server is unreachable or returns an error — Home now shows a clear "Couldn't load your library" message that names the active server, along with a Retry button and a reminder to check the server (or switch servers) in Settings, instead of a silent blank screen.
- Rebuilt the Add/Edit server screen. It's now a single screen (no separate detail step), with clean full-width fields instead of a grouped form — fixing the "field inside a field" look — and Save and Delete return you to the servers list. This also removes the grouped-form text-field machinery implicated in a freeze when opening the server editor on tvOS, and cuts the navigation depth to reach it.

## 1.06: Offline caching, selectable quality & connection reliability

- **Cache played songs for offline replay.** Tracks now download to disk as they stream and are served from cache on replay, with a configurable size cap (1–10 GB, LRU eviction) and a Clear cache action in Settings. A track is only cached once it's played all the way through — skipped or interrupted plays are never partially cached.
- **Selectable stream quality.** Choose Original (lossless), MP3 320 kbps, or MP3 192 kbps from Settings — the same setting drives both live playback and what gets cached, so a replayed track always matches its first play.
- **Passwords moved to the Keychain.** Server passwords are no longer stored in plain text in UserDefaults; existing servers are migrated automatically on first launch.
- **Fixed intermittent failures to load an album's tracks or cover art**, especially noticeable after the app had been idle for a while. Network requests now hedge against dead pooled connections — a slow or stalled request is raced against a fresh one rather than just timed out, so first-open failures that used to require backing out and reopening now resolve on their own, typically within a few seconds. A "Couldn't load tracks" screen with a Retry button now covers the rare case where the server is genuinely unreachable, instead of an empty screen.
- Servers screen restyled to match the rest of the app (card rows instead of a plain list).
- Home screen loads faster: the artist list (which can be slow on large libraries) is no longer fetched as part of Home, and playlists are now fetched once and shared across shelves instead of once per shelf.

## 1.05: Home text polish

- Fixed clipped album/track text on the Home screen — descenders (e.g. the "g"/"y" in titles) were being cut off by fixed-height frames.
- Home cards now use the same focus-driven marquee scrolling for titles that don't fit.

## 1.04: Layout overhaul, theming & playback fixes

- New layout architecture: the now-playing mini-player is now a system safe-area inset, so content shifts smoothly when playback starts/stops instead of jumping. Centralized spacing (AppLayout) for consistent padding across every screen.
- Custom highlight colour: new Appearance setting lets you pick an accent (orange, red, pink, purple, blue, teal, green, yellow) that drives focus outlines, the now-playing glow, and play/pause indicators.
- Accent focus rings: cards and rows draw a consistent accent outline + soft glow when focused (no more system magnification jitter).
- Marquee text: long titles/artist names scroll while focused instead of just truncating.
- Richer Home screen shelves: Just arrived, Keep spinning, Recently played, Discover.
- Playback fixes: fixed artist→album navigation, fixed a double-skip when a track ended, and moved audio-session setup off the main thread for smoother UI.

## 1.03: Navigation & structure

- Reworked the tab bar to text-only items (dropped icons), with a dedicated magnifying-glass Search tab.
- Flattened navigation so albums/artists push cleanly instead of nesting.
- Reordered Album detail so the action buttons (Play/Shuffle/Star) sit above the artwork.
- Shuffle now scoped to the current list rather than the whole library.
- Song rows made self-contained, and lazy-fetching of album/track detail so lists load faster.
- Hid track numbers in list views outside of an album context.
