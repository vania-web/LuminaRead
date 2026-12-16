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
    @State private var showingNavigator = false
    @State private var showingAudioSearch = false
    @State private var isVisible = false

    init(model: ReaderModel) {
        _model = State(initialValue: model)
    }

    private var settings: AppSettings { app.settings }
    private var theme: ReaderTheme { settings.theme }
    private var isListening: Bool { app.player.bookID == model.book.id }

    private var showsOriginalPDF: Bool {
        model.book.format == .pdf && settings.pdfShowsOriginal && !isListening && model.pdf != nil
    }

    /// Текст гортається сторінками (а не суцільною стрічкою).
    private var isPaged: Bool { settings.pageTurning && !showsOriginalPDF }

    /// Номер поточної сторінки (від нуля) та їх кількість.
    private var pageNumber: (index: Int, count: Int) {
        if showsOriginalPDF { return (model.pdfPage, model.pdf?.count ?? 1) }
        return (model.textPage, max(1, model.pages.count))
    }

    private var isOnLastPage: Bool {
        guard model.document != nil, showsOriginalPDF || (isPaged && !model.pages.isEmpty) else { return false }
        return pageNumber.index + 1 >= pageNumber.count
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
            .sheet(isPresented: $showingContents) {
                ContentsSheet(model: model, originalPDF: showsOriginalPDF, paged: isPaged)
            }
            .sheet(isPresented: $showingAppearance) {
                AppearanceSheet(settings: app.settings)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showingNavigator) {
                PageNavigatorSheet(page: pageNumber.index, count: pageNumber.count,
                                   session: showsOriginalPDF ? model.pdf : nil, onSelect: selectPage)
            }
            .sheet(isPresented: $showingAudioSearch) {
                AudioSearchSheet(bookID: model.book.id, bookTitle: model.book.title)
            }
            .task { await model.load() }
            .task(id: isOnLastPage) {
                // Коротка затримка, щоб випадковий перехід у кінець не зараховував книгу.
                guard isOnLastPage else { return }
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled { model.reachedEndOfBook() }
            }
            .onAppear {
                isVisible = true
                app.tracker.startReading(bookID: model.book.id)
                if model.document != nil { model.reloadMarks() }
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
            .onChange(of: app.player.sentenceRange) { _, _ in if isPaged { followPlayer() } }
            .onChange(of: settings.targetLanguage) { _, _ in
                model.syncTranslationSettings()
                showTranslatableText()
            }
            .onChange(of: settings.displayMode) { _, _ in showTranslatableText() }
            .onChange(of: settings.provider) { _, _ in model.syncTranslationSettings() }
            .onChange(of: settings.pdfShowsOriginal) { _, original in model.syncAfterModeChange(showsOriginal: original) }
    }

    private func followPlayer() {
        guard isListening else { return }
        model.follow(chapter: app.player.chapterIndex, segment: app.player.segmentIndex,
                     location: app.player.sentenceRange?.location ?? 0, paged: settings.pageTurning)
    }

    /// Переклад видно лише в тексті, тому з оригіналу PDF переходимо туди.
    private func showTranslatableText() {
        if showsOriginalPDF && settings.displayMode != .original { settings.pdfShowsOriginal = false }
    }

    private func selectPage(_ index: Int) {
        if showsOriginalPDF {
            model.turnPDF(to: index)
        } else {
            model.turn(to: index)
        }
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
                if showsSameLanguageHint { sameLanguageHint }
                if showsOriginalPDF, let session = model.pdf {
                    originalReader(session)
                } else if settings.pageTurning {
                    pagedReader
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

    // MARK: - Мова перекладу

    private var showsSameLanguageHint: Bool {
        guard let language = model.document?.languageCode, !showsOriginalPDF, !isListening,
              settings.displayMode != .original else { return false }
        return language.prefix(2) == settings.targetLanguage.prefix(2)
    }

    private var sameLanguageHint: some View {
        let others = ["de", "en", "uk"].filter { $0 != settings.targetLanguage }.prefix(2)
        return VStack(spacing: 6) {
            Text("Книга вже цією мовою. Якою перекладати?")
                .font(.footnote)
                .foregroundStyle(theme.text)
            HStack {
                ForEach(Array(others), id: \.self) { code in
                    Button(TranslationLanguage.name(for: code)) { settings.targetLanguage = code }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    // MARK: - Сторінки

    private func originalReader(_ session: PDFSession) -> some View {
        PDFReaderView(
            session: session,
            page: model.pdfPage,
            revision: model.pdfRevision,
            invert: theme.isDark,
            marks: model.pdfMarks,
            background: UIColor(theme.background),
            onTurn: { model.turnPDF(to: $0) },
            onHighlight: { page, range, color, text in
                model.highlightPDF(page: page, range: range, color: color, text: text)
            },
            onRemoveHighlight: { model.removePDFHighlights(page: $0, range: $1) }
        )
        .task(id: model.pdfPage) { await model.straightenPDF() }
    }

    private var pagedReader: some View {
        GeometryReader { geometry in
            let layout = PageLayout(
                width: geometry.size.width - settings.margin * 2,
                height: geometry.size.height - TextPageView.verticalPadding * 2,
                font: settings.font, fontSize: settings.fontSize, lineSpacing: settings.lineSpacing,
                parallel: settings.displayMode == .parallel)
            Group {
                if model.pages.isEmpty {
                    ProgressView("Розкладаємо на сторінки…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    PageCurl(
                        count: model.pages.count,
                        index: min(model.textPage, model.pages.count - 1),
                        contentKey: "\(model.pagesRevision)|\(theme.rawValue)|\(settings.margin)",
                        makePage: makeTextPage,
                        onTurn: { model.turn(to: $0) })
                }
            }
            .task(id: layout) { await model.paginate(layout) }
        }
        .onAppear { model.syncTextPage() }
    }

    private func makeTextPage(_ index: Int) -> NumberedPage {
        let content = model.pages[safe: index].map { page in
            AnyView(TextPageView(model: model, app: app, page: page).environment(app.settings))
        }
        return HostedPage(pageNumber: index, background: UIColor(theme.background),
                          content: content ?? AnyView(theme.background))
    }

    // MARK: - Суцільна стрічка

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
                            ReaderRow(model: model, app: app, segment: segment, chapter: chapter.id,
                                      slice: NSRange(location: 0, length: segment.text.utf16.count))
                                .id(segment.id)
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

    // MARK: - Панелі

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
            Button { showingAudioSearch = true } label: {
                Label("Знайти аудіокнигу в інтернеті", systemImage: "globe")
            }
            displayMenu
            Button { showingAppearance = true } label: {
                Label("Вигляд", systemImage: "textformat.size")
            }
        }
    }

    private var displayMenu: some View {
        @Bindable var settings = app.settings
        // Найчастіші мови — одразу в меню, решта — у вкладеному списку.
        var quick = ["uk", "de", "en", "pl"]
        if !quick.contains(settings.targetLanguage) { quick.append(settings.targetLanguage) }
        return Menu {
            if showsOriginalPDF {
                Button {
                    if settings.displayMode == .original { settings.displayMode = .parallel }
                    settings.pdfShowsOriginal = false
                } label: {
                    Label("Перекласти (відкрити текст)", systemImage: "character.book.closed")
                }
            }
            Picker("Мова перекладу", selection: $settings.targetLanguage) {
                ForEach(quick, id: \.self) { Text(TranslationLanguage.name(for: $0)).tag($0) }
            }
            Picker("Інші мови", selection: $settings.targetLanguage) {
                ForEach(TranslationLanguage.all) { Text($0.name).tag($0.code) }
            }
            .pickerStyle(.menu)
            Picker("Режим", selection: $settings.displayMode) {
                ForEach(ReaderDisplayMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.symbol).tag(mode)
                }
            }
            Button { model.translateChapter() } label: {
                Label("Перекласти весь розділ", systemImage: "square.and.arrow.down")
            }
            .disabled(settings.displayMode == .original)
        } label: {
            Label("Переклад", systemImage: "character.bubble")
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            if app.external.bookID == model.book.id {
                ExternalAudioBar()
            }
            readerBar
        }
    }

    @ViewBuilder
    private var readerBar: some View {
        if isListening {
            AudioControlBar(language: model.document?.languageCode ?? "en")
        } else if model.document != nil && (showsOriginalPDF || isPaged) {
            PageBar(
                page: pageNumber.index,
                count: pageNumber.count,
                isBookmarked: !model.visibleBookmarks(originalPDF: showsOriginalPDF, paged: isPaged).isEmpty,
                onRotate: showsOriginalPDF ? { model.rotatePDF(by: $0, scope: $1) } : nil,
                onSelect: selectPage,
                onBookmark: { model.toggleBookmark(originalPDF: showsOriginalPDF, paged: isPaged) },
                onNavigator: { showingNavigator = true }
            )
            .environment(\.colorScheme, theme.colorScheme)
        }
    }
}
