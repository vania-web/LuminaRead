import MediaPlayer
import UIKit

/// Екран блокування, Dynamic Island та AirPods.
@MainActor
final class NowPlayingController {
    struct Handlers {
        let play: @MainActor () -> Void
        let pause: @MainActor () -> Void
        let toggle: @MainActor () -> Void
        let skipForward: @MainActor () -> Void
        let skipBackward: @MainActor () -> Void
        let nextParagraph: @MainActor () -> Void
        let previousParagraph: @MainActor () -> Void
    }

    private var registered = false
    private var artwork: MPMediaItemArtwork?

    func register(_ handlers: Handlers) {
        guard !registered else { return }
        registered = true
        let center = MPRemoteCommandCenter.shared()
        bind(center.playCommand, handlers.play)
        bind(center.pauseCommand, handlers.pause)
        bind(center.togglePlayPauseCommand, handlers.toggle)
        center.skipForwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.preferredIntervals = [15]
        bind(center.skipForwardCommand, handlers.skipForward)
        bind(center.skipBackwardCommand, handlers.skipBackward)
        bind(center.nextTrackCommand, handlers.nextParagraph)
        bind(center.previousTrackCommand, handlers.previousParagraph)
    }

    private func bind(_ command: MPRemoteCommand, _ action: @escaping @MainActor () -> Void) {
        command.isEnabled = true
        command.addTarget { _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { action() }
            }
            return .success
        }
    }

    func setCover(_ data: Data?) {
        artwork = data.flatMap(Self.makeArtwork)
    }

    /// Обробник обкладинки викликається з фонової черги, тому він не ізольований.
    private nonisolated static func makeArtwork(_ data: Data) -> MPMediaItemArtwork? {
        guard let image = UIImage(data: data) else { return nil }
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    func update(book: String, chapter: String, author: String, elapsed: Double, duration: Double, isPlaying: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: chapter,
            MPMediaItemPropertyArtist: author.isEmpty ? book : author,
            MPMediaItemPropertyAlbumTitle: book,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func clear() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}
