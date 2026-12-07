import AppKit
import RasidCore
import SwiftUI

/// راصد يُدار من AppKit: أيقونة في شريط القوائم تفتح لوحاً زجاجياً شفافاً (NSPanel) بدل MenuBarExtra،
/// لأن نافذة MenuBarExtra ترسم خلفية معتمة خاصة بها لا يمكن إزالتها.
/// نقطة البدء من AppKit مباشرة — بلا مشاهد SwiftUI. كان مشهد `Settings { EmptyView() }` شرطاً شكلياً لهيكل
/// SwiftUI، لكن النظام صار يستعيد نافذته الفارغة «إعدادات راصد» عند كل تشغيل.
@main
enum RasidMain {
    @MainActor private static let delegate = AppDelegate()
    @MainActor static func main() {
        // لا استعادة لنوافذ الجلسة السابقة
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel!
    private var status: StatusController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        model = AppModel()
        let a = CommandLine.arguments
        if a.contains("--render-check") || a.contains("--render-icon") || a.contains("--dump") || a.contains("--bench") {
            RenderCheck.run(model: model)
            return
        }
        status = StatusController(model: model)
        // للمراجعة فقط: `--tour <ثوانٍ>` ينتظر ثم يفتح اللوح ويمرّ على كل صفحة 5 ثوانٍ، لالتقاط الصور بسجل حقيقي.
        if let i = a.firstIndex(of: "--tour"), i + 1 < a.count, let delay = Double(a[i + 1]) {
            let pages: [Detail?] = [nil, .cpu, .memory, .power, .thermal, .disk, .network, .app("")]
            for (n, d) in pages.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay + Double(n) * 5) { [self] in
                    if n == 0 { status?.show() }
                    if case .app = d { model.detail = model.snap.topCPU.first.map { .app($0.key) } } else { model.detail = d }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + Double(pages.count) * 5) { [self] in status?.close() }
        }
        // للمراجعة: `--open menu` يفتح اللوح، و `--open settings` يفتح الإعدادات.
        if let i = a.firstIndex(of: "--open"), i + 1 < a.count {
            let id = a[i + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in
                if id == "menu" { status?.show() } else { Windows.open(id, model: model) }
            }
        }
    }
}

// MARK: النوافذ

@MainActor
enum Windows {
    private static var open: [String: NSWindow] = [:]

    static func open(_ id: String, model: AppModel) {
        StatusController.shared?.close()
        if let w = open[id] {
            bringToFront(w)
            return
        }
        let root = AnyView(SettingsView(onClose: { Windows.close(id) })
            .environmentObject(model).localized().preferredColorScheme(.dark))
        let host = NSHostingController(rootView: root)
        let w = SettingsWindow(contentViewController: host)
        w.title = tr("راصد — الإعدادات", "Rasid — Settings")
        w.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        w.isReleasedWhenClosed = false
        // نافذة شفافة: يظهر زجاج الإعدادات وحده، ويتأثر بمقياس الشفافية مثل اللوح.
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = true
        // لا شريط عنوان: أزرار النظام مخفية، والأزرار الثلاثة تُرسم داخل رأس الإعدادات،
        // والنافذة تُسحب من أي فراغ فيها. الإغلاق أيضاً بـ Esc أو ⌘W.
        WindowChrome.apply(w)
        // الارتفاع لا يتجاوز الشاشة
        let screenH = NSScreen.main?.visibleFrame.height ?? 800
        w.setContentSize(NSSize(width: 440, height: min(760, screenH - 40)))
        w.center()
        open[id] = w
        bringToFront(w)
    }

    static func close(_ id: String) {
        open[id]?.close()
    }

    /// تطبيق شريط القوائم لا يصبح نشطاً تلقائياً؛ بدون هذا تفتح النافذة خلف غيرها ولا تستقبل النقر الأول.
    private static func bringToFront(_ w: NSWindow) {
        if #available(macOS 14, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
    }
}

/// نافذة الإعدادات: Esc و⌘W يغلقانها — تطبيق الشريط بلا قائمة رئيسية، فلا يعمل ⌘W وحده.
final class SettingsWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w" {
            close(); return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

// MARK: أيقونة شريط القوائم واللوح الزجاجي

/// لوح بلا إطار ولا خلفية: كل ما يظهر هو زجاج MenuView نفسه فوق سطح المكتب.
final class GlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { StatusController.shared?.close() }
}

@MainActor
final class StatusController: NSObject, NSWindowDelegate {
    static weak var shared: StatusController?

    private let model: AppModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel: GlassPanel
    private let host: NSHostingView<AnyView>
    private var clickMonitor: Any?
    private var lastClose = Date.distantPast
    private let barView = StatusBarView()

    init(model: AppModel) {
        self.model = model
        host = NSHostingView(rootView: AnyView(
            MenuView().environmentObject(model).localized().preferredColorScheme(.dark)))
        panel = GlassPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        super.init()
        StatusController.shared = self

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.delegate = self
        panel.contentView = host
        // قصّ النافذة على شكل الزجاج المستدير، حتى لا يظهر ظلّ أو حافة مربّعة عند الزوايا.
        host.wantsLayer = true
        host.layer?.cornerRadius = 20
        host.layer?.cornerCurve = .continuous
        host.layer?.masksToBounds = true

        if let b = item.button {
            b.target = self
            b.action = #selector(toggle)
            b.image = nil
            b.title = ""
            barView.frame = b.bounds
            barView.autoresizingMask = [.width, .height]
            b.addSubview(barView)
        }
        item.length = StatusBarView.totalWidth(barView.content)
        model.onStatus = { [weak self] c in self?.updateStatus(c) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.ensureVisible(attempt: 0) }
    }

    /// إذا امتلأ شريط القوائم (خصوصاً بجانب النتوء) يُخفي macOS الأيقونة بصمت، فيبدو أن راصد لا يعمل.
    /// نختصر الشريط إلى المعالج وحده، فإن بقيت مخفية نفتح اللوح حتى يرى المستخدم أن التطبيق يعمل.
    private func ensureVisible(attempt: Int) {
        guard let w = item.button?.window else { return }
        // جُرّب على الجهاز: الأيقونة التي لا تتسع يضعها النظام خارج كل الشاشات (y سالب)، مع أن حالتها «ظاهرة».
        if NSScreen.screens.contains(where: { $0.frame.intersects(w.frame) }) { return }
        if attempt == 0 && Settings.menuStats.count > 1 {
            UserDefaults.standard.set("cpu", forKey: "menuStats")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.ensureVisible(attempt: 1) }
        } else if !panel.isVisible {
            show()
        }
    }

    /// يُستدعى فقط حين يتغيّر محتوى الشريط؛ العرض يتغيّر فقط حين تتغيّر الكتل المختارة.
    private func updateStatus(_ c: StatusContent) {
        barView.content = c
        let w = StatusBarView.totalWidth(c)
        if abs(item.length - w) > 0.5 { item.length = w }
        item.button?.setAccessibilityLabel(c.blocks.map { b -> String in
            switch b {
            case .value(let l, let v, _): "\(l) \(v)"
            case .battery(let f, _, _): "BAT \(Format.percent(f, .en))"
            case .net(let u, let d): "↑ \(u) ↓ \(d)"
            }
        }.joined(separator: ", "))
    }

    @objc private func toggle() {
        if panel.isVisible { close(); return }
        // الضغط على الأيقونة وهو مفتوح يغلقه أولاً (بفقدان التركيز)، فلا نعيد فتحه فوراً.
        if Date().timeIntervalSince(lastClose) < 0.25 { return }
        show()
    }

    func show() {
        model.panelOpen = true
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        guard let button = item.button, let bw = button.window else { return }
        let r = bw.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = Self.screen(for: r)
        let vf = screen.visibleFrame
        // لا نعتمد على ارتفاع الزر: بعد نوم الشاشات لساعات (ومع أكثر من شاشة) قد يعود موضعه قديماً
        // فيُرسم اللوح فوق الشاشة. الحافة العليا دائماً تحت شريط القوائم مباشرة في الشاشة الصحيحة.
        let anchorX = screen.frame.contains(NSPoint(x: r.midX, y: r.midY)) ? r.midX : NSEvent.mouseLocation.x
        let h = min(size.height, vf.height - 12)
        var x = anchorX - size.width / 2
        x = min(max(x, vf.minX + 8), vf.maxX - size.width - 8)
        let y = vf.maxY - h - 6
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: h), display: true)
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.14; panel.animator().alphaValue = 1 }
        panel.invalidateShadow()
        button.highlight(true)
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
    }

    /// يعيد حساب حجم اللوح حين يتغيّر محتواه (ظهور سطر التنبيه مثلاً) مع تثبيت حافته العليا.
    func refit() {
        guard panel.isVisible else { return }
        let size = host.fittingSize
        let f = panel.frame
        let vf = (panel.screen ?? NSScreen.main)?.visibleFrame ?? f
        let top = min(f.maxY, vf.maxY - 6)
        let h = min(size.height, vf.height - 12)
        panel.setFrame(NSRect(x: f.minX, y: top - h, width: size.width, height: h), display: true)
        panel.invalidateShadow()
    }

    /// الشاشة التي فيها زر الشريط؛ وإن كان موضعه قديماً (خارج كل الشاشات) فالشاشة التي تحت الماوس.
    private static func screen(for r: NSRect) -> NSScreen {
        let mid = NSPoint(x: r.midX, y: r.midY)
        if let s = NSScreen.screens.first(where: { $0.frame.contains(mid) }) { return s }
        let m = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(m, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
    }

    func close() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        item.button?.highlight(false)
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
        lastClose = Date()
        model.panelOpen = false
    }

    func windowDidResignKey(_ notification: Notification) { close() }
}

/// أيقونات التطبيقات من النظام، مخزّنة حتى لا تُطلب مع كل تحديث.
@MainActor
enum AppIcons {
    private static var cache: [String: NSImage?] = [:]

    /// أيقونة التطبيق إن كان له أيقونة حقيقية، وإلا `nil` فتُرسم بلاطة حرف بدل أيقونة «exec» العامة.
    static func icon(for p: ProcessLoad) -> NSImage? {
        let key = p.key
        if let i = cache[key] { return i }
        var img: NSImage?
        if let bundle = ProcessMath.appBundle(of: p.path) {
            img = NSWorkspace.shared.icon(forFile: bundle)
        } else if let app = NSRunningApplication(processIdentifier: p.pid), app.bundleURL != nil,
                  app.activationPolicy != .prohibited, let i = app.icon {
            // الخدمات الخلفية (prohibited) أيقونتها exec العامة، فتأخذ بلاطة حرف بدلها.
            img = i
        }
        if cache.count > 200 { cache.removeAll() }
        cache[key] = img
        return img
    }

    /// الاسم المحلّي للتطبيق كما يعرضه النظام، إن وُجد.
    static func name(for p: ProcessLoad) -> String {
        NSRunningApplication(processIdentifier: p.pid)?.localizedName ?? p.name
    }
}
