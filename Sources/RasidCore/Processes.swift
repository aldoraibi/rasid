import Darwin
import Foundation

/// قراءة خام لعملية واحدة: وقت المعالج التراكمي (نانوثانية) وبصمة الذاكرة الفعلية.
public struct ProcessReading: Equatable, Sendable {
    public var pid: Int32
    public var cpuTimeNs: UInt64
    public var footprint: UInt64
    public init(pid: Int32, cpuTimeNs: UInt64, footprint: UInt64) {
        self.pid = pid; self.cpuTimeNs = cpuTimeNs; self.footprint = footprint
    }
}

/// تطبيق (أو مجموعة عمليات تطبيق واحد) مع حمله الحالي.
/// `cpu` كسر من نواة واحدة كما في عمود «٪ المعالج» في مراقب النشاط: 1.0 = نواة كاملة، وقد يتجاوز 1.
public struct ProcessLoad: Identifiable, Equatable, Sendable {
    public var id: String { key }
    /// مفتاح التجميع: مسار حزمة التطبيق الخارجية، أو مسار الملف التنفيذي.
    public var key: String
    /// العملية الرئيسية (أصغر رقم في المجموعة) — التي يُرسل إليها أمر الإنهاء.
    public var pid: Int32
    public var name: String
    public var path: String
    public var cpu: Double
    public var memory: UInt64
    public var processCount: Int
    /// نصيب التطبيق من المعالج الرسومي كله (0…1) — يُقاس فقط واللوح مفتوح.
    public var gpu: Double
    public init(key: String, pid: Int32, name: String, path: String, cpu: Double, memory: UInt64,
                processCount: Int = 1, gpu: Double = 0) {
        self.key = key; self.pid = pid; self.name = name; self.path = path
        self.cpu = cpu; self.memory = memory; self.processCount = processCount; self.gpu = gpu
    }
}

public enum ProcessMath {
    /// مسار حزمة التطبيق الخارجية (أول «.app») إن كانت العملية داخل تطبيق، وإلا `nil`.
    /// العمليات المساعدة داخل التطبيق (مثل عمليات المتصفح) تُجمع تحت تطبيقها الأم.
    public static func appBundle(of path: String) -> String? {
        guard let r = path.range(of: ".app/") else { return path.hasSuffix(".app") ? path : nil }
        return String(path[..<r.lowerBound]) + ".app"
    }

    /// اسم مقروء من المسار: اسم التطبيق بلا «.app»، أو اسم الملف التنفيذي.
    public static func displayName(path: String, fallback: String) -> String {
        if let app = appBundle(of: path) {
            let n = (app as NSString).lastPathComponent
            return n.hasSuffix(".app") ? String(n.dropLast(4)) : n
        }
        let n = (path as NSString).lastPathComponent
        return n.isEmpty ? fallback : n
    }

    /// حمل كل عملية: فرق وقت المعالج بين قراءتين ÷ الزمن المنقضي. العمليات الجديدة حملها 0.
    public static func loads(previous: [Int32: UInt64], current: [ProcessReading], elapsed: TimeInterval) -> [Int32: Double] {
        guard elapsed > 0 else { return [:] }
        var out: [Int32: Double] = [:]
        let ns = elapsed * 1_000_000_000
        for r in current {
            if let p = previous[r.pid], r.cpuTimeNs >= p {
                out[r.pid] = Double(r.cpuTimeNs - p) / ns
            } else {
                out[r.pid] = 0
            }
        }
        return out
    }

    /// يجمع العمليات في تطبيقات ويرتّبها. `groupHelpers = false` يبقيها منفصلة كما في مراقب النشاط.
    public static func group(readings: [ProcessReading], loads: [Int32: Double],
                             paths: [Int32: String], names: [Int32: String], groupHelpers: Bool = true,
                             gpu: [Int32: Double] = [:], gpuNames: [Int32: String] = [:]) -> [ProcessLoad] {
        var groups: [String: ProcessLoad] = [:]
        var seen = Set<Int32>()
        for r in readings {
            seen.insert(r.pid)
            let path = paths[r.pid] ?? ""
            let fallback = names[r.pid] ?? "\(r.pid)"
            let key = (groupHelpers ? appBundle(of: path) : nil) ?? (path.isEmpty ? "pid:\(r.pid)" : path)
            let cpu = loads[r.pid] ?? 0
            let gp = gpu[r.pid] ?? 0
            if var g = groups[key] {
                g.cpu += cpu
                g.gpu += gp
                g.memory &+= r.footprint
                g.processCount += 1
                if r.pid < g.pid { g.pid = r.pid }
                groups[key] = g
            } else {
                groups[key] = ProcessLoad(key: key, pid: r.pid, name: displayName(path: path, fallback: fallback),
                                          path: path, cpu: cpu, memory: r.footprint, gpu: gp)
            }
        }
        // عمليات النظام التي لا تُقرأ بـ libproc (مثل WindowServer) لكنها تظهر في إحصاءات الرسوميات
        for (pid, gp) in gpu where !seen.contains(pid) && gp > 0 {
            groups["pid:\(pid)"] = ProcessLoad(key: "pid:\(pid)", pid: pid, name: gpuNames[pid] ?? "\(pid)",
                                               path: "", cpu: 0, memory: 0, gpu: gp)
        }
        return Array(groups.values)
    }

    public static func topGPU(_ loads: [ProcessLoad], count: Int = 5) -> [ProcessLoad] {
        Array(loads.filter { $0.gpu > 0 }.sorted { $0.gpu > $1.gpu }.prefix(count))
    }

    public static func top(_ loads: [ProcessLoad], by cpu: Bool, count: Int = 5) -> [ProcessLoad] {
        let sorted = cpu ? loads.sorted { $0.cpu > $1.cpu } : loads.sorted { $0.memory > $1.memory }
        return Array(sorted.prefix(count))
    }
}

/// يقرأ كل العمليات عبر `libproc` (نفس مصدر مراقب النشاط) بلا أي أمر خارجي.
public final class ProcessSampler {
    private var lastTimes: [Int32: UInt64] = [:]
    private var lastAt: TimeInterval?
    private var pathCache: [Int32: String] = [:]
    private var nameCache: [Int32: String] = [:]
    private let timebase: (numer: UInt64, denom: UInt64)
    public var groupHelpers = true
    /// عمليات رفض النظام قراءتها (EPERM): عمليات الجذر والمستخدمين الآخرين مثل WindowServer وkernel_task.
    /// قراءتها تحتاج الامتياز الخاص `com.apple.system-task-ports.read` الذي تملكه أدوات Apple فقط (top، ps، مراقب النشاط).
    public private(set) var unreadableCount = 0

    public init() {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        timebase = (UInt64(tb.numer), UInt64(tb.denom))
    }

    /// وقت المعالج من `proc_pid_rusage` يأتي بوحدات `mach_absolute_time`، فيُحوَّل إلى نانوثانية.
    private func ns(_ ticks: UInt64) -> UInt64 {
        timebase.numer == timebase.denom ? ticks : ticks * timebase.numer / timebase.denom
    }

    public func readings() -> [ProcessReading] {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return [] }
        var pids = [Int32](repeating: 0, count: Int(n) + 64)
        let got = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.stride))
        guard got > 0 else { return [] }
        var out: [ProcessReading] = []
        out.reserveCapacity(Int(got))
        var unreadable = 0
        defer { unreadableCount = unreadable }
        for pid in pids.prefix(Int(got)) where pid > 0 {
            var ri = rusage_info_v4()
            // توقيع C: `rusage_info_t *buffer` حيث rusage_info_t = void* — أي عنوان البنية نفسها مُعاد تفسيره.
            let rc = withUnsafeMutablePointer(to: &ri) { p -> Int32 in
                p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard rc == 0 else { unreadable += 1; continue }
            out.append(ProcessReading(pid: pid, cpuTimeNs: ns(ri.ri_user_time &+ ri.ri_system_time),
                                      footprint: ri.ri_phys_footprint))
        }
        return out
    }

    private func path(of pid: Int32) -> String {
        if let p = pathCache[pid] { return p }
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))   // PROC_PIDPATHINFO_MAXSIZE
        let p = proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : ""
        pathCache[pid] = p
        return p
    }

    private func name(of pid: Int32) -> String {
        if let n = nameCache[pid] { return n }
        var buf = [CChar](repeating: 0, count: 256)
        let n = proc_name(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : "\(pid)"
        nameCache[pid] = n
        return n
    }

    /// كل التطبيقات مع حملها منذ القراءة السابقة. أول قراءة تعيد حملاً صفرياً.
    private var lastGPU: [Int32: UInt64] = [:]
    private var lastGPUAt: TimeInterval?

    /// `gpuTimes`: قراءة `GPUReader.perProcessTimes()` — تُمرَّر فقط واللوح مفتوح؛ nil يعني بلا قياس رسوميات.
    public func sample(now: TimeInterval = ProcessInfo.processInfo.systemUptime,
                       gpuTimes: [Int32: (name: String, ns: UInt64)]? = nil) -> [ProcessLoad] {
        var gpuLoads: [Int32: Double] = [:], gpuNames: [Int32: String] = [:]
        if let g = gpuTimes {
            let cur = g.mapValues(\.ns)
            if let t = lastGPUAt { gpuLoads = GPUMath.loads(previous: lastGPU, current: cur, elapsed: now - t) }
            gpuNames = g.mapValues(\.name)
            lastGPU = cur; lastGPUAt = now
        } else {
            lastGPU = [:]; lastGPUAt = nil
        }
        let rs = readings()
        let elapsed = lastAt.map { now - $0 } ?? 0
        let loads = ProcessMath.loads(previous: lastTimes, current: rs, elapsed: elapsed)
        var times: [Int32: UInt64] = [:]
        var paths: [Int32: String] = [:], names: [Int32: String] = [:]
        for r in rs {
            times[r.pid] = r.cpuTimeNs
            paths[r.pid] = path(of: r.pid)
            names[r.pid] = name(of: r.pid)
        }
        // تنظيف ذاكرة التخزين من العمليات المنتهية
        let alive = Set(rs.map(\.pid))
        pathCache = pathCache.filter { alive.contains($0.key) }
        nameCache = nameCache.filter { alive.contains($0.key) }
        lastTimes = times
        lastAt = now
        return ProcessMath.group(readings: rs, loads: loads, paths: paths, names: names, groupHelpers: groupHelpers,
                                 gpu: gpuLoads, gpuNames: gpuNames)
    }

    /// هل العملية ما زالت حيّة؟ (`kill` بإشارة 0 لا يقتل، بل يفحص فقط.)
    public static func isAlive(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }

    public enum EndResult: Equatable { case sent, notPermitted, gone, failed }

    /// إنهاء طبيعي (SIGTERM) أو قسري (SIGKILL). لا صلاحيات إدارية: عمليات النظام والمستخدمين الآخرين تُرفض.
    public static func end(_ pid: Int32, force: Bool) -> EndResult {
        if kill(pid, force ? SIGKILL : SIGTERM) == 0 { return .sent }
        switch errno {
        case EPERM: return .notPermitted
        case ESRCH: return .gone
        default: return .failed
        }
    }
}
