import Foundation
import Observation
import SwiftData

enum AppTab: Hashable {
    case library, reader, vocabulary, progress
}

/// Корінь застосунку: створює сервіси та пов'язує їх між собою.
@MainActor
@Observable
final class AppModel {
    let container: ModelContainer
    let settings: AppSettings
    let broker: AppleTranslationBroker
    let translation: TranslationService
    let player: AudiobookPlayer
    /// Аудіокнига з інтернету (LibriVox, Internet Archive).
    let external = ExternalAudioPlayer()
    let tracker: SessionTracker
    let achievements: AchievementEngine
    let library: LibraryService

    var selectedTab: AppTab = .library
    var errorMessage: String?
    var isImporting = false
    var activeBookID: UUID? {
        didSet { UserDefaults.standard.set(activeBookID?.uuidString, forKey: "activeBookID") }
    }

    static func make() -> AppModel? {
        let schema = Schema([
            BookRecord.self, Bookmark.self, SavedWord.self,
            CachedTranslation.self, ReadingSession.self, AchievementRecord.self, Highlight.self,
        ])
        do {
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema))
            VoiceCatalog.prepare()
            return AppModel(container: container)
        } catch {
            return nil
        }
    }

    private init(container: ModelContainer) {
        let context = container.mainContext
        let settings = AppSettings()
        let broker = AppleTranslationBroker()
        let translation = TranslationService(settings: settings, context: context, broker: broker)
        let achievements = AchievementEngine(context: context, settings: settings)

        self.container = container
        self.settings = settings
        self.broker = broker
        self.translation = translation
        self.achievements = achievements
        self.player = AudiobookPlayer(settings: settings, translation: translation)
        self.tracker = SessionTracker(context: context, achievements: achievements)
        self.library = LibraryService(context: context)
        self.activeBookID = UserDefaults.standard.string(forKey: "activeBookID").flatMap { UUID(uuidString: $0) }
        connect()
    }

    private func connect() {
        tracker.isAudioPlaying = { [weak self] in
            self?.player.state == .playing || self?.external.isPlaying == true
        }
        // Одночасно звучить лише одне: або синтез мовлення, або запис з інтернету.
        player.onStarted = { [weak self] in self?.external.stop() }
        external.onStarted = { [weak self] in self?.player.stop() }
        external.onListened = { [weak self] bookID, seconds, words in
            self?.tracker.recordListening(bookID: bookID, seconds: seconds, words: words)
        }
        external.onStopped = { [weak self] in self?.tracker.flush() }
        player.onListened = { [weak self] bookID, seconds, words in
            self?.tracker.recordListening(bookID: bookID, seconds: seconds, words: words)
        }
        player.onPositionChanged = { [weak self] bookID, chapter, segment, progress in
            self?.library.updatePosition(bookID: bookID, chapter: chapter, segment: segment, progress: progress)
        }
        player.onStopped = { [weak self] in self?.tracker.flush() }
    }

    func bootstrap() async {
        await library.installSamplesIfNeeded()
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "debugPDF"), let url = try? DebugSample.pdf() {
            _ = try? await library.importBook(from: url)
        }
        #endif
        achievements.evaluate()
    }

    func open(_ book: BookRecord) {
        activeBookID = book.id
        book.lastOpenedAt = .now
        selectedTab = .reader
    }

    func delete(_ book: BookRecord) {
        if player.bookID == book.id { player.stop() }
        if external.bookID == book.id { external.stop() }
        ExternalAudioPlayer.forget(book.id)
        if activeBookID == book.id { activeBookID = nil }
        library.delete(book)
    }

    /// Імпорт із «Файлів», Telegram, Safari тощо.
    func importFiles(_ urls: [URL], openFirst: Bool) async {
        isImporting = true
        defer { isImporting = false }
        var first: BookRecord?
        var failures: [String] = []
        for url in urls {
            do {
                let book = try await library.importBook(from: url)
                if first == nil { first = book }
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if openFirst, let first { open(first) }
        if !failures.isEmpty { errorMessage = failures.joined(separator: "\n\n") }
        achievements.evaluate()
    }
}
