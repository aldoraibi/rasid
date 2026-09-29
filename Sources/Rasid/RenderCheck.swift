import AppKit
import RasidCore
import SwiftUI

/// للمطوّر فقط:
/// `Rasid --render-check <مجلد>` يقيس بضع ثوانٍ ثم يرسم اللوح والإعدادات بلغتين وحالات الأيقونة إلى صور ويخرج.
/// `Rasid --render-icon <ملف.png>` يرسم أيقونة التطبيق 1024×1024 ثم يخرج.
enum RenderCheck {
    @MainActor
    static func run(model: AppModel) {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--render-icon"), i + 1 < args.count {
            renderIcon(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
        if args.contains("--bench") {
            // للتحقق: متوسط زمن كل قراءة بالملّي ثانية (50 مرة).
            func t(_ name: String, _ f: () -> Void) {
                let s = DispatchTime.now().uptimeNanoseconds
                for _ in 0..<50 { f() }
                print(name, String(format: "%.3f ms", Double(DispatchTime.now().uptimeNanoseconds - s) / 50 / 1e6))
            }
            let cpu = CPUSampler(), procs = ProcessSampler()
            t("cpu") { _ = cpu.sample() }
            t("memory") { _ = MemoryReader.read() }
            t("gpu") { _ = GPUReader.utilization() }
            t("gpu-per-process") { _ = GPUReader.perProcessTimes() }
            t("net") { _ = NetReader.read() }
            t("storage") { _ = StorageReader.read() }
            t("power") { _ = PowerReader.read() }
            t("thermal") { _ = ThermalLevel.current }
            t("processes") { _ = procs.sample() }
            t("statusbar-draw") { _ = barImage(demoContent(cpu: 0.34), dark: true, scale: 2) }
            exit(0)
        }
        if args.contains("--dump") {
            // للتحقق: يطبع القراءات بعد 6 ثوانٍ ثم يخرج، لمقارنتها بمراقب النشاط في اللحظة نفسها.
            model.panelOpen = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 7) {
                let s = model.snap
                let m = s.memory
                print("cpu total=\(Format.percent(s.cpu.total, .en)) user=\(Format.percent(s.cpu.user, .en)) system=\(Format.percent(s.cpu.system, .en)) cores=\(s.coreCount)")
                if let m { print("mem used=\(Format.bytes(m.used, .en)) app=\(Format.bytes(m.app, .en)) wired=\(Format.bytes(m.wired, .en)) compressed=\(Format.bytes(m.compressed, .en)) cached=\(Format.bytes(m.cached, .en)) swap=\(Format.bytes(m.swapUsed, .en)) pressure=\(m.pressure)") }
                print("power \(s.power)")
                print("thermal \(s.thermal)")
                for p in s.topCPU { print("top cpu: \(p.name) \(Format.percent(p.cpu, .en)) mem=\(Format.bytes(p.memory, .en)) procs=\(p.processCount)") }
                for p in s.topMemory { print("top mem: \(p.name) \(Format.bytes(p.memory, .en))") }
                for p in s.topGPU { print("top gpu: \(p.name) \(Format.percent(p.gpu, .en))") }
                print("gpu total=\(s.gpu.map { Format.percent($0, .en) } ?? "-")")
                print("unreadable=\(s.unreadableCount) unmeasured=\(Format.percent(s.unmeasuredFraction, .en))")
                exit(0)
            }
            return
        }
        guard let i = args.firstIndex(of: "--render-check"), i + 1 < args.count else { exit(0) }
        let dir = URL(fileURLWithPath: args[i + 1])
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        model.panelOpen = true
        // ننتظر قراءتين للمعالج ومسحين للعمليات حتى تكون الأرقام حقيقية
        // `--wait <ثوانٍ>` لجمع سجل أطول قبل الرسم (الافتراضي 5.5)
        let wait = args.firstIndex(of: "--wait").flatMap { $0 + 1 < args.count ? Double(args[$0 + 1]) : nil } ?? 5.5
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            let original = UserDefaults.standard.string(forKey: "lang")
            for lang in Lang.allCases {
                UserDefaults.standard.set(lang.rawValue, forKey: "lang")
                let sub = dir.appendingPathComponent(lang.rawValue)
                try? FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
                png(backdrop(MenuView().environmentObject(model).localized().environment(\.colorScheme, .dark)),
                    to: sub.appendingPathComponent("menu.png"))
                png(backdrop(SettingsView(scrolls: false).environmentObject(model).localized().environment(\.colorScheme, .dark)),
                    to: sub.appendingPathComponent("settings.png"))
            }
            if let original { UserDefaults.standard.set(original, forKey: "lang") } else { UserDefaults.standard.removeObject(forKey: "lang") }
            // صفحات التفاصيل (بالعربية)
            UserDefaults.standard.set("ar", forKey: "lang")
            let sub = dir.appendingPathComponent("ar")
            var details: [(String, Detail)] = [("cpu", .cpu), ("memory", .memory), ("power", .power), ("thermal", .thermal),
                                               ("disk", .disk), ("network", .network)]
            if let k = model.snap.topCPU.first?.key { details.append(("app", .app(k))) }
            for (name, d) in details {
                model.detail = d
                png(backdrop(MenuView().environmentObject(model).localized().environment(\.colorScheme, .dark)),
                    to: sub.appendingPathComponent("detail-\(name).png"))
            }
            model.detail = nil
            if let original { UserDefaults.standard.set(original, forKey: "lang") } else { UserDefaults.standard.removeObject(forKey: "lang") }
            // الشعار وحالات الشريط (داكن وفاتح) مكبّرة ×3
            let states: [(Double, PowerStats.State, Bool)] = [(0.34, .pluggedIdle, false), (0.93, .charging, false), (0.2, .battery, false), (0.5, .battery, true)]
            png(VStack(spacing: 14) {
                HStack(spacing: 40) { BrandLogo(size: 96); BrandLogo(size: 30); BrandLogo(size: 18) }.padding(.bottom, 10)
                ForEach(Array(states.enumerated()), id: \.offset) { _, st in
                    let c = demoContent(cpu: st.0, state: st.1, low: st.2)
                    HStack(spacing: 30) {
                        Image(nsImage: barImage(c, dark: true, scale: 3)).interpolation(.none)
                            .padding(6).background(Color(hex: 0x2A303C))
                        Image(nsImage: barImage(c, dark: false, scale: 3)).interpolation(.none)
                            .padding(6).background(Color(hex: 0xE6E6EA))
                    }
                }
            }.padding(24).background(Color(hex: 0x0E131C)), to: dir.appendingPathComponent("logos.png"))
            exit(0)
        }
    }

    /// محتوى شريط تجريبي لكل الكتل.
    static func demoContent(cpu: Double, state: PowerStats.State = .pluggedIdle, low: Bool = false) -> StatusContent {
        let hist = [0.18, 0.22, 0.35, 0.30, 0.52, 0.41, 0.33, cpu]
        return StatusContent(bars: hist.map { Int(($0 * 28).rounded()) }, blocks: [
            .value(label: "CPU", value: Format.percent(cpu, .en), warn: cpu > 0.8),
            .value(label: "RAM", value: "56%", warn: false),
            .value(label: "GPU", value: "58%", warn: false),
            .value(label: "SSD", value: "49%", warn: false),
            .battery(fraction: low ? 0.08 : 0.8, state: state, low: low),
            .net(up: "5.1 KB/s", down: "107 KB/s"),
        ])
    }

    /// يرسم الشريط الحقيقي (StatusBarView) إلى صورة بمقياس مكبّر، بمظهر داكن أو فاتح.
    @MainActor
    static func barImage(_ c: StatusContent, dark: Bool, scale: CGFloat) -> NSImage {
        let size = NSSize(width: StatusBarView.totalWidth(c), height: 24)
        let v = StatusBarView(frame: NSRect(origin: .zero, size: size))
        v.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        v.content = c
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        v.appearance!.performAsCurrentDrawingAppearance { v.cacheDisplay(in: v.bounds, to: rep) }
        let img = NSImage(size: NSSize(width: size.width * scale, height: size.height * scale))
        img.addRepresentation(rep)
        return img
    }

    /// خلفية «منتصف الليل» العميقة بتوهّجين — الزجاج لا يظهر خارج الشاشة، فتحلّ محلّه في الصور.
    private static func backdrop(_ v: some View) -> some View {
        v.padding(40).background(
            ZStack {
                Color(hex: 0x0E131C)
                Circle().fill(Color(hex: 0x2E3A50, 0.9)).frame(width: 420).blur(radius: 120).offset(x: 160, y: -260)
                Circle().fill(Color(hex: 0x3E4A5E, 0.55)).frame(width: 340).blur(radius: 130).offset(x: -180, y: 300)
            })
    }

    @MainActor
    private static func renderIcon(to url: URL) {
        let icon = ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x2E3A50), Color(hex: 0x141A24)], startPoint: .top, endPoint: .bottom))
                .frame(width: 824, height: 824)
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0)], startPoint: .top, endPoint: .center))
                .frame(width: 824, height: 824)
            RoundedRectangle(cornerRadius: 184, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 3)
                .frame(width: 821, height: 821)
            BrandLogo(size: 560)
        }
        .frame(width: 1024, height: 1024)
        let r = ImageRenderer(content: icon)
        r.scale = 1
        if let img = r.nsImage, let tiff = img.tiffRepresentation,
           let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
    }

    @MainActor
    static func png(_ view: some View, to url: URL) {
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: url)
    }
}
