#if DEBUG
import UIKit

/// PDF для перевірки в симуляторі (аргумент `-debugPDF YES`): шість сторінок,
/// друга лежить боком, як у деяких сканах.
enum DebugSample {
    static func pdf() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("debug.pdf")
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: "Тестовий PDF"]
        let portrait = CGRect(x: 0, y: 0, width: 420, height: 595)
        let sideways = CGRect(x: 0, y: 0, width: 595, height: 420)
        let body = Array(repeating: "Вечір опускався на місто, і вікна одне за одним спалахували теплим світлом. "
            + "Марта читала листа вдруге й не могла повірити жодному слову.", count: 4).joined(separator: " ")

        try UIGraphicsPDFRenderer(bounds: portrait, format: format).writePDF(to: url) { context in
            for number in 1...6 {
                let turned = number == 2
                context.beginPage(withBounds: turned ? sideways : portrait, pageInfo: [:])
                if turned {
                    context.cgContext.translateBy(x: 0, y: sideways.height)
                    context.cgContext.rotate(by: -.pi / 2)
                }
                let heading = "Сторінка номер \(number)" as NSString
                heading.draw(at: CGPoint(x: 40, y: 40), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 22)])
                (body as NSString).draw(in: CGRect(x: 40, y: 90, width: 340, height: 460),
                                        withAttributes: [.font: UIFont.systemFont(ofSize: 15)])
            }
        }
        return url
    }
}
#endif
