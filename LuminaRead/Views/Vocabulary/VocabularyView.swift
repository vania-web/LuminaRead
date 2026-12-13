import SwiftData
import SwiftUI

struct VocabularyView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SavedWord.createdAt, order: .reverse) private var words: [SavedWord]
    @State private var search = ""
    @State private var reviewing = false

    private var visible: [SavedWord] {
        guard !search.isEmpty else { return words }
        return words.filter {
            $0.word.localizedCaseInsensitiveContains(search) || $0.translation.localizedCaseInsensitiveContains(search)
        }
    }

    private var due: [SavedWord] {
        words.filter { $0.nextReview <= .now }
    }

    var body: some View {
        NavigationStack {
            Group {
                if words.isEmpty {
                    ContentUnavailableView("Словник порожній", systemImage: "character.book.closed",
                                           description: Text("Торкніться слова під час читання й збережіть його."))
                } else {
                    list
                }
            }
            .navigationTitle("Словник")
            .fullScreenCover(isPresented: $reviewing) {
                FlashcardReviewView(cards: due.isEmpty ? Array(words.shuffled().prefix(20)) : Array(due.prefix(30)))
            }
        }
    }

    private var list: some View {
        List {
            Section {
                Button { reviewing = true } label: {
                    Label(due.isEmpty ? "Повторити випадкові картки"
                            : "Повторити: \(Formatting.plural(due.count, "слово", "слова", "слів"))",
                          systemImage: "rectangle.on.rectangle.angled")
                }
            }
            Section(Formatting.plural(words.count, "слово", "слова", "слів")) {
                ForEach(visible) { word in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(word.word).font(.headline)
                            Text(word.translation)
                            Text(word.context).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            Text(word.bookTitle).font(.caption2).foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Button {
                            Pronouncer.shared.speak(word.word, language: word.sourceLanguage)
                        } label: {
                            Image(systemName: "speaker.wave.2")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Вимова")
                    }
                }
                .onDelete { offsets in
                    let current = visible
                    offsets.compactMap { current[safe: $0] }.forEach { context.delete($0) }
                }
            }
        }
        .searchable(text: $search, prompt: "Пошук слова")
    }
}

struct FlashcardReviewView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// Копія на момент відкриття, щоб список не змінювався під час повторення.
    @State private var cards: [SavedWord]
    @State private var index = 0
    @State private var flipped = false

    /// Інтервали системи Лейтнера в днях.
    private let intervals = [0, 1, 3, 7, 16, 35]

    init(cards: [SavedWord]) {
        _cards = State(initialValue: cards)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if let card = cards[safe: index] {
                    ProgressView(value: Double(index), total: Double(cards.count))
                    Text("\(index + 1) з \(cards.count)").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    cardFace(card)
                    Spacer()
                    if flipped {
                        HStack(spacing: 16) {
                            answer("Ще раз", color: .orange) { grade(card, known: false) }
                            answer("Знаю", color: .green) { grade(card, known: true) }
                        }
                    } else {
                        Text("Торкніться картки, щоб побачити переклад").foregroundStyle(.secondary)
                    }
                } else {
                    ContentUnavailableView("Повторення завершено", systemImage: "party.popper",
                                           description: Text("Чудова робота!"))
                }
            }
            .padding()
            .navigationTitle("Флеш-картки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрити") { dismiss() }
                }
            }
        }
    }

    private func cardFace(_ card: SavedWord) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24).fill(Color(.secondarySystemBackground))
            VStack(spacing: 16) {
                Text(flipped ? card.translation : card.word)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                Text(card.context)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    Pronouncer.shared.speak(card.word, language: card.sourceLanguage)
                } label: {
                    Image(systemName: "speaker.wave.2.fill").font(.title2)
                }
                .accessibilityLabel("Вимова")
            }
            .padding()
            // Щоб текст на звороті не був дзеркальним.
            .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0))
        }
        .frame(height: 320)
        .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0))
        .onTapGesture { withAnimation(.spring(duration: 0.45)) { flipped.toggle() } }
    }

    private func answer(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .tint(color)
    }

    private func grade(_ card: SavedWord, known: Bool) {
        card.box = known ? min(card.box + 1, intervals.count - 1) : 0
        card.reviewCount += 1
        card.nextReview = Calendar.current.date(byAdding: .day, value: intervals[safe: card.box] ?? 0, to: .now) ?? .now
        flipped = false
        index += 1
        if index >= cards.count { app.achievements.evaluate() }
    }
}
