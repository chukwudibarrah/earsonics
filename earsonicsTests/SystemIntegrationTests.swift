import AVFoundation
import MediaPlayer
import Testing
import UIKit
@testable import earsonics
@testable import EarsonicsCore

@Suite("Audio session interruptions")
struct InterruptionParsingTests {

    private func info(_ type: AVAudioSession.InterruptionType, options: AVAudioSession.InterruptionOptions? = nil) -> [AnyHashable: Any] {
        var dict: [AnyHashable: Any] = [AVAudioSessionInterruptionTypeKey: type.rawValue]
        if let options { dict[AVAudioSessionInterruptionOptionKey] = options.rawValue }
        return dict
    }

    @Test func beganIsRecognised() {
        #expect(AudioPlayerService.interruptionEvent(fromLegacy: info(.began)) == .began)
    }

    @Test func endedCarriesTheResumeRecommendation() {
        #expect(AudioPlayerService.interruptionEvent(fromLegacy: info(.ended, options: .shouldResume))
                == .ended(shouldResume: true))
        #expect(AudioPlayerService.interruptionEvent(fromLegacy: info(.ended, options: []))
                == .ended(shouldResume: false))
        // No options key at all: don't resume.
        #expect(AudioPlayerService.interruptionEvent(fromLegacy: info(.ended)) == .ended(shouldResume: false))
    }

    @Test func malformedNotificationsAreIgnored() {
        #expect(AudioPlayerService.interruptionEvent(fromLegacy: nil) == nil)
        #expect(AudioPlayerService.interruptionEvent(fromLegacy: [:]) == nil)
        #expect(AudioPlayerService.interruptionEvent(fromLegacy: [AVAudioSessionInterruptionTypeKey: UInt(99)]) == nil)
    }
}

/// Uses the shared player with an empty queue, so nothing actually plays.
/// Serialized: the tests share the player's state.
@MainActor
@Suite("Interruption resume decisions", .serialized)
struct InterruptionDecisionTests {
    let player = AudioPlayerService.shared

    @Test func resumesOnlyIfMusicWasPlayingAndTheSystemAgrees() {
        player.clearQueue()
        player.play()                       // user wants music
        #expect(player.intendsToPlay)
        player.handleInterruption(.began)
        #expect(player.resumesAfterInterruption)
        player.handleInterruption(.ended(shouldResume: false))
        #expect(!player.resumesAfterInterruption)
        #expect(!player.intendsToPlay)      // stays paused, and the UI says so
    }

    @Test func doesNotResumeWhatTheUserHadPaused() {
        player.clearQueue()
        player.pause()
        player.handleInterruption(.began)
        #expect(!player.resumesAfterInterruption)
        player.handleInterruption(.ended(shouldResume: true))
        #expect(!player.resumesAfterInterruption)
        #expect(!player.intendsToPlay)
    }

    @Test func anEndWithoutABeginningDoesNothing() {
        player.clearQueue()
        player.handleInterruption(.ended(shouldResume: true))
        #expect(!player.resumesAfterInterruption)
        #expect(!player.intendsToPlay)
    }
}

/// A song that can't be loaded: the server is an address nothing answers, so
/// nothing plays. A player of its own, as other tests need the shared one empty.
@MainActor
@Suite("Skipping a song that fails", .serialized)
struct FailedSongTests {
    @Test(arguments: [true, false])
    func theNextSongWaitsIfItWasPaused(_ paused: Bool) async throws {
        let server = Server(name: "Nothing here", url: "http://127.0.0.1:9", username: "u", password: "p")
        let player = AudioPlayerService()
        player.server = server
        defer {
            player.server = nil
            LocalQueueStore.delete(serverID: server.id)
        }
        player.load(songs: makeSongs("a", "b", "c", "d"))
        if paused { player.pause() }
        for _ in 0..<2000 where player.currentSong?.id == "a" { try await Task.sleep(for: .milliseconds(5)) }
        #expect(player.currentSong?.id == "b", "the song that failed wasn't skipped")
        #expect(player.intendsToPlay == !paused)
    }
}

@Suite("Now Playing artwork")
struct NowPlayingArtworkTests {
    /// The system calls the artwork handler on its own queue. If the handler
    /// inherited main-actor isolation, calling it off the main thread would
    /// trap, failing this test.
    @Test func artworkHandlerCanBeCalledOffTheMainThread() async {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let artwork = AudioPlayerService.makeArtwork(image)
        #expect(artwork.bounds.size == CGSize(width: 8, height: 8))
        // Call it from a background queue, as the system does.
        nonisolated(unsafe) let art = artwork
        let (onMain, size) = await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: (Thread.isMainThread, art.image(at: CGSize(width: 4, height: 4))?.size))
            }
        }
        #expect(!onMain)
        #expect(size != nil)
    }
}
