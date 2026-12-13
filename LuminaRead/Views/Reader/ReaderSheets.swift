import SwiftData
import SwiftUI
import UIKit

/// Зміст і закладки.
struct ContentsSheet: View {
    let model: ReaderModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Bookmark.createdAt, order: .reverse) private var allBookmarks: [Bookmark]
    @State private var showsBookmarks = false

    private var bookmarks: [Bookmark] {
        allBookmarks.filter { $0.bookID == model.book.id }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Розділ", selection: $showsBookmarks) {
                    Text("Зміст").tag(false)
                    Text("Закладки").tag(true)
                }
                .pickerStyle(.segmented)
                .padding()

                if showsBookmarks { bookmarkList } else { chapterList }
            }
            .navigationTitle(model.book.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрити") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        model.addBookmark(segment: model.topSegment)
                        showsBookmarks = true
                    } label: {
                        Label("Закладка тут", systemImage: "bookmark.fill")
                    }
                }
            }
        }
    }

    private var chapterList: some View {
        List(model.document?.chapters ?? []) { chapter in
            Button {
                model.go(toChapter: chapter.id)
                dismiss()
            } label: {
                HStack {
                    Text(chapter.title).foregroundStyle(.primary)
                    Spacer()
                    if chapter.id == model.chapterIndex {
                        Image(systemName: "checkmark")
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    @ViewBuilder
    private var bookmarkList: some View {
        if bookmarks.isEmpty {
            ContentUnavailableView("Закладок ще немає", systemImage: "bookmark",
                                   description: Text("Утримуйте абзац, щоб додати закладку."))
        } else {
            List {
                ForEach(bookmarks) { bookmark in
                    Button {
                        model.go(toChapter: bookmark.chapterIndex, segment: bookmark.segmentIndex)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.document?.chapters[safe: bookmark.chapterIndex]?.title ?? "")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(bookmark.snippet).lineLimit(3).foregroundStyle(.primary)
                        }
                    }
                }
                .onDelete { offsets in
                    let current = bookmarks
                    offsets.compactMap { current[safe: $0] }.forEach { context.delete($0) }
                }
            }
            .listStyle(.plain)
        }
    }
}

/// Шрифт, інтервали, теми та яскравість.
struct AppearanceSheet: View {
    @Bindable var settings: AppSettings
    @State private var brightness = 0.5

    private var screen: UIScreen? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.screen
    }

    var body: some View {
        Form {
            Section("Тема") {
                HStack {
                    ForEach(ReaderTheme.allCases) { theme in
                        Button { settings.theme = theme } label: {
                            VStack(spacing: 6) {
                                Circle()
                                    .fill(theme.background)
                                    .overlay { Text("Аа").foregroundStyle(theme.text) }
                                    .overlay {
                                        Circle().stroke(settings.theme == theme ? Color.accentColor : .gray.opacity(0.4),
                                                        lineWidth: settings.theme == theme ? 3 : 1)
                                    }
                                    .frame(width: 46, height: 46)
                                Text(theme.title).font(.caption2).foregroundStyle(.primary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Section("Шрифт") {
                Picker("Гарнітура", selection: $settings.font) {
                    ForEach(ReaderFont.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                slider("Розмір", value: $settings.fontSize, range: 14...32)
                slider("Інтерліньяж", value: $settings.lineSpacing, range: 0...18)
                slider("Поля", value: $settings.margin, range: 8...44)
            }
            Section("Яскравість") {
                HStack {
                    Image(systemName: "sun.min")
                    Slider(value: $brightness, in: 0...1)
                    Image(systemName: "sun.max")
                }
            }
        }
        .onAppear { brightness = Double(screen?.brightness ?? 0.5) }
        .onChange(of: brightness) { _, value in screen?.brightness = CGFloat(value) }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title).frame(width: 100, alignment: .leading)
            Slider(value: value, in: range, step: 1)
            Text("\(Int(value.wrappedValue))").monospacedDigit().frame(width: 30)
        }
    }
}
