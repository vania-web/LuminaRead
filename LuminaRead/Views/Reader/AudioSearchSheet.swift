import SwiftUI

/// Пошук озвученої версії книги в інтернеті.
struct AudioSearchSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    let bookID: UUID
    let bookTitle: String

    private enum Phase: Equatable {
        case idle, searching, done, failed(String)
    }

    @State private var query: String
    @State private var results: [AudioBookResult] = []
    @State private var phase: Phase = .idle
    @State private var openingID: String?
    @State private var message: String?

    init(bookID: UUID, bookTitle: String) {
        self.bookID = bookID
        self.bookTitle = bookTitle
        _query = State(initialValue: AudiobookSearch.clean(bookTitle))
    }

    var body: some View {
        NavigationStack {
            List {
                if let saved = ExternalAudioPlayer.saved(for: bookID) {
                    Section("Продовжити") {
                        Button { resume(saved) } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(saved.title).font(.headline)
                                    Text("\(saved.trackTitle) · \(Formatting.clock(saved.time))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "play.circle.fill")
                            }
                        }
                        .accessibilityIdentifier("Продовжити аудіокнигу")
                    }
                }

                Section {
                    HStack {
                        TextField("Назва книги або автор", text: $query)
                            .submitLabel(.search)
                            .onSubmit { Task { await search() } }
                            .accessibilityIdentifier("Пошук аудіокниги")
                        Button { Task { await search() } } label: {
                            Image(systemName: "magnifyingglass")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Шукати")
                        .disabled(phase == .searching)
                    }
                } footer: {
                    Text("Шукаю вільні записи (суспільне надбання) у LibriVox та Internet Archive. Назва книги надсилається цим сервісам.")
                }

                resultsSection

                Section {
                    Button { openURL(youTubeURL) } label: {
                        Label("Шукати на YouTube", systemImage: "play.rectangle")
                    }
                    .accessibilityIdentifier("Шукати на YouTube")
                } footer: {
                    Text("Відкриє пошук в YouTube. Вбудовано відтворити звідти не можна: у фоні воно не грає.")
                }
            }
            .navigationTitle("Аудіокнига з інтернету")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрити") { dismiss() }
                }
            }
            .task { if phase == .idle, !query.isEmpty { await search() } }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder
    private var resultsSection: some View {
        switch phase {
        case .idle:
            EmptyView()
        case .searching:
            Section { HStack { ProgressView(); Text("Шукаю…").padding(.leading, 8) } }
        case .failed(let text):
            Section { Label(text, systemImage: "wifi.exclamationmark").foregroundStyle(.secondary) }
        case .done:
            Section {
                if results.isEmpty {
                    Text("Нічого не знайдено. Спробуйте назву англійською або прізвище автора.")
                        .foregroundStyle(.secondary)
                }
                ForEach(results) { result in
                    Button { Task { await open(result) } } label: { row(result) }
                        .disabled(openingID != nil)
                }
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
            } header: {
                if !results.isEmpty { Text("Знайдено") }
            }
        }
    }

    private func row(_ result: AudioBookResult) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(result.title).font(.headline).foregroundStyle(.primary)
                Text(details(result)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if openingID == result.id {
                ProgressView()
            } else {
                Image(systemName: "play.circle").font(.title3)
            }
        }
    }

    private func details(_ result: AudioBookResult) -> String {
        var parts: [String] = []
        if !result.author.isEmpty { parts.append(result.author) }
        if !result.language.isEmpty { parts.append(result.language) }
        if result.seconds > 0 { parts.append(Formatting.duration(result.seconds)) }
        parts.append(result.sourceName)
        return parts.joined(separator: " · ")
    }

    private var youTubeURL: URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.youtube.com"
        components.path = "/results"
        components.queryItems = [URLQueryItem(name: "search_query", value: "\(AudiobookSearch.clean(query)) аудіокнига")]
        return components.url ?? URL(fileURLWithPath: "/")
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        phase = .searching
        message = nil
        do {
            results = try await AudiobookSearch.search(text)
            phase = .done
        } catch {
            results = []
            phase = .failed("Не вдалося з'єднатися. Перевірте інтернет і спробуйте ще раз.")
        }
    }

    private func open(_ result: AudioBookResult) async {
        openingID = result.id
        message = nil
        defer { openingID = nil }
        do {
            let tracks = try await AudiobookSearch.tracks(for: result)
            guard !tracks.isEmpty else {
                message = "У цього запису немає частин, які можна відтворити."
                return
            }
            app.external.start(bookID: bookID, title: result.title, tracks: tracks)
            dismiss()
        } catch {
            message = "Не вдалося завантажити список частин. Спробуйте ще раз."
        }
    }

    private func resume(_ saved: SavedExternalAudio) {
        app.external.start(bookID: bookID, title: saved.title, tracks: saved.tracks, index: saved.index, time: saved.time)
        dismiss()
    }
}
