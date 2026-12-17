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

    private enum SourceFilter: String, CaseIterable, Identifiable {
        case all = "Усі"
        case librivox = "LibriVox"
        case archive = "Archive"

        var id: String { rawValue }
    }

    @State private var query: String
    @State private var results: [AudioBookResult] = []
    @State private var phase: Phase = .idle
    @State private var filter: SourceFilter = .all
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
                                Image(systemName: "play.circle.fill").font(.title)
                            }
                        }
                        .accessibilityIdentifier("Продовжити аудіокнигу")
                    }
                }

                searchSection
                otherSourcesSection
                resultsSection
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

    // MARK: - Пошук і джерела

    private var searchSection: some View {
        Section {
            HStack(spacing: 10) {
                TextField("Назва книги, автор або посилання", text: $query)
                    .submitLabel(.search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { Task { await search() } }
                    .accessibilityIdentifier("Пошук аудіокниги")
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Очистити")
                }
            }
            Button { Task { await search() } } label: {
                HStack {
                    Spacer()
                    if phase == .searching { ProgressView().padding(.trailing, 6) }
                    Label("Знайти аудіокнигу", systemImage: "magnifyingglass").font(.headline)
                    Spacer()
                }
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(phase == .searching || query.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityLabel("Шукати")
        } footer: {
            Text("Спершу шукаю вільні записи (суспільне надбання) у LibriVox та Internet Archive: вони грають у застосунку, зокрема у фоні. Назва книги надсилається цим сервісам.")
        }
    }

    private var otherSourcesSection: some View {
        Section {
            HStack(spacing: 8) {
                sourceButton("YouTube", systemImage: "play.rectangle.fill", tint: .red,
                             identifier: "Шукати на YouTube") { youTubeURL }
                sourceButton("Spotify", systemImage: "music.note", tint: .green,
                             identifier: "Шукати в Spotify") { spotifyURL }
                sourceButton("Google", systemImage: "globe", tint: .blue,
                             identifier: "Шукати в Google") { googleURL }
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            PasteButton(payloadType: String.self) { strings in
                guard let text = strings.first else { return }
                query = text
                Task { await search() }
            }
            .labelStyle(.titleAndIcon)
            .buttonBorderShape(.capsule)
            .accessibilityIdentifier("Вставити посилання")
        } header: {
            Text("Або шукайте деінде")
        } footer: {
            Text("YouTube і Spotify відкриваються у своїх застосунках: у фоні та з нашого плеєра вони не граються. Знайшли пряме посилання на mp3 чи сторінку archive.org — натисніть «Вставити», і я відтворю його тут.")
        }
    }

    private func sourceButton(_ title: String, systemImage: String, tint: Color, identifier: String,
                              url: @escaping () -> URL?) -> some View {
        Button {
            if let link = url() { openURL(link) }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: systemImage).font(.title2)
                Text(title).font(.footnote.bold())
            }
            .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.bordered)
        .tint(tint)
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Результати

    private var filtered: [AudioBookResult] {
        switch filter {
        case .all: return results
        case .librivox: return results.filter(\.isLibriVox)
        case .archive: return results.filter { !$0.isLibriVox }
        }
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
            if results.count > 1 {
                Section {
                    Picker("Джерело", selection: $filter) {
                        ForEach(SourceFilter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            Section {
                if filtered.isEmpty {
                    Text("Нічого не знайдено. Спробуйте назву англійською, прізвище автора або кнопки YouTube чи Spotify вище.")
                        .foregroundStyle(.secondary)
                }
                ForEach(filtered) { result in
                    Button { Task { await open(result) } } label: { row(result) }
                        .buttonStyle(.plain)
                        .disabled(openingID != nil)
                        .accessibilityIdentifier("Результат аудіокниги")
                }
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
            } header: {
                if !filtered.isEmpty { Text("Знайдено: \(filtered.count). Торкніться, щоб слухати") }
            }
        }
    }

    private func row(_ result: AudioBookResult) -> some View {
        HStack(spacing: 14) {
            if openingID == result.id {
                ProgressView().frame(width: 40, height: 40)
            } else {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 40, height: 40)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(result.title).font(.headline).foregroundStyle(.primary)
                    .multilineTextAlignment(.leading).lineLimit(2)
                Text(details(result)).font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func details(_ result: AudioBookResult) -> String {
        var parts: [String] = []
        if !result.author.isEmpty { parts.append(result.author) }
        if !result.language.isEmpty { parts.append(result.language) }
        if result.seconds > 0 { parts.append(Formatting.duration(result.seconds)) }
        parts.append(result.sourceName)
        return parts.joined(separator: " · ")
    }

    // MARK: - Посилання на пошук

    private var searchText: String {
        let text = AudiobookSearch.clean(query)
        return text.isEmpty ? AudiobookSearch.clean(bookTitle) : text
    }

    private func webURL(host: String, path: String, queryName: String?, value: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        if let queryName { components.queryItems = [URLQueryItem(name: queryName, value: value)] }
        return components.url
    }

    private var youTubeURL: URL? {
        webURL(host: "www.youtube.com", path: "/results", queryName: "search_query", value: "\(searchText) аудіокнига")
    }

    private var spotifyURL: URL? {
        webURL(host: "open.spotify.com", path: "/search/\(searchText)", queryName: nil, value: "")
    }

    private var googleURL: URL? {
        webURL(host: "www.google.com", path: "/search", queryName: "q", value: "\(searchText) слухати аудіокнигу")
    }

    // MARK: - Дії

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        message = nil
        filter = .all
        if let link = AudiobookSearch.link(in: text) {
            await openLink(link)
            return
        }
        phase = .searching
        do {
            results = try await AudiobookSearch.search(text)
            phase = .done
        } catch {
            results = []
            phase = .failed("Не вдалося з'єднатися. Перевірте інтернет і спробуйте ще раз.")
        }
    }

    private func openLink(_ url: URL) async {
        phase = .searching
        do {
            switch try await AudiobookSearch.resolve(url) {
            case .playable(let title, let tracks):
                guard !tracks.isEmpty else {
                    phase = .failed("За цим посиланням немає частин, які можна відтворити.")
                    return
                }
                app.external.start(bookID: bookID, title: title, tracks: tracks)
                dismiss()
            case .external(let link):
                phase = .idle
                openURL(link)
            case .unsupported:
                phase = .failed("Це посилання тут не відтворити. Підходять пряме аудіо (mp3, m4a) і сторінки archive.org.")
            }
        } catch {
            phase = .failed("Не вдалося відкрити посилання. Перевірте інтернет і спробуйте ще раз.")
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
