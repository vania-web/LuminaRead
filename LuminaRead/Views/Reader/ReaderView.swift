import SwiftData
import SwiftUI
import UIKit

/// Вкладка «Читалка»: остання відкрита книга.
struct ReaderTabView: View {
    @Environment(AppModel.self) private var app
    @Query private var books: [BookRecord]

    var body: some View {
        NavigationStack {
            if let book = books.first(where: { $0.id == app.activeBookID }) {
                ReaderView(model: ReaderModel(book: book, app: app))
                    .id(book.id)
            } else {
                ContentUnavailableView {
                    Label("Немає відкритої книги", systemImage: "book.closed")
                } description: {
                    Text("Оберіть книгу в бібліотеці.")
                } actions: {
                    Button("До бібліотеки") { app.selectedTab = .library }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}

struct ReaderView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: ReaderModel
    @State private var showingContents = false
    @State private var showingAppearance = false
    @State private var isVisible = false

    init(model: ReaderModel) {
        _model = State(initialValue: model)
    }

    private var settings: AppSettings { app.settings }
    private var theme: ReaderTheme { settings.theme }
    private var isListening: Bool { app.player.bookID == model.book.id }

    private var showsOriginalPDF: Bool {
        model.book.format == .pdf && settings.pdfShowsOriginal && !isListening
    }

    var body: some View {
        content
            .background(theme.background.ignoresSafeArea())
            .environment(app.settings)
            .navigationTitle(model.book.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(theme.background, for: .navigationBar, .tabBar)
            .toolbarBackground(.visible, for: .navigationBar, .tabBar)
            .toolbarColorScheme(theme.colorScheme, for: .navigationBar, .tabBar)
            .toolbar { toolbarItems }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
            .sheet(isPresented: $showingContents) { ContentsSheet(model: model) }
            .sheet(isPresented: $showingAppearance) {
                AppearanceSheet(settings: app.settings)
                    .presentationDetents([.medium, .large])
            }
            .task { await model.load() }
            .onAppear {
                isVisible = true
                app.tracker.startReading(bookID: model.book.id)
            }
            .onDisappear {
                isVisible = false
                app.tracker.stopReading()
            }
            .onChange(of: scenePhase) { _, phase in
                guard isVisible else { return }
                if phase == .active {
                    app.tracker.startReading(bookID: model.book.id)
                } else if phase == .background {
                    app.tracker.stopReading()
                }
            }
            .onChange(of: app.player.segmentIndex) { _, _ in followPlayer() }
            .onChange(of: app.player.chapterIndex) { _, _ in followPlayer() }
            .onChange(of: settings.targetLanguage) { _, _ in model.syncTranslationSettings() }
            .onChange(of: settings.provider) { _, _ in model.syncTranslationSettings() }
            .onChange(of: settings.pdfShowsOriginal) { _, original in model.syncAfterModeChange(showsOriginal: original) }
    }

    private func followPlayer() {
        guard isListening else { return }
        model.follow(chapter: app.player.chapterIndex, segment: app.player.segmentIndex)
    }

    @ViewBuilder
    private var content: some View {
        if let error = model.loadError {
            ContentUnavailableView("Не вдалося відкрити книгу", systemImage: "exclamationmark.triangle",
                                   description: Text(error))
        } else if model.document == nil {
            ProgressView("Відкриваємо…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                if model.book.format == .pdf && !isListening { pdfModePicker }
                if showsOriginalPDF {
                    PDFReaderView(url: app.library.fileURL(for: model.book), page: model.pdfPage,
                                  jump: model.pdfJump, invert: theme.isDark) { page in
                        model.pdfPageChanged(page)
                    }
                } else {
                    textReader
                }
            }
            .overlay(alignment: .bottom) {
                if let selection = model.selectedWord {
                    WordCardView(selection: selection, book: model.book,
                                 sourceLanguage: model.document?.languageCode) {
                        model.selectedWord = nil
                    }
                    .id(selection.id)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }

    private var pdfModePicker: some View {
        @Bindable var settings = app.settings
        return Picker("Режим PDF", selection: $settings.pdfShowsOriginal) {
            Text("Оригінал").tag(true)
            Text("Текст").tag(false)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.vertical, 6)
    }

    private var textReader: some View {
        @Bindable var model = self.model
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: settings.fontSize * 0.9) {
                    if let chapter = model.chapter {
                        if chapter.segments.isEmpty {
                            Text("На цих сторінках немає тексту. Перегляньте їх у режимі «Оригінал».")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(chapter.segments) { segment in
                            row(segment, in: chapter)
                        }
                        chapterNavigation
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, settings.margin)
                .padding(.vertical, 16)
            }
            .scrollPosition(id: $model.visibleSegment)
            .onChange(of: model.visibleSegment) { _, segment in
                if let segment { model.topSegmentChanged(to: segment) }
            }
            .onChange(of: model.scrollRequest, initial: true) { _, request in
                guard let request else { return }
                let anchor: UnitPoint = isListening ? UnitPoint(x: 0.5, y: 0.25) : .top
                DispatchQueue.main.async {
                    withAnimation(isListening ? .easeInOut(duration: 0.4) : nil) {
                        proxy.scrollTo(request.segment, anchor: anchor)
                    }
                }
            }
        }
        .id(model.chapterIndex)
    }

    private func row(_ segment: TextSegment, in chapter: BookChapter) -> some View {
        let isSpoken = isListening && app.player.chapterIndex == chapter.id && app.player.segmentIndex == segment.id
        return SegmentView(
            segment: segment,
            wordRanges: settings.displayMode == .original ? [] : model.wordRanges(for: segment),
            translation: model.translations[segment.id],
            isTranslating: model.pending.contains(segment.id),
            failure: model.failures[segment.id],
            isRevealed: model.revealed.contains(segment.id),
            highlight: isSpoken ? SpeechHighlight(sentence: app.player.sentenceRange, word: app.player.wordRange) : nil,
            onReveal: {
                app.tracker.userInteracted()
                model.revealed.insert(segment.id)
                model.translate(segment)
            },
            onHide: { model.revealed.remove(segment.id) },
            onRetry: { model.translate(segment) },
            onWord: { range in select(range, in: segment) }
        )
        .id(segment.id)
        .contextMenu {
            Button { model.listen(from: segment.id) } label: {
                Label("Слухати звідси", systemImage: "headphones")
            }
            Button { model.addBookmark(segment: segment.id) } label: {
                Label("Додати закладку", systemImage: "bookmark")
            }
            Button { UIPasteboard.general.string = segment.text } label: {
                Label("Скопіювати", systemImage: "doc.on.doc")
            }
            if settings.displayMode != .original {
                Button {
                    model.revealed.insert(segment.id)
                    model.retranslate(segment)
                } label: {
                    Label("Перекласти заново", systemImage: "arrow.triangle.2.circlepath")
                }
            }
        }
        .task(id: "\(settings.displayMode.rawValue)-\(settings.targetLanguage)-\(settings.provider.rawValue)") {
            if settings.displayMode == .parallel { model.autoTranslate(segment) }
        }
    }

    private func select(_ range: NSRange, in segment: TextSegment) {
        let source = segment.text as NSString
        guard range.location + range.length <= source.length else { return }
        let sentence = TextTools.sentenceRanges(in: segment.text)
            .first { NSLocationInRange(range.location, $0) }
            .map { source.substring(with: $0) } ?? segment.text
        app.tracker.userInteracted()
        withAnimation { model.selectedWord = WordSelection(word: source.substring(with: range), sentence: sentence) }
    }

    private var chapterNavigation: some View {
        let count = model.document?.chapters.count ?? 0
        return HStack {
            if model.chapterIndex > 0 {
                Button("← Попередній") { model.go(toChapter: model.chapterIndex - 1) }
            }
            Spacer()
            if model.chapterIndex + 1 < count {
                Button("Наступний розділ →") { model.go(toChapter: model.chapterIndex + 1) }
            } else {
                Label("Кінець книги", systemImage: "checkmark.seal")
                    .foregroundStyle(.secondary)
                    // Коротка затримка, щоб випадкове відкриття кінця не зараховувало книгу.
                    .task {
                        try? await Task.sleep(for: .seconds(8))
                        if !Task.isCancelled { model.reachedEndOfBook() }
                    }
            }
        }
        .buttonStyle(.bordered)
        .padding(.top, 24)
        .id(-1)
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { showingContents = true } label: {
                Label("Зміст і закладки", systemImage: "list.bullet")
            }
            .disabled(model.document == nil)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { model.toggleAudiobook() } label: {
                Label("Аудіокнига", systemImage: isListening ? "headphones.circle.fill" : "headphones")
            }
            .disabled((model.document?.totalSegments ?? 0) == 0)
            displayMenu
            Button { showingAppearance = true } label: {
                Label("Вигляд", systemImage: "textformat.size")
            }
        }
    }

    private var displayMenu: some View {
        @Bindable var settings = app.settings
        return Menu {
            Picker("Режим", selection: $settings.displayMode) {
                ForEach(ReaderDisplayMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.symbol).tag(mode)
                }
            }
            Picker("Мова перекладу", selection: $settings.targetLanguage) {
                ForEach(TranslationLanguage.all) { Text($0.name).tag($0.code) }
            }
            .pickerStyle(.menu)
            Button { model.translateChapter() } label: {
                Label("Перекласти весь розділ", systemImage: "square.and.arrow.down")
            }
            .disabled(settings.displayMode == .original)
        } label: {
            Label("Переклад", systemImage: "character.bubble")
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        if isListening {
            AudioControlBar(language: model.document?.languageCode ?? "en")
        }
    }
}
