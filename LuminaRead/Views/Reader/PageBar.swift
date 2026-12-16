import PDFKit
import SwiftUI

/// Нижня панель читалки: номер сторінки, гортання, закладка, поворот PDF.
struct PageBar: View {
    /// Номер поточної сторінки від нуля.
    let page: Int
    let count: Int
    let isBookmarked: Bool
    /// Лише для оригіналу PDF.
    let onRotate: ((Int, PDFRotationScope) -> Void)?
    let onSelect: (Int) -> Void
    let onBookmark: () -> Void
    let onNavigator: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            if let onRotate {
                Menu {
                    Button { onRotate(270, .page) } label: { Label("Ця сторінка — ліворуч", systemImage: "rotate.left") }
                    Button { onRotate(90, .page) } label: { Label("Ця сторінка — праворуч", systemImage: "rotate.right") }
                    Button { onRotate(270, .following) } label: {
                        Label("Ця й наступні — ліворуч", systemImage: "arrow.down.right.and.arrow.up.left")
                    }
                    Button { onRotate(90, .following) } label: {
                        Label("Ця й наступні — праворуч", systemImage: "arrow.down.right.and.arrow.up.left")
                    }
                    Button { onRotate(270, .all) } label: {
                        Label("Усі сторінки — ліворуч", systemImage: "square.stack")
                    }
                    Button { onRotate(90, .all) } label: {
                        Label("Усі сторінки — праворуч", systemImage: "square.stack")
                    }
                    Button { onRotate(270, .landscape) } label: {
                        Label("Усі горизонтальні — ліворуч", systemImage: "rectangle.portrait.rotate")
                    }
                } label: {
                    icon("rotate.left")
                } primaryAction: {
                    // Дотик одразу повертає; утримання відкриває решту варіантів.
                    onRotate(270, .page)
                }
                .accessibilityLabel("Повернути сторінку")
            }

            button("Попередня сторінка", "chevron.left") { onSelect(page - 1) }
                .disabled(page <= 0)

            Button(action: onNavigator) {
                Text("\(page + 1) із \(count)")
                    .font(.subheadline.monospacedDigit().weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("Номер сторінки")

            button("Наступна сторінка", "chevron.right") { onSelect(page + 1) }
                .disabled(page + 1 >= count)

            button(isBookmarked ? "Прибрати закладку" : "Додати закладку",
                   isBookmarked ? "bookmark.fill" : "bookmark", action: onBookmark)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(.regularMaterial)
    }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.body.weight(.medium)).frame(width: 44, height: 36)
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { icon(symbol) }
            .accessibilityLabel(title)
    }
}

/// Перехід на сторінку: повзунок, номер і мініатюри для PDF.
struct PageNavigatorSheet: View {
    let count: Int
    let session: PDFSession?
    let onSelect: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var target: Double
    @State private var typed = ""

    init(page: Int, count: Int, session: PDFSession?, onSelect: @escaping (Int) -> Void) {
        self.count = count
        self.session = session
        self.onSelect = onSelect
        _target = State(initialValue: Double(page + 1))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Text("Сторінка \(Int(target)) із \(count)")
                    .font(.title3.monospacedDigit().bold())
                if count > 1 {
                    Slider(value: $target, in: 1...Double(count), step: 1)
                }
                HStack {
                    TextField("Номер сторінки", text: $typed)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: typed) { _, value in
                            if let number = Int(value), number >= 1, number <= count { target = Double(number) }
                        }
                    Button("Перейти") { open(Int(target) - 1) }
                        .buttonStyle(.borderedProminent)
                }
                if let session {
                    thumbnails(session)
                } else {
                    Spacer()
                }
            }
            .padding()
            .navigationTitle("Перехід на сторінку")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрити") { dismiss() }
                }
            }
        }
        .presentationDetents(session == nil ? [.medium] : [.large])
    }

    private func thumbnails(_ session: PDFSession) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 12)], spacing: 14) {
                    ForEach(0..<count, id: \.self) { index in
                        Button { open(index) } label: {
                            VStack(spacing: 4) {
                                PDFThumbnail(session: session, index: index)
                                    .frame(height: 124)
                                    .overlay {
                                        if index == Int(target) - 1 {
                                            RoundedRectangle(cornerRadius: 4).stroke(Color.accentColor, lineWidth: 3)
                                        }
                                    }
                                Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.primary)
                            }
                        }
                        .buttonStyle(.plain)
                        .id(index)
                    }
                }
            }
            .onAppear { proxy.scrollTo(Int(target) - 1, anchor: .center) }
        }
    }

    private func open(_ index: Int) {
        onSelect(index)
        dismiss()
    }
}

private struct PDFThumbnail: View {
    let session: PDFSession
    let index: Int

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(.secondarySystemBackground)
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .task {
            image = session.page(index)?.thumbnail(of: CGSize(width: 240, height: 320), for: .cropBox)
        }
    }
}
