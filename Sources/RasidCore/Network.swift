import Darwin
import Foundation

/// عدّادات الشبكة التراكمية (بايت) منذ تشغيل الجهاز.
public struct NetCounters: Equatable, Sendable {
    public var rx: UInt64
    public var tx: UInt64
    public init(rx: UInt64, tx: UInt64) { self.rx = rx; self.tx = tx }
}

/// سرعة الشبكة اللحظية بالبايت في الثانية.
public struct NetRate: Equatable, Sendable {
    public var down: Double
    public var up: Double
    public init(down: Double, up: Double) { self.down = down; self.up = up }
    public static let zero = NetRate(down: 0, up: 0)
}

public enum NetMath {
    /// الفرق بين قراءتين ÷ الزمن. إن نقص عدّاد (إعادة تشغيل الواجهة) يُعدّ صفراً بدل رقم سالب.
    public static func rate(from a: NetCounters, to b: NetCounters, elapsed: TimeInterval) -> NetRate? {
        guard elapsed > 0 else { return nil }
        let rx = b.rx >= a.rx ? b.rx - a.rx : 0
        let tx = b.tx >= a.tx ? b.tx - a.tx : 0
        return NetRate(down: Double(rx) / elapsed, up: Double(tx) / elapsed)
    }

    /// الواجهات المحسوبة: Wi-Fi وEthernet فقط (en*). تُستبعد الحلقة المحلية والأنفاق (utun) والجسور
    /// حتى لا تُعدّ حركة الـ VPN مرتين.
    public static func isCounted(_ name: String) -> Bool { name.hasPrefix("en") }
}

/// يقرأ العدّادات من جدول التوجيه في النواة (`sysctl NET_RT_IFLIST2`) بعدّادات 64 بت.
/// قراءة محلية بحتة — راصد لا يتصل بالشبكة ولا يرى محتوى الحركة، بل مجموع البايتات فقط.
public enum NetReader {
    private static var names: [UInt16: String] = [:]
    private static let lock = NSLock()

    private static func name(_ index: UInt16) -> String {
        lock.lock(); defer { lock.unlock() }
        if let n = names[index] { return n }
        var buf = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        let n = if_indextoname(UInt32(index), &buf) != nil ? String(cString: buf) : ""
        names[index] = n
        return n
    }

    public static func read() -> NetCounters? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return nil }
        var rx: UInt64 = 0, tx: UInt64 = 0
        buf.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= len {
                let hdr = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let msglen = Int(hdr.ifm_msglen)
                guard msglen > 0 else { break }
                if Int32(hdr.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= len {
                    let h = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if h.ifm_flags & IFF_LOOPBACK == 0, NetMath.isCounted(name(h.ifm_index)) {
                        rx &+= h.ifm_data.ifi_ibytes
                        tx &+= h.ifm_data.ifi_obytes
                    }
                }
                offset += msglen
            }
        }
        return NetCounters(rx: rx, tx: tx)
    }
}
