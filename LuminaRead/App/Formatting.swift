import Foundation

enum Formatting {
    /// Українські форми множини: 1 слово, 2 слова, 5 слів.
    static func plural(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
        let mod10 = abs(count) % 10
        let mod100 = abs(count) % 100
        if mod10 == 1 && mod100 != 11 { return "\(count) \(one)" }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "\(count) \(few)" }
        return "\(count) \(many)"
    }

    static func duration(_ seconds: Double) -> String {
        if seconds > 0 && seconds < 60 { return "< 1 хв" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes) хв" }
        return "\(minutes / 60) год \(minutes % 60) хв"
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// Стабільний між запусками хеш (стандартний `hashValue` щоразу інший).
func stableHash(_ text: String) -> Int {
    var hash: UInt64 = 0xcbf29ce484222325
    for byte in text.utf8 {
        hash ^= UInt64(byte)
        hash = hash &* 0x100000001b3
    }
    return Int(truncatingIfNeeded: hash)
}
