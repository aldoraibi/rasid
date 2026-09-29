import Darwin
import Foundation

/// ضغط الذاكرة كما يعلنه النظام (`kern.memorystatus_vm_pressure_level`).
public enum MemoryPressure: Int, Sendable, Equatable {
    case normal = 1, warning = 2, critical = 4

    public static func from(level: Int) -> MemoryPressure {
        switch level {
        case ...1: .normal
        case 2, 3: .warning
        default: .critical
        }
    }

    public func label(_ lang: Lang = .current) -> String {
        switch self {
        case .normal: tr("طبيعي", "Normal", lang)
        case .warning: tr("مرتفع", "Elevated", lang)
        case .critical: tr("حرج", "Critical", lang)
        }
    }
}

/// إحصاءات الذاكرة بمقاييس مراقب النشاط: «الذاكرة المستخدمة» = ذاكرة التطبيقات + المثبّتة + المضغوطة.
public struct MemoryStats: Equatable, Sendable {
    public var total: UInt64
    public var app: UInt64
    public var wired: UInt64
    public var compressed: UInt64
    public var cached: UInt64
    public var swapUsed: UInt64
    public var pressure: MemoryPressure
    /// نسبة ضغط الذاكرة 0…1 = 1 − (الذاكرة المتاحة كما تعلنها النواة `kern.memorystatus_level`).
    /// هي الأساس المرجّح لرسم «ضغط الذاكرة» في مراقب النشاط (استنتاج، لا توثيق رسمي).
    public var pressureFraction: Double

    public init(total: UInt64, app: UInt64, wired: UInt64, compressed: UInt64, cached: UInt64 = 0,
                swapUsed: UInt64 = 0, pressure: MemoryPressure = .normal, pressureFraction: Double = 0) {
        self.total = total; self.app = app; self.wired = wired; self.compressed = compressed
        self.cached = cached; self.swapUsed = swapUsed; self.pressure = pressure; self.pressureFraction = pressureFraction
    }

    public var used: UInt64 { app &+ wired &+ compressed }
    public var usedFraction: Double { total > 0 ? min(Double(used) / Double(total), 1) : 0 }
    public var compressedFraction: Double { total > 0 ? Double(compressed) / Double(total) : 0 }
}

extension MemoryStats {
    func with(pressureFraction f: Double) -> MemoryStats { var s = self; s.pressureFraction = f; return s }
}

public enum MemoryMath {
    public static func pressureFraction(availablePercent: Int) -> Double {
        Double(100 - min(max(availablePercent, 0), 100)) / 100
    }

    /// من عدّادات الصفحات إلى بايتات — المعادلة نفسها المستخدمة في مراقب النشاط:
    /// ذاكرة التطبيقات = الصفحات الداخلية − القابلة للتفريغ؛ الملفات المخزّنة = الخارجية + القابلة للتفريغ.
    public static func stats(pageSize: UInt64, total: UInt64, internalPages: UInt64, purgeable: UInt64,
                             wired: UInt64, compressor: UInt64, external: UInt64,
                             swapUsed: UInt64, pressure: MemoryPressure) -> MemoryStats {
        let app = internalPages > purgeable ? (internalPages - purgeable) * pageSize : 0
        return MemoryStats(total: total, app: app, wired: wired * pageSize, compressed: compressor * pageSize,
                           cached: (external + purgeable) * pageSize, swapUsed: swapUsed, pressure: pressure)
    }
}

public enum MemoryReader {
    private static let host = mach_host_self()

    public static func read() -> MemoryStats? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        var pageSize: vm_size_t = 0
        host_page_size(host, &pageSize)
        return MemoryMath.stats(pageSize: UInt64(pageSize), total: ProcessInfo.processInfo.physicalMemory,
                                internalPages: UInt64(stats.internal_page_count),
                                purgeable: UInt64(stats.purgeable_count),
                                wired: UInt64(stats.wire_count),
                                compressor: UInt64(stats.compressor_page_count),
                                external: UInt64(stats.external_page_count),
                                swapUsed: swapUsed(), pressure: pressure())
            .with(pressureFraction: pressureFraction())
    }

    /// 1 − (المتاح ٪ من `kern.memorystatus_level`).
    public static func pressureFraction() -> Double {
        var level: Int32 = 100
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_level", &level, &size, nil, 0) == 0 else { return 0 }
        return MemoryMath.pressureFraction(availablePercent: Int(level))
    }

    /// مستوى الضغط من النواة: 1 طبيعي، 2 تحذير، 4 حرج.
    public static func pressure() -> MemoryPressure {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .normal }
        return .from(level: Int(level))
    }

    public static func swapUsed() -> UInt64 {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 else { return 0 }
        return swap.xsu_used
    }
}
