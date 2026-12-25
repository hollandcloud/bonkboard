import AVFoundation
import Foundation

/// One sound's run: when it started and how many seconds it plays for.
struct Playback: Equatable {
    let started: Date
    let length: Double

    /// 1 at the start, 0 when it ends.
    func remaining(at date: Date) -> Double {
        guard length > 0 else { return 0 }
        return max(0, min(1, 1 - date.timeIntervalSince(started) / length))
    }
}

/// Plays sounds between their trim points. Sounds can overlap; tapping one that is playing restarts it.
@MainActor
final class AudioPlayerService: ObservableObject {
    @Published private(set) var playing: Set<UUID> = []
    /// When each playing sound started and how long it will run, for the countdown ring.
    @Published private(set) var playback: [UUID: Playback] = [:]
    private var players: [UUID: AVAudioPlayer] = [:]
    private var tokens: [UUID: UUID] = [:]

    init() {
        Self.usePlaybackSession()
    }

    /// The session the board plays through. Recording switches away from it and back.
    static func usePlaybackSession() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
    }

    func play(_ sound: Sound, url: URL) {
        stop(sound.id)
        guard let player = try? AVAudioPlayer(contentsOf: url) else { return }
        let start = sound.effectiveStart
        let length = max(0.02, min(sound.effectiveEnd, player.duration) - start)
        player.currentTime = start
        player.prepareToPlay()
        guard player.play() else { return }
        let token = UUID()
        players[sound.id] = player
        tokens[sound.id] = token
        playing.insert(sound.id)
        playback[sound.id] = Playback(started: Date(), length: length)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(length * 1_000_000_000))
            guard let self, self.tokens[sound.id] == token else { return }
            self.stop(sound.id)
        }
    }

    func stop(_ id: UUID) {
        players[id]?.stop()
        players[id] = nil
        tokens[id] = nil
        playing.remove(id)
        playback[id] = nil
    }

    func stopAll() {
        for id in Array(players.keys) { stop(id) }
    }
}
