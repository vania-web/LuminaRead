import SwiftUI
import UIKit

/// Сторінка з відомим номером.
protocol NumberedPage: UIViewController {
    var pageNumber: Int { get }
    /// `false`, коли жест зайнятий самою сторінкою (масштаб, виділення).
    var allowsTurning: Bool { get }
}

/// Перегортання сторінок із загином аркуша, як у паперовій книзі.
struct PageCurl: UIViewControllerRepresentable {
    let count: Int
    let index: Int
    /// Зміна ключа перебудовує поточну сторінку (інша розкладка чи оформлення).
    let contentKey: String
    let makePage: (Int) -> NumberedPage
    let onTurn: (Int) -> Void
    /// Оновлює вже показану сторінку без її перебудови.
    var refresh: (NumberedPage) -> Void = { _ in }

    private var fullKey: String { "\(count)|\(contentKey)" }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let controller = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal)
        controller.dataSource = context.coordinator
        controller.delegate = context.coordinator
        controller.isDoubleSided = false
        // Системний делегат не дає гортати туди, де сторінки немає; його відповідь треба зберегти.
        context.coordinator.systemDelegate = controller.gestureRecognizers.first?.delegate
        controller.gestureRecognizers.forEach { $0.delegate = context.coordinator }
        context.coordinator.controller = controller
        context.coordinator.show(index, animated: false)
        return controller
    }

    func updateUIViewController(_ controller: UIPageViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.sync()
    }

    @MainActor
    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate,
                             UIGestureRecognizerDelegate {
        var parent: PageCurl
        weak var controller: UIPageViewController?
        weak var systemDelegate: UIGestureRecognizerDelegate?
        private var isTurning = false
        private var shownKey = ""

        init(parent: PageCurl) {
            self.parent = parent
        }

        private var current: NumberedPage? { controller?.viewControllers?.first as? NumberedPage }

        /// Приводить екран у відповідність до `parent`, якщо зараз нічого не гортається.
        func sync() {
            guard !isTurning else { return }
            if shownKey != parent.fullKey {
                show(parent.index, animated: false)
            } else if current?.pageNumber != parent.index {
                show(parent.index, animated: true)
            } else if let current {
                parent.refresh(current)
            }
        }

        func show(_ index: Int, animated: Bool) {
            guard let controller, index >= 0, index < parent.count else { return }
            let direction: UIPageViewController.NavigationDirection =
                index >= (current?.pageNumber ?? 0) ? .forward : .reverse
            shownKey = parent.fullKey
            isTurning = animated
            controller.setViewControllers([parent.makePage(index)], direction: direction,
                                          animated: animated) { [weak self] _ in
                guard animated, let self else { return }
                self.isTurning = false
                // Поки гортали, могли попросити іншу сторінку.
                self.sync()
            }
        }

        func pageViewController(_ pageViewController: UIPageViewController,
                                viewControllerBefore viewController: UIViewController) -> UIViewController? {
            guard let page = viewController as? NumberedPage, page.pageNumber > 0 else { return nil }
            return parent.makePage(page.pageNumber - 1)
        }

        func pageViewController(_ pageViewController: UIPageViewController,
                                viewControllerAfter viewController: UIViewController) -> UIViewController? {
            guard let page = viewController as? NumberedPage, page.pageNumber + 1 < parent.count else { return nil }
            return parent.makePage(page.pageNumber + 1)
        }

        func pageViewController(_ pageViewController: UIPageViewController,
                                willTransitionTo pendingViewControllers: [UIViewController]) {
            isTurning = true
        }

        func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            isTurning = false
            if completed, let page = current { parent.onTurn(page.pageNumber) }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            // Дотик гортає лише біля самого краю, щоб не заважати словам.
            guard gestureRecognizer is UITapGestureRecognizer, let view = gestureRecognizer.view else { return true }
            let x = touch.location(in: view).x
            return x < 20 || x > view.bounds.width - 20
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let page = current, page.allowsTurning,
                  hasNeighbour(for: gestureRecognizer, at: page.pageNumber) else { return false }
            return systemDelegate?.gestureRecognizerShouldBegin?(gestureRecognizer) ?? true
        }

        /// Без сусідньої сторінки жест не повинен починатися: інакше UIKit аварійно закриває застосунок.
        private func hasNeighbour(for gesture: UIGestureRecognizer, at page: Int) -> Bool {
            let isFirst = page <= 0
            let isLast = page + 1 >= parent.count
            if let pan = gesture as? UIPanGestureRecognizer {
                let velocity = pan.velocity(in: pan.view).x
                // Рух праворуч веде назад, ліворуч — уперед.
                if isFirst && velocity >= 0 { return false }
                if isLast && velocity <= 0 { return false }
            } else if let view = gesture.view {
                let back = gesture.location(in: view).x < view.bounds.width / 2
                if back ? isFirst : isLast { return false }
            }
            return true
        }

        /// Жести самої сторінки (прокручування, PDF) не повинні забирати перегортання.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            gestureRecognizer is UIPanGestureRecognizer
        }
    }
}

/// Сторінка з вмістом SwiftUI.
final class HostedPage: UIHostingController<AnyView>, NumberedPage {
    let pageNumber: Int

    init(pageNumber: Int, background: UIColor, content: AnyView) {
        self.pageNumber = pageNumber
        super.init(rootView: content)
        view.backgroundColor = background
    }

    @available(*, unavailable)
    @MainActor required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) не використовується")
    }

    var allowsTurning: Bool { !Self.hasSelection(in: view) }

    private static func hasSelection(in view: UIView) -> Bool {
        if let text = view as? UITextView, text.selectedRange.length > 0 { return true }
        return view.subviews.contains(where: hasSelection)
    }
}
