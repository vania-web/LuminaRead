import Foundation
import Observation
import SwiftUI
import Translation

/// Черга запитів до Apple Translation.
/// `TranslationSession` на iOS 18 видається лише через модифікатор SwiftUI,
/// тому сервіси кладуть сюди завдання, а `AppleTranslationHost` їх виконує.
@MainActor
@Observable
final class AppleTranslationBroker {
    struct Pair: Equatable {
        let source: String?
        let target: String
    }

    private struct Job {
        let id: UUID
        let text: String
        let pair: Pair
        let continuation: CheckedContinuation<String, Error>
    }

    private(set) var activePair: Pair?
    private(set) var generation = 0

    @ObservationIgnored private var queue: [Job] = []
    @ObservationIgnored private var running: [UUID: Job] = [:]
    @ObservationIgnored private var isDraining = false

    func translate(_ text: String, source: String?, target: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let job = Job(id: UUID(), text: text, pair: Pair(source: source, target: target),
                          continuation: continuation)
            queue.append(job)
            scheduleIfNeeded()
            expire(job.id)
        }
    }

    /// Щоб виклик не «завис», якщо сесію так і не створено.
    private func expire(_ id: UUID) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(120))
            guard let self, let index = self.queue.firstIndex(where: { $0.id == id }) else { return }
            let job = self.queue.remove(at: index)
            job.continuation.resume(throwing: TranslatorError.timedOut)
            self.isDraining = false
            self.scheduleIfNeeded()
        }
    }

    private func scheduleIfNeeded() {
        guard !isDraining, let next = queue.first else { return }
        isDraining = true
        activePair = next.pair
        generation += 1
    }

    /// Виконує всі завдання поточної мовної пари в одній сесії.
    @available(iOS 18.0, *)
    func drain(using session: TranslationSession) async {
        guard let pair = activePair else { return }
        while let job = nextJob(for: pair) {
            do {
                let response = try await session.translate(job.text)
                complete(job.id, text: response.targetText)
            } catch {
                fail(job.id, error: error)
            }
        }
        finishedDraining()
    }

    private func nextJob(for pair: Pair) -> (id: UUID, text: String)? {
        guard let index = queue.firstIndex(where: { $0.pair == pair }) else { return nil }
        let job = queue.remove(at: index)
        running[job.id] = job
        return (job.id, job.text)
    }

    private func complete(_ id: UUID, text: String) {
        running.removeValue(forKey: id)?.continuation.resume(returning: text)
    }

    private func fail(_ id: UUID, error: Error) {
        guard let job = running.removeValue(forKey: id) else { return }
        job.continuation.resume(throwing: error)
        // Якщо мову не завантажено чи пара не підтримується, не показуємо запит повторно.
        let samePair = queue.filter { $0.pair == job.pair }
        queue.removeAll { $0.pair == job.pair }
        samePair.forEach { $0.continuation.resume(throwing: error) }
    }

    private func finishedDraining() {
        isDraining = false
        scheduleIfNeeded()
    }
}

/// Підключається один раз до кореневого екрана.
struct AppleTranslationHost: ViewModifier {
    let broker: AppleTranslationBroker

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.modifier(SessionHost(broker: broker))
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
private struct SessionHost: ViewModifier {
    let broker: AppleTranslationBroker
    @State private var configuration: TranslationSession.Configuration? = nil

    func body(content: Content) -> some View {
        content
            .onChange(of: broker.generation, initial: true) { _, _ in update() }
            .translationTask(configuration) { session in
                await broker.drain(using: session)
            }
    }

    private func update() {
        guard let pair = broker.activePair else { return }
        let source = pair.source.map { Locale.Language(identifier: $0) }
        let target = Locale.Language(identifier: pair.target)
        if var current = configuration, current.source == source, current.target == target {
            current.invalidate()
            configuration = current
        } else {
            configuration = TranslationSession.Configuration(source: source, target: target)
        }
    }
}
