import Foundation

/// سعة القرص الداخلي (SSD) كما يعرضها Finder: «المتاح» يشمل المساحة القابلة للتفريغ (purgeable).
public struct StorageStats: Equatable, Sendable {
    public var total: UInt64
    public var available: UInt64
    public init(total: UInt64, available: UInt64) { self.total = total; self.available = available }
    public var used: UInt64 { total > available ? total - available : 0 }
    public var usedFraction: Double { total > 0 ? min(Double(used) / Double(total), 1) : 0 }
}

public enum StorageReader {
    /// قرص البيانات في APFS (يشارك الحاوية نفسها مع قرص النظام). يعود إلى «/» إن لم يوجد.
    public static func read() -> StorageStats? {
        let path = FileManager.default.fileExists(atPath: "/System/Volumes/Data") ? "/System/Volumes/Data" : "/"
        let url = URL(fileURLWithPath: path)
        guard let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = v.volumeTotalCapacity, total > 0 else { return nil }
        let avail = v.volumeAvailableCapacityForImportantUsage ?? 0
        return StorageStats(total: UInt64(total), available: UInt64(max(avail, 0)))
    }
}
