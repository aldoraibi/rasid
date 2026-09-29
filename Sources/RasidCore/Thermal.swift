import Foundation

/// الحالة الحرارية كما يعلنها النظام (`ProcessInfo.thermalState`) — أربع درجات.
public enum ThermalLevel: Int, CaseIterable, Sendable, Equatable {
    case nominal = 0, fair, serious, critical

    public init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .nominal
        }
    }

    public static var current: ThermalLevel { ThermalLevel(ProcessInfo.processInfo.thermalState) }

    public func label(_ lang: Lang = .current) -> String {
        switch self {
        case .nominal: tr("طبيعية", "Normal", lang)
        case .fair: tr("معتدلة", "Fair", lang)
        case .serious: tr("مرتفعة", "High", lang)
        case .critical: tr("حرجة", "Critical", lang)
        }
    }

    /// سطر قصير للبطاقة.
    public func short(_ lang: Lang = .current) -> String {
        switch self {
        case .nominal: tr("لا قيود على الأداء", "No throttling", lang)
        case .fair: tr("بدأت ترتفع", "Warming up", lang)
        case .serious: tr("النظام يخفّض الأداء", "Performance reduced", lang)
        case .critical: tr("أوقف المهام الثقيلة", "Stop heavy tasks", lang)
        }
    }

    public func explanation(_ lang: Lang = .current) -> String {
        switch self {
        case .nominal: tr("الجهاز بارد ولا يقيّد النظام أداءه.", "The Mac is cool; nothing is being throttled.", lang)
        case .fair: tr("الحرارة بدأت ترتفع؛ قد تُخفَّض بعض المهام الخلفية.", "Warming up; some background work may be reduced.", lang)
        case .serious: tr("الحرارة مرتفعة؛ النظام يخفّض سرعة المعالج ويؤجّل المهام.", "Hot; the system is slowing the CPU and deferring work.", lang)
        case .critical: tr("الحرارة حرجة؛ أوقف المهام الثقيلة ودع الجهاز يبرد.", "Critical; stop heavy tasks and let the Mac cool down.", lang)
        }
    }

    public var isWarning: Bool { self >= .serious }
}

extension ThermalLevel: Comparable {
    public static func < (a: ThermalLevel, b: ThermalLevel) -> Bool { a.rawValue < b.rawValue }
}
