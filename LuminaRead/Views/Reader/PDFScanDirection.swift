import CoreGraphics
import Vision

/// Напрямок тексту за зображенням сторінки — для сканів, де текстовий шар нічого не каже.
enum PDFScanDirection {
    /// На скільки градусів за годинниковою стрілкою ще повернути сторінку; `nil`, якщо тексту не знайдено.
    static func correction(for image: CGImage) -> Int? {
        let width = Double(image.width)
        let height = Double(image.height)
        let candidates: [(degrees: Int, orientation: CGImagePropertyOrientation, width: Double, height: Double)] = [
            (0, .up, width, height),
            (90, .right, height, width),
            (270, .left, height, width)
        ]
        let scores = candidates.map { candidate in
            (degrees: candidate.degrees,
             score: score(image, orientation: candidate.orientation,
                          width: candidate.width, height: candidate.height))
        }
        guard let best = scores.max(by: { $0.score < $1.score }), best.score >= 30 else { return nil }
        // Без явної переваги сторінку не чіпаємо.
        let upright = scores.first?.score ?? 0
        return best.score > upright * 1.3 ? best.degrees : 0
    }

    /// Скільки впевнено прочитаного тексту йде горизонтально зліва направо.
    private static func score(_ image: CGImage, orientation: CGImagePropertyOrientation,
                              width: Double, height: Double) -> Double {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        let languages = ["uk-UA", "en-US"].filter { supported.contains($0) }
        if !languages.isEmpty { request.recognitionLanguages = languages }
        #if targetEnvironment(simulator)
        request.usesCPUOnly = true
        #endif

        let handler = VNImageRequestHandler(cgImage: image, orientation: orientation)
        guard (try? handler.perform([request])) != nil else { return 0 }
        return (request.results ?? []).reduce(0) { total, line in
            let dx = Double(line.topRight.x - line.topLeft.x) * width
            let dy = Double(line.topRight.y - line.topLeft.y) * height
            guard dx > 0, dx > abs(dy) * 2,
                  Double(line.boundingBox.width) * width > Double(line.boundingBox.height) * height,
                  let text = line.topCandidates(1).first else { return total }
            return total + Double(text.confidence) * Double(text.string.count)
        }
    }
}
