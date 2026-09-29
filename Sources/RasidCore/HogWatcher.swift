import Foundation

/// التنبيه الذكي: تطبيق يتجاوز الحد (50٪ من المعالج افتراضياً) لأكثر من المدة (دقيقتان) يُعلَن مرة واحدة فقط.
/// لا يتكرر لنفس التطبيق ما دام يعمل؛ إذا أُغلق ثم فُتح من جديد فهو تطبيق جديد.
public struct HogWatcher: Equatable, Sendable {
    public struct Hog: Equatable, Sendable {
        public let key: String
        public let name: String
        public let cpu: Double
        public let since: TimeInterval
    }

    public var threshold: Double
    public var minDuration: TimeInterval
    private var overSince: [String: TimeInterval] = [:]
    private var names: [String: String] = [:]
    private var lastCPU: [String: Double] = [:]
    private var notified: Set<String> = []

    public init(threshold: Double = 0.5, minDuration: TimeInterval = 120) {
        self.threshold = threshold; self.minDuration = minDuration
    }

    /// يُغذّى بعد كل مسح للعمليات. يعيد التطبيقات التي استحقت إشعاراً الآن (لأول مرة).
    @discardableResult
    public mutating func update(loads: [ProcessLoad], now: TimeInterval) -> [Hog] {
        var fired: [Hog] = []
        var seen: Set<String> = []
        for l in loads {
            seen.insert(l.key)
            names[l.key] = l.name
            lastCPU[l.key] = l.cpu
            if l.cpu >= threshold {
                let since = overSince[l.key] ?? now
                overSince[l.key] = since
                if now - since >= minDuration, !notified.contains(l.key) {
                    notified.insert(l.key)
                    fired.append(Hog(key: l.key, name: l.name, cpu: l.cpu, since: since))
                }
            } else {
                overSince[l.key] = nil
            }
        }
        // ما اختفى من العمليات يُنسى، فيُنبَّه عليه من جديد إن عاد
        overSince = overSince.filter { seen.contains($0.key) }
        notified = notified.filter { seen.contains($0) }
        names = names.filter { seen.contains($0.key) }
        lastCPU = lastCPU.filter { seen.contains($0.key) }
        return fired
    }

    /// التطبيقات المتجاوزة للحد منذ أكثر من المدة — لسطر التحذير داخل اللوح.
    public func current(now: TimeInterval) -> [Hog] {
        overSince.compactMap { key, since in
            now - since >= minDuration
                ? Hog(key: key, name: names[key] ?? key, cpu: lastCPU[key] ?? 0, since: since) : nil
        }
        .sorted { $0.cpu > $1.cpu }
    }
}
