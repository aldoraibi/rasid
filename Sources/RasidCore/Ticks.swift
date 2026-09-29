import Foundation

/// حلقة العلامات الاثنتي عشرة: كل علامة 1/12 من الحمل، وما فوق حد التحذير (80٪) بلون التحذير.
public enum TickMath {
    public struct Piece: Equatable, Sendable {
        public let k: Int        // موضع العلامة: 0 في الأعلى ثم مع عقارب الساعة
        public let a: CGFloat    // بداية الامتلاء (0 = من الداخل)
        public let b: CGFloat    // نهاية الامتلاء (1 = حتى الخارج)
        public let warn: Bool
        public init(k: Int, a: CGFloat, b: CGFloat, warn: Bool) { self.k = k; self.a = a; self.b = b; self.warn = warn }
    }

    public static let warnFraction = 0.8

    /// الحمل (0…1) إلى أجزاء العلامات. العلامة التي يقطعها حد التحذير تنقسم إلى جزء عادي وجزء تحذير.
    public static func pieces(fraction: Double, warnFrom: Double = warnFraction) -> [Piece] {
        var out: [Piece] = []
        let h = max(0, min(fraction, 1)) * 12
        let w = max(0, min(warnFrom, 1)) * 12
        for i in 0..<12 {
            let f = min(max(h - Double(i), 0), 1)
            guard f > 0 else { continue }
            let normalEnd = min(f, max(0, w - Double(i)))
            if normalEnd > 0 { out.append(Piece(k: i, a: 0, b: normalEnd, warn: false)) }
            if f > normalEnd + 1e-9 { out.append(Piece(k: i, a: CGFloat(normalEnd), b: CGFloat(f), warn: true)) }
        }
        return out
    }

    /// الحمل مقرّباً للأسفل إلى نصف علامة (1/24). الأيقونة تُعاد رسمها فقط حين تتغيّر هذه القيمة.
    public static func halfTicks(fraction: Double) -> Int {
        Int((max(0, min(fraction, 1)) * 24).rounded(.down))
    }

    public static func hasWarn(fraction: Double, warnFrom: Double = warnFraction) -> Bool {
        fraction > warnFrom
    }
}
