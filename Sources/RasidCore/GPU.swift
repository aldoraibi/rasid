import Foundation
import IOKit

public enum GPUReader {
    /// استخدام معالج الرسوميات (0…1) من إحصاءات المسرّع في سجل IOKit:
    /// المفتاح «Device Utilization %» داخل «PerformanceStatistics» — قراءة بواجهة عامة، والمفتاح غير موثّق رسمياً («بحسب النظام»).
    public static func utilization() -> Double? {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iter) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iter) }
        var best: Double?
        while true {
            let s = IOIteratorNext(iter)
            if s == 0 { break }
            defer { IOObjectRelease(s) }
            guard let raw = IORegistryEntryCreateCFProperty(s, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0),
                  let perf = raw.takeRetainedValue() as? [String: Any] else { continue }
            let v = (perf["Device Utilization %"] as? NSNumber)?.doubleValue
                ?? (perf["GPU Activity(%)"] as? NSNumber)?.doubleValue
            if let v { best = max(best ?? 0, min(max(v, 0), 100) / 100) }
        }
        return best
    }
}

// MARK: الرسوميات لكل عملية

public enum GPUMath {
    /// «pid 420, WindowServer» ← (420, "WindowServer").
    public static func parseCreator(_ s: String) -> (pid: Int32, name: String)? {
        guard s.hasPrefix("pid ") else { return nil }
        let rest = s.dropFirst(4)
        let parts = rest.split(separator: ",", maxSplits: 1)
        guard let pid = Int32(parts.first?.trimmingCharacters(in: .whitespaces) ?? "") else { return nil }
        let name = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : "\(pid)"
        return (pid, name)
    }

    /// نصيب كل عملية من وقت الرسوميات بين قراءتين (0…1 من المعالج الرسومي كله).
    public static func loads(previous: [Int32: UInt64], current: [Int32: UInt64], elapsed: TimeInterval) -> [Int32: Double] {
        guard elapsed > 0 else { return [:] }
        var out: [Int32: Double] = [:]
        for (pid, ns) in current {
            guard let p = previous[pid], ns >= p else { continue }
            out[pid] = min(Double(ns - p) / (elapsed * 1_000_000_000), 1)
        }
        return out
    }
}

public extension GPUReader {
    /// وقت الرسوميات التراكمي (نانوثانية) لكل عملية، من عملاء المسرّع في سجل IOKit:
    /// كل عميل يحمل «IOUserClientCreator» (رقم العملية واسمها) و«AppUsage» (accumulatedGPUTime).
    /// المفاتيح غير موثّقة رسمياً — «بحسب النظام». تشمل عمليات النظام مثل WindowServer.
    static func perProcessTimes() -> [Int32: (name: String, ns: UInt64)] {
        var out: [Int32: (name: String, ns: UInt64)] = [:]
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iter) == KERN_SUCCESS else { return out }
        defer { IOObjectRelease(iter) }
        while true {
            let acc = IOIteratorNext(iter)
            if acc == 0 { break }
            defer { IOObjectRelease(acc) }
            var kids: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(acc, kIOServicePlane, &kids) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(kids) }
            while true {
                let c = IOIteratorNext(kids)
                if c == 0 { break }
                defer { IOObjectRelease(c) }
                guard let usageRaw = IORegistryEntryCreateCFProperty(c, "AppUsage" as CFString, kCFAllocatorDefault, 0),
                      let usage = usageRaw.takeRetainedValue() as? [[String: Any]],
                      let creatorRaw = IORegistryEntryCreateCFProperty(c, "IOUserClientCreator" as CFString, kCFAllocatorDefault, 0),
                      let creator = creatorRaw.takeRetainedValue() as? String,
                      let who = GPUMath.parseCreator(creator) else { continue }
                let ns = usage.reduce(UInt64(0)) { $0 &+ ((($1["accumulatedGPUTime"] as? NSNumber)?.uint64Value) ?? 0) }
                let prev = out[who.pid]?.ns ?? 0
                out[who.pid] = (who.name, prev &+ ns)
            }
        }
        return out
    }
}
