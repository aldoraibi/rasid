import AppKit
import RasidCore
import SwiftUI

/// اللوح الزجاجي من شريط القوائم — تصميم «منتصف الليل»:
/// الرأس، ثم أربع بطاقات (المعالج، الذاكرة، الطاقة، الحرارة)، ثم أكثر ما يستهلك الآن، ثم التنبيه والأسفل.
struct MenuView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.palette) private var pal
    @AppStorage("menuTransparency") private var transparency = 0.8
    @State private var logoHover = false
    @State private var topMode = 0
    @State private var hovered: String?

    private var snap: Snapshot { model.snap }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.bottom, 12)
            Hairline()
            if let d = model.detail {
                DetailView(detail: d).padding(.vertical, 12)
            } else {
                cards.padding(.top, 12).padding(.bottom, 10)
                if let st = snap.storage { tappable(.disk) { storageRow(st) }.padding(.bottom, 4) }
                tappable(.network) { netRow }.padding(.bottom, 8)
                Hairline()
                top.padding(.vertical, 10)
                if !snap.hogs.isEmpty { alertLine.padding(.bottom, 10) }
            }
            Hairline()
            footer.padding(.top, 10)
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
        .frame(width: 420)
        .glassSheet(transparency: transparency, radius: 20)
        .onChange(of: snap.hogs.isEmpty) { StatusController.shared?.refit() }
        .onChange(of: model.detail) { DispatchQueue.main.async { StatusController.shared?.refit() } }
    }

    // MARK: الرأس

    private var header: some View {
        HStack(spacing: 10) {
            BrandLogo(size: 30)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
                .onHover { inside in withAnimation(.easeOut(duration: 0.15)) { logoHover = inside } }
            VStack(alignment: .leading, spacing: 1) {
                Text(tr("راصد", "Rasid")).font(.mz(15, .bold))
                Text(logoHover
                     ? tr("اضغط أي بطاقة أو تطبيق لترى رسمه البياني", "Tap any card or app to see its graph")
                     : tr("جهازك الآن بنظرة", "Your Mac at a glance"))
                    .font(.mz(11)).foregroundStyle(logoHover ? pal.text : pal.muted)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer()
            Button { Windows.open("settings", model: model) } label: { Image(systemName: "slider.horizontal.3") }
                .buttonStyle(GlassIcon()).help(tr("الإعدادات", "Settings"))
        }
    }

    /// عنصر يُضغط فيفتح صفحة تفاصيله، ويُبرز عند مرور الماوس.
    private func tappable(_ d: Detail, @ViewBuilder _ content: () -> some View) -> some View {
        Tappable(action: { model.detail = d }) { content() }
    }

    // MARK: البطاقات

    private var cards: some View {
        // خمس بطاقات: صفّان من اثنتين، والحرارة بعرض اللوح.
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                tappable(.cpu) { cpuCard }.frame(maxWidth: .infinity)
                tappable(.cpu) { gpuCard }.frame(maxWidth: .infinity)
            }
            HStack(spacing: 10) {
                tappable(.memory) { memoryCard }.frame(maxWidth: .infinity)
                tappable(.power) { powerCard }.frame(maxWidth: .infinity)
            }
            tappable(.thermal) { thermalCard }
        }
    }

    private var cpuCard: some View {
        let c = snap.cpu
        return StatCard(section: .cpu, value: snap.ready ? Format.percent(c.total) : "—",
                        sub: tr("مستخدم \(Format.percent(c.user)) · نظام \(Format.percent(c.system))",
                                "User \(Format.percent(c.user)) · System \(Format.percent(c.system))"),
                        sub2: tr("\(snap.coreCount) أنوية", "\(snap.coreCount) cores"),
                        points: snap.cpuTotal.normalized(now: snap.now, span: 60, maxValue: 1),
                        warn: c.total > TickMath.warnFraction)
            .help(tr("حمل المعالج من طاقة الجهاز كلها، كما في أسفل نافذة مراقب النشاط. الرسوميات من إحصاءات المسرّع بحسب النظام.",
                     "CPU load out of the whole Mac's capacity, as at the bottom of Activity Monitor. GPU from the accelerator statistics as reported by the system."))
    }

    /// الرسوميات: النسبة من إحصاءات المسرّع، والسطر الثاني أعلى تطبيق يستخدمها (يُقاس واللوح مفتوح).
    private var gpuCard: some View {
        let top = snap.topGPU.first
        return StatCard(section: .gpu, value: snap.gpu.map { Format.percent($0) } ?? "—",
                        sub: top.map { tr("الأعلى: \($0.name)", "Top: \($0.name)") } ?? tr("لا تطبيق يستخدمها الآن", "No app using it now"),
                        sub2: top.map { tr("\(Format.percent($0.gpu)) من الرسوميات", "\(Format.percent($0.gpu)) of the GPU") } ?? "",
                        points: snap.gpuHistory.normalized(now: snap.now, span: 60, maxValue: 1),
                        warn: (snap.gpu ?? 0) > TickMath.warnFraction)
            .help(tr("استخدام معالج الرسوميات كما تعلنه إحصاءات المسرّع في النظام. اضغط لترى رسمه مع المعالج.",
                     "GPU utilization as reported by the system's accelerator statistics. Click to see its graph with the CPU."))
    }

    private var memoryCard: some View {
        let m = snap.memory
        let pressure = m?.pressure ?? .normal
        return StatCard(section: .memory, value: m.map { Format.percent($0.usedFraction) } ?? "—",
                        sub: m.map { tr("\(Format.bytes($0.used)) من \(Format.bytes($0.total))", "\(Format.bytes($0.used)) of \(Format.bytes($0.total))") } ?? "",
                        sub2: tr("الضغط: \(pressure.label()) · مضغوطة \(Format.bytes(m?.compressed ?? 0))",
                                 "Pressure: \(pressure.label()) · \(Format.bytes(m?.compressed ?? 0)) compressed"),
                        points: snap.memUsed.normalized(now: snap.now, span: 60, maxValue: 1),
                        warn: pressure != .normal)
            .help(tr("الذاكرة المستخدمة = ذاكرة التطبيقات + المثبّتة + المضغوطة (معادلة مراقب النشاط). الضغط كما تعلنه النواة.",
                     "Used = app memory + wired + compressed (Activity Monitor's formula). Pressure as reported by the kernel."))
    }

    private var powerCard: some View {
        let p = snap.power
        let value: String, sub: String
        if !p.hasBattery {
            value = "—"
            sub = tr("لا توجد بطارية · متصل بالكهرباء", "No battery · On power adapter")
        } else {
            value = Format.percent(Double(p.percent) / 100)
            let left = p.minutesRemaining.map { Format.minutes($0) }
            if p.isCharging {
                sub = tr("يشحن", "Charging") + (left.map { tr(" · \($0) حتى الامتلاء", " · \($0) to full") } ?? "")
            } else if p.onAC {
                sub = tr("متصل بالكهرباء", "On power adapter") + (p.adapterWatts.map { tr(" · شاحن \($0) واط", " · \($0) W adapter") } ?? "")
            } else {
                sub = tr("على البطارية", "On battery") + (left.map { tr(" · \($0) متبقية", " · \($0) left") } ?? "")
            }
        }
        var bits: [String] = []
        if let w = p.watts { bits.append(p.isCharging ? tr("يشحن بـ \(Format.watts(w))", "charging at \(Format.watts(w))") : tr("يستهلك \(Format.watts(w))", "drawing \(Format.watts(w))")) }
        if let h = p.healthPercent { bits.append(tr("الصحة \(h)٪", "Health \(h)%")) }
        if let c = p.cycleCount { bits.append(tr("\(c) دورة", "\(c) cycles")) }
        return StatCard(section: .power, value: value, sub: sub, sub2: bits.joined(separator: " · "),
                        points: snap.wattsHistory.normalized(now: snap.now, span: 60), warn: false)
            .help(tr("النسبة والشحن من واجهة الطاقة العامة. الواط والصحة والدورات من سجل البطارية بحسب النظام.",
                     "Percent and charging from the public power API. Watts, health and cycles from the battery registry as reported by the system."))
    }

    private var thermalCard: some View {
        let t = snap.thermal
        var sub2 = tr("بحسب النظام", "As reported by the system")
        if let b = snap.power.batteryTemperatureC {
            sub2 = tr("البطارية \(String(format: "%.0f", b))° · ", "Battery \(String(format: "%.0f", b))° · ") + sub2
        }
        return StatCard(section: .thermal, value: t.label(), valueSize: 22, sub: t.short(), sub2: sub2,
                        points: snap.thermalHistory.normalized(now: snap.now, span: 60, maxValue: 3), warn: t.isWarning)
            .help(t.explanation() + " " + tr("الحالة كما يعلنها النظام (أربع درجات)؛ راصد لا يقرأ الحساسات مباشرة.",
                                              "State as declared by the system (four levels); Rasid does not read sensors directly."))
    }

    // MARK: القرص

    private func storageRow(_ s: StorageStats) -> some View {
        let warn = s.usedFraction >= 0.9
        return HStack(spacing: 10) {
            Image(systemName: "internaldrive").font(.system(size: 12, weight: .semibold)).foregroundStyle(pal.muted)
            Text(term("القرص", "SSD")).font(.mz(12, .medium)).foregroundStyle(pal.muted)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(pal.line)
                    Capsule().fill(warn ? Color.brandWarn : Section.power.color)
                        .frame(width: max(5, g.size.width * s.usedFraction))
                }
            }
            .frame(height: 5)
            Text(Format.percent(s.usedFraction)).font(.display(14)).monospacedDigit()
                .foregroundStyle(warn ? Color.brandWarn : pal.text)
            Text(tr("متاح \(Format.bytes(s.available))", "\(Format.bytes(s.available)) free"))
                .font(.mz(10.5)).foregroundStyle(pal.faint).lineLimit(1)
        }
        .padding(.horizontal, 4)
        .help(tr("المستخدم \(Format.bytes(s.used)) من \(Format.bytes(s.total)). «المتاح» كما في Finder يشمل المساحة القابلة للتفريغ.",
                 "\(Format.bytes(s.used)) used of \(Format.bytes(s.total)). “Free” as in Finder includes purgeable space."))
    }

    // MARK: الشبكة

    private var netRow: some View {
        let r = snap.net ?? .zero
        return HStack(spacing: 10) {
            Image(systemName: "network").font(.system(size: 12, weight: .semibold)).foregroundStyle(pal.muted)
            Text(tr("الشبكة", "Network")).font(.mz(12, .medium)).foregroundStyle(pal.muted)
            Spacer(minLength: 6)
            HStack(spacing: 4) {
                Image(systemName: "arrow.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Section.cpu.color)
                Text(tr("تنزيل", "Down")).font(.mz(10.5)).foregroundStyle(pal.faint)
                Text(Format.rate(r.down)).font(.display(14)).monospacedDigit()
            }
            HStack(spacing: 4) {
                Image(systemName: "arrow.up").font(.system(size: 10, weight: .bold)).foregroundStyle(Section.power.color)
                Text(tr("رفع", "Up")).font(.mz(10.5)).foregroundStyle(pal.faint)
                Text(Format.rate(r.up)).font(.display(14)).monospacedDigit()
            }
        }
        .padding(.horizontal, 4)
        .help(snap.netTotals.map {
            tr("منذ تشغيل الجهاز: تنزيل \(Format.bytes($0.rx)) · رفع \(Format.bytes($0.tx)). يُحسب Wi-Fi وEthernet فقط، من عدّادات النظام — راصد نفسه لا يتصل بالشبكة.",
               "Since boot: \(Format.bytes($0.rx, .en)) down · \(Format.bytes($0.tx, .en)) up. Wi-Fi and Ethernet only, from system counters — Rasid itself never connects to the network.")
        } ?? "")
    }

    // MARK: أكثر ما يستهلك

    private var list: [ProcessLoad] { [snap.topCPU, snap.topMemory, snap.topGPU][min(topMode, 2)] }

    private var top: some View {
        VStack(spacing: 2) {
            HStack {
                Eyebrow(tr("أكثر ما يستهلك الآن", "Using the most right now"))
                Spacer()
                TabBar(items: [(0, term("المعالج", "CPU")), (1, term("الذاكرة", "RAM")), (2, term("الرسوميات", "GPU"))], selection: $topMode, compact: true)
            }
            .padding(.bottom, 6)
            if list.isEmpty {
                Text(topMode == 2 ? tr("لا يستخدم أي تطبيق الرسوميات الآن", "No app is using the GPU right now") : tr("جارٍ القياس…", "Measuring…")).font(.mz(12)).foregroundStyle(pal.faint)
                    .frame(maxWidth: .infinity, minHeight: 5 * 34, alignment: .center)
            } else {
                ForEach(list) { p in row(p) }
                if snap.unreadableCount > 0 {
                    Text(tr("عمليات النظام (\(snap.unreadableCount)) لا تُقاس فردياً بلا صلاحيات — نصيبها نحو \(Format.percent(snap.unmeasuredFraction)) من المعالج",
                            "System processes (\(snap.unreadableCount)) can't be measured individually without privileges — about \(Format.percent(snap.unmeasuredFraction)) of CPU"))
                        .font(.mz(10)).foregroundStyle(pal.faint).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6).padding(.top, 4)
                        .help(tr("مثل WindowServer وkernel_task: قراءتها تحتاج امتيازاً خاصاً تملكه أدوات Apple فقط. مجموع المعالج في البطاقة أعلاه يشملها.",
                                 "E.g. WindowServer and kernel_task: reading them needs a private entitlement only Apple's tools have. The CPU card above still includes them."))
                }
            }
        }
    }

    private func row(_ p: ProcessLoad) -> some View {
        let byCPU = topMode == 0
        let (value, maxValue, valueText): (Double, Double, String) = switch topMode {
        case 0: (p.cpu, max(list.first?.cpu ?? 0, 0.01), Format.percent(p.cpu))
        case 1: (Double(p.memory), Double(max(list.first?.memory ?? 1, 1)), Format.bytes(p.memory))
        default: (p.gpu, max(list.first?.gpu ?? 0, 0.01), Format.percent(p.gpu))
        }
        let on = hovered == p.key
        return HStack(spacing: 10) {
            if let icon = AppIcons.icon(for: p) {
                Image(nsImage: icon).resizable().interpolation(.high).frame(width: 22, height: 22)
            } else {
                LetterTile(name: AppIcons.name(for: p), size: 22)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(AppIcons.name(for: p)).font(.mz(12.5, .medium)).lineLimit(1)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(pal.line)
                        Capsule().fill(byCPU ? Section.cpu.color : topMode == 1 ? Section.memory.color : Color.brandOn.opacity(0.8))
                            .frame(width: max(4, g.size.width * min(value / maxValue, 1)))
                    }
                }
                .frame(height: 3)
            }
            Text(valueText).font(.display(14)).monospacedDigit().lineLimit(1)
                .frame(width: 66, alignment: .leading)
            Button(tr("إنهاء", "End")) { model.endProcess(p) }
                .buttonStyle(GlassPill(warn: true))
                .opacity(on ? 1 : 0)
                .accessibilityHidden(!on)
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .frame(height: 34)
        .background {
            if on {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.detail = .app(p.key) }
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { hovered = inside ? p.key : (hovered == p.key ? nil : hovered) }
        }
        // الشرح يطفو تحت الصف فوق ما بعده، فلا يتغيّر ارتفاع اللوح
        .overlay(alignment: .bottom) {
            if on {
                HintText(text: hint(p))
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(hex: 0x1E2430)))
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
                    .frame(maxWidth: .infinity, maxHeight: 0, alignment: .top)
                    .allowsHitTesting(false)
            }
        }
        .zIndex(on ? 1 : 0)
    }

    private func hint(_ p: ProcessLoad) -> String {
        let name = AppIcons.name(for: p)
        let cores = tr("من \(snap.coreCount) أنوية", "of \(snap.coreCount) cores")
        let procs = p.processCount > 1 ? tr(" في \(p.processCount) عمليات", " across \(p.processCount) processes") : ""
        let cpu = p.cpu >= 1
            ? tr("يستخدم \(Format.percent(p.cpu)) من المعالج — أكثر من نواة كاملة \(cores)", "uses \(Format.percent(p.cpu)) CPU — more than one full core \(cores)")
            : tr("يستخدم \(Format.percent(p.cpu)) من نواة واحدة \(cores)", "uses \(Format.percent(p.cpu)) of one core \(cores)")
        let memFrac = snap.memory.map { Double(p.memory) / Double(max($0.total, 1)) } ?? 0
        let mem = tr("وذاكرته \(Format.bytes(p.memory)) (\(Format.percent(memFrac)) من الذاكرة)", "and \(Format.bytes(p.memory)) memory (\(Format.percent(memFrac)) of RAM)")
        let gpu = p.gpu >= 0.01 ? tr("، والرسوميات \(Format.percent(p.gpu))", ", GPU \(Format.percent(p.gpu))") : ""
        return "«\(name)» \(cpu)، \(mem)\(gpu)\(procs). " + tr("اضغط لرسمه البياني.", "Tap for its graph.")
    }

    // MARK: التنبيه

    private var alertLine: some View {
        let names = snap.hogs.prefix(2).map { "«\($0.name)»" }.joined(separator: tr(" و", " and "))
        let threshold = Format.percent(Settings.alertThreshold)
        return HintText(text: snap.hogs.count == 1
                        ? tr("\(names) يستهلك أكثر من \(threshold) من المعالج منذ أكثر من دقيقتين.", "\(names) has used over \(threshold) CPU for more than two minutes.")
                        : tr("\(names) يستهلكان أكثر من \(threshold) من المعالج منذ أكثر من دقيقتين.", "\(names) have used over \(threshold) CPU for more than two minutes."),
                        warn: true)
    }

    // MARK: الأسفل

    private var footer: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Button { model.openActivityMonitor() } label: {
                    Label(tr("افتح مراقب النشاط", "Open Activity Monitor"), systemImage: "waveform.path.ecg")
                }
                .buttonStyle(GlassPill())
                Spacer()
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .buttonStyle(GlassIcon()).help(tr("إنهاء راصد", "Quit Rasid"))
            }
            DeveloperCredit().padding(.top, 2)
        }
    }
}

/// بطاقة قياس: أيقونة القسم وعنوانه، رقم كبير بخط ثمانية Serif Display، سطران صغيران، وخط آخر 60 ثانية.
struct StatCard: View {
    @Environment(\.palette) private var pal
    let section: Section
    let value: String
    var valueSize: CGFloat = 28
    let sub: String
    let sub2: String
    let points: [(x: Double, y: Double)]
    let warn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                SectionIcon(section: section, size: 22)
                Text(section.title).font(.mz(11.5, .medium)).foregroundStyle(pal.muted)
                Spacer()
            }
            Text(value).font(.display(valueSize)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(warn ? Color.brandWarn : pal.text)
                .frame(height: 34, alignment: .leading)
            Text(sub).font(.mz(10.5)).foregroundStyle(pal.muted).lineLimit(1).minimumScaleFactor(0.8)
            Text(sub2).font(.mz(10)).foregroundStyle(pal.faint).lineLimit(1).minimumScaleFactor(0.8)
            Sparkline(points: points, color: warn ? .brandWarn : section.color)
                .frame(height: 22).padding(.top, 4)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(12)
    }
}

/// غلاف يجعل العنصر قابلاً للضغط مع إبراز خفيف عند المرور.
struct Tappable<Content: View>: View {
    let action: () -> Void
    @ViewBuilder let content: Content
    @State private var hover = false
    var body: some View {
        content
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(hover ? 0.06 : 0)))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture(perform: action)
    }
}
