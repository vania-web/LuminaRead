import SwiftData
import SwiftUI

/// Плаваюча словникова картка.
struct WordCardView: View {
    @Environment(AppModel.self) private var app

    let selection: WordSelection
    let book: BookRecord
    let sourceLanguage: String?
    let onClose: () -> Void

    @State private var translation: String? = nil
    @State private var failure: String? = nil
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(selection.word).font(.title2.bold())
                Button {
                    if app.player.state == .playing { app.player.pause() }
                    Pronouncer.shared.speak(selection.word, language: sourceLanguage ?? "en")
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                }
                .accessibilityLabel("Вимова")
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
                }
                .accessibilityLabel("Закрити")
            }
            if let translation {
                Text(translation).font(.title3)
            } else if let failure {
                Text(failure).font(.footnote).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
            Button(action: save) {
                Label(saved ? "Збережено" : "Зберегти в словник", systemImage: saved ? "checkmark" : "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(translation == nil || saved)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .shadow(radius: 14)
        .padding()
        .environment(\.colorScheme, app.settings.theme.colorScheme)
        .task {
            saved = isAlreadySaved
            do {
                translation = try await app.translation.translateWord(
                    selection.word, sentence: selection.sentence, source: sourceLanguage)
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private var isAlreadySaved: Bool {
        let word = selection.word
        let target = app.settings.targetLanguage
        let descriptor = FetchDescriptor<SavedWord>(predicate: #Predicate {
            $0.word == word && $0.targetLanguage == target
        })
        return ((try? app.container.mainContext.fetchCount(descriptor)) ?? 0) > 0
    }

    private func save() {
        guard let translation else { return }
        let context = app.container.mainContext
        context.insert(SavedWord(word: selection.word, translation: translation,
                                 sourceLanguage: sourceLanguage ?? "en",
                                 targetLanguage: app.settings.targetLanguage,
                                 context: selection.sentence, bookTitle: book.title))
        try? context.save()
        saved = true
        app.achievements.evaluate()
    }
}
