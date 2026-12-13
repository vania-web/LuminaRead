import PDFKit
import SwiftUI
import UIKit

/// Оригінальні сторінки PDF: векторний рендеринг, масштабування, мініатюри, нічний режим.
struct PDFReaderView: UIViewRepresentable {
    let url: URL
    let page: Int
    /// Збільшується, коли треба перейти на `page` ззовні (зміст, закладки).
    let jump: Int
    let invert: Bool
    let onPageChange: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PDFContainerView {
        let view = PDFContainerView()
        view.pdfView.document = PDFDocument(url: url)
        context.coordinator.jump = jump
        context.coordinator.onPageChange = onPageChange
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.pageChanged(_:)),
                                               name: .PDFViewPageChanged, object: view.pdfView)
        let initialPage = page
        let coordinator = context.coordinator
        DispatchQueue.main.async {
            view.show(page: initialPage)
            coordinator.isReady = true
        }
        return view
    }

    func updateUIView(_ view: PDFContainerView, context: Context) {
        context.coordinator.onPageChange = onPageChange
        view.setInverted(invert)
        if context.coordinator.jump != jump {
            context.coordinator.jump = jump
            view.show(page: page)
        }
    }

    static func dismantleUIView(_ view: PDFContainerView, coordinator: Coordinator) {
        NotificationCenter.default.removeObserver(coordinator)
    }

    @MainActor
    final class Coordinator: NSObject {
        var jump = 0
        var isReady = false
        var onPageChange: (Int) -> Void = { _ in }

        @objc func pageChanged(_ notification: Notification) {
            guard isReady, let view = notification.object as? PDFView,
                  let current = view.currentPage, let document = view.document else { return }
            onPageChange(document.index(for: current))
        }
    }
}

final class PDFContainerView: UIView {
    let pdfView = PDFView()
    private let thumbnails = PDFThumbnailView()
    private let inversion = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical

        thumbnails.pdfView = pdfView
        thumbnails.layoutMode = .horizontal
        thumbnails.thumbnailSize = CGSize(width: 34, height: 46)

        // Біле накриття в режимі «різниця» інвертує кольори сторінки.
        inversion.backgroundColor = .white
        inversion.layer.compositingFilter = "differenceBlendMode"
        inversion.isUserInteractionEnabled = false
        inversion.isHidden = true

        for view in [pdfView, inversion, thumbnails] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            pdfView.topAnchor.constraint(equalTo: topAnchor),
            pdfView.leadingAnchor.constraint(equalTo: leadingAnchor),
            pdfView.trailingAnchor.constraint(equalTo: trailingAnchor),
            pdfView.bottomAnchor.constraint(equalTo: thumbnails.topAnchor),
            inversion.topAnchor.constraint(equalTo: pdfView.topAnchor),
            inversion.leadingAnchor.constraint(equalTo: pdfView.leadingAnchor),
            inversion.trailingAnchor.constraint(equalTo: pdfView.trailingAnchor),
            inversion.bottomAnchor.constraint(equalTo: pdfView.bottomAnchor),
            thumbnails.leadingAnchor.constraint(equalTo: leadingAnchor),
            thumbnails.trailingAnchor.constraint(equalTo: trailingAnchor),
            thumbnails.bottomAnchor.constraint(equalTo: bottomAnchor),
            thumbnails.heightAnchor.constraint(equalToConstant: 58),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) не використовується")
    }

    func setInverted(_ inverted: Bool) {
        inversion.isHidden = !inverted
    }

    func show(page index: Int) {
        guard let page = pdfView.document?.page(at: index) else { return }
        pdfView.go(to: page)
    }
}
