import Foundation
import SwiftData

/// Записує час читання та прослуховування у SwiftData.
@MainActor
final class SessionTracker {
    var isAudioPlaying: () -> Bool = { false }

    private let context: ModelContext
    private let achievements: AchievementEngine
    private var readingBookID: UUID?
    private var timer: Task<Void, Never>?
    private var lastTick = Date.now
    private var lastInteraction = Date.now
    private var sessions: [ActivityMode: (record: ReadingSession, updated: Date)] = [:]
    private var lastSave = Date.distantPast

    /// Без жодного дотику чи прокручування довше за це — користувач не читає.
    private let idleLimit: TimeInterval = 240

    init(context: ModelContext, achievements: AchievementEngine) {
        self.context = context
        self.achievements = achievements
    }

    func startReading(bookID: UUID) {
        stopReading()
        readingBookID = bookID
        lastTick = .now
        lastInteraction = .now
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                self?.tick()
            }
        }
    }

    func stopReading() {
        guard readingBookID != nil else { return }
        tick()
        timer?.cancel()
        timer = nil
        readingBookID = nil
        flush()
    }

    func userInteracted() {
        lastInteraction = .now
    }

    func wordsRead(_ count: Int) {
        guard let bookID = readingBookID, count > 0, !isAudioPlaying() else { return }
        lastInteraction = .now
        let record = session(for: .reading, bookID: bookID)
        // Швидке гортання не рахується як читання (не більше 10 слів за секунду).
        let limit = Int((record.durationSeconds + 15) * 10)
        let accepted = max(0, min(count, limit - record.wordsCount))
        record.wordsCount += accepted
        record.pagesEquivalent = Double(record.wordsCount) / 250
    }

    func recordListening(bookID: UUID, seconds: Double, words: Int) {
        let record = session(for: .audiobook, bookID: bookID)
        record.durationSeconds += seconds
        record.wordsCount += words
        record.pagesEquivalent = Double(record.wordsCount) / 250
        saveIfNeeded()
    }

    func flush() {
        try? context.save()
        lastSave = .now
        achievements.evaluate()
    }

    private func tick() {
        let now = Date.now
        let delta = min(now.timeIntervalSince(lastTick), 6)
        lastTick = now
        guard let bookID = readingBookID, !isAudioPlaying(),
              now.timeIntervalSince(lastInteraction) < idleLimit, delta > 0 else { return }
        session(for: .reading, bookID: bookID).durationSeconds += delta
        saveIfNeeded()
    }

    private func saveIfNeeded() {
        if Date.now.timeIntervalSince(lastSave) > 30 { flush() }
    }

    /// Продовжує поточну сесію, доки це та сама книга, той самий день і пауза менше 10 хвилин.
    private func session(for mode: ActivityMode, bookID: UUID) -> ReadingSession {
        let now = Date.now
        if let current = sessions[mode], current.record.bookID == bookID,
           Calendar.current.isDate(current.record.date, inSameDayAs: now),
           now.timeIntervalSince(current.updated) < 600 {
            sessions[mode] = (current.record, now)
            return current.record
        }
        let record = ReadingSession(bookID: bookID, mode: mode)
        context.insert(record)
        sessions[mode] = (record, now)
        return record
    }
}
