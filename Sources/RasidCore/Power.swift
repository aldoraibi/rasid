import Foundation
import IOKit
import IOKit.ps

/// حالة الطاقة والبطارية.
public struct PowerStats: Equatable, Sendable {
    public var hasBattery = false
    public var percent = 0
    public var isCharging = false
    public var onAC = false
    /// الدقائق حتى الفراغ (على البطارية) أو حتى الامتلاء (يشحن). `nil` = يحسبها النظام.
    public var minutesRemaining: Int?
    public var cycleCount: Int?
    /// السعة القصوى الحالية ÷ سعة التصميم.
    public var healthPercent: Int?
    /// الاستهلاك أو الشحن اللحظي بالواط (من التيار والجهد اللحظيين).
    public var watts: Double?
    /// حرارة البطارية بالمئوية كما يبلّغها النظام (غير متاحة على كل الأجهزة).
    public var batteryTemperatureC: Double?
    /// قدرة الشاحن المتصل بالواط.
    public var adapterWatts: Int?
    public init() {}

    /// حالة الطاقة للرسمة: يشحن، أو موصول ولا يشحن (مثل التوقف عند 80٪ لحماية البطارية)، أو على البطارية.
    public enum State: Equatable, Sendable { case charging, pluggedIdle, battery }
    public var state: State { isCharging ? .charging : (onAC ? .pluggedIdle : .battery) }
    public var isLow: Bool { hasBattery && state == .battery && percent <= 10 }
}

public enum PowerMath {
    /// القيم السالبة قد تصل كأعداد غير موقّعة ملفوفة (two's complement) — تُعاد إلى إشارتها.
    public static func signed(_ v: Int64) -> Int64 {
        v > Int64(Int32.max) ? Int64(Int32(truncatingIfNeeded: v)) : v
    }

    /// واط من ملّي أمبير × ملّي فولت.
    public static func watts(milliAmps: Int64, milliVolts: Int64) -> Double {
        Double(abs(signed(milliAmps))) * Double(milliVolts) / 1_000_000
    }

    public static func health(maxCapacity: Int64, designCapacity: Int64) -> Int? {
        guard designCapacity > 0, maxCapacity > 0 else { return nil }
        return Int((Double(maxCapacity) / Double(designCapacity) * 100).rounded())
    }
}

public enum PowerReader {
    /// من `IOPSCopyPowerSourcesInfo` (واجهة عامة موثّقة) ومن سجل `AppleSmartBattery`
    /// (القراءة بواجهة عامة، لكن أسماء المفاتيح غير موثّقة رسمياً — لذلك تُوصف قيمها بـ «بحسب النظام»).
    public static func read() -> PowerStats {
        var s = PowerStats()
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for src in list {
                guard let d = IOPSGetPowerSourceDescription(blob, src)?.takeUnretainedValue() as? [String: Any],
                      (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
                s.hasBattery = true
                let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
                let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
                s.percent = max > 0 ? Int((Double(cur) / Double(max) * 100).rounded()) : cur
                s.isCharging = d[kIOPSIsChargingKey] as? Bool ?? false
                s.onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
                let key = s.isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
                if let m = d[key] as? Int, m > 0 { s.minutesRemaining = m }
                break
            }
        }
        readRegistry(into: &s)
        return s
    }

    private static func readRegistry(into s: inout PowerStats) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let d = props?.takeRetainedValue() as? [String: Any] else { return }
        // في الإصدارات الحديثة تنتقل بعض المفاتيح إلى قاموس فرعي «BatteryData»، فنبحث في المستويين.
        let battery = d["BatteryData"] as? [String: Any] ?? [:]
        func int(_ k: String) -> Int64? {
            for dict in [d, battery] {
                if let v = dict[k] as? Int64 { return v }
                if let v = dict[k] as? Int { return Int64(v) }
                if let v = dict[k] as? NSNumber { return v.int64Value }
            }
            return nil
        }
        if let c = int("CycleCount") { s.cycleCount = Int(c) }
        if let design = int("DesignCapacity"),
           let max = int("AppleRawMaxCapacity") ?? int("NominalChargeCapacity") ?? int("FullChargeCapacity") {
            s.healthPercent = PowerMath.health(maxCapacity: max, designCapacity: design).map { min($0, 100) }
        }
        if let a = int("InstantAmperage"), let v = int("Voltage"), v > 0, PowerMath.signed(a) != 0 {
            s.watts = PowerMath.watts(milliAmps: a, milliVolts: v)
        }
        if let t = int("Temperature"), t > 0 { s.batteryTemperatureC = Double(t) / 100 }
        if let adapter = d["AdapterDetails"] as? [String: Any], let w = adapter["Watts"] as? Int, w > 0 { s.adapterWatts = w }
        if !s.hasBattery, int("CurrentCapacity") != nil { s.hasBattery = true }
    }
}
