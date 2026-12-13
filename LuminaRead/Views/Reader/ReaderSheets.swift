import SwiftData
import SwiftUI
import UIKit

/// Зміст, закладки та виділення.
struct ContentsSheet: View {
    let model: ReaderModel
    let originalPDF: Bool
    let paged: Bool

    private enum ContentsTab: String, CaseIterable, Identifiable {
        case contents = "Зміст"
        case bookmarks = "Закладки"
        case highlights = "Виділення"

        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var section = ContentsTab.contents

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Розділ", selection: $section) {
                    ForEach(ContentsTab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding()

                switch section {
                case .contents: chapterList
                case .bookmarks: bookmarkList
                case .highlights: highlightList
                }
            }
            .navigationTitle(model.book.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрити") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        model.addBookmarkHere(originalPDF: originalPDF, paged: paged)
                        section = .bookmarks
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
        if model.bookmarks.isEmpty {
            ContentUnavailableView("Закладок ще немає", systemImage: "bookmark",
                                   description: Text("Торкніться прапорця внизу сторінки."))
        } else {
            List {
                ForEach(model.bookmarks) { bookmark in
                    Button {
                        model.open(bookmark)
                        dismiss()
                    } label: {
                        row(title: title(chapter: bookmark.chapterIndex, page: bookmark.pageIndex),
                            text: bookmark.snippet, color: nil)
                    }
                }
                .onDelete { offsets in
                    let current = model.bookmarks
                    offsets.compactMap { current[safe: $0] }.forEach { model.delete($0) }
                }
            }
            .listStyle(.plain)
        }
    }

    @ViewBuilder
    private var highlightList: some View {
        if model.highlights.isEmpty {
            ContentUnavailableView("Виділень ще немає", systemImage: "highlighter",
                                   description: Text("Утримуйте слово, розтягніть виділення та оберіть колір."))
        } else {
            List {
                ForEach(model.highlights) { highlight in
                    Button {
                        model.open(highlight)
                        dismiss()
                    } label: {
                        row(title: title(chapter: highlight.chapterIndex, page: highlight.pageIndex),
                            text: highlight.snippet, color: Color(uiColor: highlight.color.uiColor))
                    }
                }
                .onDelete { offsets in
                    let current = model.highlights
                    offsets.compactMap { current[safe: $0] }.forEach { model.delete($0) }
                }
            }
            .listStyle(.plain)
        }
    }

    private func title(chapter: Int, page: Int?) -> String {
        if let page { return "Сторінка PDF \(page + 1)" }
        return model.document?.chapters[safe: chapter]?.title ?? ""
    }

    private func row(title: String, text: String, color: Color?) -> some View {
        HStack(spacing: 10) {
            if let color {
                Capsule().fill(color).frame(width: 5)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                if !text.isEmpty {
                    Text(text).lineLimit(3).foregroundStyle(.primary)
                }
            }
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
            Section("Сторінки") {
                Toggle("Гортати сторінками", isOn: $settings.pageTurning)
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
