import AppKit
import RasidCore
import SwiftUI

// MARK: الرسم البياني

/// طبقة في الرسم: مساحة ممتلئة أو خط، فوق خط الأساس أو تحته (مثل رفع الشبكة وكتابة القرص في مراقب النشاط).
struct ChartLayer {
    enum Kind { case area, line, bars }
    var points: [(x: Double, y: Double)]
    var color: Color
    var kind: Kind = .area
    var below = false
    /// ألوان لكل نقطة في الأعمدة (ضغط الذاكرة).
    var barColors: [Color] = []
}

/// رسم زمني يُرسم مرة واحدة لكل تحديث — بلا حركة متحرّكة. الزمن من اليسار (أقدم) إلى اليمين (الآن) في اللغتين.
struct HistoryChart: View {
    @Environment(\.palette) private var pal
    let layers: [ChartLayer]
    var topLabel = ""
    var bottomLabel = ""
    var spanLabel = tr("قبل 10 د", "10 min ago")
    var height: CGFloat = 130

    private var mirrored: Bool { layers.contains(where: \.below) }

    var body: some View {
        VStack(spacing: 4) {
            Canvas { ctx, size in
                let w = size.width, h = size.height
                let mid = mirrored ? h / 2 : h
                // الشبكة: 4 خطوط أفقية
                for i in 0...4 {
                    let y = (h * CGFloat(i) / 4).rounded() + 0.5
                    var g = Path(); g.move(to: CGPoint(x: 0, y: y)); g.addLine(to: CGPoint(x: w, y: y))
                    ctx.stroke(g, with: .color(pal.line), lineWidth: 1)
                }
                for l in layers {
                    let span = l.below ? h - mid : mid
                    func pt(_ p: (x: Double, y: Double)) -> CGPoint {
                        CGPoint(x: w * p.x, y: l.below ? mid + span * p.y : mid - span * p.y)
                    }
                    switch l.kind {
                    case .bars:
                        let bw = max(1.5, w / CGFloat(max(l.points.count, 60)) - 0.5)
                        for (i, p) in l.points.enumerated() {
                            let top = pt(p)
                            let r = CGRect(x: top.x - bw, y: min(top.y, mid), width: bw, height: abs(mid - top.y))
                            ctx.fill(Path(r), with: .color(i < l.barColors.count ? l.barColors[i] : l.color))
                        }
                    case .area, .line:
                        guard l.points.count > 1 else { continue }
                        var line = Path()
                        for (i, p) in l.points.enumerated() { i == 0 ? line.move(to: pt(p)) : line.addLine(to: pt(p)) }
                        if l.kind == .area {
                            var area = line
                            area.addLine(to: CGPoint(x: w * l.points.last!.x, y: mid))
                            area.addLine(to: CGPoint(x: w * l.points.first!.x, y: mid))
                            area.closeSubpath()
                            ctx.fill(area, with: .color(l.color.opacity(0.28)))
                        }
                        ctx.stroke(line, with: .color(l.color), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                    }
                }
                if mirrored {
                    var m = Path(); m.move(to: CGPoint(x: 0, y: mid)); m.addLine(to: CGPoint(x: w, y: mid))
                    ctx.stroke(m, with: .color(pal.muted.opacity(0.5)), lineWidth: 1)
                }
            }
            .frame(height: height)
            .overlay(alignment: .topLeading) {
                Text(topLabel).font(.mz(9.5)).foregroundStyle(pal.faint).padding(.leading, 3).padding(.top, 1)
            }
            .overlay(alignment: .bottomLeading) {
                Text(bottomLabel).font(.mz(9.5)).foregroundStyle(pal.faint).padding(.leading, 3).padding(.bottom, 1)
            }
            HStack {
                Text(spanLabel)
                Spacer()
                Text(tr("الآن", "now"))
            }
            .font(.mz(9.5)).foregroundStyle(pal.faint)
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(10)
        .card(12)
    }
}

/// مفتاح لون في وسيلة الإيضاح.
struct LegendDot: View {
    @Environment(\.palette) private var pal
    let color: Color
    let text: String
    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
            Text(text).font(.mz(11)).foregroundStyle(pal.muted)
        }
    }
}

// MARK: صفحة التفاصيل

struct DetailView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.palette) private var pal
    let detail: Detail
    private var snap: Snapshot { model.snap }

    /// ألوان ثانوية ضمن الهوية الأحادية.
    private let c1 = Color(hex: 0xDCE4F0), c2 = Color(hex: 0x7C889E), c3 = Color(hex: 0x9AA7BB)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            content
            if let note = historyNote {
                Text(note).font(.mz(10)).foregroundStyle(pal.faint).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: الرأس

    private var header: some View {
        HStack(spacing: 10) {
            Button { model.detail = nil } label: { Image(systemName: "chevron.backward") }
                .buttonStyle(GlassIcon()).help(tr("رجوع", "Back"))
            titleIcon
            Text(title).font(.mz(14, .bold)).lineLimit(1)
            Spacer(minLength: 6)
            Text(bigValue).font(.display(26)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(bigWarn ? Color.brandWarn : pal.text)
        }
    }

    @ViewBuilder private var titleIcon: some View {
        switch detail {
        case .cpu: SectionIcon(section: .cpu, size: 24)
        case .memory: SectionIcon(section: .memory, size: 24)
        case .power: SectionIcon(section: .power, size: 24)
        case .thermal: SectionIcon(section: .thermal, size: 24)
        case .disk: symbolTile("internaldrive")
        case .network: symbolTile("network")
        case .app(let k):
            if let p = snap.allLoads[k], let icon = AppIcons.icon(for: p) {
                Image(nsImage: icon).resizable().frame(width: 24, height: 24)
            } else {
                LetterTile(name: appName(k), size: 24)
            }
        }
    }

    private func symbolTile(_ name: String) -> some View {
        RoundedRectangle(cornerRadius: 24 * 0.28, style: .continuous)
            .fill(LinearGradient(colors: [c3.opacity(0.95), c3.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: 24 * 0.28, style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8))
            .overlay(Image(systemName: name).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(hex: 0x141A24)))
            .frame(width: 24, height: 24)
    }

    private func appName(_ k: String) -> String {
        if let p = snap.allLoads[k] { return AppIcons.name(for: p) }
        return snap.apps[k]?.name ?? k
    }

    private var title: String {
        switch detail {
        case .cpu: term("المعالج", "CPU")
        case .memory: term("الذاكرة", "RAM")
        case .power: tr("الطاقة والبطارية", "Energy & battery")
        case .thermal: tr("الحرارة", "Thermal")
        case .disk: term("القرص", "SSD")
        case .network: tr("الشبكة", "Network")
        case .app(let k): appName(k)
        }
    }

    private var bigValue: String {
        switch detail {
        case .cpu: Format.percent(snap.cpu.total)
        case .memory: snap.memory.map { Format.percent($0.usedFraction) } ?? "—"
        case .power: snap.power.hasBattery ? Format.percent(Double(snap.power.percent) / 100) : "—"
        case .thermal: snap.thermal.label()
        case .disk: Format.rate((snap.disk?.read ?? 0) + (snap.disk?.write ?? 0))
        case .network: Format.rate((snap.net?.down ?? 0) + (snap.net?.up ?? 0))
        case .app(let k): snap.allLoads[k].map { Format.percent($0.cpu) } ?? "—"
        }
    }

    private var bigWarn: Bool {
        switch detail {
        case .cpu: snap.cpu.total > TickMath.warnFraction
        case .memory: (snap.memory?.pressure ?? .normal) != .normal
        case .power: snap.power.isLow
        case .thermal: snap.thermal.isWarning
        default: false
        }
    }

    /// السجل في الذاكرة فقط، فيبدأ من تشغيل راصد.
    private var historyNote: String? {
        let mins = Int((snap.now - snap.startedAt) / 60)
        if case .power = detail {
            return tr("سجل البطارية 12 ساعة بنقطة كل دقيقة، ويبدأ من تشغيل راصد قبل \(Format.minutes(mins)). لا يُحفظ شيء على القرص.",
                      "Battery history: 12 h at one point per minute, starting when Rasid launched \(Format.minutes(mins, .en)) ago. Nothing is saved to disk.")
        }
        guard mins < 10 else { return nil }
        return tr("السجل يبدأ من تشغيل راصد قبل \(Format.minutes(mins)) — ويُحفظ في الذاكرة فقط.",
                  "History starts when Rasid launched \(Format.minutes(mins, .en)) ago — kept in memory only.")
    }

    // MARK: المحتوى

    @ViewBuilder private var content: some View {
        switch detail {
        case .cpu: cpu
        case .memory: memory
        case .power: power
        case .thermal: thermal
        case .disk: disk
        case .network: network
        case .app(let k): app(k)
        }
    }

    private func n(_ h: History, _ maxValue: Double? = nil) -> [(x: Double, y: Double)] {
        h.normalized(now: snap.now, maxValue: maxValue)
    }

    /// أعلى قيمة مقرّبة لأعلى إلى رقم «جميل» حتى لا يقفز المقياس مع كل تحديث.
    private func niceMax(_ v: Double, floor f: Double) -> Double {
        let x = max(v, f)
        let e = pow(10, (log10(x)).rounded(.down))
        for m in [1.0, 2, 2.5, 5, 10] where m * e >= x { return m * e }
        return 10 * e
    }

    // المعالج: مساحة الكل (مستخدم + نظام) وفوقها النظام، وخط الرسوميات.
    private var cpu: some View {
        let c = snap.cpu
        let maxTen = snap.cpuTotal.max(now: snap.now) ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            HistoryChart(layers: [
                ChartLayer(points: n(snap.cpuTotal, 1), color: c1),
                ChartLayer(points: n(snap.cpuSystem, 1), color: c2),
                ChartLayer(points: n(snap.gpuHistory, 1), color: .brandOn, kind: .line),
            ], topLabel: "100%")
            HStack(spacing: 14) {
                LegendDot(color: c1, text: tr("مستخدم", "User"))
                LegendDot(color: c2, text: tr("نظام", "System"))
                LegendDot(color: .brandOn, text: term("الرسوميات", "GPU"))
            }
            stats([
                (tr("مستخدم", "User"), Format.percent(c.user)),
                (tr("نظام", "System"), Format.percent(c.system)),
                (tr("خامل", "Idle"), Format.percent(1 - c.total)),
                (term("الرسوميات", "GPU"), snap.gpu.map { Format.percent($0) } ?? "—"),
                (tr("الأنوية", "Cores"), "\(snap.coreCount)"),
                (tr("أعلى حمل خلال 10 د", "Peak, 10 min"), Format.percent(maxTen)),
            ])
        }
    }

    // الذاكرة: أعمدة ضغط الذاكرة بلون حالتها، وخط المستخدم منها.
    private var memory: some View {
        let m = snap.memory
        // لون كل عمود من مستوى الضغط في اللحظة نفسها (1 طبيعي، 2 مرتفع، 4 حرج) — يُسجَّلان معاً في كل قراءة.
        let barColors = snap.memPressureLevel.points.filter { $0.t >= snap.now - 600 }
            .map { $0.v >= 4 ? Color.brandWarn : $0.v >= 2 ? Color.brandWarn.opacity(0.55) : c3.opacity(0.85) }
        return VStack(alignment: .leading, spacing: 10) {
            HistoryChart(layers: [
                ChartLayer(points: n(snap.memPressure, 1), color: c3, kind: .bars, barColors: barColors),
                ChartLayer(points: n(snap.memUsed, 1), color: c1, kind: .line),
            ], topLabel: "100%")
            HStack(spacing: 14) {
                LegendDot(color: c3, text: tr("ضغط الذاكرة", "Pressure"))
                LegendDot(color: Color.brandWarn.opacity(0.55), text: tr("مرتفع", "Elevated"))
                LegendDot(color: c1, text: tr("المستخدمة", "Used"))
            }
            if let m {
                stats([
                    (tr("المستخدمة", "Used"), Format.bytes(m.used) + " / " + Format.bytes(m.total)),
                    (tr("الضغط", "Pressure"), m.pressure.label() + " · " + Format.percent(m.pressureFraction)),
                    (tr("ذاكرة التطبيقات", "App memory"), Format.bytes(m.app)),
                    (tr("المثبّتة", "Wired"), Format.bytes(m.wired)),
                    (tr("المضغوطة", "Compressed"), Format.bytes(m.compressed)),
                    (tr("الملفات المخزّنة", "Cached files"), Format.bytes(m.cached)),
                    (tr("التبديل (swap)", "Swap used"), Format.bytes(m.swapUsed)),
                ])
            }
        }
    }

    // الطاقة: نسبة البطارية (12 ساعة) والاستهلاك بالواط (10 د).
    private var power: some View {
        let p = snap.power
        let stateText: String = switch p.state {
        case .charging: tr("يشحن", "Charging")
        case .pluggedIdle: tr("موصول ولا يشحن", "Plugged in, not charging")
        case .battery: tr("على البطارية", "On battery")
        }
        let wMax = niceMax(snap.wattsHistory.max(now: snap.now) ?? 0, floor: 10)
        return VStack(alignment: .leading, spacing: 10) {
            if p.hasBattery {
                HistoryChart(layers: [ChartLayer(points: n(snap.batteryHistory, 1), color: p.isLow ? .brandWarn : c1)],
                             topLabel: "100%", spanLabel: tr("قبل 12 س", "12 h ago"), height: 100)
            }
            HistoryChart(layers: [ChartLayer(points: n(snap.wattsHistory, wMax), color: c3)],
                         topLabel: Format.watts(wMax), height: 70)
            stats([
                (tr("الحالة", "State"), stateText),
                (tr("الاستهلاك الآن", "Drawing now"), p.watts.map { Format.watts($0) } ?? "—"),
                (tr("الشاحن", "Adapter"), p.adapterWatts.map { tr("\($0) واط", "\($0) W") } ?? "—"),
                (tr("الوقت المتبقي", "Time left"), p.minutesRemaining.map { Format.minutes($0) } ?? "—"),
                (tr("صحة البطارية", "Health"), p.healthPercent.map { "\($0)٪" } ?? "—"),
                (tr("دورات الشحن", "Cycles"), p.cycleCount.map { "\($0)" } ?? "—"),
            ])
            Text(tr("الواط والصحة والدورات من سجل البطارية بحسب النظام.", "Watts, health and cycles from the battery registry, as reported by the system."))
                .font(.mz(10)).foregroundStyle(pal.faint)
        }
    }

    // الحرارة: خط زمني للحالة (طبيعية ← حرجة).
    private var thermal: some View {
        VStack(alignment: .leading, spacing: 10) {
            HistoryChart(layers: [ChartLayer(points: n(snap.thermalHistory, 3), color: snap.thermal.isWarning ? .brandWarn : c3)],
                         topLabel: ThermalLevel.critical.label(), bottomLabel: ThermalLevel.nominal.label(), height: 90)
            Text(snap.thermal.explanation()).font(.mz(12)).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true)
            stats([
                (tr("الحالة الآن", "Now"), snap.thermal.label()),
                (tr("حرارة البطارية", "Battery temp"), snap.power.batteryTemperatureC.map { String(format: "%.0f°", $0) } ?? "—"),
            ])
            Text(tr("الحالة كما يعلنها النظام بأربع درجات؛ راصد لا يقرأ حساسات الحرارة مباشرة.",
                    "State as declared by the system (four levels); Rasid does not read temperature sensors directly."))
                .font(.mz(10)).foregroundStyle(pal.faint)
        }
    }

    // القرص: القراءة فوق والكتابة تحت، كما في مراقب النشاط.
    private var disk: some View {
        let top = niceMax(max(snap.diskRead.max(now: snap.now) ?? 0, snap.diskWrite.max(now: snap.now) ?? 0), floor: 1_000_000)
        let s = snap.storage
        return VStack(alignment: .leading, spacing: 10) {
            HistoryChart(layers: [
                ChartLayer(points: n(snap.diskRead, top), color: c1),
                ChartLayer(points: n(snap.diskWrite, top), color: c3, below: true),
            ], topLabel: Format.rate(top), bottomLabel: Format.rate(top))
            HStack(spacing: 14) {
                LegendDot(color: c1, text: tr("قراءة", "Read"))
                LegendDot(color: c3, text: tr("كتابة", "Write"))
            }
            stats([
                (tr("قراءة الآن", "Reading"), Format.rate(snap.disk?.read ?? 0)),
                (tr("كتابة الآن", "Writing"), Format.rate(snap.disk?.write ?? 0)),
                (tr("قُرئ منذ التشغيل", "Read since boot"), snap.diskTotals.map { Format.bytes($0.read) } ?? "—"),
                (tr("كُتب منذ التشغيل", "Written since boot"), snap.diskTotals.map { Format.bytes($0.written) } ?? "—"),
                (tr("المستخدم", "Used"), s.map { Format.bytes($0.used) + " / " + Format.bytes($0.total) } ?? "—"),
                (tr("المتاح", "Free"), s.map { Format.bytes($0.available) } ?? "—"),
            ])
        }
    }

    // الشبكة: التنزيل فوق والرفع تحت.
    private var network: some View {
        let top = niceMax(max(snap.netDown.max(now: snap.now) ?? 0, snap.netUp.max(now: snap.now) ?? 0), floor: 100_000)
        return VStack(alignment: .leading, spacing: 10) {
            HistoryChart(layers: [
                ChartLayer(points: n(snap.netDown, top), color: c1),
                ChartLayer(points: n(snap.netUp, top), color: c3, below: true),
            ], topLabel: Format.rate(top), bottomLabel: Format.rate(top))
            HStack(spacing: 14) {
                LegendDot(color: c1, text: tr("تنزيل", "Down"))
                LegendDot(color: c3, text: tr("رفع", "Up"))
            }
            stats([
                (tr("تنزيل الآن", "Down now"), Format.rate(snap.net?.down ?? 0)),
                (tr("رفع الآن", "Up now"), Format.rate(snap.net?.up ?? 0)),
                (tr("نُزّل منذ التشغيل", "Downloaded since boot"), snap.netTotals.map { Format.bytes($0.rx) } ?? "—"),
                (tr("رُفع منذ التشغيل", "Uploaded since boot"), snap.netTotals.map { Format.bytes($0.tx) } ?? "—"),
            ])
            Text(tr("يُحسب اتصال Wi-Fi وEthernet فقط، من عدّادات النظام — راصد نفسه لا يتصل بالشبكة.",
                    "Wi-Fi and Ethernet only, from system counters — Rasid itself never connects to the network."))
                .font(.mz(10)).foregroundStyle(pal.faint)
        }
    }

    // تطبيق: معالجه وذاكرته على الزمن.
    @ViewBuilder private func app(_ k: String) -> some View {
        let h = snap.apps[k]
        let p = snap.allLoads[k]
        let cpuTop = niceMax(h?.cpu.max(now: snap.now) ?? 0, floor: 1)
        let memTop = niceMax(h?.memory.max(now: snap.now) ?? 0, floor: 100_000_000)
        VStack(alignment: .leading, spacing: 10) {
            HistoryChart(layers: [ChartLayer(points: h.map { n($0.cpu, cpuTop) } ?? [], color: c1)],
                         topLabel: tr("المعالج ", "CPU ") + Format.percent(cpuTop), height: 100)
            HistoryChart(layers: [ChartLayer(points: h.map { n($0.memory, memTop) } ?? [], color: c3)],
                         topLabel: tr("الذاكرة ", "Memory ") + Format.bytes(UInt64(memTop)), height: 70)
            if let p {
                stats([
                    (term("المعالج", "CPU"), Format.percent(p.cpu) + tr(" من نواة", " of a core")),
                    (term("الذاكرة", "RAM"), Format.bytes(p.memory)),
                    (term("الرسوميات", "GPU"), p.gpu > 0 ? Format.percent(p.gpu) : "—"),
                    (tr("العمليات", "Processes"), "\(p.processCount)"),
                    (tr("رقم العملية", "PID"), "\(p.pid)"),
                ])
                Text(p.path.isEmpty ? "—" : p.path).font(.system(size: 10, design: .monospaced)).foregroundStyle(pal.faint)
                    .lineLimit(1).truncationMode(.middle)
                    .environment(\.layoutDirection, .leftToRight)
                HStack {
                    Spacer()
                    Button { model.endProcess(p) } label: { Label(tr("إنهاء", "End"), systemImage: "xmark.circle") }
                        .buttonStyle(GlassPill(warn: true))
                }
            } else {
                Text(tr("انتهى هذا التطبيق.", "This app has quit.")).font(.mz(12)).foregroundStyle(pal.muted)
            }
        }
    }

    // MARK: جدول الأرقام

    private func stats(_ rows: [(String, String)]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], alignment: .leading, spacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                VStack(alignment: .leading, spacing: 1) {
                    Text(r.0).font(.mz(10.5)).foregroundStyle(pal.muted).lineLimit(1)
                    Text(r.1).font(.display(15)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .card(12)
    }
}
