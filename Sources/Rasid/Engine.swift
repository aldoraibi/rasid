import Foundation
import RasidCore

/// سجل تطبيق واحد: المعالج (كسر من نواة) والذاكرة (بايت).
struct AppHistory {
    var cpu = History()
    var memory = History()
    var lastSeen: TimeInterval = 0
    var name = ""
}

/// لقطة كاملة لحالة الجهاز — قيمة تُنسخ إلى الواجهة كما هي.
struct Snapshot {
    var cpu = CPUUsage.zero
    var coreCount = 1
    var gpu: Double?
    var storage: StorageStats?
    var net: NetRate?
    var netTotals: NetCounters?
    var disk: DiskRate?
    var diskTotals: DiskCounters?
    var memory: MemoryStats?
    var power = PowerStats()
    var thermal = ThermalLevel.nominal

    // سجل 10 دقائق (في الذاكرة فقط)
    var cpuUser = History()
    var cpuSystem = History()
    var cpuTotal = History()
    var gpuHistory = History()
    var memUsed = History()
    var memPressure = History()
    var memPressureLevel = History()
    var thermalHistory = History()
    var netDown = History()
    var netUp = History()
    var diskRead = History()
    var diskWrite = History()
    var wattsHistory = History()
    /// نسبة البطارية: 12 ساعة بنقطة كل دقيقة.
    var batteryHistory = History(window: 12 * 3600)
    /// أحدث 8 قراءات للمعالج لأعمدة الشريط.
    var cpuBars: [Double] = []

    var apps: [String: AppHistory] = [:]
    var topCPU: [ProcessLoad] = []
    var topMemory: [ProcessLoad] = []
    var topGPU: [ProcessLoad] = []
    /// كل التطبيقات في آخر مسح — لصفحة تطبيق معيّن.
    var allLoads: [String: ProcessLoad] = [:]
    var hogs: [HogWatcher.Hog] = []
    var unreadableCount = 0
    var unmeasuredFraction = 0.0
    var now: TimeInterval = 0
    var startedAt: TimeInterval = 0
    var ready = false
}

/// محرّك القياس: يعمل على قائمة خلفية بمؤقّت واحد، ولا يلمس الواجهة.
/// اللوح مغلق: القراءات الخفيفة كل فترة، ومسح العمليات كل 5 ثوانٍ فقط.
/// اللوح مفتوح: كل شيء كل فترة، والعمليات كل ثانيتين على الأقل.
final class Engine {
    struct Config: Equatable {
        var interval: TimeInterval = 2
        var panelOpen = false
        var groupHelpers = true
        var alertThreshold = 0.5
        var alertsEnabled = true
        /// تطبيق مفتوحة صفحته: يُسجَّل حتى لو لم يكن في الأعلى.
        var pinnedApp: String?
    }

    private let q = DispatchQueue(label: "local.rasid.engine", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var config = Config()
    private let cpu = CPUSampler()
    private let procs = ProcessSampler()
    private var watcher = HogWatcher()
    private var snap = Snapshot()
    private var lastScan: TimeInterval = -1000
    private var lastPower: TimeInterval = -1000
    private var lastStorage: TimeInterval = -1000
    private var lastBattery: TimeInterval = -1000
    private var lastNet: (c: NetCounters, t: TimeInterval)?
    private var lastDisk: (c: DiskCounters, t: TimeInterval)?
    /// عدد التطبيقات التي يُحفظ سجلها من كل قائمة (المعالج والذاكرة).
    private let trackedApps = 15

    var onSnapshot: ((Snapshot) -> Void)?
    var onHogs: (([HogWatcher.Hog]) -> Void)?

    func start(_ c: Config) {
        q.async {
            self.config = c
            self.snap.startedAt = ProcessInfo.processInfo.systemUptime
            self.reschedule(); self.tick()
        }
    }

    func update(_ c: Config) {
        q.async {
            let reopened = c.panelOpen && !self.config.panelOpen
            let newPin = c.pinnedApp != nil && c.pinnedApp != self.config.pinnedApp
            let intervalChanged = c.interval != self.config.interval
            self.config = c
            self.procs.groupHelpers = c.groupHelpers
            self.watcher.threshold = c.alertThreshold
            if intervalChanged { self.reschedule() }
            if reopened || newPin { self.tick(forceScan: true) }
        }
    }

    private func reschedule() {
        timer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now() + config.interval, repeating: config.interval, leeway: .milliseconds(150))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    private func tick(forceScan: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        snap.now = now
        snap.coreCount = max(cpu.coreCount, 1)
        if let u = cpu.sample() {
            snap.cpu = u
            snap.cpuUser.append(u.user, at: now)
            snap.cpuSystem.append(u.system, at: now)
            snap.cpuTotal.append(u.total, at: now)
            snap.cpuBars.append(u.total)
            if snap.cpuBars.count > 8 { snap.cpuBars.removeFirst(snap.cpuBars.count - 8) }
            snap.ready = true
        }
        if let m = MemoryReader.read() {
            snap.memory = m
            snap.memUsed.append(m.usedFraction, at: now)
            snap.memPressure.append(m.pressureFraction, at: now)
            snap.memPressureLevel.append(Double(m.pressure.rawValue), at: now)
        }
        snap.gpu = GPUReader.utilization()
        if let g = snap.gpu { snap.gpuHistory.append(g, at: now) }
        if let c = NetReader.read() {
            if let prev = lastNet, let r = NetMath.rate(from: prev.c, to: c, elapsed: now - prev.t) {
                snap.net = r
                snap.netDown.append(r.down, at: now)
                snap.netUp.append(r.up, at: now)
            }
            lastNet = (c, now)
            snap.netTotals = c
        }
        if let c = DiskIOReader.read() {
            if let prev = lastDisk, let r = DiskMath.rate(from: prev.c, to: c, elapsed: now - prev.t) {
                snap.disk = r
                snap.diskRead.append(r.read, at: now)
                snap.diskWrite.append(r.write, at: now)
            }
            lastDisk = (c, now)
            snap.diskTotals = c
        }
        snap.thermal = .current
        snap.thermalHistory.append(Double(snap.thermal.rawValue), at: now)

        // سعة القرص تتغيّر ببطء: كل 30 ثانية، أو فور فتح اللوح.
        if forceScan || snap.storage == nil || now - lastStorage >= 30 {
            snap.storage = StorageReader.read()
            lastStorage = now
        }

        if config.panelOpen || now - lastPower >= 5 {
            snap.power = PowerReader.read()
            lastPower = now
            if let w = snap.power.watts { snap.wattsHistory.append(w, at: now) }
            if snap.power.hasBattery, now - lastBattery >= 60 {
                snap.batteryHistory.append(Double(snap.power.percent) / 100, at: now)
                lastBattery = now
            }
        }

        let scanEvery: TimeInterval = config.panelOpen ? max(config.interval, 2) : 5
        if forceScan || now - lastScan >= scanEvery - 0.05 {
            // الرسوميات لكل تطبيق تُقاس فقط واللوح مفتوح (قراءة سجل IOKit أثقل من غيرها)
            let loads = procs.sample(now: now, gpuTimes: config.panelOpen ? GPUReader.perProcessTimes() : nil)
            lastScan = now
            snap.topCPU = ProcessMath.top(loads, by: true)
            snap.topMemory = ProcessMath.top(loads, by: false)
            snap.topGPU = ProcessMath.topGPU(loads)
            snap.allLoads = Dictionary(loads.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            snap.unreadableCount = procs.unreadableCount
            let measured = loads.reduce(0) { $0 + $1.cpu } / Double(snap.coreCount)
            snap.unmeasuredFraction = max(0, snap.cpu.total - measured)
            recordApps(loads, now: now)
            if config.alertsEnabled {
                let fired = watcher.update(loads: loads, now: now)
                snap.hogs = watcher.current(now: now)
                if !fired.isEmpty { onHogs?(fired) }
            } else {
                snap.hogs = []
            }
        }
        onSnapshot?(snap)
    }

    /// سجل أعلى 15 تطبيقاً في المعالج وأعلى 15 في الذاكرة، والتطبيق المفتوحة صفحته.
    /// ما غاب أكثر من 10 دقائق يُحذف، فيبقى الحجم محدوداً.
    private func recordApps(_ loads: [ProcessLoad], now: TimeInterval) {
        var keys = Set(ProcessMath.top(loads, by: true, count: trackedApps).map(\.key))
        keys.formUnion(ProcessMath.top(loads, by: false, count: trackedApps).map(\.key))
        if let p = config.pinnedApp { keys.insert(p) }
        for l in loads where keys.contains(l.key) {
            var h = snap.apps[l.key] ?? AppHistory()
            h.cpu.append(l.cpu, at: now)
            h.memory.append(Double(l.memory), at: now)
            h.lastSeen = now
            h.name = l.name
            snap.apps[l.key] = h
        }
        snap.apps = snap.apps.filter { now - $0.value.lastSeen <= 600 || $0.key == config.pinnedApp }
    }
}
