import XCTest
@testable import RasidCore

final class RasidCoreTests: XCTestCase {

    // MARK: المعالج

    func testCPUUsageFromTicks() {
        let a = CPUTicks(user: 100, system: 50, idle: 850, nice: 0)
        let b = CPUTicks(user: 130, system: 60, idle: 900, nice: 10)   // مشغول 50 من 100
        let u = CPUMath.usage(from: a, to: b)!
        XCTAssertEqual(u.user, 0.4, accuracy: 1e-9)      // (30 + 10) / 100
        XCTAssertEqual(u.system, 0.1, accuracy: 1e-9)
        XCTAssertEqual(u.total, 0.5, accuracy: 1e-9)
    }

    func testCPUUsageNoTimeElapsed() {
        let a = CPUTicks(user: 1, system: 1, idle: 1, nice: 0)
        XCTAssertNil(CPUMath.usage(from: a, to: a))
    }

    func testCPUUsageSurvivesCounterWrap() {
        let a = CPUTicks(user: UInt64.max - 5, system: 0, idle: 0, nice: 0)
        let b = CPUTicks(user: 4, system: 0, idle: 10, nice: 0)   // التفّ العدّاد: 10 مشغول
        XCTAssertEqual(CPUMath.usage(from: a, to: b)!.total, 0.5, accuracy: 1e-9)
    }

    func testSamplerReadsRealTicks() {
        let s = CPUSampler()
        let t = s.readTicks()
        XCTAssertNotNil(t)
        XCTAssertGreaterThan(s.coreCount, 0)
        XCTAssertGreaterThan(t!.idle + t!.user + t!.system, 0)
    }

    // MARK: العلامات

    func testTicksEmptyAndFull() {
        XCTAssertTrue(TickMath.pieces(fraction: 0).isEmpty)
        let full = TickMath.pieces(fraction: 1)
        XCTAssertEqual(full.filter { !$0.warn }.count, 10)   // 0…9.6 → 9 كاملة + جزء من العاشرة
        XCTAssertEqual(full.filter(\.warn).count, 3)          // جزء العاشرة + 11 + 12
        XCTAssertEqual(Set(full.map(\.k)).count, 12)
    }

    func testTicksHalfLoad() {
        let p = TickMath.pieces(fraction: 0.5)
        XCTAssertEqual(p.count, 6)
        XCTAssertTrue(p.allSatisfy { !$0.warn && $0.a == 0 && $0.b == 1 })
        XCTAssertEqual(p.map(\.k), [0, 1, 2, 3, 4, 5])
    }

    func testTicksWarnSplitAtEighty() {
        let p = TickMath.pieces(fraction: 0.9)   // 10.8 علامة
        let tenth = p.filter { $0.k == 9 }
        XCTAssertEqual(tenth.count, 2)
        XCTAssertEqual(Double(tenth[0].b), 0.6, accuracy: 1e-9)   // عادي حتى 9.6
        XCTAssertTrue(tenth[1].warn)
        XCTAssertEqual(Double(tenth[1].b), 1, accuracy: 1e-9)
        XCTAssertTrue(p.first { $0.k == 10 }!.warn)
        XCTAssertEqual(Double(p.first { $0.k == 10 }!.b), 0.8, accuracy: 1e-9)
        XCTAssertNil(p.first { $0.k == 11 })
    }

    func testHalfTicksQuantization() {
        XCTAssertEqual(TickMath.halfTicks(fraction: 0), 0)
        XCTAssertEqual(TickMath.halfTicks(fraction: 0.04), 0)
        XCTAssertEqual(TickMath.halfTicks(fraction: 0.0417), 1)
        XCTAssertEqual(TickMath.halfTicks(fraction: 0.5), 12)
        XCTAssertEqual(TickMath.halfTicks(fraction: 1), 24)
        XCTAssertEqual(TickMath.halfTicks(fraction: 1.7), 24)
    }

    // MARK: الذاكرة

    func testMemoryStatsFormula() {
        let s = MemoryMath.stats(pageSize: 16384, total: 16 * 1_073_741_824,
                                 internalPages: 1000, purgeable: 100, wired: 200, compressor: 50, external: 300,
                                 swapUsed: 0, pressure: .warning)
        XCTAssertEqual(s.app, 900 * 16384)
        XCTAssertEqual(s.wired, 200 * 16384)
        XCTAssertEqual(s.compressed, 50 * 16384)
        XCTAssertEqual(s.cached, 400 * 16384)
        XCTAssertEqual(s.used, 1150 * 16384)
        XCTAssertEqual(s.pressure, .warning)
    }

    func testMemoryPressureMapping() {
        XCTAssertEqual(MemoryPressure.from(level: 1), .normal)
        XCTAssertEqual(MemoryPressure.from(level: 2), .warning)
        XCTAssertEqual(MemoryPressure.from(level: 4), .critical)
        XCTAssertEqual(MemoryPressure.from(level: 0), .normal)
    }

    func testMemoryReaderReadsSomething() {
        let m = MemoryReader.read()
        XCTAssertNotNil(m)
        XCTAssertGreaterThan(m!.used, 0)
        XCTAssertLessThanOrEqual(m!.used, m!.total)
    }

    // MARK: العمليات

    func testProcessLoadDelta() {
        let prev: [Int32: UInt64] = [1: 1_000_000_000, 2: 500]
        let cur = [ProcessReading(pid: 1, cpuTimeNs: 2_000_000_000, footprint: 1),
                   ProcessReading(pid: 2, cpuTimeNs: 500, footprint: 1),
                   ProcessReading(pid: 3, cpuTimeNs: 999, footprint: 1)]      // جديدة
        let l = ProcessMath.loads(previous: prev, current: cur, elapsed: 2)
        XCTAssertEqual(l[1]!, 0.5, accuracy: 1e-9)   // ثانية معالج في ثانيتين = 50٪ من نواة
        XCTAssertEqual(l[2]!, 0)
        XCTAssertEqual(l[3]!, 0)
        XCTAssertTrue(ProcessMath.loads(previous: prev, current: cur, elapsed: 0).isEmpty)
    }

    func testAppBundleGrouping() {
        XCTAssertEqual(ProcessMath.appBundle(of: "/Applications/Safari.app/Contents/MacOS/Safari"), "/Applications/Safari.app")
        XCTAssertEqual(ProcessMath.appBundle(of: "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/1/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"),
                       "/Applications/Google Chrome.app")
        XCTAssertNil(ProcessMath.appBundle(of: "/usr/libexec/trustd"))
        XCTAssertEqual(ProcessMath.displayName(path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", fallback: "x"), "Google Chrome")
        XCTAssertEqual(ProcessMath.displayName(path: "/usr/libexec/trustd", fallback: "x"), "trustd")
        XCTAssertEqual(ProcessMath.displayName(path: "", fallback: "kernel_task"), "kernel_task")
    }

    func testGroupSumsHelpersUnderApp() {
        let rs = [ProcessReading(pid: 10, cpuTimeNs: 0, footprint: 100),
                  ProcessReading(pid: 11, cpuTimeNs: 0, footprint: 50),
                  ProcessReading(pid: 12, cpuTimeNs: 0, footprint: 7)]
        let paths: [Int32: String] = [10: "/Applications/X.app/Contents/MacOS/X",
                                      11: "/Applications/X.app/Contents/Frameworks/H.app/Contents/MacOS/H",
                                      12: "/usr/libexec/y"]
        let g = ProcessMath.group(readings: rs, loads: [10: 0.2, 11: 0.3, 12: 0.1], paths: paths, names: [12: "y"])
        let x = g.first { $0.name == "X" }!
        XCTAssertEqual(x.pid, 10)
        XCTAssertEqual(x.cpu, 0.5, accuracy: 1e-9)
        XCTAssertEqual(x.memory, 150)
        XCTAssertEqual(x.processCount, 2)
        XCTAssertEqual(g.count, 2)
        let ungrouped = ProcessMath.group(readings: rs, loads: [:], paths: paths, names: [:], groupHelpers: false)
        XCTAssertEqual(ungrouped.count, 3)
    }

    func testTopFive() {
        let ls = (0..<8).map { ProcessLoad(key: "\($0)", pid: Int32($0), name: "\($0)", path: "", cpu: Double($0), memory: UInt64(100 - $0)) }
        XCTAssertEqual(ProcessMath.top(ls, by: true).map(\.name), ["7", "6", "5", "4", "3"])
        XCTAssertEqual(ProcessMath.top(ls, by: false).map(\.name), ["0", "1", "2", "3", "4"])
    }

    func testProcessSamplerReadsRealProcesses() {
        let s = ProcessSampler()
        let rs = s.readings()
        XCTAssertGreaterThan(rs.count, 10)
        XCTAssertTrue(rs.contains { $0.pid == ProcessInfo.processInfo.processIdentifier })
    }

    // MARK: التنبيه الذكي

    func testHogFiresOnceAfterDuration() {
        var w = HogWatcher(threshold: 0.5, minDuration: 120)
        let hog = ProcessLoad(key: "a", pid: 1, name: "A", path: "", cpu: 0.9, memory: 0)
        let calm = ProcessLoad(key: "b", pid: 2, name: "B", path: "", cpu: 0.1, memory: 0)
        XCTAssertTrue(w.update(loads: [hog, calm], now: 0).isEmpty)
        XCTAssertTrue(w.update(loads: [hog, calm], now: 119).isEmpty)
        XCTAssertTrue(w.current(now: 119).isEmpty)
        let fired = w.update(loads: [hog, calm], now: 120)
        XCTAssertEqual(fired.map(\.name), ["A"])
        XCTAssertEqual(w.current(now: 121).map(\.name), ["A"])
        XCTAssertTrue(w.update(loads: [hog, calm], now: 300).isEmpty)    // لا يتكرر
    }

    func testHogResetsWhenDropsBelowThreshold() {
        var w = HogWatcher(threshold: 0.5, minDuration: 120)
        var p = ProcessLoad(key: "a", pid: 1, name: "A", path: "", cpu: 0.9, memory: 0)
        w.update(loads: [p], now: 0)
        p.cpu = 0.2
        w.update(loads: [p], now: 60)          // نزل تحت الحد: يبدأ العدّ من جديد
        p.cpu = 0.9
        w.update(loads: [p], now: 61)
        XCTAssertTrue(w.update(loads: [p], now: 180).isEmpty)
        XCTAssertEqual(w.update(loads: [p], now: 181).count, 1)
    }

    func testHogNotifiesAgainAfterRelaunch() {
        var w = HogWatcher(threshold: 0.5, minDuration: 10)
        let p = ProcessLoad(key: "a", pid: 1, name: "A", path: "", cpu: 0.9, memory: 0)
        w.update(loads: [p], now: 0)
        XCTAssertEqual(w.update(loads: [p], now: 10).count, 1)
        w.update(loads: [], now: 11)             // أُغلق
        w.update(loads: [p], now: 12)            // فُتح من جديد
        XCTAssertEqual(w.update(loads: [p], now: 22).count, 1)
    }

    // MARK: الطاقة

    func testPowerMath() {
        XCTAssertEqual(PowerMath.signed(-1200), -1200)
        XCTAssertEqual(PowerMath.signed(Int64(UInt32.max) - 1199), -1200)   // ملفوفة 32 بت
        XCTAssertEqual(PowerMath.watts(milliAmps: -1200, milliVolts: 12000), 14.4, accuracy: 1e-9)
        XCTAssertEqual(PowerMath.health(maxCapacity: 4500, designCapacity: 5000), 90)
        XCTAssertNil(PowerMath.health(maxCapacity: 0, designCapacity: 5000))
    }

    // MARK: السجل

    func testHistoryWindow() {
        var h = History(window: 60)
        for t in stride(from: 0, through: 90, by: 10) { h.append(Double(t), at: TimeInterval(t)) }
        XCTAssertEqual(h.points.first?.t, 30)
        XCTAssertEqual(h.points.count, 7)
        let n = h.normalized(now: 90, maxValue: 90)
        XCTAssertEqual(n.last!.x, 1, accuracy: 1e-9)
        XCTAssertEqual(n.first!.x, 0, accuracy: 1e-9)
        XCTAssertEqual(n.last!.y, 1, accuracy: 1e-9)
    }

    // MARK: التنسيق

    func testFormat() {
        XCTAssertEqual(Format.percent(0.4249, .en), "42%")
        XCTAssertEqual(Format.percent(0.425, .ar), "43٪")
        XCTAssertEqual(Format.bytes(12_884_901_888, .en), "12.0 GB")
        XCTAssertEqual(Format.bytes(536_870_912, .en), "512 MB")
        XCTAssertEqual(Format.bytes(536_870_912, .ar), "\u{2067}512 م.ب\u{2069}")
        XCTAssertEqual(Format.minutes(200, .en), "3h 20m")
        XCTAssertEqual(Format.minutes(45, .ar), "\u{2067}45 د\u{2069}")
    }

    // MARK: التخزين

    func testStorageMath() {
        let s = StorageStats(total: 250, available: 100)
        XCTAssertEqual(s.used, 150)
        XCTAssertEqual(s.usedFraction, 0.6, accuracy: 1e-9)
        XCTAssertEqual(StorageStats(total: 100, available: 120).used, 0)   // لا سالب
        XCTAssertEqual(StorageStats(total: 0, available: 0).usedFraction, 0)
    }

    func testStorageReaderReadsDisk() {
        let s = StorageReader.read()
        XCTAssertNotNil(s)
        XCTAssertGreaterThan(s!.total, 0)
        XCTAssertLessThanOrEqual(s!.available, s!.total)
    }

    // MARK: الشبكة

    func testNetRate() {
        let a = NetCounters(rx: 1_000, tx: 500)
        let b = NetCounters(rx: 5_000, tx: 700)
        let r = NetMath.rate(from: a, to: b, elapsed: 2)!
        XCTAssertEqual(r.down, 2_000, accuracy: 1e-9)
        XCTAssertEqual(r.up, 100, accuracy: 1e-9)
        XCTAssertNil(NetMath.rate(from: a, to: b, elapsed: 0))
        XCTAssertEqual(NetMath.rate(from: b, to: a, elapsed: 1)!, .zero)   // عدّاد أُعيد: لا سالب
    }

    func testNetInterfaceFilter() {
        XCTAssertTrue(NetMath.isCounted("en0"))
        XCTAssertFalse(NetMath.isCounted("lo0"))
        XCTAssertFalse(NetMath.isCounted("utun3"))
        XCTAssertFalse(NetMath.isCounted("bridge0"))
    }

    func testNetReaderReadsCounters() {
        XCTAssertNotNil(NetReader.read())
    }

    func testFormatRate() {
        XCTAssertEqual(Format.rate(0), "0 B/s")
        XCTAssertEqual(Format.rate(850), "850 B/s")
        XCTAssertEqual(Format.rate(999.7), "1.0 KB/s")
        XCTAssertEqual(Format.rate(5_200), "5.2 KB/s")
        XCTAssertEqual(Format.rate(48_000), "48 KB/s")
        XCTAssertEqual(Format.rate(1_230_000), "1.2 MB/s")
    }

    // MARK: السجل بنافذة جزئية، والضغط، والقرص، وحالة الطاقة

    func testHistorySpanAndMax() {
        var h = History(window: 600)
        for t in stride(from: 0, through: 600, by: 60) { h.append(Double(t), at: TimeInterval(t)) }
        let last60 = h.normalized(now: 600, span: 60, maxValue: 600)
        XCTAssertEqual(last60.count, 2)                       // 540 و600
        XCTAssertEqual(last60.first!.x, 0, accuracy: 1e-9)
        XCTAssertEqual(h.max(span: 120, now: 600), 600)
        XCTAssertEqual(h.max(now: 600), 600)
        XCTAssertEqual(h.points.count, 11)
    }

    func testPressureFraction() {
        XCTAssertEqual(MemoryMath.pressureFraction(availablePercent: 37), 0.63, accuracy: 1e-9)
        XCTAssertEqual(MemoryMath.pressureFraction(availablePercent: 120), 0)
        XCTAssertEqual(MemoryMath.pressureFraction(availablePercent: -5), 1)
    }

    func testDiskRate() {
        let a = DiskCounters(read: 0, written: 1_000)
        let b = DiskCounters(read: 4_000_000, written: 500)   // عدّاد الكتابة أُعيد
        let r = DiskMath.rate(from: a, to: b, elapsed: 2)!
        XCTAssertEqual(r.read, 2_000_000, accuracy: 1e-9)
        XCTAssertEqual(r.write, 0)
        XCTAssertNil(DiskMath.rate(from: a, to: b, elapsed: 0))
    }

    func testDiskReaderReadsCounters() {
        XCTAssertNotNil(DiskIOReader.read())
    }

    func testPowerState() {
        var p = PowerStats()
        p.hasBattery = true; p.percent = 80; p.onAC = true; p.isCharging = false
        XCTAssertEqual(p.state, .pluggedIdle)
        p.isCharging = true
        XCTAssertEqual(p.state, .charging)
        p.isCharging = false; p.onAC = false; p.percent = 9
        XCTAssertEqual(p.state, .battery)
        XCTAssertTrue(p.isLow)
        p.onAC = true
        XCTAssertFalse(p.isLow)
    }

    // MARK: الرسوميات لكل عملية

    func testGPUCreatorParse() {
        XCTAssertEqual(GPUMath.parseCreator("pid 420, WindowServer")?.pid, 420)
        XCTAssertEqual(GPUMath.parseCreator("pid 420, WindowServer")?.name, "WindowServer")
        XCTAssertEqual(GPUMath.parseCreator("pid 7, Google Chrome Helper, x")?.name, "Google Chrome Helper, x")
        XCTAssertNil(GPUMath.parseCreator("kernel"))
    }

    func testGPULoads() {
        let l = GPUMath.loads(previous: [1: 0, 2: 500], current: [1: 1_000_000_000, 2: 400, 3: 9], elapsed: 2)
        XCTAssertEqual(l[1]!, 0.5, accuracy: 1e-9)
        XCTAssertNil(l[2])      // عدّاد نقص: يُتجاهل
        XCTAssertNil(l[3])      // جديدة بلا قراءة سابقة
    }

    func testGroupAddsGPUOnlyProcesses() {
        let rs = [ProcessReading(pid: 10, cpuTimeNs: 0, footprint: 1)]
        let g = ProcessMath.group(readings: rs, loads: [:], paths: [10: "/Applications/X.app/Contents/MacOS/X"], names: [:],
                                  gpu: [10: 0.2, 420: 0.3, 500: 0], gpuNames: [420: "WindowServer"])
        XCTAssertEqual(g.count, 2)
        XCTAssertEqual(ProcessMath.topGPU(g).map(\.name), ["WindowServer", "X"])
    }

    func testGPUReaderPerProcess() {
        XCTAssertFalse(GPUReader.perProcessTimes().isEmpty)
    }

    func testThermalMapping() {
        XCTAssertEqual(ThermalLevel(.serious), .serious)
        XCTAssertTrue(ThermalLevel.critical.isWarning)
        XCTAssertFalse(ThermalLevel.fair.isWarning)
        XCTAssertLessThan(ThermalLevel.nominal, ThermalLevel.fair)
    }

    func testTermShowsEnglishCodeBesideArabic() {
        XCTAssertEqual(term("المعالج", "CPU", .ar), "المعالج \u{2066}CPU\u{2069}")
        XCTAssertEqual(term("المعالج", "CPU", .en), "CPU")
    }
}
