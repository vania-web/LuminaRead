import CoreGraphics
import Foundation

/// Напрямок тексту на сторінці PDF за матрицями в потоці вмісту.
///
/// Прямокутники символів із PDFKit для повернутого тексту ненадійні, тому
/// читаємо самі команди сторінки: `cm`, `Tm` та виведення рядків.
enum PDFTextDirection {
    private final class State {
        var matrix = CGAffineTransform.identity
        var saved: [CGAffineTransform] = []
        var textMatrix = CGAffineTransform.identity
        /// Кількість рядків для кожного кута: 0, 90, 180, 270.
        var votes: [Int: Int] = [:]

        func show() {
            let combined = textMatrix.concatenating(matrix)
            guard abs(combined.a) + abs(combined.b) > 0 else { return }
            let angle = atan2(combined.b, combined.a) * 180 / .pi
            let quarter = (Int((angle / 90).rounded()) * 90 + 360) % 360
            votes[quarter, default: 0] += 1
        }

        static func from(_ info: UnsafeMutableRawPointer?) -> State? {
            info.map { Unmanaged<State>.fromOpaque($0).takeUnretainedValue() }
        }
    }

    /// Кут, на який треба повернути сторінку за годинниковою стрілкою; `nil`, якщо тексту немає.
    static func rotation(of page: CGPDFPage) -> Int? {
        let createdTable: CGPDFOperatorTableRef? = CGPDFOperatorTableCreate()
        guard let table = createdTable else { return nil }
        defer { CGPDFOperatorTableRelease(table) }

        CGPDFOperatorTableSetCallback(table, "q") { _, info in
            guard let state = State.from(info) else { return }
            state.saved.append(state.matrix)
        }
        CGPDFOperatorTableSetCallback(table, "Q") { _, info in
            guard let state = State.from(info), let last = state.saved.popLast() else { return }
            state.matrix = last
        }
        CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in
            guard let state = State.from(info), let matrix = PDFTextDirection.popMatrix(scanner) else { return }
            state.matrix = matrix.concatenating(state.matrix)
        }
        CGPDFOperatorTableSetCallback(table, "BT") { _, info in
            State.from(info)?.textMatrix = .identity
        }
        CGPDFOperatorTableSetCallback(table, "Tm") { scanner, info in
            guard let state = State.from(info), let matrix = PDFTextDirection.popMatrix(scanner) else { return }
            state.textMatrix = matrix
        }
        CGPDFOperatorTableSetCallback(table, "Tj") { _, info in State.from(info)?.show() }
        CGPDFOperatorTableSetCallback(table, "TJ") { _, info in State.from(info)?.show() }
        CGPDFOperatorTableSetCallback(table, "'") { _, info in State.from(info)?.show() }
        CGPDFOperatorTableSetCallback(table, "\"") { _, info in State.from(info)?.show() }

        let createdStream: CGPDFContentStreamRef? = CGPDFContentStreamCreateWithPage(page)
        guard let stream = createdStream else { return nil }
        defer { CGPDFContentStreamRelease(stream) }

        let state = State()
        let createdScanner: CGPDFScannerRef? = CGPDFScannerCreate(stream, table, Unmanaged.passUnretained(state).toOpaque())
        guard let scanner = createdScanner else { return nil }
        defer { CGPDFScannerRelease(scanner) }
        withExtendedLifetime(state) { _ = CGPDFScannerScan(scanner) }

        let total = state.votes.values.reduce(0, +)
        guard total >= 3, let best = state.votes.max(by: { $0.value < $1.value }),
              best.value * 10 >= total * 7 else { return nil }
        return best.key
    }

    /// Шість чисел матриці лежать у стеку в зворотному порядку.
    private static func popMatrix(_ scanner: CGPDFScannerRef) -> CGAffineTransform? {
        var values: [CGFloat] = []
        for _ in 0..<6 {
            var value: CGPDFReal = 0
            guard CGPDFScannerPopNumber(scanner, &value) else { return nil }
            values.append(value)
        }
        return CGAffineTransform(a: values[5], b: values[4], c: values[3], d: values[2],
                                 tx: values[1], ty: values[0])
    }
}
