import Foundation

/// سجل زمني محدود في الذاكرة فقط (لا يُكتب على القرص). النافذة الافتراضية 10 دقائق.
public struct History: Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        public let t: TimeInterval
        public let v: Double
        public init(t: TimeInterval, v: Double) { self.t = t; self.v = v }
    }

    public let window: TimeInterval
    public private(set) var points: [Point] = []

    public init(window: TimeInterval = 600) { self.window = window }

    public mutating func append(_ v: Double, at t: TimeInterval) {
        points.append(Point(t: t, v: v))
        let cutoff = t - window
        if let first = points.firstIndex(where: { $0.t >= cutoff }), first > 0 {
            points.removeFirst(first)
        }
    }

    public var last: Double? { points.last?.v }
    public var isEmpty: Bool { points.isEmpty }

    /// أعلى قيمة ضمن آخر `span` ثانية.
    public func max(span: TimeInterval? = nil, now: TimeInterval) -> Double? {
        let from = now - (span ?? window)
        return points.lazy.filter { $0.t >= from }.map(\.v).max()
    }

    /// النقاط منسّبة إلى آخر `span` ثانية (الافتراضي: النافذة كلها): x من 0 (أقدم) إلى 1 (الآن).
    public func normalized(now: TimeInterval, span: TimeInterval? = nil, maxValue: Double? = nil) -> [(x: Double, y: Double)] {
        let s = span ?? window
        let from = now - s
        let visible = points.filter { $0.t >= from }
        let top = Swift.max(maxValue ?? (visible.map(\.v).max() ?? 1), 1e-9)
        return visible.map { (x: Swift.max(0, Swift.min(1, ($0.t - from) / s)), y: Swift.min($0.v / top, 1)) }
    }
}
