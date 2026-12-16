import PDFKit
import SwiftUI
import UIKit

/// Виділення на сторінці оригіналу.
struct PDFMark: Equatable {
    let page: Int
    let range: NSRange
    let color: HighlightColor
}

/// Які сторінки повертає команда повороту.
enum PDFRotationScope {
    case page, following, all, landscape
}

/// Відкритий PDF: сторінки з виправленим поворотом.
@MainActor
final class PDFSession {
    private let document: PDFDocument
    private let key: String
    /// Поворот, заданий користувачем, поверх автоматичного.
    private var manual: [Int: Int]
    private var baseRotation: [Int: Int] = [:]
    /// Повороти, знайдені за зображенням сканованих сторінок.
    private var scanned: [Int: Int]
    private var checking: Set<Int> = []
    private let scanKey: String
    private(set) var revision = 0

    init?(url: URL, bookID: UUID) {
        guard let document = PDFDocument(url: url) else { return nil }
        self.document = document
        key = "pdfRotation-\(bookID.uuidString)"
        let stored = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
        manual = Self.pages(stored)
        scanKey = "pdfScan-\(bookID.uuidString)"
        scanned = Self.pages(UserDefaults.standard.dictionary(forKey: scanKey) as? [String: Int] ?? [:])
    }

    var count: Int { document.pageCount }

    func page(_ index: Int) -> PDFPage? {
        guard let page = document.page(at: index) else { return nil }
        if baseRotation[index] == nil {
            // Спершу матриці тексту, а коли вони нічого не кажуть (напр., текст у XObject) — символи.
            baseRotation[index] = scanned[index]
                ?? page.pageRef.flatMap(PDFTextDirection.rotation(of:))
                ?? Self.readingRotation(page) ?? page.rotation
        }
        page.rotation = ((baseRotation[index] ?? 0) + (manual[index] ?? 0)) % 360
        return page
    }

    /// Вирівнює горизонтально лежачу сторінку за напрямком тексту на зображенні.
    /// Повертає `true`, якщо поворот змінився.
    func straighten(_ index: Int) async -> Bool {
        guard index >= 0, index < count, manual[index] == nil, scanned[index] == nil,
              !checking.contains(index), let page = page(index), Self.isLandscape(page),
              let image = page.thumbnail(of: CGSize(width: 1100, height: 1100), for: .cropBox).cgImage
        else { return false }
        checking.insert(index)
        let current = page.rotation
        let correction = await Task.detached(priority: .userInitiated) {
            PDFScanDirection.correction(for: image)
        }.value
        checking.remove(index)
        // Поки розпізнавали, сторінку могли повернути вручну.
        guard manual[index] == nil else { return false }

        let rotation = (current + (correction ?? 0)) % 360
        scanned[index] = rotation
        baseRotation[index] = rotation
        UserDefaults.standard.set(Self.stored(scanned), forKey: scanKey)
        guard rotation != current else { return false }
        revision += 1
        return true
    }

    private static func isLandscape(_ page: PDFPage) -> Bool {
        let bounds = page.bounds(for: .cropBox)
        return page.rotation % 180 != 0 ? bounds.height > bounds.width : bounds.width > bounds.height
    }

    private static func pages(_ stored: [String: Int]) -> [Int: Int] {
        Dictionary(uniqueKeysWithValues: stored.compactMap { item in Int(item.key).map { ($0, item.value) } })
    }

    private static func stored(_ pages: [Int: Int]) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: pages.map { (String($0.key), $0.value) })
    }

    func rotate(page index: Int, by degrees: Int) {
        manual[index] = ((manual[index] ?? 0) + degrees + 360) % 360
        save()
    }

    /// Повертає потрібні сторінки відносно сторінки `current`.
    func rotate(_ scope: PDFRotationScope, from current: Int, by degrees: Int) {
        switch scope {
        case .page:
            rotate(page: current, by: degrees)
        case .following:
            turn(Array(max(0, current)..<count), by: degrees)
        case .all:
            turn(Array(0..<count), by: degrees)
        case .landscape:
            rotateLandscapePages(by: degrees)
        }
    }

    private func turn(_ indices: [Int], by degrees: Int) {
        for index in indices { manual[index] = ((manual[index] ?? 0) + degrees + 360) % 360 }
        save()
    }

    /// Для сканів, де боком лежить багато сторінок, а напрямок тексту визначити не вдалося.
    func rotateLandscapePages(by degrees: Int) {
        for index in 0..<count {
            guard let page = page(index) else { continue }
            if Self.isLandscape(page) { manual[index] = ((manual[index] ?? 0) + degrees + 360) % 360 }
        }
        save()
    }

    private func save() {
        revision += 1
        UserDefaults.standard.set(Self.stored(manual), forKey: key)
    }

    /// Поворот, за якого текстовий шар читається зліва направо; `nil`, якщо тексту замало.
    static func readingRotation(_ page: PDFPage) -> Int? {
        let count = page.numberOfCharacters
        guard count > 20 else { return nil }
        var votes: [Int: Int] = [:]
        var total = 0
        var index = 0
        let step = max(1, count / 120)
        while index + 1 < count && total < 100 {
            let first = page.characterBounds(at: index)
            let second = page.characterBounds(at: index + 1)
            index += step
            guard first.width > 0, first.height > 0, second.width > 0, second.height > 0 else { continue }
            let dx = second.midX - first.midX
            let dy = second.midY - first.midY
            let reach = 2 * max(first.width, first.height)
            // Переноси рядків і пропуски не враховуємо.
            guard abs(dx) + abs(dy) > 0.5, abs(dx) < reach, abs(dy) < reach else { continue }
            let direction = abs(dx) >= abs(dy) ? (dx > 0 ? 0 : 180) : (dy > 0 ? 90 : 270)
            votes[direction, default: 0] += 1
            total += 1
        }
        guard total >= 12, let best = votes.max(by: { $0.value < $1.value }),
              best.value * 10 >= total * 7 else { return nil }
        return best.key
    }
}

/// Оригінальні сторінки PDF: перегортання, масштабування, виділення, нічний режим.
struct PDFReaderView: View {
    let session: PDFSession
    let page: Int
    let revision: Int
    let invert: Bool
    let marks: [PDFMark]
    let background: UIColor
    let onTurn: (Int) -> Void
    let onHighlight: (Int, NSRange, HighlightColor, String) -> Void
    let onRemoveHighlight: (Int, NSRange) -> Void

    var body: some View {
        PageCurl(
            count: session.count,
            index: min(max(0, page), max(0, session.count - 1)),
            contentKey: "\(revision)|\(invert)|\(background)",
            makePage: { index in
                PDFPageController(pageNumber: index, page: session.page(index), invert: invert, background: background,
                                  marks: marks.filter { $0.page == index },
                                  onHighlight: { onHighlight(index, $0, $1, $2) },
                                  onRemove: { onRemoveHighlight(index, $0) })
            },
            onTurn: onTurn,
            // Нові виділення домальовуються на відкритій сторінці: масштаб зберігається.
            refresh: { current in
                guard let controller = current as? PDFPageController else { return }
                controller.apply(marks.filter { $0.page == controller.pageNumber })
            }
        )
    }
}

final class PDFPageController: UIViewController, NumberedPage {
    let pageNumber: Int
    private let pdfView = HighlightingPDFView()
    private var shownPage: PDFPage?
    private var annotations: [PDFAnnotation] = []
    private let invert: Bool
    private let background: UIColor

    init(pageNumber: Int, page: PDFPage?, invert: Bool, background: UIColor, marks: [PDFMark],
         onHighlight: @escaping (NSRange, HighlightColor, String) -> Void,
         onRemove: @escaping (NSRange) -> Void) {
        self.pageNumber = pageNumber
        self.invert = invert
        // Під інверсією світле тло стає темним.
        self.background = invert ? UIColor(white: 0.9, alpha: 1) : background
        super.init(nibName: nil, bundle: nil)

        // Окремий документ з однією сторінкою: PDFView не зможе перейти на іншу сам.
        let single = PDFDocument()
        if let copy = page?.copy() as? PDFPage {
            copy.rotation = page?.rotation ?? 0
            single.insert(copy, at: 0)
            shownPage = copy
        }
        pdfView.document = single
        pdfView.onHighlight = onHighlight
        pdfView.onRemove = onRemove
        apply(marks)
    }

    /// Замінює виділення на сторінці, якщо вони змінилися.
    func apply(_ marks: [PDFMark]) {
        guard let shownPage, marks != pdfView.marks else { return }
        annotations.forEach { shownPage.removeAnnotation($0) }
        annotations = marks.flatMap { mark in
            (shownPage.selection(for: mark.range)?.selectionsByLine() ?? []).map { line in
                let annotation = PDFAnnotation(bounds: line.bounds(for: shownPage), forType: .highlight,
                                               withProperties: nil)
                annotation.color = mark.color.uiColor.withAlphaComponent(0.45)
                return annotation
            }
        }
        annotations.forEach { shownPage.addAnnotation($0) }
        pdfView.marks = marks
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) не використовується")
    }

    var allowsTurning: Bool {
        // До першого компонування масштаб «за розміром» ще нульовий.
        let fit = pdfView.scaleFactorForSizeToFit
        return (fit <= 0 || pdfView.scaleFactor <= fit * 1.05)
            && (pdfView.currentSelection?.string ?? "").isEmpty
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = background
        pdfView.displayMode = .singlePage
        pdfView.autoScales = true
        pdfView.backgroundColor = background
        pdfView.frame = view.bounds
        pdfView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(pdfView)

        // PDFKit аварійно завершується, коли служби доступності розбирають вміст сторінки
        // з виділенням, тому віддаємо їм лише її текст.
        pdfView.accessibilityElementsHidden = true
        view.isAccessibilityElement = true
        view.accessibilityLabel = shownPage?.string

        if invert {
            // Біле накриття в режимі «різниця» інвертує кольори сторінки.
            let inversion = UIView(frame: view.bounds)
            inversion.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            inversion.backgroundColor = .white
            inversion.layer.compositingFilter = "differenceBlendMode"
            inversion.isUserInteractionEnabled = false
            view.addSubview(inversion)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Без «пружини» горизонтальний жест дістається перегортанню.
        pdfView.subviews.compactMap { $0 as? UIScrollView }.forEach { $0.bounces = false }
    }
}

/// PDFView з кольоровим виділенням у меню виділеного тексту.
final class HighlightingPDFView: PDFView {
    var marks: [PDFMark] = []
    var onHighlight: (NSRange, HighlightColor, String) -> Void = { _, _, _ in }
    var onRemove: (NSRange) -> Void = { _ in }

    private var selectedRange: NSRange? {
        guard let selection = currentSelection, let page = selection.pages.first,
              selection.numberOfTextRanges(on: page) > 0 else { return nil }
        var result = selection.range(at: 0, on: page)
        for index in 1..<max(1, selection.numberOfTextRanges(on: page)) {
            result = NSUnionRange(result, selection.range(at: index, on: page))
        }
        return result.length > 0 ? result : nil
    }

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system != .main, let range = selectedRange else { return }
        let text = currentSelection?.string ?? ""
        var items: [UIMenuElement] = HighlightColor.allCases.map { color in
            UIAction(title: color.title, image: color.menuImage) { [weak self] _ in
                self?.clearSelection()
                self?.onHighlight(range, color, text)
            }
        }
        if marks.contains(where: { NSIntersectionRange($0.range, range).length > 0 }) {
            items.append(UIAction(title: "Прибрати виділення", image: UIImage(systemName: "eraser")) { [weak self] _ in
                self?.clearSelection()
                self?.onRemove(range)
            })
        }
        builder.insertChild(UIMenu(options: .displayInline, children: items), atStartOfMenu: .root)
    }
}
