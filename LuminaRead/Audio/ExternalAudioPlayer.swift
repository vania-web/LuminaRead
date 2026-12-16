import AVFoundation
import MediaPlayer
import Observation

/// Місце, на якому зупинилась аудіокнига з інтернету.
struct SavedExternalAudio: Codable {
    let title: String
    let tracks: [AudioTrack]
    let index: Int
    let time: Double

    var trackTitle: String { tracks.indices.contains(index) ? tracks[index].title : title }
}

/// Відтворення аудіокниги з інтернету по частинах, у фоні й на екрані блокування.
@MainActor
@Observable
final class ExternalAudioPlayer {
    private(set) var bookID: UUID?
    private(set) var title = ""
    private(set) var tracks: [AudioTrack] = []
    private(set) var index = 0
    private(set) var isPlaying = false
    private(set) var isLoading = false
    private(set) var failed = false
    private(set) var elapsed = 0.0
    private(set) var duration = 0.0
    private(set) var speed: Double

    @ObservationIgnored var onStarted: (() -> Void)?
    @ObservationIgnored var onListened: ((UUID, Double, Int) -> Void)?
    @ObservationIgnored var onStopped: (() -> Void)?

    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var itemObservation: NSKeyValueObservation?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var failObserver: NSObjectProtocol?
    @ObservationIgnored private var commandTargets: [(MPRemoteCommand, Any)] = []
    @ObservationIgnored private var lastTick: Double?
    @ObservationIgnored private var pendingSeconds = 0.0
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private var wasInterrupted = false
    @ObservationIgnored private var settling = false

    private static let speedKey = "externalAudioSpeed"

    init() {
        let stored = UserDefaults.standard.double(forKey: Self.speedKey)
        speed = stored > 0 ? stored : 1.0
        observeAudioSession()
    }

    var isActive: Bool { bookID != nil }

    var trackTitle: String { tracks[safe: index]?.title ?? title }

    // MARK: - Збережене місце

    static func saved(for bookID: UUID) -> SavedExternalAudio? {
        UserDefaults.standard.data(forKey: key(bookID)).flatMap { try? JSONDecoder().decode(SavedExternalAudio.self, from: $0) }
    }

    static func forget(_ bookID: UUID) {
        UserDefaults.standard.removeObject(forKey: key(bookID))
    }

    private static func key(_ bookID: UUID) -> String { "externalAudio-\(bookID.uuidString)" }

    private func save() {
        guard let bookID, !tracks.isEmpty else { return }
        let saved = SavedExternalAudio(title: title, tracks: tracks, index: index, time: elapsed)
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: Self.key(bookID))
        }
    }

    // MARK: - Керування

    func start(bookID: UUID, title: String, tracks: [AudioTrack], index: Int = 0, time: Double = 0) {
        guard tracks.indices.contains(index) else { return }
        onStarted?()
        if isActive { finishListening() }
        self.bookID = bookID
        self.title = title
        self.tracks = tracks
        activateSession()
        registerRemoteCommands()
        installTimeObserver()
        load(index, at: time)
        play()
    }

    func play() {
        guard isActive else { return }
        if failed { load(index, at: elapsed) }
        activateSession()
        player.rate = Float(speed)
        isPlaying = true
        lastTick = nil
        updateNowPlaying()
    }

    func pause() {
        guard isActive else { return }
        player.pause()
        isPlaying = false
        lastTick = nil
        finishListening()
        save()
        updateNowPlaying()
    }

    func toggle() {
        if isPlaying { pause() } else { play() }
    }

    func stop() {
        guard isActive else { return }
        finishListening()
        save()
        teardown()
    }

    func next() {
        guard index + 1 < tracks.count else { return }
        let wasPlaying = isPlaying
        load(index + 1, at: 0)
        if wasPlaying { play() }
    }

    func previous() {
        let wasPlaying = isPlaying
        if elapsed > 3 || index == 0 {
            seek(to: 0)
        } else {
            load(index - 1, at: 0)
            if wasPlaying { play() }
        }
    }

    func select(_ newIndex: Int) {
        guard tracks.indices.contains(newIndex) else { return }
        load(newIndex, at: 0)
        play()
    }

    func skip(seconds: Double) {
        let target = elapsed + seconds
        if target < 0 {
            previous()
        } else if duration > 0, target >= duration {
            next()
        } else {
            seek(to: target)
        }
    }

    func seek(to seconds: Double) {
        let target = max(0, seconds)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        elapsed = target
        lastTick = nil
        updateNowPlaying()
    }

    func setSpeed(_ value: Double) {
        speed = value
        UserDefaults.standard.set(value, forKey: Self.speedKey)
        if isPlaying { player.rate = Float(value) }
        updateNowPlaying()
    }

    // MARK: - Доріжки

    private func load(_ newIndex: Int, at time: Double) {
        guard let track = tracks[safe: newIndex] else { return }
        index = newIndex
        failed = false
        isLoading = true
        elapsed = time
        duration = track.seconds
        lastTick = nil
        removeItemObservers()

        let item = AVPlayerItem(url: track.url)
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackEnded() }
        }
        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.markFailed() }
        }
        itemObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let status = item.status
            let seconds = item.duration.seconds
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.itemStatusChanged(status, duration: seconds) }
            }
        }
        player.replaceCurrentItem(with: item)
        settling = time > 0
        if time > 0 {
            // Поки не доїдемо до збереженого місця, годинник плеєра показує нуль — його ігноруємо.
            player.seek(to: CMTime(seconds: time, preferredTimescale: 600)) { [weak self] _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.settling = false }
                }
            }
        }
        updateNowPlaying()
    }

    private func itemStatusChanged(_ status: AVPlayerItem.Status, duration seconds: Double) {
        switch status {
        case .readyToPlay:
            isLoading = false
            if seconds.isFinite, seconds > 0 { duration = seconds }
            updateNowPlaying()
        case .failed:
            markFailed()
        default:
            break
        }
    }

    private func markFailed() {
        settling = false
        failed = true
        isLoading = false
        isPlaying = false
        player.pause()
        finishListening()
        save()
        updateNowPlaying()
    }

    private func trackEnded() {
        if index + 1 < tracks.count {
            load(index + 1, at: 0)
            play()
        } else {
            // Книгу дослухано: наступного разу почнемо спочатку.
            finishListening()
            if let bookID { Self.forget(bookID) }
            teardown()
        }
    }

    private func removeItemObservers() {
        itemObservation?.invalidate()
        itemObservation = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let failObserver { NotificationCenter.default.removeObserver(failObserver) }
        endObserver = nil
        failObserver = nil
    }

    private func teardown() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        removeItemObservers()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        unregisterRemoteCommands()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        isPlaying = false
        isLoading = false
        failed = false
        bookID = nil
        tracks = []
        index = 0
        elapsed = 0
        duration = 0
        onStopped?()
    }

    // MARK: - Час і статистика

    private func installTimeObserver() {
        guard timeObserver == nil else { return }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            let seconds = time.seconds
            MainActor.assumeIsolated { self?.tick(seconds) }
        }
    }

    private func tick(_ seconds: Double) {
        guard isActive, !isLoading, !settling, seconds.isFinite else { return }
        elapsed = seconds
        if isPlaying {
            if let lastTick, seconds > lastTick, seconds - lastTick < 2 {
                pendingSeconds += (seconds - lastTick) / max(speed, 0.1)
            }
            lastTick = seconds
        }
        if Date.now.timeIntervalSince(lastSave) > 5 {
            lastSave = .now
            finishListening()
            save()
        }
    }

    /// Передає статистиці прослухане з останнього разу.
    private func finishListening() {
        guard let bookID, pendingSeconds >= 1 else { return }
        onListened?(bookID, pendingSeconds, 0)
        pendingSeconds = 0
    }

    // MARK: - Екран блокування, аудіосесія

    private func updateNowPlaying() {
        guard isActive else { return }
        let info: [String: Any] = [
            MPMediaItemPropertyTitle: trackTitle,
            MPMediaItemPropertyArtist: title,
            MPMediaItemPropertyAlbumTitle: title,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? speed : 0.0,
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func registerRemoteCommands() {
        guard commandTargets.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        center.skipForwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.preferredIntervals = [15]
        bind(center.playCommand) { $0.play() }
        bind(center.pauseCommand) { $0.pause() }
        bind(center.togglePlayPauseCommand) { $0.toggle() }
        bind(center.skipForwardCommand) { $0.skip(seconds: 15) }
        bind(center.skipBackwardCommand) { $0.skip(seconds: -15) }
        bind(center.nextTrackCommand) { $0.next() }
        bind(center.previousTrackCommand) { $0.previous() }
    }

    private func bind(_ command: MPRemoteCommand, _ action: @escaping @MainActor (ExternalAudioPlayer) -> Void) {
        command.isEnabled = true
        let token = command.addTarget { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let self { action(self) }
                }
            }
            return .success
        }
        commandTargets.append((command, token))
    }

    private func unregisterRemoteCommands() {
        for (command, token) in commandTargets { command.removeTarget(token) }
        commandTargets = []
    }

    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio)
        try? session.setActive(true)
    }

    private func observeAudioSession() {
        let center = NotificationCenter.default
        _ = center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil,
                               queue: .main) { [weak self] notification in
            let type = (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                .flatMap(AVAudioSession.InterruptionType.init)
            let options = AVAudioSession.InterruptionOptions(
                rawValue: notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated {
                self?.handleInterruption(type, shouldResume: options.contains(.shouldResume))
            }
        }
        _ = center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil,
                               queue: .main) { [weak self] notification in
            let reason = (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                .flatMap(AVAudioSession.RouteChangeReason.init)
            // Витягнули навушники — ставимо на паузу.
            guard reason == .oldDeviceUnavailable else { return }
            MainActor.assumeIsolated {
                if self?.isPlaying == true { self?.pause() }
            }
        }
    }

    private func handleInterruption(_ type: AVAudioSession.InterruptionType?, shouldResume: Bool) {
        switch type {
        case .began:
            wasInterrupted = isPlaying
            if isPlaying { pause() }
        case .ended:
            if wasInterrupted && shouldResume { play() }
            wasInterrupted = false
        default:
            break
        }
    }
}
