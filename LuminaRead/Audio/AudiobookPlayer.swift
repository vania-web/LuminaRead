import AVFoundation
import Foundation
import Observation

enum SleepOption: String, CaseIterable, Identifiable {
    case off, minutes15, minutes30, minutes45, endOfChapter

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Вимкнено"
        case .minutes15: return "15 хв"
        case .minutes30: return "30 хв"
        case .minutes45: return "45 хв"
        case .endOfChapter: return "Кінець розділу"
        }
    }

    var minutes: Int? {
        switch self {
        case .minutes15: return 15
        case .minutes30: return 30
        case .minutes45: return 45
        case .off, .endOfChapter: return nil
        }
    }
}

private final class SpeechDelegate: NSObject, AVSpeechSynthesizerDelegate {
    var onRange: ((ObjectIdentifier, NSRange) -> Void)?
    var onFinish: ((ObjectIdentifier) -> Void)?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange,
                           utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        DispatchQueue.main.async { [weak self] in self?.onRange?(id, characterRange) }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        DispatchQueue.main.async { [weak self] in self?.onFinish?(id) }
    }
}

/// Озвучення книги по реченнях із синхронною підсвіткою.
@MainActor
@Observable
final class AudiobookPlayer {
    enum State { case idle, playing, paused }

    private(set) var state: State = .idle
    private(set) var bookID: UUID?
    private(set) var chapterIndex = 0
    private(set) var segmentIndex = 0
    /// Діапазони (UTF-16) у тексті поточного абзацу.
    private(set) var sentenceRange: NSRange?
    private(set) var wordRange: NSRange?
    private(set) var spokenTranslation: String?
    private(set) var sleepOption: SleepOption = .off

    @ObservationIgnored var onListened: ((UUID, Double, Int) -> Void)?
    @ObservationIgnored var onPositionChanged: ((UUID, Int, Int, Double) -> Void)?
    @ObservationIgnored var onStopped: (() -> Void)?
    @ObservationIgnored var onStarted: (() -> Void)?

    private let settings: AppSettings
    private let translation: TranslationService
    private let synthesizer = AVSpeechSynthesizer()
    private let delegate = SpeechDelegate()
    private let nowPlaying = NowPlayingController()

    @ObservationIgnored private var document: BookDocument?
    @ObservationIgnored private var sentences: [NSRange] = []
    @ObservationIgnored private var sentenceIndex = 0
    @ObservationIgnored private var resumeOffset = 0
    @ObservationIgnored private var utteranceBase = 0
    @ObservationIgnored private var isSpeakingTranslation = false
    @ObservationIgnored private var currentUtterance: AVSpeechUtterance?
    /// Змінюється, коли асинхронні результати вже неактуальні.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var checkpoint: Date?
    @ObservationIgnored private var wasInterrupted = false
    @ObservationIgnored private var sleepDeadline: Date?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?

    private static let charactersPerSecond = 14.0

    init(settings: AppSettings, translation: TranslationService) {
        self.settings = settings
        self.translation = translation
        synthesizer.delegate = delegate
        delegate.onRange = { [weak self] id, range in
            MainActor.assumeIsolated { self?.handleRange(id, range) }
        }
        delegate.onFinish = { [weak self] id in
            MainActor.assumeIsolated { self?.handleFinish(id) }
        }
        observeAudioSession()
    }

    // MARK: - Керування

    func start(_ document: BookDocument, bookID: UUID, chapter: Int, segment: Int, cover: Data?) {
        onStarted?()
        if state == .playing { reportListening(words: 0) }
        silence()
        self.document = document
        self.bookID = bookID
        nowPlaying.setCover(cover)
        registerRemoteCommands()
        activateSession()
        state = .playing
        checkpoint = .now
        load(chapter: chapter, segment: segment)
        speakCurrent()
    }

    func play() {
        guard state == .paused else { return }
        activateSession()
        state = .playing
        checkpoint = .now
        speakCurrent()
        updateNowPlaying()
    }

    func pause() {
        guard state == .playing else { return }
        rememberOffset()
        reportListening(words: 0)
        silence()
        state = .paused
        checkpoint = nil
        updateNowPlaying()
        onStopped?()
    }

    func toggle() {
        if state == .playing { pause() } else { play() }
    }

    func stop() {
        guard state != .idle else { return }
        if state == .playing { reportListening(words: 0) }
        silence()
        sleepTask?.cancel()
        prefetchTask?.cancel()
        sleepOption = .off
        sleepDeadline = nil
        state = .idle
        bookID = nil
        document = nil
        sentenceRange = nil
        wordRange = nil
        spokenTranslation = nil
        checkpoint = nil
        nowPlaying.clear()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        onStopped?()
    }

    func jump(chapter: Int, segment: Int) {
        guard state != .idle else { return }
        silence()
        load(chapter: chapter, segment: segment)
        speakCurrent()
    }

    func nextParagraph() {
        guard let next = position(after: chapterIndex, segmentIndex) else { return }
        jump(chapter: next.chapter, segment: next.segment)
    }

    func previousParagraph() {
        if sentenceIndex == 0, let previous = position(before: chapterIndex, segmentIndex) {
            jump(chapter: previous.chapter, segment: previous.segment)
        } else {
            jump(chapter: chapterIndex, segment: segmentIndex)
        }
    }

    /// `AVSpeechSynthesizer` не вміє перемотувати за часом, тому рахуємо за символами.
    func skip(seconds: Double) {
        guard state != .idle else { return }
        silence()
        var remaining = abs(seconds) * Self.charactersPerSecond * settings.speed
        while remaining > 0 {
            let moved = seconds > 0 ? stepForward() : stepBackward()
            if !moved { break }
            remaining -= Double(sentences[safe: sentenceIndex]?.length ?? 0)
        }
        resumeOffset = 0
        sentenceRange = sentences[safe: sentenceIndex]
        updateNowPlaying()
        speakCurrent()
    }

    /// Застосовує новий голос чи швидкість одразу.
    func settingsChanged() {
        guard state == .playing else { return }
        rememberOffset()
        silence()
        speakCurrent()
        updateNowPlaying()
        prefetch()
    }

    func setSleep(_ option: SleepOption) {
        sleepTask?.cancel()
        sleepOption = option
        sleepDeadline = nil
        guard let minutes = option.minutes else { return }
        sleepDeadline = Date.now.addingTimeInterval(Double(minutes * 60))
        sleepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(minutes * 60))
            guard !Task.isCancelled else { return }
            self?.sleepNow()
        }
    }

    private func sleepNow() {
        setSleep(.off)
        pause()
    }

    // MARK: - Озвучення

    private var currentSegment: TextSegment? {
        document?.chapters[safe: chapterIndex]?.segments[safe: segmentIndex]
    }

    private var bookLanguage: String { document?.languageCode ?? "en" }

    private func silence() {
        generation += 1
        currentUtterance = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func rememberOffset() {
        if !isSpeakingTranslation, let wordRange, let sentenceRange {
            resumeOffset = max(0, wordRange.location - sentenceRange.location)
        }
    }

    private func load(chapter: Int, segment: Int) {
        guard let document, !document.chapters.isEmpty else { return }
        var chapter = min(max(0, chapter), document.chapters.count - 1)
        var segment = segment
        while document.chapters[chapter].segments.isEmpty && chapter + 1 < document.chapters.count {
            chapter += 1
            segment = 0
        }
        chapterIndex = chapter
        segmentIndex = min(max(0, segment), max(0, document.chapters[chapter].segments.count - 1))
        sentences = currentSegment.map { TextTools.sentenceRanges(in: $0.text) } ?? []
        sentenceIndex = 0
        resumeOffset = 0
        sentenceRange = sentences.first
        wordRange = nil
        spokenTranslation = nil
        if let bookID {
            onPositionChanged?(bookID, chapterIndex, segmentIndex,
                               document.progress(chapter: chapterIndex, segment: segmentIndex))
        }
        updateNowPlaying()
        prefetch()
    }

    private func sentenceText() -> String? {
        guard let segment = currentSegment, let range = sentences[safe: sentenceIndex] else { return nil }
        return (segment.text as NSString).substring(with: range)
    }

    private func speakCurrent() {
        guard state == .playing else { return }
        guard let sentence = sentenceText() else {
            stop()
            return
        }
        sentenceRange = sentences[safe: sentenceIndex]
        wordRange = nil
        spokenTranslation = nil
        isSpeakingTranslation = false

        let source = sentence as NSString
        if resumeOffset >= source.length { resumeOffset = 0 }
        utteranceBase = resumeOffset
        let spoken = source.substring(from: resumeOffset)
        guard spoken.contains(where: { $0.isLetter || $0.isNumber }) else {
            advance()
            return
        }
        speak(spoken, language: bookLanguage)
    }

    private func speak(_ text: String, language: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = VoiceCatalog.voice(for: language, preferredID: settings.voiceIDs[String(language.prefix(2))])
        utterance.rate = VoiceCatalog.rate(forSpeed: settings.speed)
        currentUtterance = utterance
        synthesizer.speak(utterance)
    }

    private func handleRange(_ id: ObjectIdentifier, _ range: NSRange) {
        guard let currentUtterance, ObjectIdentifier(currentUtterance) == id, !isSpeakingTranslation,
              let sentenceRange else { return }
        wordRange = NSRange(location: sentenceRange.location + utteranceBase + range.location, length: range.length)
    }

    private func handleFinish(_ id: ObjectIdentifier) {
        guard state == .playing, let utterance = currentUtterance, ObjectIdentifier(utterance) == id else { return }
        currentUtterance = nil
        reportListening(words: isSpeakingTranslation ? 0 : TextTools.wordCount(utterance.speechString))

        if let sleepDeadline, Date.now >= sleepDeadline {
            resumeOffset = 0
            sleepNow()
            return
        }
        if !isSpeakingTranslation && settings.bilingualAudio {
            speakTranslation()
        } else {
            advance()
        }
    }

    private func speakTranslation() {
        guard let sentence = sentenceText(), let bookID else {
            advance()
            return
        }
        generation += 1
        let token = generation
        isSpeakingTranslation = true
        wordRange = nil

        Task { [weak self] in
            guard let self else { return }
            let result = try? await self.translation.translate(
                sentence, source: self.document?.languageCode, bookID: bookID,
                chapter: self.chapterIndex, segment: self.segmentIndex, unit: self.sentenceIndex)
            guard token == self.generation, self.state == .playing else { return }
            if let result {
                self.generation += 1
                self.spokenTranslation = result
                self.speak(result, language: self.translation.targetLanguage)
            } else {
                self.advance()
            }
        }
        // Не зупиняємо аудіо надовго, якщо переклад недоступний (наприклад, офлайн).
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard let self, token == self.generation, self.state == .playing else { return }
            self.generation += 1
            self.advance()
        }
    }

    private func advance() {
        resumeOffset = 0
        if sentenceIndex + 1 < sentences.count {
            sentenceIndex += 1
            speakCurrent()
            return
        }
        guard let next = position(after: chapterIndex, segmentIndex) else {
            if let bookID { onPositionChanged?(bookID, chapterIndex, segmentIndex, 1) }
            stop()
            return
        }
        let chapterEnded = next.chapter != chapterIndex
        load(chapter: next.chapter, segment: next.segment)
        if chapterEnded && sleepOption == .endOfChapter {
            sleepNow()
        } else {
            speakCurrent()
        }
    }

    private func position(after chapter: Int, _ segment: Int) -> (chapter: Int, segment: Int)? {
        guard let chapters = document?.chapters, let current = chapters[safe: chapter] else { return nil }
        if segment + 1 < current.segments.count { return (chapter, segment + 1) }
        var next = chapter + 1
        while next < chapters.count {
            if !chapters[next].segments.isEmpty { return (next, 0) }
            next += 1
        }
        return nil
    }

    private func position(before chapter: Int, _ segment: Int) -> (chapter: Int, segment: Int)? {
        if segment > 0 { return (chapter, segment - 1) }
        guard let chapters = document?.chapters else { return nil }
        var previous = chapter - 1
        while previous >= 0 {
            if let count = chapters[safe: previous]?.segments.count, count > 0 { return (previous, count - 1) }
            previous -= 1
        }
        return nil
    }

    private func stepForward() -> Bool {
        if sentenceIndex + 1 < sentences.count {
            sentenceIndex += 1
            return true
        }
        guard let next = position(after: chapterIndex, segmentIndex) else { return false }
        load(chapter: next.chapter, segment: next.segment)
        return true
    }

    private func stepBackward() -> Bool {
        if sentenceIndex > 0 {
            sentenceIndex -= 1
            return true
        }
        guard let previous = position(before: chapterIndex, segmentIndex) else { return false }
        load(chapter: previous.chapter, segment: previous.segment)
        sentenceIndex = max(0, sentences.count - 1)
        return true
    }

    /// Заздалегідь перекладає наступні речення, щоб двомовний режим працював із заблокованим екраном.
    private func prefetch() {
        prefetchTask?.cancel()
        guard settings.bilingualAudio, let document, let bookID,
              let chapter = document.chapters[safe: chapterIndex] else { return }
        let chapterNumber = chapterIndex
        let upcoming = chapter.segments.dropFirst(segmentIndex).prefix(6)
        let language = document.languageCode
        prefetchTask = Task { [weak self] in
            for segment in upcoming {
                let source = segment.text as NSString
                for (unit, range) in TextTools.sentenceRanges(in: segment.text).enumerated() {
                    guard !Task.isCancelled, let self else { return }
                    _ = try? await self.translation.translate(
                        source.substring(with: range), source: language, bookID: bookID,
                        chapter: chapterNumber, segment: segment.id, unit: unit)
                }
            }
        }
    }

    // MARK: - Статистика, екран блокування, аудіосесія

    private func reportListening(words: Int) {
        guard let checkpoint, let bookID else { return }
        let now = Date.now
        let seconds = min(now.timeIntervalSince(checkpoint), 120)
        self.checkpoint = now
        if seconds > 0 { onListened?(bookID, seconds, words) }
    }

    private func updateNowPlaying() {
        guard let document, let chapter = document.chapters[safe: chapterIndex] else { return }
        let total = chapter.segments.reduce(0) { $0 + $1.text.utf16.count }
        let before = chapter.segments.prefix(segmentIndex).reduce(0) { $0 + $1.text.utf16.count }
        let offset = sentences[safe: sentenceIndex]?.location ?? 0
        let speed = Self.charactersPerSecond * settings.speed
        nowPlaying.update(book: document.title, chapter: chapter.title, author: document.author,
                          elapsed: Double(before + offset) / speed, duration: Double(total) / speed,
                          isPlaying: state == .playing)
    }

    private func registerRemoteCommands() {
        nowPlaying.register(.init(
            play: { [weak self] in self?.play() },
            pause: { [weak self] in self?.pause() },
            toggle: { [weak self] in self?.toggle() },
            skipForward: { [weak self] in self?.skip(seconds: 15) },
            skipBackward: { [weak self] in self?.skip(seconds: -15) },
            nextParagraph: { [weak self] in self?.nextParagraph() },
            previousParagraph: { [weak self] in self?.previousParagraph() }
        ))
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
            // Витягнули AirPods чи навушники — ставимо на паузу.
            guard reason == .oldDeviceUnavailable else { return }
            MainActor.assumeIsolated { self?.pause() }
        }
    }

    private func handleInterruption(_ type: AVAudioSession.InterruptionType?, shouldResume: Bool) {
        switch type {
        case .began:
            wasInterrupted = state == .playing
            pause()
        case .ended:
            if wasInterrupted && shouldResume { play() }
            wasInterrupted = false
        default:
            break
        }
    }
}
