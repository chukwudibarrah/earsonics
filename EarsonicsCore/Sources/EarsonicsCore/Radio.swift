// EarsonicsCore/Radio.swift
import Foundation

/// A song's radio: the song, then songs like it, picked the way autoplay
/// picks them (similar songs from the server; if it has none, the same
/// artist's; else random), so it works on any server. It carries on the same
/// way when it runs out (see `PlayContext.radio`).
public enum Radio {
    /// The song first, then a batch of songs like it.
    public static func songs(startingWith song: Song, server: Server) async -> [Song] {
        await songs(startingWith: song, using: Autoplay(source: .server(server)))
    }

    /// The same, from any source (tests use a stand-in).
    public static func songs(startingWith song: Song, using autoplay: Autoplay) async -> [Song] {
        let more = await autoplay.nextBatch(for: .similarSongs, seed: Autoplay.Seed(song), excluding: [song.id])
        return [song] + more.filter { $0.id != song.id }
    }
}
