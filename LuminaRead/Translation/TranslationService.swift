import Foundation
import SwiftData

enum TranslationProvider: String, CaseIterable, Identifiable {
    case apple, cloud

    var id: String { rawValue }
    var title: String { self == .apple ? "Apple (офлайн)" : "ШІ-перекладач (API)" }
}

enum TranslatorError: LocalizedError {
    case appleUnavailable
    case simulator
    case missingAPIKey
    case sameLanguage
    case invalidURL
    case server(Int)
    case emptyResponse
    case timedOut

    var errorDescription: String? {
        switch self {
        case .appleUnavailable:
            return "Вбудований переклад Apple доступний з iOS 18. Додайте API-ключ у налаштуваннях."
        case .simulator:
            return "Переклад Apple не працює в симуляторі — перевірте на iPhone."
        case .missingAPIKey:
            return "Додайте API-ключ ШІ-перекладача в налаштуваннях."
        case .sameLanguage:
            return "Мова книги збігається з мовою перекладу."
        case .invalidURL:
            return "Адреса API має починатися з https://."
        case .server(let code):
            return code == 401 ? "API-ключ відхилено (401)." : "Сервер перекладу повернув помилку \(code)."
        case .emptyResponse:
            return "Перекладач повернув порожню відповідь."
        case .timedOut:
            return "Переклад не відповідає. Спробуйте ще раз."
        }
    }
}

/// Два провайдери перекладу та постійний кеш у SwiftData.
@MainActor
final class TranslationService {
    private let settings: AppSettings
    private let context: ModelContext
    private let broker: AppleTranslationBroker
    private var inFlight: [String: Task<String, Error>] = [:]
    private var wordCache: [String: String] = [:]

    init(settings: AppSettings, context: ModelContext, broker: AppleTranslationBroker) {
        self.settings = settings
        self.context = context
        self.broker = broker
    }

    var targetLanguage: String { settings.targetLanguage }

    private func key(_ bookID: UUID, _ chapter: Int, _ segment: Int, _ unit: Int, _ target: String) -> String {
        "\(bookID.uuidString)|\(chapter)|\(segment)|\(unit)|\(target)"
    }

    private func record(for key: String) -> CachedTranslation? {
        var descriptor = FetchDescriptor<CachedTranslation>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    func cached(_ text: String, bookID: UUID, chapter: Int, segment: Int, unit: Int = -1) -> String? {
        guard let record = record(for: key(bookID, chapter, segment, unit, settings.targetLanguage)),
              record.sourceHash == stableHash(text) else { return nil }
        return record.text
    }

    func translate(_ text: String, source: String?, bookID: UUID, chapter: Int, segment: Int,
                   unit: Int = -1) async throws -> String {
        if let cached = cached(text, bookID: bookID, chapter: chapter, segment: segment, unit: unit) {
            return cached
        }
        let target = settings.targetLanguage
        let cacheKey = key(bookID, chapter, segment, unit, target)
        if let running = inFlight[cacheKey] { return try await running.value }

        let task = Task { try await self.perform(text, source: source, target: target, context: nil) }
        inFlight[cacheKey] = task
        defer { inFlight[cacheKey] = nil }
        let result = try await task.value

        if let existing = record(for: cacheKey) {
            existing.text = result
            existing.sourceHash = stableHash(text)
        } else {
            context.insert(CachedTranslation(key: cacheKey, bookID: bookID, chapterIndex: chapter,
                                             segmentIndex: segment, unitIndex: unit, targetLanguage: target,
                                             sourceHash: stableHash(text), text: result))
        }
        try? context.save()
        return result
    }

    func translateWord(_ word: String, sentence: String, source: String?) async throws -> String {
        let target = settings.targetLanguage
        let cacheKey = "\(word.lowercased())|\(source ?? "")|\(target)|\(settings.provider.rawValue)"
        if let cached = wordCache[cacheKey] { return cached }
        let result = try await perform(word, source: source, target: target, context: sentence)
        wordCache[cacheKey] = result
        return result
    }

    private func perform(_ text: String, source: String?, target: String, context sentence: String?) async throws -> String {
        if let source, source.prefix(2) == target.prefix(2) { throw TranslatorError.sameLanguage }

        switch settings.provider {
        case .apple:
            #if targetEnvironment(simulator)
            // Інакше система показує поверх читалки власне вікно «не підтримується».
            throw TranslatorError.simulator
            #else
            guard #available(iOS 18.0, *) else { throw TranslatorError.appleUnavailable }
            return try await broker.translate(text, source: source, target: target)
            #endif
        case .cloud:
            guard let key = KeychainStore.read(KeychainStore.apiKeyAccount), !key.isEmpty else {
                throw TranslatorError.missingAPIKey
            }
            guard let url = URL(string: settings.cloudBaseURL), url.scheme == "https" else {
                throw TranslatorError.invalidURL
            }
            let translator = CloudTranslator(baseURL: url, apiKey: key, model: settings.cloudModel)
            let targetName = Locale(identifier: "en_US").localizedString(forLanguageCode: target) ?? target
            return try await translator.translate(text, targetName: targetName, context: sentence)
        }
    }

    func removeCached(bookID: UUID, chapter: Int, segment: Int) {
        let target = settings.targetLanguage
        let descriptor = FetchDescriptor<CachedTranslation>(predicate: #Predicate {
            $0.bookID == bookID && $0.chapterIndex == chapter
        })
        let records = (try? context.fetch(descriptor)) ?? []
        for record in records where record.segmentIndex == segment && record.targetLanguage == target {
            context.delete(record)
        }
        try? context.save()
    }

    func clearCache() {
        try? context.delete(model: CachedTranslation.self)
        try? context.save()
        wordCache.removeAll()
    }

    var cachedCount: Int {
        (try? context.fetchCount(FetchDescriptor<CachedTranslation>())) ?? 0
    }
}
