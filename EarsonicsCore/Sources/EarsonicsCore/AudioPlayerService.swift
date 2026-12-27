// EarsonicsCore/AudioPlayerService.swift
import AVFoundation
import MediaPlayer
import Combine
import Foundation
import os

// MARK: - Playback Transition State
public enum PlaybackTransitionState: Sendable {
    case idle
    case prewarming
    case crossfading
}

// MARK: - Audio Player Service
@MainActor
@Observable
public final class AudioPlayerService: NSObject {
    public static let shared = AudioPlayerService()

    private static let log = Logger(subsystem: "com.wonderworks.earsonics", category: "player")

    @ObservationIgnored private var deckA: AVPlayer
    @ObservationIgnored private var deckB: AVPlayer
    @ObservationIgnored private var activeDeck: AVPlayer

    /// The deck that isn't playing the current track — where the next track is
    /// prewarmed and faded in from.
    private var standbyDeck: AVPlayer { activeDeck === deckA ? deckB : deckA }

    // Observers and Timers
    @ObservationIgnored private var timeObserverA: Any?
    @ObservationIgnored private var timeObserverB: Any?
    /// Drives a crossfade. A task rather than a CADisplayLink: display links
    /// stop while the app is in the background (a locked phone, CarPlay), and
    /// the next song then started at volume 0 and the queue never moved on.
    @ObservationIgnored private var fadeTask: Task<Void, Never>?
    @ObservationIgnored private var notificationTokens: [NSObjectProtocol] = []

    /// One status observer per deck, replaced whenever that deck's item changes,
    /// so observers never outlive (or retain) the items they watch.
    @ObservationIgnored private var itemStatusObservers: [ObjectIdentifier: AnyCancellable] = [:]

    // Transition State
    @ObservationIgnored private var transitionState: PlaybackTransitionState = .idle
    @ObservationIgnored private var fadeStartTime: CFTimeInterval = 0
    @ObservationIgnored private var fadeStartDuration: Double = 0
    @ObservationIgnored private var hasUpdatedMetadataDuringFade = false

    /// Queue entry loaded on the standby deck while prewarming. A queue edit
    /// that changes which entry comes next invalidates the prewarm.
    @ObservationIgnored private var prewarmedEntryID: UUID?
    /// The entry whose next song was last prepared (see `prepareNextSongIfDue`).
    @ObservationIgnored private var lookAheadEntryID: UUID?

    // Telemetry for startup latency
    @ObservationIgnored private var lastStreamRequestTime: CFTimeInterval = 0
    @ObservationIgnored private var recentStartupLatencies: [Double] = []

    /// Tracks in a row that failed to play. Auto-skipping stops at
    /// `maxConsecutiveFailures` so an unreachable server can't race through
    /// the whole queue.
    @ObservationIgnored private var consecutiveFailures = 0
    private static let maxConsecutiveFailures = 3

    // Settings mapping
    /// Set in Settings; read live.
    private var appCrossfadeDuration: Double { UserDefaults.standard.double(forKey: PlaybackPreferences.crossfadeKey) }
    public var normalizeVolume: Bool = UserDefaults.standard.object(forKey: "normalizeVolume") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(normalizeVolume, forKey: "normalizeVolume")
            refreshVolume()
        }
    }
    /// Eases the playing song to a new level when it's measured early on.
    @ObservationIgnored private var volumeRamp: Task<Void, Never>?

    // Transition State additions
    @ObservationIgnored private var fadeOutVolume: Float = 1.0
    @ObservationIgnored private var fadeInVolume: Float = 1.0

    @ObservationIgnored private var cancellables = Set<AnyCancellable>()

    /// Play order, position, shuffle and repeat. All queue rules live in
    /// `PlayQueue`; this class turns its changes into player actions.
    public private(set) var playQueue = PlayQueue() {
        didSet { scheduleQueueSave() }
    }
    public var isPlaying: Bool = false
    public var currentTime: Double = 0
    public var duration: Double = 0
    public var isBuffering: Bool = false

    public var queue: [Song] { playQueue.songs }
    public var currentIndex: Int { playQueue.currentIndex }
    public var isShuffled: Bool { playQueue.isShuffled }
    public var repeatMode: RepeatMode { playQueue.repeatMode }

    /// User-facing message when a track couldn't be played; cleared when the
    /// next track starts.
    public var playbackError: String?

    public var server: Server? {
        didSet {
            // Queue entries are song ids from the previous server's library —
            // meaningless (or a different song) on another server. Edits to the
            // same server (name, credentials) leave playback alone; new player
            // items pick up the updated details automatically.
            guard oldValue?.id != server?.id else { return }
            // Keep the old server's queue (and position) for when it's
            // switched back to — unless it was deleted — then empty the queue
            // without saving the empty queue over the new server's.
            if let old = oldValue, ServerStore.shared.servers.contains(where: { $0.id == old.id }) {
                saveQueue(to: old)
            }
            suppressQueueSaves = true
            clearQueue()
            suppressQueueSaves = false
            // Learn whether it can start a stream partway (see
            // `StreamRestart`) before the first seek or restored position.
            if let server { Task { _ = await SubsonicClient.shared.openSubsonicExtensions(server: server) } }
        }
    }

    public var currentSong: Song? { playQueue.currentSong }

    // Caching: one resource-loader delegate per streaming player item. The
    // resource loader holds its delegate weakly, so we keep a strong reference
    // here keyed by item and release it (cancelling its download) when the item
    // is replaced. Items played straight from the cache file have no delegate.
    @ObservationIgnored private var loaderDelegates: [ObjectIdentifier: CachingResourceLoaderDelegate] = [:]
    private static let cacheScheme = "earsonicscache"

    /// How a streamed player item was requested: its quality, and how many
    /// seconds into the song it starts (non-zero for a stream restarted at a
    /// new position; see `StreamRestart`). Keyed by item, like
    /// `loaderDelegates`; items playing a file on the device have none.
    private struct StreamedItem {
        let quality: StreamQuality
        let offset: Int
    }
    @ObservationIgnored private var streamedItems: [ObjectIdentifier: StreamedItem] = [:]
    /// Songs (by server, song and quality) whose server ignored `timeOffset`
    /// this session: they're seeked in whole streams, as before restarts.
    @ObservationIgnored private var offsetsIgnored: Set<String> = []

    private static func offsetKey(songId: String, serverID: UUID, quality: StreamQuality) -> String {
        "\(serverID.uuidString)/\(songId)/\(quality.cacheTag)"
    }

    public override init() {
        self.deckA = AVPlayer()
        self.deckB = AVPlayer()
        self.activeDeck = self.deckA

        super.init()

        deckA.automaticallyWaitsToMinimizeStalling = true
        deckB.automaticallyWaitsToMinimizeStalling = true
        activeDeck.volume = 1.0

        configureAudioSession()
        Task { await AudioCache.shared.removeUnplayableFiles() }
        setupPlayer(deck: deckA, isDeckA: true)
        setupPlayer(deck: deckB, isDeckA: false)
        setupItemNotifications()
        setupAudioSessionObservers()
        setupRemoteCommandCenter()
        LoudnessStore.shared.onMeasured = { [weak self] songId, serverID in
            self?.loudnessMeasured(songId: songId, serverID: serverID)
        }
    }

    isolated deinit {
        fadeTask?.cancel()
    }

    // MARK: - Audio Session
    private func configureAudioSession() {
        #if os(tvOS)
        // Session activation can block, so keep it off the main thread.
        // Playback starts on user action long after launch, so the async
        // activation always completes in time.
        Task.detached(priority: .userInitiated) {
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .default, options: [])
                try session.setActive(true)
            } catch {
                print("Audio session error: \(error)")
            }
        }
        #elseif os(iOS)
        // iPhone/iPad: a long-form music player, so audio keeps playing when
        // the phone locks or is set to silent, and AirPlay 2 treats it as
        // music. Only the category is set here: activating the session at
        // launch would stop whatever else is playing just by opening the
        // app. AVPlayer activates it when playback starts.
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        } catch {
            print("Audio session error: \(error)")
        }
        #endif
    }

    // MARK: - Player setup
    private func setupPlayer(deck: AVPlayer, isDeckA: Bool) {
        deck.publisher(for: \.timeControlStatus)
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                guard let self = self, self.activeDeck === deck else { return }
                let wasPlaying = self.isPlaying
                self.isPlaying = (status == .playing)
                self.isBuffering = (status == .waitingToPlayAtSpecifiedRate)
                // Publish the new rate: `play()`/`pause()` update Now Playing
                // before the deck actually changes state, so on its own the
                // system would keep showing the old one (e.g. "paused").
                if wasPlaying != self.isPlaying { self.updateNowPlaying() }
            }
            .store(in: &cancellables)

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        let observer = deck.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            // The item this time belongs to (see `handleTimeTick`).
            let itemID = deck.currentItem.map(ObjectIdentifier.init)
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.handleTimeTick(for: deck, item: itemID, itemTime: time.seconds)
            }
        }

        if isDeckA {
            timeObserverA = observer
        } else {
            timeObserverB = observer
        }
    }

    // MARK: - Item notifications
    // Registered once (not per deck) so each notification is delivered a single
    // time — otherwise a natural track end would double-skip and double-scrobble.
    // Delivered on the main queue, so handlers run on the main actor.
    private func setupItemNotifications() {
        let center = NotificationCenter.default
        notificationTokens.append(center.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main
        ) { [weak self] note in
            guard let item = note.object as? AVPlayerItem else { return }
            MainActor.assumeIsolated { self?.handleItemDidFinish(item) }
        })
        notificationTokens.append(center.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: nil, queue: .main
        ) { [weak self] note in
            guard let item = note.object as? AVPlayerItem else { return }
            let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            MainActor.assumeIsolated {
                guard let self, item === self.activeDeck.currentItem else { return }
                self.handleActiveItemFailure(error)
            }
        })
    }

    // MARK: - Audio session interruptions and route changes
    /// What an audio-session notification means for playback.
    public nonisolated enum InterruptionEvent: Equatable, Sendable {
        case began
        case ended(shouldResume: Bool)
    }

    /// True between an interruption starting while music was playing and the
    /// system saying whether to resume.
    public private(set) var resumesAfterInterruption = false

    /// Whether the user wants music playing — set by play/pause and track
    /// loads, and unaffected by the system pausing the player during an
    /// interruption (which `isPlaying` would reflect).
    public private(set) var intendsToPlay = false {
        didSet {
            guard intendsToPlay != oldValue else { return }
            playingSince = intendsToPlay ? .now : nil
            // So other devices know it's playing (see `QueueSaveNote`).
            // Pausing saves for itself.
            if intendsToPlay { scheduleQueueSave() }
        }
    }

    #if os(macOS)
    /// The Mac has no audio session: other apps' sound mixes with the music,
    /// so nothing interrupts it.
    private func setupAudioSessionObservers() {}
    #else
    private func setupAudioSessionObservers() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()

        if #available(iOS 27.0, tvOS 27.0, *) {
            // iOS/tvOS 27 model interruptions as deactivation + a resumption
            // recommendation, which can't get stuck if an "ended" signal never
            // arrives. Both are posted on the main queue.
            notificationTokens.append(center.addObserver(
                forName: AVAudioSession.didBecomeInactiveNotification, object: session, queue: .main
            ) { [weak self] note in
                guard let context = note.userInfo?[AVAudioSession.deactivationContextKey]
                        as? AVAudioSession.DeactivationContext,
                      context.source == .system else { return }
                MainActor.assumeIsolated { self?.handleInterruption(.began) }
            })
            notificationTokens.append(center.addObserver(
                forName: AVAudioSession.resumptionRecommendationNotification, object: session, queue: .main
            ) { [weak self] note in
                guard let context = note.userInfo?[AVAudioSession.resumptionContextKey]
                        as? AVAudioSession.ResumptionContext else { return }
                let shouldResume = context.recommendation == .shouldResume
                MainActor.assumeIsolated { self?.handleInterruption(.ended(shouldResume: shouldResume)) }
            })
        } else {
            notificationTokens.append(center.addObserver(
                forName: AVAudioSession.interruptionNotification, object: session, queue: .main
            ) { [weak self] note in
                guard let event = Self.interruptionEvent(fromLegacy: note.userInfo) else { return }
                MainActor.assumeIsolated { self?.handleInterruption(event) }
            })
        }

        // An output that disappears (Bluetooth headphones, an AirPlay speaker)
        // pauses rather than switching to the TV speakers mid-song.
        notificationTokens.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: session, queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard raw.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:)) == .oldDeviceUnavailable else { return }
            MainActor.assumeIsolated { self?.pause() }
        })
    }

    /// Reads the pre-tvOS 27 interruption notification. Returns nil for
    /// anything it doesn't recognise.
    public nonisolated static func interruptionEvent(fromLegacy userInfo: [AnyHashable: Any]?) -> InterruptionEvent? {
        guard let raw = userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return nil }
        switch type {
        case .began:
            return .began
        case .ended:
            let options = AVAudioSession.InterruptionOptions(
                rawValue: userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            return .ended(shouldResume: options.contains(.shouldResume))
        @unknown default:
            return nil
        }
    }
    #endif

    /// AVPlayer pauses itself when an interruption begins; this decides
    /// whether to resume when it ends: only if music was playing beforehand
    /// and the system recommends it.
    public func handleInterruption(_ event: InterruptionEvent) {
        switch event {
        case .began:
            resumesAfterInterruption = intendsToPlay
            // Both decks were paused mid-fade; finish the fade so a single
            // deck is left to resume.
            if transitionState == .crossfading { settleTransition() }
        case .ended(let shouldResume):
            let resume = resumesAfterInterruption && shouldResume
            resumesAfterInterruption = false
            guard resume else {
                intendsToPlay = false
                updateNowPlaying()
                return
            }
            // Reactivate the session (which can block) off the main thread,
            // then resume.
            Task.detached(priority: .userInitiated) { [weak self] in
                #if !os(macOS)
                try? AVAudioSession.sharedInstance().setActive(true)
                #endif
                await self?.play()
            }
        }
    }

    // MARK: - Remote Command Center
    private func setupRemoteCommandCenter() {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.addTarget { [weak self] _ in self?.play(); return .success }
        cc.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        // The Siri Remote's play/pause button (and other remotes, headphones)
        // send this toggle rather than separate play and pause commands.
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in self?.togglePlayPause(); return .success }
        cc.nextTrackCommand.addTarget { [weak self] _ in self?.skipNext(); return .success }
        cc.previousTrackCommand.addTarget { [weak self] _ in self?.skipPrevious(); return .success }
        cc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            // Guard against seeking during fade (it's handled in seek method, but adding here as safety)
            self?.seek(to: e.positionTime)
            return .success
        }
        // Shuffle and repeat buttons on CarPlay's Now Playing screen (and
        // other system controls) send these.
        cc.changeShuffleModeCommand.addTarget { [weak self] event in
            guard let self, let e = event as? MPChangeShuffleModeCommandEvent else { return .commandFailed }
            if (e.shuffleType != .off) != self.isShuffled { self.toggleShuffle() }
            return .success
        }
        cc.changeRepeatModeCommand.addTarget { [weak self] event in
            guard let self, let e = event as? MPChangeRepeatModeCommandEvent else { return .commandFailed }
            let wanted: RepeatMode = switch e.repeatType {
            case .one: .one
            case .all: .all
            default: .off
            }
            // off → all → one → off: at most two steps to any mode.
            for _ in 0..<RepeatMode.allCases.count where self.repeatMode != wanted { self.cycleRepeat() }
            return .success
        }
        #if os(iOS)
        // Favourite on the Lock Screen and in Control Center. (On Apple TV
        // the focused heart on Now Playing does this.)
        cc.likeCommand.addTarget { [weak self] _ in
            guard let song = self?.currentSong else { return .noActionableNowPlayingItem }
            let starred = LibraryStore.shared.isStarred(.song, id: song.id, fetched: song.starred)
            Task { await LibraryStore.shared.toggleStar(.song, id: song.id, isStarred: starred) }
            return .success
        }
        #endif
        updateRemoteModes()
    }

    /// Shows the current shuffle and repeat modes on system controls, and
    /// (iPhone/iPad) whether the song is a favourite. `LibraryStore` calls
    /// this when a song's favourite changes anywhere in the app.
    func updateRemoteModes() {
        let cc = MPRemoteCommandCenter.shared()
        #if os(iOS)
        let favourite = currentSong.map { LibraryStore.shared.isStarred(.song, id: $0.id, fetched: $0.starred) } ?? false
        cc.likeCommand.isEnabled = currentSong != nil
        cc.likeCommand.isActive = favourite
        cc.likeCommand.localizedTitle = favourite ? "Remove from Favourites" : "Add to Favourites"
        cc.likeCommand.localizedShortTitle = "Favourite"
        #endif
        cc.changeShuffleModeCommand.currentShuffleType = isShuffled ? .items : .off
        cc.changeRepeatModeCommand.currentRepeatType = switch repeatMode {
        case .off: .off
        case .one: .one
        case .all: .all
        }
    }

    // MARK: - Load songs
    /// Replaces the queue and starts playing. `shuffle: nil` keeps the current
    /// shuffle setting. An empty list is ignored, so whatever is playing keeps
    /// playing.
    public func load(songs: [Song], startIndex: Int = 0, shuffle: Bool? = nil, context: PlayContext = .mix) {
        guard playQueue.load(songs, startIndex: startIndex, shuffle: shuffle, context: context) else { return }
        cancelAutoplay()
        consecutiveFailures = 0
        rebuildPlayerItems()
    }

    /// Plays the song's radio (see `Radio`): the song now, then songs like
    /// it, carrying on with more like them.
    public func startRadio(from song: Song) async {
        guard let srv = server else { return }
        let songs = await Radio.songs(startingWith: song, server: srv)
        load(songs: songs, startIndex: 0, context: .radio(songID: song.id))
        Messages.shared.showConfirmation("Radio from “\(song.title)”")
    }

    // MARK: - Volume normalisation
    /// The song's volume: its Replay Gain tags, else its on-device
    /// measurement, else a safe guess (see `VolumeNormalisation`). The old
    /// version could only turn songs down, so quiet songs stayed quiet, and
    /// untagged songs (most of a typical library) played at full volume.
    private func getTargetVolume(for song: Song?) -> Float {
        guard normalizeVolume, let song else { return Float(outputVolume) }
        let measured = server.flatMap { LoudnessStore.shared.measurement(songId: song.id, serverID: $0.id) }
        let gain = VolumeNormalisation.gain(for: song, mode: .current, measured: measured)
        return VolumeNormalisation.volume(forGain: gain.dB) * Float(outputVolume)
    }

    /// The app's own volume, 0 to 1 (the Mac app's slider; the other devices
    /// only have the system's). Every song's level is scaled by it.
    public var outputVolume: Double = (UserDefaults.standard.object(forKey: "playerVolume") == nil
        ? 1 : min(max(UserDefaults.standard.double(forKey: "playerVolume"), 0), 1)) {
        didSet {
            guard outputVolume != oldValue else { return }
            UserDefaults.standard.set(outputVolume, forKey: "playerVolume")
            if outputVolume == 0 { volumeBeforeMute = oldValue }
            if transitionState == .crossfading {
                // The fade's next step uses these. Halfway through it, the
                // queue has already moved on to the incoming song.
                let hasMoved = hasUpdatedMetadataDuringFade
                let previous = playQueue.previousIndex.map { playQueue.entries[$0].song }
                fadeOutVolume = getTargetVolume(for: hasMoved ? previous : currentSong)
                fadeInVolume = getTargetVolume(for: hasMoved ? currentSong : playQueue.next?.song)
            } else {
                volumeRamp?.cancel()
                activeDeck.volume = getTargetVolume(for: currentSong)
            }
        }
    }

    /// What to go back to after muting.
    @ObservationIgnored private var volumeBeforeMute = 1.0

    /// Silences the app, or puts its volume back.
    public func toggleMute() {
        // Slid down to nothing rather than muted: back to something that can
        // be heard.
        outputVolume = outputVolume > 0 ? 0 : volumeBeforeMute < 0.05 ? 0.3 : volumeBeforeMute
    }

    /// The player that's sounding now, for the Mac's AirPlay picker, which
    /// routes one player. It changes from song to song.
    public var playingDeck: AVPlayer { activeDeck }

    /// Applies the current normalisation settings to the playing song now,
    /// rather than from the next song (Settings calls this on a change).
    public func refreshVolume() {
        guard transitionState != .crossfading else { return }
        rampVolume(to: getTargetVolume(for: currentSong), over: 0.5)
    }

    /// A song was just measured. If it's the one playing and it started
    /// moments ago, ease it to its level; later in the song a change would be
    /// noticeable, so the level waits for the next play.
    private func loudnessMeasured(songId: String, serverID: UUID) {
        guard normalizeVolume, transitionState != .crossfading, currentSong?.id == songId,
              server?.id == serverID, currentTime < 30 else { return }
        rampVolume(to: getTargetVolume(for: currentSong), over: 1.5)
    }

    private func rampVolume(to target: Float, over seconds: Double) {
        volumeRamp?.cancel()
        let deck = activeDeck
        let start = deck.volume
        guard abs(start - target) > 0.001 else { return }
        volumeRamp = Task { [weak self] in
            let steps = max(Int(seconds / 0.05), 1)
            for step in 1...steps {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, let self, self.transitionState != .crossfading,
                      self.activeDeck === deck else { return }
                deck.volume = start + (target - start) * Float(step) / Float(steps)
            }
        }
    }

    // MARK: - Player item construction / teardown

    /// Builds a player item for a song, honouring the streaming/cache quality
    /// setting. Plays from the cache file on a hit; otherwise streams through the
    /// caching resource loader (unless caching is disabled).
    ///
    /// `startingAt` asks for a stream that starts that many seconds into the
    /// song (see `StreamRestart`). Only a transcoded stream from a server that
    /// supports it can, so `startOffset(of:)` says where the item really starts.
    private func makePlayerItem(for song: Song, server srv: Server, startingAt requestedOffset: Int = 0) -> AVPlayerItem? {
        // A downloaded copy plays first: it works offline and costs no data.
        if let downloaded = DownloadStore.shared.localFile(songId: song.id, serverID: srv.id) {
            LoudnessStore.shared.measureIfNeeded(fileURL: downloaded, songId: song.id, serverID: srv.id,
                                                 urgent: song.id == currentSong?.id)
            return AVPlayerItem(url: downloaded)
        }
        // On mobile data or in Low Data Mode, the mobile-data quality.
        let quality = StreamQuality.forStreaming
        let cachingEnabled = UserDefaults.standard.object(forKey: "audioCacheEnabled") as? Bool ?? true
        // Only a conversion can start partway: originals (which support
        // ranges anyway) and files sent as they are ignore `timeOffset`. Only
        // through the caching loader, which checks the server's reply.
        let canStartPartway = requestedOffset > 0 && cachingEnabled
            && StreamRestart.serverConverts(suffix: song.suffix, bitRate: song.bitRate, quality: quality)
            && !offsetsIgnored.contains(Self.offsetKey(songId: song.id, serverID: srv.id, quality: quality))
            && supportsStreamRestart(on: srv)
        let offset = canStartPartway ? requestedOffset : 0
        guard let streamURL = SubsonicClient.shared.streamURL(songId: song.id, quality: quality, timeOffset: offset,
                                                              server: srv) else {
            return nil
        }
        func streamed(_ item: AVPlayerItem) -> AVPlayerItem {
            streamedItems[ObjectIdentifier(item)] = StreamedItem(quality: quality, offset: offset)
            return item
        }
        // Learn the server's extensions with the first stream, for later seeks.
        if !quality.knownLength { _ = supportsStreamRestart(on: srv) }
        guard cachingEnabled else { return streamed(AVPlayerItem(url: streamURL)) }

        // Any cached copy is free to play, so on mobile data a copy cached
        // at the Wi-Fi quality beats streaming again.
        for cacheQuality in quality == StreamQuality.current ? [quality] : [quality, StreamQuality.current] {
            let cacheExt = AudioCache.fileExtension(quality: cacheQuality, songSuffix: song.suffix, contentType: song.contentType)
            if let cached = AudioCache.cachedFileURL(for: song.id, serverID: srv.id, quality: cacheQuality, fileExtension: cacheExt) {
                // Songs cached before measuring existed, or measured since.
                LoudnessStore.shared.measureIfNeeded(fileURL: cached, songId: song.id, serverID: srv.id,
                                                     urgent: song.id == currentSong?.id)
                return AVPlayerItem(url: cached)
            }
        }

        // Swap the scheme to a custom one so AVFoundation routes byte requests
        // through our resource-loader delegate.
        guard var comps = URLComponents(url: streamURL, resolvingAgainstBaseURL: false) else {
            return streamed(AVPlayerItem(url: streamURL))
        }
        comps.scheme = Self.cacheScheme
        guard let customURL = comps.url else { return streamed(AVPlayerItem(url: streamURL)) }

        let delegate = CachingResourceLoaderDelegate(
            realURL: streamURL, songId: song.id, serverID: srv.id, quality: quality, timeOffset: offset,
            contentType: song.contentType, suffix: song.suffix,
            size: song.size.map(Int64.init))
        let asset = AVURLAsset(url: customURL)
        asset.resourceLoader.setDelegate(delegate, queue: delegate.loaderQueue)
        let item = AVPlayerItem(asset: asset)
        loaderDelegates[ObjectIdentifier(item)] = delegate
        return streamed(item)
    }

    /// Whether `srv` can start a transcode partway through a song (see
    /// `StreamRestart`). Unknown until its extensions have been fetched; until
    /// then this asks for them and says no, so they're known for next time.
    private func supportsStreamRestart(on srv: Server) -> Bool {
        if let extensions = SubsonicClient.shared.knownOpenSubsonicExtensions(server: srv) {
            return extensions.contains(StreamRestart.extensionName)
        }
        Task { _ = await SubsonicClient.shared.openSubsonicExtensions(server: srv) }
        return false
    }

    /// Seconds into the song at which `item` starts: 0 except for a stream
    /// restarted at a new position. The item's own clock starts at 0 there.
    private func startOffset(of item: AVPlayerItem?) -> Double {
        item.flatMap { streamedItems[ObjectIdentifier($0)] }.map { Double($0.offset) } ?? 0
    }

    /// The length of the song `item` plays, in seconds: the item's own
    /// length plus where it starts. Nil until the item knows its length.
    private func songDuration(of item: AVPlayerItem?) -> Double? {
        guard let item, item.duration.isNumeric, item.duration.seconds > 0 else { return nil }
        return item.duration.seconds + startOffset(of: item)
    }

    /// The parts of the song `item` can play without waiting for more of its
    /// download, in seconds into the song: what the player has buffered, and
    /// everything the caching download has fetched, which is usually further.
    /// Also the stream's start, even before anything has arrived: that's
    /// what arrives first, so a seek just past it is never worth a restart.
    private func playableRanges(of item: AVPlayerItem) -> [ClosedRange<Double>] {
        let start = startOffset(of: item)
        var ranges = [start...start]
        ranges += item.loadedTimeRanges.compactMap { value -> ClosedRange<Double>? in
            let range = value.timeRangeValue
            let lower = range.start.seconds, upper = range.end.seconds
            guard lower.isFinite, upper.isFinite, lower <= upper else { return nil }
            return (start + lower)...(start + upper)
        }
        if let fraction = loaderDelegates[ObjectIdentifier(item)]?.downloadedFraction,
           item.duration.isNumeric, item.duration.seconds > 0 {
            ranges.append(start...(start + fraction * item.duration.seconds))
        }
        return ranges
    }

    /// Replaces the current item on a deck, tearing down the outgoing item's
    /// resource-loader delegate (if any) so its download is cancelled, and
    /// moving the deck's status observer onto the new item.
    private func setItem(_ item: AVPlayerItem?, on deck: AVPlayer) {
        if let old = deck.currentItem {
            loaderDelegates.removeValue(forKey: ObjectIdentifier(old))?.invalidate()
            streamedItems.removeValue(forKey: ObjectIdentifier(old))
        }
        itemStatusObservers[ObjectIdentifier(deck)] = item.map { observeStatus(of: $0, on: deck) }
        deck.replaceCurrentItem(with: item)
    }

    /// Watches an item's load status: records prewarm latency, and routes a
    /// failure on the active deck to `handleActiveItemFailure`. A failure on the
    /// standby deck is picked up when it becomes active (see `completeCrossfade`).
    private func observeStatus(of item: AVPlayerItem, on deck: AVPlayer) -> AnyCancellable {
        item.publisher(for: \.status)
            .receive(on: RunLoop.main)
            .sink { [weak self, weak item] status in
                guard let self, let item, deck.currentItem === item else { return }
                switch status {
                case .readyToPlay:
                    if deck === self.activeDeck {
                        self.consecutiveFailures = 0
                        self.applyPendingSeek(for: item)
                    } else if self.transitionState == .prewarming {
                        let latency = CACurrentMediaTime() - self.lastStreamRequestTime
                        self.recentStartupLatencies.append(latency)
                        if self.recentStartupLatencies.count > 5 { self.recentStartupLatencies.removeFirst() }
                    }
                case .failed:
                    if deck === self.activeDeck, !self.streamWholeSongIfOffsetIgnored(item) {
                        self.handleActiveItemFailure(item.error)
                    }
                default:
                    break
                }
            }
    }

    // MARK: - Rebuild: sets up current track on active deck
    /// `playing: false` loads the track and leaves it paused.
    public func rebuildPlayerItems(playing: Bool = true) {
        guard let srv = server else { return }

        resetTransition()

        // Stop both decks
        deckA.pause()
        setItem(nil, on: deckA)
        deckB.pause()
        setItem(nil, on: deckB)

        activeDeck = deckA
        volumeRamp?.cancel()
        activeDeck.volume = getTargetVolume(for: currentSong)
        playbackError = nil
        // Until the new item's first time tick, show the new track's start
        // rather than the previous track's position.
        currentTime = 0
        duration = currentSong?.duration.map(Double.init) ?? 0

        // A restored queue resumes where it left off, but only for the slot
        // it was saved on; any other track starts from the top.
        let startPosition = pendingStart.flatMap { $0.entryID == playQueue.current?.id ? $0.position : nil } ?? 0
        pendingStart = nil
        pendingSeek = nil

        // Far into an uncached transcode, a stream that starts there (see
        // `StreamRestart`): seeking in a whole one would wait for its download.
        let offset = StreamRestart.offset(forPosition: startPosition, duration: duration)
        guard let currentSong = playQueue.currentSong,
              let item = makePlayerItem(for: currentSong, server: srv, startingAt: offset) else { return }

        setItem(item, on: activeDeck)
        intendsToPlay = playing
        currentTime = startPosition
        if startPosition > 0 {
            // Seek once the item is ready, then play (see `applyPendingSeek`),
            // so nothing is heard from before that point first. For a stream
            // that starts partway that's at most a second in, and it's also
            // where to go if the server ignores the offset.
            pendingSeek = (ObjectIdentifier(item), startPosition)
        } else if playing {
            activeDeck.play()
        }
        beginListening()
        updateNowPlaying()
    }

    /// Stops playback and empties the queue.
    public func clearQueue() {
        resetTransition()
        deckA.pause()
        setItem(nil, on: deckA)
        deckB.pause()
        setItem(nil, on: deckB)
        activeDeck = deckA

        playQueue.clear()
        cancelAutoplay()
        playedSongIDs = []
        scrobbleTracker = nil
        pendingStart = nil
        pendingSeek = nil
        currentTime = 0
        duration = 0
        // Set directly: the paused deck's status update may arrive after
        // `activeDeck` has switched, and would then be ignored.
        isPlaying = false
        isBuffering = false
        intendsToPlay = false
        playbackError = nil
        consecutiveFailures = 0
        updateNowPlaying()
    }

    // MARK: - Time Tick and Transitions
    /// `itemTime` is a position in the item identified by `itemID`. A tick
    /// from an item that has since been replaced (by a restart at a new
    /// position; see `restartStreamIfNeeded`) is dropped: read against the
    /// new item's start, it would be wrong.
    private func handleTimeTick(for deck: AVPlayer, item itemID: ObjectIdentifier?, itemTime: Double) {
        guard let item = deck.currentItem, ObjectIdentifier(item) == itemID else { return }
        // Seconds into the song, not into the item.
        let time = itemTime + startOffset(of: item)
        recordListening(on: deck, time: time)

        // The time and length shown follow the current song: in the second
        // half of a crossfade that's the incoming deck, not the active one
        // (which showed the outgoing song's for the rest of the fade).
        if deck === listeningDeck {
            // Keep the saved position reasonably fresh while playing, so
            // another app picking up the queue starts close to where this one was.
            if isPlaying, CACurrentMediaTime() - lastPositionSave > Self.positionSaveInterval {
                lastPositionSave = CACurrentMediaTime()
                scheduleQueueSave(after: .zero)
            }
            stopIfTakenOverWhenDue()
            currentTime = time
            prepareNextSongIfDue(at: time)
            if let dur = songDuration(of: item) {
                duration = dur
                // Fetch the next batch well before the last song ends, so the
                // usual prewarm/crossfade carries straight on into it.
                if dur - time <= appCrossfadeDuration + Self.autoplayLeadTime { requestAutoplayIfNeeded() }
            }
        }

        // When to prewarm and crossfade follows the deck playing out.
        guard deck === activeDeck, let dur = songDuration(of: item) else { return }
        checkTransitionPhase(currentTime: time, duration: dur)
    }

    /// A few seconds into a song, fetches and measures the next one (see
    /// `LookAhead`), once per song.
    private func prepareNextSongIfDue(at time: Double) {
        guard normalizeVolume, isPlaying, time >= LookAhead.delay,
              let current = playQueue.current, lookAheadEntryID != current.id,
              let next = playQueue.next, let server else { return }
        lookAheadEntryID = current.id
        LookAhead.shared.prepare(next.song, server: server)
    }

    private func getAdaptivePrewarmBudget() -> Double {
        // Minimum budget of 2s, maximum of 10s based on recent transcoder startups
        guard !recentStartupLatencies.isEmpty else { return 4.0 }
        let avg = recentStartupLatencies.reduce(0, +) / Double(recentStartupLatencies.count)
        return min(max(avg * 1.5, 2.0), 10.0)
    }

    private func checkTransitionPhase(currentTime: Double, duration: Double) {
        // Repeat One loops the track with a seek when it ends (see
        // `handleItemDidFinish`); there's no different next track to prepare.
        // Nor when the sleep timer stops at the end of this song.
        guard repeatMode != .one, sleepTimer != .endOfSong else { return }

        let fadeDuration = appCrossfadeDuration
        let prewarmBudget = getAdaptivePrewarmBudget()

        let remainingTime = duration - currentTime

        // 1. Check for Prewarming (start T-(fade+budget) )
        if transitionState == .idle && remainingTime <= (fadeDuration + prewarmBudget) {
            startPrewarming()
        }

        // 2. Check for Crossfading (start T-fade). With a 0s crossfade this
        // rarely fires — the switch happens on the end-of-item notification.
        if transitionState == .prewarming && remainingTime <= fadeDuration {
            startCrossfade()
        }
    }

    private func startPrewarming() {
        guard transitionState == .idle else { return }
        guard let next = playQueue.next, let srv = server else { return }
        guard let item = makePlayerItem(for: next.song, server: srv) else { return }

        transitionState = .prewarming
        prewarmedEntryID = next.id

        let standbyDeck = self.standbyDeck
        standbyDeck.volume = 0.0

        // Startup latency is recorded by the status observer (`observeStatus`).
        lastStreamRequestTime = CACurrentMediaTime()

        setItem(item, on: standbyDeck)
        // Ensure standby deck starts loading
        standbyDeck.play()
        standbyDeck.pause() // Play/pause forces buffer to start
    }

    /// Discards the prewarmed next track, if any.
    private func cancelPrewarm() {
        guard transitionState == .prewarming else { return }
        let standbyDeck = self.standbyDeck
        standbyDeck.pause()
        setItem(nil, on: standbyDeck)
        transitionState = .idle
        prewarmedEntryID = nil
    }

    /// After a queue edit, drops the prewarmed track if it's no longer the one
    /// that plays next. The next time tick prewarms the correct one.
    private func revalidatePrewarm() {
        if transitionState == .prewarming, playQueue.next?.id != prewarmedEntryID {
            cancelPrewarm()
        }
    }

    /// Brings any in-progress transition to a stable state before an edit that
    /// reorders or removes queue entries: a prewarm is discarded, and a running
    /// crossfade is completed instantly.
    private func settleTransition() {
        switch transitionState {
        case .idle:
            break
        case .prewarming:
            cancelPrewarm()
        case .crossfading:
            if !hasUpdatedMetadataDuringFade { advanceForCrossfade() }
            completeCrossfade()
        }
    }

    private func resetTransition() {
        transitionState = .idle
        stopCrossfade()
        hasUpdatedMetadataDuringFade = false
        prewarmedEntryID = nil
    }

    private func startCrossfade() {
        guard transitionState == .prewarming else { return }
        guard let nextSong = playQueue.next?.song else { return }

        transitionState = .crossfading
        hasUpdatedMetadataDuringFade = false
        volumeRamp?.cancel()

        fadeOutVolume = getTargetVolume(for: currentSong)
        fadeInVolume = getTargetVolume(for: nextSong)

        standbyDeck.play()

        let fadeDuration = appCrossfadeDuration

        if fadeDuration == 0.0 {
            // No crossfade: the outgoing track has ended, so switch now,
            // without waiting for a tick.
            activeDeck.volume = 0
            standbyDeck.volume = fadeInVolume
            advanceForCrossfade()
            completeCrossfade()
            return
        }

        fadeStartTime = CACurrentMediaTime()
        fadeStartDuration = fadeDuration
        fadeTask?.cancel()
        fadeTask = Task { [weak self] in
            // About 60 steps a second, in the background too.
            while !Task.isCancelled, let self, !self.handleCrossfadeTick() {
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    /// One step of the fade. Returns true once the crossfade is complete.
    private func handleCrossfadeTick() -> Bool {
        let elapsed = CACurrentMediaTime() - fadeStartTime
        let fadeDur = max(fadeStartDuration, 0.01)
        let progress = min(elapsed / fadeDur, 1.0)

        // Equal power curve scaled by target volumes
        activeDeck.volume = fadeOutVolume * Float(cos(progress * .pi / 2))
        standbyDeck.volume = fadeInVolume * Float(sin(progress * .pi / 2))

        if progress >= 0.5 && !hasUpdatedMetadataDuringFade {
            advanceForCrossfade()
        }

        if progress >= 1.0 {
            completeCrossfade()
            return true
        }
        return false
    }

    /// Moves the queue position onto the incoming track. Runs once per
    /// crossfade, at its midpoint.
    private func advanceForCrossfade() {
        hasUpdatedMetadataDuringFade = true

        playQueue.moveToNext()
        playbackError = nil
        beginListening()
        updateNowPlaying()
    }

    private func completeCrossfade() {
        stopCrossfade()

        let oldActiveDeck = activeDeck
        activeDeck = standbyDeck

        activeDeck.volume = getTargetVolume(for: currentSong)

        // Full reset and stop transcoder
        oldActiveDeck.pause()
        setItem(nil, on: oldActiveDeck)

        transitionState = .idle
        prewarmedEntryID = nil

        // Status updates from the new deck were ignored while it was on
        // standby, so sync them now.
        isPlaying = activeDeck.timeControlStatus == .playing
        isBuffering = activeDeck.timeControlStatus == .waitingToPlayAtSpecifiedRate
        if let item = activeDeck.currentItem, item.status == .failed {
            handleActiveItemFailure(item.error)
        }
        // A fresh time and length for system controls (CarPlay, the Lock
        // Screen), which count on from the last update.
        updateNowPlaying()
    }

    private func stopCrossfade() {
        fadeTask?.cancel()
        fadeTask = nil
    }

    // MARK: - Playback controls
    public func play() {
        // A track that failed to load can't simply resume — retry it.
        if currentSong != nil,
           activeDeck.currentItem == nil || activeDeck.currentItem?.status == .failed {
            rebuildPlayerItems()
            return
        }
        intendsToPlay = true
        // Still waiting to jump to a restored position: playing now would
        // start from the top. `applyPendingSeek` plays once it's there.
        guard pendingSeek == nil else { return }
        activeDeck.play()
        updateNowPlaying()
    }
    public func pause() {
        intendsToPlay = false
        activeDeck.pause()
        updateNowPlaying()
        scheduleQueueSave(after: .milliseconds(300))
    }
    /// Goes by intent, not just `isPlaying`: while a track is buffering the
    /// player isn't "playing" yet, and a press should still pause it.
    public func togglePlayPause() { (intendsToPlay || isPlaying) ? pause() : play() }

    public func skipNext() {
        guard !playQueue.isEmpty else { return }
        // Mid-crossfade, act on what the screen shows. Before the midpoint
        // that's still the outgoing track, so "next" is the one fading in:
        // finish the fade now. After it, the incoming track is already
        // current, so finish the fade and skip past it. (Presses used to be
        // ignored for the whole fade — up to 12 s.)
        if transitionState == .crossfading {
            let incomingAlreadyCurrent = hasUpdatedMetadataDuringFade
            settleTransition()
            guard incomingAlreadyCurrent else { return }
        }

        // No scrobble here: a play is recorded once enough of it has been
        // heard (see `recordListening`), not because it was skipped.
        if playQueue.moveToNext() {
            rebuildPlayerItems()
        } else if continuation != .stop {
            // Skipping past the last song moves on into autoplay.
            waitingForAutoplay = true
            requestAutoplayIfNeeded()
        }
    }

    public func skipPrevious() {
        guard !playQueue.isEmpty else { return }
        if transitionState == .crossfading { settleTransition() }

        // The deck's own position: `currentTime` can still hold the outgoing
        // track's time just after a crossfade.
        if currentPosition > 3 {
            seek(to: 0)
        } else if playQueue.moveToPrevious() {
            rebuildPlayerItems()
        }
    }

    public func seek(to seconds: Double) {
        // AVPlayer raises an exception (a crash) for a seek to an invalid
        // time, and a NaN would get past every check below.
        guard transitionState != .crossfading, seconds.isFinite else { return }
        let target = max(seconds, 0)
        if restartStreamIfNeeded(at: target) { return }
        // Before a restored track is ready, just change where it will start.
        if pendingSeek != nil {
            pendingSeek?.position = target
            currentTime = target
            updateNowPlaying()
            return
        }

        // If we are prewarming, cancel the prewarm because the track might not end soon anymore
        cancelPrewarm()

        // The item's clock starts where its stream does.
        let time = CMTime(seconds: max(target - startOffset(of: activeDeck.currentItem), 0), preferredTimescale: 600)
        activeDeck.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        updateNowPlaying()
        scheduleQueueSave()
    }

    /// Replaces the current song's stream with one that starts at `target`
    /// (seconds into the song) when seeking in it would wait for its download
    /// to get there, or the stream starts after `target` (see
    /// `StreamRestart`). Returns false, changing nothing, when an ordinary
    /// seek is the way: a file on the device, an original (which supports
    /// ranges), audio already fetched, or a server that can't.
    private func restartStreamIfNeeded(at target: Double) -> Bool {
        guard let item = activeDeck.currentItem, let streamed = streamedItems[ObjectIdentifier(item)],
              !streamed.quality.knownLength, let song = currentSong, let srv = server else { return false }
        let start = Double(streamed.offset)
        guard StreamRestart.shouldRestart(seekingTo: target, streamStart: start, playable: playableRanges(of: item)),
              target < start || supportsStreamRestart(on: srv) else { return false }
        let length = duration > 0 ? duration : song.duration.map(Double.init) ?? 0
        let offset = StreamRestart.offset(forPosition: target, duration: length)
        // The same stream again would be no quicker.
        guard offset != streamed.offset,
              let newItem = makePlayerItem(for: song, server: srv, startingAt: offset) else { return false }

        // The track won't end where it was going to.
        cancelPrewarm()
        pendingSeek = nil
        // Paused first, as for a new song, so nothing is heard from before
        // `target` (the stream starts on a whole second, up to one before).
        // The same play of the song carries on: no new scrobble.
        activeDeck.pause()
        setItem(newItem, on: activeDeck)
        currentTime = target
        if target > 0 {
            // Plays once it's there, if playing (see `applyPendingSeek`).
            pendingSeek = (ObjectIdentifier(newItem), target)
        } else if intendsToPlay {
            activeDeck.play()
        }
        updateNowPlaying()
        scheduleQueueSave()
        return true
    }

    /// The server sent the whole file, from the top, for a stream asked to
    /// start partway (see `CachingResourceLoaderDelegate.ignoredTimeOffset`):
    /// streams the whole song instead and seeks in it, as without restarts,
    /// and doesn't ask for an offset for this song again. False, changing
    /// nothing, for any other failure.
    private func streamWholeSongIfOffsetIgnored(_ item: AVPlayerItem) -> Bool {
        let itemID = ObjectIdentifier(item)
        guard loaderDelegates[itemID]?.ignoredTimeOffset == true, let streamed = streamedItems[itemID],
              let song = currentSong, let srv = server else { return false }
        offsetsIgnored.insert(Self.offsetKey(songId: song.id, serverID: srv.id, quality: streamed.quality))
        // Where it was going to start: the pending seek, which offset streams
        // always have (see `rebuildPlayerItems` and `restartStreamIfNeeded`).
        let position = pendingSeek.flatMap { $0.item == itemID ? $0.position : nil } ?? Double(streamed.offset)
        guard let whole = makePlayerItem(for: song, server: srv) else { return false }
        setItem(whole, on: activeDeck)
        currentTime = position
        pendingSeek = (ObjectIdentifier(whole), position)
        updateNowPlaying()
        return true
    }

    public func playFromQueue(index: Int) {
        guard playQueue.jump(to: index) else { return }
        consecutiveFailures = 0
        rebuildPlayerItems()
    }

    public func addToQueue(_ song: Song) {
        addToQueue([song])
    }

    public func addToQueue(_ songs: [Song]) {
        playQueue.append(songs)
        revalidatePrewarm()
    }

    public func addToQueueNext(_ song: Song) {
        addToQueueNext([song])
    }

    public func addToQueueNext(_ songs: [Song]) {
        // Mid-crossfade (before the midpoint) the incoming track is already
        // committed as "next", so the new song goes after it. If that incoming
        // track is a Repeat All wrap to the start, finish the fade first so
        // "next" is unambiguous.
        if transitionState == .crossfading && !hasUpdatedMetadataDuringFade
            && currentIndex + 1 >= playQueue.count {
            settleTransition()
        }
        let incomingPending = transitionState == .crossfading && !hasUpdatedMetadataDuringFade
        playQueue.insertNext(songs, skippingIncoming: incomingPending)
        revalidatePrewarm()
    }

    public func removeFromQueue(at offsets: IndexSet) {
        if transitionState == .crossfading { settleTransition() }
        switch playQueue.remove(at: offsets) {
        case .emptied:
            clearQueue()
        case .removedCurrent:
            // Play whichever track slid into the removed one's place.
            rebuildPlayerItems()
        case .keptCurrent:
            revalidatePrewarm()
        }
    }

    public func moveQueueItem(from source: IndexSet, to destination: Int) {
        if transitionState == .crossfading { settleTransition() }
        playQueue.move(fromOffsets: source, toOffset: destination)
        revalidatePrewarm()
    }

    /// Removes songs from Up Next (positions as Up Next shows them).
    public func removeFromUpNext(at offsets: IndexSet) {
        removeFromQueue(at: playQueue.entryOffsets(fromUpNext: offsets))
    }

    /// Reorders Up Next (positions as Up Next shows them).
    public func moveUpNext(from source: IndexSet, to destination: Int) {
        if transitionState == .crossfading { settleTransition() }
        playQueue.moveUpNext(fromOffsets: source, toOffset: destination)
        revalidatePrewarm()
    }

    /// Moves one song in Up Next by `steps` places; returns how many it moved.
    @discardableResult
    public func moveUpNext(entryID: UUID, by steps: Int) -> Int {
        if transitionState == .crossfading { settleTransition() }
        let moved = playQueue.moveUpNext(entryID: entryID, by: steps)
        if moved != 0 { revalidatePrewarm() }
        return moved
    }

    /// Makes the song at queue position `index` play next.
    public func playNext(entryAt index: Int) {
        if transitionState == .crossfading { settleTransition() }
        playQueue.moveToPlayNext(entryAt: index)
        revalidatePrewarm()
    }

    /// Empties Up Next; the current song keeps playing.
    public func clearUpNext() {
        let offsets = playQueue.upNextOffsets
        guard !offsets.isEmpty else { return }
        removeFromQueue(at: offsets)
    }

    // MARK: - Shuffle
    public func toggleShuffle() {
        if transitionState == .crossfading { settleTransition() }
        playQueue.toggleShuffle()
        revalidatePrewarm()
        updateRemoteModes()
    }

    // MARK: - Repeat
    public func cycleRepeat() {
        playQueue.cycleRepeat()
        // Repeat One never transitions to another track; otherwise the mode
        // can change what comes after the last track.
        if repeatMode == .one { cancelPrewarm() } else { revalidatePrewarm() }
        updateRemoteModes()
    }

    // MARK: - Saving and restoring the queue
    /// While set, queue changes aren't saved (restoring, or emptying the
    /// queue during a server switch).
    @ObservationIgnored private var suppressQueueSaves = false
    @ObservationIgnored private var queueSaveTask: Task<Void, Never>?
    @ObservationIgnored private var lastPositionSave: CFTimeInterval = 0
    private static let positionSaveInterval: CFTimeInterval = 60
    /// Where a restored queue left off: used the first time that slot is played.
    @ObservationIgnored private var pendingStart: (entryID: UUID, position: Double)?
    /// A seek to apply once the given item is ready, before it starts playing.
    @ObservationIgnored private var pendingSeek: (item: ObjectIdentifier, position: Double)?

    /// Seconds into the current song, from the deck when a track is loaded.
    public var currentPosition: Double {
        // The deck playing the current song (the incoming one in the second
        // half of a crossfade; see `listeningDeck`).
        let deck = listeningDeck, item = deck.currentItem
        let deckTime = item != nil ? deck.currentTime().seconds + startOffset(of: item) : .nan
        return deckTime.isFinite && pendingSeek == nil ? deckTime : currentTime
    }

    /// Saves after a short pause, so a burst of edits makes one save.
    public func scheduleQueueSave(after delay: Duration = .seconds(3)) {
        guard !suppressQueueSaves, let srv = server else { return }
        queueSaveTask?.cancel()
        queueSaveTask = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled, let self, self.server?.id == srv.id else { return }
            self.saveQueue(to: srv)
        }
    }

    /// Saves straight away — e.g. when the app goes to the background.
    public func saveQueueNow() {
        guard let srv = server else { return }
        queueSaveTask?.cancel()
        saveQueue(to: srv)
    }

    /// Writes the local copy, then (if enabled) the server copy. An empty
    /// queue clears the server's, so other apps don't resume something the
    /// user cleared here.
    private func saveQueue(to srv: Server) {
        let position = currentPosition
        LocalQueueStore.save(QueueSnapshot(queue: playQueue, position: position, savedAt: Date()),
                             serverID: srv.id)
        guard PlaybackPreferences.syncQueueWithServer else { return }
        let ids = playQueue.songs.map(\.id)
        let index = playQueue.currentIndex
        let note: QueueSaveNote? = !intendsToPlay ? nil : claimedUntil.map { $0 > .now } == true ? .claimed : .playing
        let isActiveServer = srv.id == server?.id
        Task {
            // Another device may have carried on with this queue: saving over
            // its copy would hide that.
            if note == .playing, isActiveServer, await stopIfTakenOver() { return }
            do {
                // Paused while checking: say so.
                try await SubsonicClient.shared.savePlayQueue(songIDs: ids, currentIndex: index, position: position,
                                                              note: intendsToPlay || !isActiveServer ? note : nil,
                                                              server: srv)
            } catch {
                ProblemLog.shared.note("Couldn't save the queue to the server", error)
                Self.log.error("Couldn't save the play queue to the server: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Restores the active server's saved queue, if the user wants that and
    /// hasn't started something else meanwhile.
    public func restoreSavedQueue() async {
        guard let srv = server, playQueue.isEmpty else { return }
        let behaviour = PlaybackPreferences.launchBehaviour
        guard behaviour != .startFresh else { return }

        let local = LocalQueueStore.load(serverID: srv.id)
        var remote: SubsonicClient.RemotePlayQueue?
        if PlaybackPreferences.syncQueueWithServer {
            do {
                remote = try await SubsonicClient.shared.getPlayQueue(server: srv)
            } catch {
                ProblemLog.shared.note("Couldn't load the queue from the server", error)
                Self.log.error("Couldn't load the play queue from the server: \(error.localizedDescription, privacy: .public)")
            }
        }
        // The server may have been switched, or playback started, meanwhile.
        guard server?.id == srv.id, playQueue.isEmpty,
              let snapshot = QueueRestore.choose(local: local, remote: remote) else { return }
        // Picked up from another device: still offer to carry on with it
        // (see `continueOffer`), since restoring it paused says nothing.
        if let remote, let changed = remote.changed, snapshot.savedAt == changed,
           remote.changedBy != SubsonicClient.clientName {
            restoredRemoteChange = changed
        }
        restore(snapshot, startPlaying: behaviour == .resumePlaying)
    }

    // MARK: - Sleep timer

    public enum SleepTimer: Equatable, Sendable {
        case minutes(Int)
        case endOfSong
    }

    /// The running sleep timer, if any.
    public private(set) var sleepTimer: SleepTimer?
    /// When a timed sleep timer fires.
    public private(set) var sleepTimerEnds: Date?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?

    /// Starts, changes or (with nil) cancels the sleep timer. A timed one
    /// fades the music out over 10 seconds, then pauses; "end of song" stops
    /// when the playing song finishes, with the next one ready.
    public func setSleepTimer(_ timer: SleepTimer?) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepTimer = timer
        sleepTimerEnds = nil
        switch timer {
        case .minutes(let minutes)?:
            let seconds = Double(minutes * 60)
            sleepTimerEnds = Date.now.addingTimeInterval(seconds)
            sleepTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled else { return }
                await self?.fadeOutForSleep()
            }
        case .endOfSong?:
            // A transition already under way would carry on into the next song.
            if transitionState == .prewarming { cancelPrewarm() }
        case nil:
            break
        }
    }

    private func fadeOutForSleep() async {
        let deck = activeDeck
        let start = deck.volume
        let steps = 40   // 10 seconds
        for step in 1...steps {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, sleepTimer != nil else {
                deck.volume = start
                return
            }
            deck.volume = start * Float(steps - step) / Float(steps)
        }
        pause()
        deck.volume = start
        sleepTimer = nil
        sleepTimerEnds = nil
    }

    /// The song ended with "end of song" set: stop, with the next song
    /// loaded paused at its start, so Play carries on from there.
    private func stopForSleepAtEndOfSong() {
        sleepTimer = nil
        sleepTimerEnds = nil
        cancelPrewarm()
        intendsToPlay = false
        activeDeck.pause()
        if playQueue.nextIndex != nil {
            playQueue.moveToNext()
            // Play rebuilds the players for the new song (see `play()`).
            setItem(nil, on: activeDeck)
            setItem(nil, on: standbyDeck)
            currentTime = 0
            duration = currentSong?.duration.map(Double.init) ?? 0
        }
        isPlaying = false
        updateNowPlaying()
    }

    // MARK: - Continue from another device

    /// A queue another device or app saved more recently, offered when this
    /// app comes back and isn't playing.
    public struct ContinueOffer: Identifiable, Sendable {
        public let id: Date
        let remote: SubsonicClient.RemotePlayQueue
        public let song: Song
        /// e.g. "your Apple TV".
        public let deviceName: String
    }

    @ObservationIgnored private var offeredRemoteChange: Date?
    /// The other device's saved queue restored at launch, if that's what was
    /// restored.
    @ObservationIgnored private var restoredRemoteChange: Date?

    /// Checks the server for a queue to continue (see
    /// `QueueRestore.shouldOffer`). Nil while playing, with sync off, or when
    /// there's nothing new.
    public func continueOffer() async -> ContinueOffer? {
        #if DEBUG
        // UI tests share one server, so another test's saved queue would pop
        // up mid-test. Only tests of this feature turn it on.
        let env = ProcessInfo.processInfo.environment
        if env["EARSONICS_UITEST_SERVER_URL"] != nil, env["EARSONICS_UITEST_CONTINUE_OFFERS"] != "1" { return nil }
        #endif
        guard PlaybackPreferences.syncQueueWithServer, !isPlaying, let srv = server,
              let remote = try? await SubsonicClient.shared.getPlayQueue(server: srv) else { return nil }
        // Playback may have started, or the server changed, meanwhile.
        let restoredFromIt = remote.changed != nil && remote.changed == restoredRemoteChange
            && remote.changed != offeredRemoteChange
        guard !isPlaying, server?.id == srv.id,
              restoredFromIt || QueueRestore.shouldOffer(remote: remote,
                                       localSavedAt: LocalQueueStore.load(serverID: srv.id)?.savedAt,
                                       currentSongID: currentSong?.id, currentPosition: currentPosition,
                                       alreadyOffered: offeredRemoteChange),
              let changed = remote.changed, remote.songs.indices.contains(remote.currentIndex) else { return nil }
        offeredRemoteChange = changed
        return ContinueOffer(id: changed, remote: remote, song: remote.songs[remote.currentIndex],
                             deviceName: SubsonicClient.deviceName(forClient: remote.changedBy))
    }

    /// Carries on with the other device's queue from where it has got to, and
    /// has that device stop.
    public func accept(_ offer: ContinueOffer) {
        let srv = server
        Task {
            // It may have moved on since the offer was made: another song, or
            // paused. Not worth a long wait, though.
            var remote = offer.remote
            if let srv, let latest = await latestQueue(on: srv, within: .seconds(2)),
               latest.changedBy == remote.changedBy, latest.songs.indices.contains(latest.currentIndex) {
                remote = latest
            }
            // Something else was started, or the server switched, meanwhile.
            guard !intendsToPlay, server?.id == srv?.id else { return }
            replaceAndPlay(QueueSnapshot(
                queue: PlayQueue(entries: remote.songs.map { QueueEntry(song: $0) }, currentIndex: remote.currentIndex,
                                 repeatMode: repeatMode, context: .mix),
                position: remote.position(at: .now), savedAt: .now))
            claimPlayback()
        }
    }

    private func latestQueue(on srv: Server, within limit: Duration) async -> SubsonicClient.RemotePlayQueue? {
        await withTaskGroup(of: SubsonicClient.RemotePlayQueue?.self) { group in
            group.addTask { try? await SubsonicClient.shared.getPlayQueue(server: srv) }
            group.addTask {
                try? await Task.sleep(for: limit)
                return nil
            }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }

    // MARK: Being taken over

    /// When this device last started playing.
    @ObservationIgnored private var playingSince: Date?
    /// Until when saves say this device took over from another.
    @ObservationIgnored private var claimedUntil: Date?
    @ObservationIgnored private var takeoverWatch = TakeoverWatch()
    @ObservationIgnored private var lastTakeoverCheck: CFTimeInterval = 0
    private static let takeoverCheckInterval: CFTimeInterval = 10

    /// Tells the device this queue came from that it carries on here. Kept up
    /// for a minute: the other device looks every so often, and an edit here
    /// would otherwise save over the message.
    private func claimPlayback() {
        claimedUntil = .now + 60
        scheduleQueueSave(after: .zero)
    }

    /// While playing, looks every few seconds for another device having
    /// carried on. On mobile data only when saving, once a minute.
    private func stopIfTakenOverWhenDue() {
        guard isPlaying, PlaybackPreferences.syncQueueWithServer, !NetworkMonitor.shared.isCostly,
              CACurrentMediaTime() - lastTakeoverCheck > Self.takeoverCheckInterval else { return }
        lastTakeoverCheck = CACurrentMediaTime()
        Task { await stopIfTakenOver() }
    }

    /// Stops if another device has carried on with this queue ("Continue
    /// from…"). True if it has.
    @discardableResult
    private func stopIfTakenOver() async -> Bool {
        guard intendsToPlay, let srv = server, let songID = currentSong?.id else { return false }
        lastTakeoverCheck = CACurrentMediaTime()
        let client = SubsonicClient.shared
        let others = try? await client.otherPlayers(server: srv)
        guard takeoverWatch.shouldFetchQueue(others: others, songID: songID, queueLength: playQueue.songs.count,
                                             isCostly: NetworkMonitor.shared.isCostly, now: .now),
              let remote = try? await client.getPlayQueue(server: srv),
              intendsToPlay, server?.id == srv.id, let playingSince, let song = currentSong,
              remote.takesOver(songID: song.id, playingSince: playingSince) else { return false }
        stopForOtherDevice(named: SubsonicClient.deviceName(forClient: remote.changedBy))
        return true
    }

    /// Another device carries on with this one's music. Doesn't save to the
    /// server: the queue there is the other device's now.
    public func stopForOtherDevice(named device: String) {
        guard intendsToPlay || isPlaying else { return }
        ProblemLog.shared.note("Paused: another device carried on")
        if transitionState != .idle { settleTransition() }
        pause()
        queueSaveTask?.cancel()
        if let server {
            LocalQueueStore.save(QueueSnapshot(queue: playQueue, position: currentPosition, savedAt: .now),
                                 serverID: server.id)
        }
        Messages.shared.show("Now playing on \(device)")
    }

    /// Picks up what another device handed off (see `HandoffState`), on the
    /// active server: the queue it saved there, at the song, or else just
    /// the song; from where it had got to. False if the song couldn't be
    /// found.
    public func continueHandoff(_ state: HandoffState) async -> Bool {
        guard let srv = server else { return false }
        let client = SubsonicClient.shared
        var queue: PlayQueue?
        // The other device saves its queue as it hands off, so it may not
        // be there yet: one more look shortly after.
        for attempt in 0..<2 where queue == nil {
            if attempt > 0 { try? await Task.sleep(for: .seconds(2)) }
            queue = HandoffPlayback.queue(from: try? await client.getPlayQueue(server: srv), songID: state.songID,
                                          repeatMode: repeatMode)
        }
        if queue == nil, let song = try? await client.getSong(id: state.songID, server: srv) {
            queue = PlayQueue(entries: [QueueEntry(song: song)], currentIndex: 0, repeatMode: repeatMode,
                              context: .mix)
        }
        guard let queue, server?.id == srv.id else { return false }
        replaceAndPlay(QueueSnapshot(queue: queue, position: state.position(at: .now), savedAt: .now))
        claimPlayback()
        return true
    }

    private func replaceAndPlay(_ snapshot: QueueSnapshot) {
        // Drop whatever is loaded, so playing starts the restored queue at
        // its saved position rather than resuming the old song.
        resetTransition()
        deckA.pause()
        setItem(nil, on: deckA)
        deckB.pause()
        setItem(nil, on: deckB)
        activeDeck = deckA
        restore(snapshot, startPlaying: true)
    }

    /// Loads a saved queue without starting a stream; the first play picks
    /// up at the saved position (see `rebuildPlayerItems`).
    public func restore(_ snapshot: QueueSnapshot, startPlaying: Bool) {
        suppressQueueSaves = true
        playQueue = snapshot.queue
        suppressQueueSaves = false
        guard let entry = playQueue.current else { return }

        let length = entry.song.duration.map(Double.init) ?? 0
        // A position at (or past) the very end would just finish the track.
        let position = length > 0 && snapshot.position >= length - 2 ? 0 : max(snapshot.position, 0)
        pendingStart = (entry.id, position)
        currentTime = position
        duration = length
        intendsToPlay = false
        playbackError = nil
        updateNowPlaying()
        if startPlaying { play() }
    }

    /// Applies a restored position once the item can seek, then starts it.
    private func applyPendingSeek(for item: AVPlayerItem) {
        let itemID = ObjectIdentifier(item)
        guard let pending = pendingSeek, pending.item == itemID else { return }
        // The item's clock starts where its stream does.
        let time = CMTime(seconds: max(pending.position - startOffset(of: item), 0), preferredTimescale: 600)
        activeDeck.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.pendingSeek?.item == itemID,
                      self.activeDeck.currentItem.map(ObjectIdentifier.init) == itemID else { return }
                self.pendingSeek = nil
                if self.intendsToPlay { self.activeDeck.play() }
                self.updateNowPlaying()
            }
        }
    }

    // MARK: - Autoplay
    /// Songs played this session, so autoplay doesn't bring them back.
    @ObservationIgnored private var playedSongIDs: Set<String> = []
    @ObservationIgnored private var autoplayTask: Task<Void, Never>?
    /// The slot autoplay last fetched for, so each ending fetches once.
    @ObservationIgnored private var autoplayFetchedFor: UUID?
    /// The last song ended (or was skipped) before the batch arrived.
    @ObservationIgnored private var waitingForAutoplay = false
    /// How long before the end of the last song the next batch is fetched.
    private static let autoplayLeadTime: Double = 30

    /// What the user wants after this kind of queue; never with Repeat on
    /// (repeat already decides what comes next).
    private var continuation: QueueContinuation {
        guard repeatMode == .off else { return .stop }
        return PlaybackPreferences.continuation(for: playQueue.context)
    }

    private func requestAutoplayIfNeeded() {
        guard playQueue.isAtEnd, continuation != .stop, autoplayTask == nil,
              let entry = playQueue.current, autoplayFetchedFor != entry.id, let srv = server else { return }
        autoplayFetchedFor = entry.id
        let choice = continuation
        let seed = Autoplay.Seed(entry.song, genre: playQueue.context.genreName)
        let played = playedSongIDs.union(playQueue.songs.map(\.id))
        autoplayTask = Task { [weak self] in
            let batch = await Autoplay(source: .server(srv)).nextBatch(for: choice, seed: seed, excluding: played)
            guard let self, !Task.isCancelled, self.server?.id == srv.id else { return }
            self.autoplayTask = nil
            self.autoplayArrived(batch)
        }
    }

    private func autoplayArrived(_ batch: [Song]) {
        let wasWaiting = waitingForAutoplay
        waitingForAutoplay = false
        guard !batch.isEmpty else {
            // Nothing to continue with: stop as if autoplay were off.
            if wasWaiting {
                intendsToPlay = false
                updateNowPlaying()
            }
            return
        }
        playQueue.appendAutoplay(batch)
        if wasWaiting {
            playQueue.moveToNext()
            rebuildPlayerItems()
        } else {
            revalidatePrewarm()
        }
    }

    private func cancelAutoplay() {
        autoplayTask?.cancel()
        autoplayTask = nil
        autoplayFetchedFor = nil
        waitingForAutoplay = false
    }

    // MARK: - Scrobbling
    /// Tracks the current play towards the "played" threshold.
    @ObservationIgnored private var scrobbleTracker: ScrobbleTracker?

    /// A new play of the current slot started: tell the server it's playing
    /// now, and start counting listening time.
    private func beginListening() {
        guard let entry = playQueue.current else {
            scrobbleTracker = nil
            return
        }
        playedSongIDs.insert(entry.song.id)
        scrobbleTracker = ScrobbleTracker(entryID: entry.id, songID: entry.song.id,
                                          duration: entry.song.duration.map(Double.init))
        let srv = server
        Task { try? await SubsonicClient.shared.scrobble(id: entry.song.id, submission: false, server: srv) }
    }

    /// The deck playing the current slot: the active one, except in the
    /// second half of a crossfade, when the queue has already moved on to the
    /// incoming track on the standby deck.
    private var listeningDeck: AVPlayer {
        transitionState == .crossfading && hasUpdatedMetadataDuringFade ? standbyDeck : activeDeck
    }

    private func recordListening(on deck: AVPlayer, time: Double) {
        guard deck === listeningDeck, var tracker = scrobbleTracker else { return }
        if let songDuration = songDuration(of: deck.currentItem) {
            tracker.updateDuration(songDuration)
        }
        let crossedThreshold = tracker.record(position: time)
        scrobbleTracker = tracker
        guard crossedThreshold else { return }
        let srv = server
        Task {
            try? await SubsonicClient.shared.scrobble(id: tracker.songID, submission: true,
                                                      time: tracker.startedAt, server: srv)
        }
    }

    // MARK: - Item finished / failed
    private func handleItemDidFinish(_ item: AVPlayerItem) {
        guard item === activeDeck.currentItem else { return }

        if sleepTimer == .endOfSong {
            stopForSleepAtEndOfSong()
            return
        }

        if repeatMode == .one {
            seek(to: 0)
            activeDeck.play()
            beginListening()   // each loop is a play of its own
            return
        }

        switch transitionState {
        case .prewarming:
            // The next track is already buffered on the standby deck — always
            // the case with a 0s crossfade, whose fade point is the very end —
            // so switch to it rather than rebuilding (which would discard it
            // and leave a gap).
            startCrossfade()
            if transitionState != .crossfading {
                cancelPrewarm()
                advanceAfterTrackEnded()
            }
        case .crossfading:
            break
        case .idle:
            // e.g. a track too short to reach the prewarm window
            advanceAfterTrackEnded()
        }
    }

    /// A track played to its end without a prepared transition.
    private func advanceAfterTrackEnded() {
        if playQueue.nextIndex != nil {
            skipNext()
        } else {
            reachedEndOfQueue()
        }
    }

    /// The last track finished and nothing follows: playback is over, so a
    /// play/pause press should start again rather than "pause".
    private func reachedEndOfQueue() {
        if continuation != .stop {
            // The batch is normally here already; if not (a short track, a
            // slow server), start it as soon as it arrives.
            waitingForAutoplay = true
            requestAutoplayIfNeeded()
            return
        }
        intendsToPlay = false
        updateNowPlaying()
    }

    /// The current track failed to load or stopped mid-stream. Skips ahead
    /// (without scrobbling) unless several tracks in a row have failed, in
    /// which case playback stops with a message. If it was paused, the next
    /// track waits, paused, too: a failure mustn't start the music.
    private func handleActiveItemFailure(_ error: Error?) {
        let title = currentSong?.title ?? "track"
        // Only the localized description: the full error can embed the stream
        // URL, which carries the auth token and salt.
        ProblemLog.shared.note("Playback failed", error)
        Self.log.error("Playback failed: \(error?.localizedDescription ?? "unknown error", privacy: .public)")
        consecutiveFailures += 1

        if consecutiveFailures < Self.maxConsecutiveFailures, playQueue.hasDifferentNext {
            playQueue.moveToNext()
            rebuildPlayerItems(playing: intendsToPlay)
            playbackError = "Skipped “\(title)” because it couldn’t be played."
        } else {
            cancelPrewarm()
            activeDeck.pause()
            isPlaying = false
            isBuffering = false
            intendsToPlay = false
            playbackError = "Couldn’t play “\(title)”. Check your connection to the server."
            updateNowPlaying()
        }
    }

    // MARK: - Now Playing Info
    /// Artwork for the system's Now Playing display, keyed by cover-art id so
    /// it's loaded once per album rather than once per update.
    @ObservationIgnored private var nowPlayingArtwork: (coverArt: String, artwork: MPMediaItemArtwork)?
    @ObservationIgnored private var artworkLoadingID: String?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    /// Same size Now Playing's own cover uses, so both share one cached image.
    private static let nowPlayingArtworkSize = 600

    public func updateNowPlaying() {
        // Loading or restoring a queue can change shuffle too.
        updateRemoteModes()
        guard let song = currentSong else {
            artworkTask?.cancel()
            artworkLoadingID = nil
            nowPlayingArtwork = nil
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            #if os(macOS)
            MPNowPlayingInfoCenter.default().playbackState = .stopped
            #endif
            return
        }
        // The deck's clock where possible (`currentTime` lags by up to a
        // tick); a restored queue waiting for play only has `currentTime`.
        let elapsed = currentPosition
        // The current song's own length: `duration` can still hold the
        // previous song's, just after a crossfade's midpoint. CarPlay and the
        // Lock Screen then showed that song's length and position all through
        // the next one.
        let total = songDuration(of: listeningDeck.currentItem)
            ?? song.duration.map(Double.init) ?? max(duration, 0)

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist ?? "",
            MPMediaItemPropertyAlbumTitle: song.album ?? "",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPMediaItemPropertyPlaybackDuration: total,
            // Tells system views (CarPlay's Dashboard, the Lock Screen) it's music.
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: false,
        ]
        if let track = song.track { info[MPMediaItemPropertyAlbumTrackNumber] = track }
        if let art = nowPlayingArtwork, art.coverArt == song.coverArt {
            info[MPMediaItemPropertyArtwork] = art.artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #if os(macOS)
        // With no audio session to go by, macOS sends the media keys only to
        // an app that says whether it's playing.
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
        #endif
        loadNowPlayingArtworkIfNeeded(for: song)
    }

    /// Fetches the current song's cover (usually already cached by the
    /// on-screen artwork), then republishes Now Playing with it.
    private func loadNowPlayingArtworkIfNeeded(for song: Song) {
        guard let coverArt = song.coverArt else {
            nowPlayingArtwork = nil
            return
        }
        guard nowPlayingArtwork?.coverArt != coverArt, artworkLoadingID != coverArt,
              let srv = server,
              let url = SubsonicClient.shared.coverArtURL(id: coverArt, size: Self.nowPlayingArtworkSize, server: srv)
        else { return }

        artworkTask?.cancel()
        artworkLoadingID = coverArt
        artworkTask = Task { [weak self] in
            let image = await ImageCache.shared.image(for: coverArt, size: Self.nowPlayingArtworkSize,
                                                      serverID: srv.id, url: url)
            guard let self, !Task.isCancelled else { return }
            self.artworkLoadingID = nil
            guard let image, self.currentSong?.coverArt == coverArt else { return }
            self.nowPlayingArtwork = (coverArt, Self.makeArtwork(image))
            self.updateNowPlaying()
        }
    }

    /// Built outside the main actor on purpose: the system calls the request
    /// handler on its own queue, and a handler inheriting main-actor isolation
    /// would trap there.
    public nonisolated static func makeArtwork(_ image: PlatformImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
