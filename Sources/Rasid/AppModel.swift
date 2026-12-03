import AppKit
import Combine
import RasidCore
import ServiceManagement
import UserNotifications

/// الأرقام التي تظهر بجانب حلقة الشريط، كلٌّ بعنوانه الصغير فوقه حتى يُعرف ما هو بنظرة.
enum MenuStat: String, CaseIterable {
    case cpu, ram, gpu, ssd, bat, net
    var label: String {
        switch self {
        case .cpu: "CPU"
        case .ram: "RAM"
        case .gpu: "GPU"
        case .ssd: "SSD"
        case .bat: "BAT"
        case .net: "NET"
        }
    }
    var title: String {
        switch self {
        case .cpu: tr("المعالج", "CPU")
        case .ram: tr("الذاكرة", "Memory")
        case .gpu: tr("الرسوميات", "GPU")
        case .ssd: tr("القرص (المستخدم منه)", "Disk (used)")
        case .bat: tr("البطارية", "Battery")
        case .net: tr("الشبكة (رفع ↑ وتنزيل ↓)", "Network (up ↑, down ↓)")
        }
    }
}

/// صفحات التفاصيل في اللوح.
enum Detail: Equatable {
    case cpu, memory, power, thermal, disk, network
    case app(String)
}

/// ما يظهر في الشريط — قيمة تُقارن، فلا يُعاد الرسم إلا حين تتغيّر.
struct StatusContent: Equatable {
    enum Block: Equatable {
        case value(label: String, value: String, warn: Bool)
        case battery(fraction: Double, state: PowerStats.State, low: Bool)
        case net(up: String, down: String)
    }
    /// أعمدة المعالج مقرّبة إلى 1/28 (نصف بكسل من ارتفاع 14 نقطة) حتى لا يُعاد الرسم لفروق لا تُرى.
    var bars: [Int]
    var blocks: [Block]

    static func make(from s: Snapshot, stats: [MenuStat]) -> StatusContent {
        let bars = s.cpuBars.map { Int(($0 * 28).rounded()) }
        let blocks: [Block] = stats.compactMap { m in
            switch m {
            case .cpu: .value(label: m.label, value: Format.percent(s.cpu.total, .en), warn: s.cpu.total > TickMath.warnFraction)
            case .ram: s.memory.map { .value(label: m.label, value: Format.percent($0.usedFraction, .en), warn: $0.pressure == .critical) }
            case .gpu: s.gpu.map { .value(label: m.label, value: Format.percent($0, .en), warn: $0 > TickMath.warnFraction) }
            case .ssd: s.storage.map { .value(label: m.label, value: Format.percent($0.usedFraction, .en), warn: $0.usedFraction >= 0.9) }
            case .bat: s.power.hasBattery ? .battery(fraction: Double(s.power.percent) / 100, state: s.power.state, low: s.power.isLow) : nil
            case .net: s.net.map { .net(up: Format.rate($0.up), down: Format.rate($0.down)) }
            }
        }
        return StatusContent(bars: bars, blocks: blocks)
    }
}

/// الإعدادات المحفوظة (UserDefaults) — القيم الافتراضية تُسجَّل عند التشغيل.
enum Settings {
    static let defaults: [String: Any] = [
        "lang": "ar", "interval": 2.0, "menuStats": "cpu,ram,gpu,ssd,bat,net", "alertsEnabled": true,
        "alertThreshold": 50.0, "menuTransparency": 0.8, "groupHelpers": true,
    ]
    static var interval: TimeInterval { UserDefaults.standard.double(forKey: "interval") }
    /// بترتيب ثابت: المعالج، الذاكرة، الرسوميات، البطارية.
    static var menuStats: [MenuStat] {
        let on = Set((UserDefaults.standard.string(forKey: "menuStats") ?? "").split(separator: ",").map(String.init))
        return MenuStat.allCases.filter { on.contains($0.rawValue) }
    }
    static func setMenuStat(_ s: MenuStat, on: Bool) {
        var set = Set(menuStats.map(\.rawValue))
        if on { set.insert(s.rawValue) } else { set.remove(s.rawValue) }
        UserDefaults.standard.set(MenuStat.allCases.map(\.rawValue).filter(set.contains).joined(separator: ","), forKey: "menuStats")
    }
    static var alertsEnabled: Bool { UserDefaults.standard.bool(forKey: "alertsEnabled") }
    static var alertThreshold: Double { UserDefaults.standard.double(forKey: "alertThreshold") / 100 }
    static var groupHelpers: Bool { UserDefaults.standard.bool(forKey: "groupHelpers") }
}

/// الحالة المعروضة: تُنشر إلى الواجهة فقط واللوح مفتوح، وتحدّث الأيقونة فقط حين تتغيّر علاماتها.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var snap = Snapshot()
    private let widget = WidgetBridge()
    private let engine = Engine()
    private var latest = Snapshot()
    private var defaultsObserver: Any?

    /// يُستدعى فقط حين يتغيّر ما يظهر في الشريط.
    var onStatus: ((StatusContent) -> Void)?
    private var lastStatus: StatusContent?

    /// الصفحة المفتوحة في اللوح: nil = الصفحة الرئيسية.
    @Published var detail: Detail? {
        didSet {
            guard detail != oldValue else { return }
            pushConfig()
            DispatchQueue.main.async { StatusController.shared?.refit() }
        }
    }

    var panelOpen = false {
        didSet {
            guard panelOpen != oldValue else { return }
            if panelOpen { snap = latest } else { detail = nil }
            pushConfig()
        }
    }

    init() {
        UserDefaults.standard.register(defaults: Settings.defaults)
        engine.onSnapshot = { [weak self] s in
            DispatchQueue.main.async { self?.receive(s) }
        }
        engine.onHogs = { [weak self] hogs in
            DispatchQueue.main.async { self?.notify(hogs) }
        }
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.pushConfig() } }
        engine.start(config)
    }

    private var config: Engine.Config {
        Engine.Config(interval: [1.0, 2.0, 5.0].contains(Settings.interval) ? Settings.interval : 2,
                      panelOpen: panelOpen, groupHelpers: Settings.groupHelpers,
                      alertThreshold: max(0.1, Settings.alertThreshold), alertsEnabled: Settings.alertsEnabled,
                      pinnedApp: { if case .app(let k) = detail { return k } else { return nil } }())
    }

    private func pushConfig() {
        engine.update(config)
        // تغيير نص الشريط من الإعدادات يظهر فوراً
        updateStatus(latest)
    }

    private func receive(_ s: Snapshot) {
        latest = s
        widget.push(s)
        updateStatus(s)
        if panelOpen { snap = s }
    }

    private func updateStatus(_ s: Snapshot) {
        guard s.ready else { return }
        let c = StatusContent.make(from: s, stats: Settings.menuStats)
        guard c != lastStatus else { return }
        lastStatus = c
        onStatus?(c)
    }

    // MARK: الإشعارات

    /// الإشعار يحتاج حزمة تطبيق حقيقية (لا يعمل من ملف تنفيذي مجرّد)، ويطلب إذن الإشعارات من النظام
    /// مرة واحدة عند أول تنبيه يستحق الإرسال.
    private var canNotify: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app") }

    private func notify(_ hogs: [HogWatcher.Hog]) {
        guard canNotify, let h = hogs.first else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let c = UNMutableNotificationContent()
            c.title = tr("راصد: «\(h.name)» يستهلك المعالج", "Rasid: “\(h.name)” is hogging the CPU")
            c.body = tr("يستخدم \(Format.percent(h.cpu)) من نواة منذ أكثر من دقيقتين. افتح راصد لإنهائه إن لزم.",
                        "Using \(Format.percent(h.cpu)) of a core for over two minutes. Open Rasid to end it if needed.")
            center.add(UNNotificationRequest(identifier: "hog-\(h.key)", content: c, trigger: nil))
        }
    }

    // MARK: إنهاء التطبيقات

    /// إنهاء بتأكيد دائماً: طبيعي أولاً، وإن لم يستجب خلال 3 ثوانٍ يُعرض تأكيد ثانٍ صريح للإنهاء القسري.
    func endProcess(_ p: ProcessLoad) {
        StatusController.shared?.close()
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = tr("إنهاء «\(p.name)»؟", "End “\(p.name)”?")
        a.informativeText = tr("سيُطلب من التطبيق الإغلاق بشكل طبيعي، وقد يسألك عن حفظ عملك. لن يُنهى قسراً إلا إذا لم يستجب وأكّدت ذلك بنفسك.",
                               "The app will be asked to quit normally and may ask you to save. It will only be force-ended if it does not respond and you confirm again.")
        a.addButton(withTitle: tr("إنهاء", "End"))
        a.addButton(withTitle: tr("إلغاء", "Cancel"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        handle(ProcessSampler.end(p.pid, force: false), p)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard ProcessSampler.isAlive(p.pid) else { return }
            self?.forceEnd(p)
        }
    }

    private func forceEnd(_ p: ProcessLoad) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.alertStyle = .critical
        a.messageText = tr("«\(p.name)» لم يستجب. إنهاء قسري؟", "“\(p.name)” did not respond. Force end?")
        a.informativeText = tr("الإنهاء القسري يغلقه فوراً دون حفظ، وقد تفقد ما لم تحفظه.",
                               "Force ending closes it immediately without saving; unsaved work will be lost.")
        a.addButton(withTitle: tr("إنهاء قسري", "Force End"))
        a.addButton(withTitle: tr("إلغاء", "Cancel"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        handle(ProcessSampler.end(p.pid, force: true), p)
    }

    private func handle(_ r: ProcessSampler.EndResult, _ p: ProcessLoad) {
        guard r == .notPermitted || r == .failed else { return }
        let a = NSAlert()
        a.alertStyle = .informational
        a.messageText = tr("لا يستطيع راصد إنهاء «\(p.name)»", "Rasid can’t end “\(p.name)”")
        a.informativeText = r == .notPermitted
            ? tr("هذه العملية تابعة للنظام أو لمستخدم آخر، وراصد يعمل بلا صلاحيات إدارية. يمكنك إنهاؤها من مراقب النشاط بكلمة المرور.",
                 "This process belongs to the system or another user, and Rasid runs without admin privileges. You can end it from Activity Monitor with your password.")
            : tr("حدث خطأ غير متوقع.", "An unexpected error occurred.")
        a.addButton(withTitle: tr("حسناً", "OK"))
        a.runModal()
    }

    // MARK: النظام

    func openActivityMonitor() {
        StatusController.shared?.close()
        let url = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// التشغيل مع الجهاز عبر SMAppService: بلا نافذة إذن؛ يظهر إشعار النظام «أُضيف إلى عناصر تسجيل الدخول».
    var launchAtLogin: Bool {
        get { canNotify && SMAppService.mainApp.status == .enabled }
        set {
            guard canNotify else { return }
            objectWillChange.send()
            if newValue { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
        }
    }
}
