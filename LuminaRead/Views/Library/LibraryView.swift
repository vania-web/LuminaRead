import SwiftData
import SwiftUI
import UniformTypeIdentifiers

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all, reading, unread, finished

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "Усі"
        case .reading: return "Читаю"
        case .unread: return "Не розпочаті"
        case .finished: return "Прочитані"
        }
    }

    func includes(_ book: BookRecord) -> Bool {
        switch self {
        case .all: return true
        case .reading: return book.finishedAt == nil && book.progress > 0
        case .unread: return book.finishedAt == nil && book.progress == 0
        case .finished: return book.finishedAt != nil
        }
    }
}

struct LibraryView: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \BookRecord.addedAt, order: .reverse) private var books: [BookRecord]
    @State private var search = ""
    @State private var filter = LibraryFilter.all
    @State private var showingImporter = false
    @State private var bookToDelete: BookRecord?

    private var importTypes: [UTType] {
        var types: [UTType] = [.epub, .pdf, .plainText, .html]
        for ext in ["fb2", "md"] {
            if let type = UTType(filenameExtension: ext) { types.append(type) }
        }
        return types
    }

    private var visibleBooks: [BookRecord] {
        books.filter { book in
            filter.includes(book) && (search.isEmpty
                || book.title.localizedCaseInsensitiveContains(search)
                || book.author.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    TodaySummaryCard()
                    Picker("Статус", selection: $filter) {
                        ForEach(LibraryFilter.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    if visibleBooks.isEmpty {
                        ContentUnavailableView("Тут порожньо", systemImage: "books.vertical",
                                               description: Text("Додайте книгу або змініть фільтр."))
                    } else if app.settings.libraryShowsGrid {
                        grid
                    } else {
                        list
                    }
                }
                .padding()
            }
            .navigationTitle("Бібліотека")
            .searchable(text: $search, prompt: "Назва або автор")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Label("Налаштування", systemImage: "gearshape")
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        app.settings.libraryShowsGrid.toggle()
                    } label: {
                        Label("Вигляд", systemImage: app.settings.libraryShowsGrid ? "list.bullet" : "square.grid.2x2")
                    }
                    Button {
                        showingImporter = true
                    } label: {
                        Label("Додати книгу", systemImage: "plus")
                    }
                }
            }
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: importTypes,
                          allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls):
                    Task { await app.importFiles(urls, openFirst: false) }
                case .failure(let error):
                    app.errorMessage = error.localizedDescription
                }
            }
            .overlay {
                if app.isImporting {
                    ProgressView("Додаємо книгу…")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .confirmationDialog("Видалити книгу?", isPresented: deleteShown, titleVisibility: .visible,
                                presenting: bookToDelete) { book in
                Button("Видалити «\(book.title)»", role: .destructive) { app.delete(book) }
            } message: { _ in
                Text("Файл, закладки та переклади буде видалено. Статистика читання залишиться.")
            }
        }
    }

    private var deleteShown: Binding<Bool> {
        Binding(get: { bookToDelete != nil }, set: { if !$0 { bookToDelete = nil } })
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 16, alignment: .top)], spacing: 20) {
            ForEach(visibleBooks) { book in
                Button { app.open(book) } label: { BookGridCell(book: book) }
                    .buttonStyle(.plain)
                    .contextMenu { menu(for: book) }
            }
        }
    }

    private var list: some View {
        LazyVStack(spacing: 12) {
            ForEach(visibleBooks) { book in
                Button { app.open(book) } label: { BookRow(book: book) }
                    .buttonStyle(.plain)
                    .contextMenu { menu(for: book) }
            }
        }
    }

    @ViewBuilder
    private func menu(for book: BookRecord) -> some View {
        Button {
            book.finishedAt = book.finishedAt == nil ? .now : nil
            app.achievements.evaluate()
        } label: {
            Label(book.finishedAt == nil ? "Позначити прочитаною" : "Зняти позначку", systemImage: "checkmark.circle")
        }
        Button(role: .destructive) {
            bookToDelete = book
        } label: {
            Label("Видалити", systemImage: "trash")
        }
    }
}
