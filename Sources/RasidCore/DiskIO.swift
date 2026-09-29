import Foundation
import IOKit

/// عدّادات القراءة والكتابة التراكمية على الأقراص (بايت) منذ تشغيل الجهاز.
public struct DiskCounters: Equatable, Sendable {
    public var read: UInt64
    public var written: UInt64
    public init(read: UInt64, written: UInt64) { self.read = read; self.written = written }
}

public struct DiskRate: Equatable, Sendable {
    public var read: Double
    public var write: Double
    public init(read: Double, write: Double) { self.read = read; self.write = write }
    public static let zero = DiskRate(read: 0, write: 0)
}

public enum DiskMath {
    public static func rate(from a: DiskCounters, to b: DiskCounters, elapsed: TimeInterval) -> DiskRate? {
        guard elapsed > 0 else { return nil }
        let r = b.read >= a.read ? b.read - a.read : 0
        let w = b.written >= a.written ? b.written - a.written : 0
        return DiskRate(read: Double(r) / elapsed, write: Double(w) / elapsed)
    }
}

/// يقرأ إحصاءات «IOBlockStorageDriver» من سجل IOKit — المصدر نفسه الذي يعتمد عليه تبويب القرص في مراقب النشاط
/// (استنتاج). يجمع كل الأقراص المتصلة.
public enum DiskIOReader {
    public static func read() -> DiskCounters? {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iter) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iter) }
        var r: UInt64 = 0, w: UInt64 = 0, found = false
        while true {
            let s = IOIteratorNext(iter)
            if s == 0 { break }
            defer { IOObjectRelease(s) }
            guard let raw = IORegistryEntryCreateCFProperty(s, "Statistics" as CFString, kCFAllocatorDefault, 0),
                  let st = raw.takeRetainedValue() as? [String: Any] else { continue }
            found = true
            r &+= (st["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            w &+= (st["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        return found ? DiskCounters(read: r, written: w) : nil
    }
}
