import Darwin
import Foundation

/// عدّادات المعالج التراكمية لكل الأنوية (وحدات «tick» من النواة).
public struct CPUTicks: Equatable, Sendable {
    public var user: UInt64 = 0
    public var system: UInt64 = 0
    public var idle: UInt64 = 0
    public var nice: UInt64 = 0
    public init(user: UInt64 = 0, system: UInt64 = 0, idle: UInt64 = 0, nice: UInt64 = 0) {
        self.user = user; self.system = system; self.idle = idle; self.nice = nice
    }
}

/// حمل المعالج بين قراءتين: كسور من 0 إلى 1 من طاقة الجهاز كلها (كما يعرضها مراقب النشاط في أسفل النافذة).
public struct CPUUsage: Equatable, Sendable {
    public var user: Double
    public var system: Double
    public var total: Double { min(user + system, 1) }
    public init(user: Double, system: Double) { self.user = user; self.system = system }
    public static let zero = CPUUsage(user: 0, system: 0)
}

public enum CPUMath {
    /// الفرق بين قراءتين ÷ مجموع الفرق (مشغول + خامل). `nil` إذا لم يمرّ وقت.
    public static func usage(from a: CPUTicks, to b: CPUTicks) -> CPUUsage? {
        let user = (b.user &- a.user) &+ (b.nice &- a.nice)
        let system = b.system &- a.system
        let idle = b.idle &- a.idle
        let total = user &+ system &+ idle
        guard total > 0 else { return nil }
        return CPUUsage(user: Double(user) / Double(total), system: Double(system) / Double(total))
    }
}

/// يقرأ عدّادات المعالج من `host_processor_info` — الواجهة نفسها التي يعتمد عليها مراقب النشاط.
public final class CPUSampler {
    private let host = mach_host_self()
    private var last: CPUTicks?
    public private(set) var coreCount = 0

    public init() {}
    deinit { mach_port_deallocate(mach_task_self_, host) }

    public func readTicks() -> CPUTicks? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t? = nil
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        coreCount = Int(cpuCount)
        var t = CPUTicks()
        let n = Int(CPU_STATE_MAX)
        for i in 0..<Int(cpuCount) {
            let base = i * n
            t.user &+= UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            t.system &+= UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            t.idle &+= UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            t.nice &+= UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
        }
        return t
    }

    /// الحمل منذ القراءة السابقة. أول قراءة تعيد `nil`.
    public func sample() -> CPUUsage? {
        guard let now = readTicks() else { return nil }
        defer { last = now }
        guard let prev = last else { return nil }
        return CPUMath.usage(from: prev, to: now)
    }
}
