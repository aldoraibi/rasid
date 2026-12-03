import RasidCore
import SwiftUI
import WidgetKit

// ودجت راصد: يعرض آخر لقطة كتبها التطبيق. لا يقيس شيئاً بنفسه.
// التحديث بيد النظام (حصة يومية)، لذلك يظهر دائماً «آخر تحديث» حتى لا يُقرأ رقم قديم كأنه حيّ.

struct Entry: TimelineEntry {
    let date: Date
    let data: WidgetData?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), data: .placeholder) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), data: context.isPreview ? (WidgetStore.load() ?? .placeholder) : WidgetStore.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let e = Entry(date: Date(), data: WidgetStore.load())
        // نطلب إعادة القراءة بعد 5 دقائق؛ راصد يطلبها أيضاً كل دقيقة، والنظام يقرر.
        completion(Timeline(entries: [e], policy: .after(Date().addingTimeInterval(300))))
    }
}

// MARK: هوية «منتصف الليل»

private extension Color {
    init(hex: UInt32, _ a: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: a)
    }
    static let text = Color(hex: 0xEEF2F8)
    static let muted = Color(hex: 0xE2E9F5, 0.60)
    static let faint = Color(hex: 0xE2E9F5, 0.34)
    static let track = Color(hex: 0xBECDE6, 0.14)
    static let warn = Color(hex: 0xFFB4A8)
    static let accent = Color(hex: 0x6EA8FF)
}

private extension Font {
    static func mz(_ size: CGFloat, _ bold: Bool = false) -> Font {
        .custom(bold ? "thmanyahsans-Bold" : "thmanyahsans-Medium", size: size)
    }
    static func display(_ size: CGFloat) -> Font { .custom("thmanyahserifdisplay-Medium", size: size) }
}

private struct Background: View {
    var body: some View {
        LinearGradient(colors: [Color(hex: 0x1E2430), Color(hex: 0x0E131C)], startPoint: .topTrailing, endPoint: .bottomLeading)
    }
}

// MARK: عناصر

private func term(_ ar: String, _ code: String, _ lang: Lang) -> String { lang == .ar ? ar : code }

/// سطر قياس: الاسم العربي والمصطلح الإنجليزي، والنسبة، وشريط.
private struct Meter: View {
    let title: String
    let code: String
    let value: Double?
    let lang: Lang
    var warnAt = 0.8
    var color = Color.text

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                if lang == .ar { Text(title).font(.mz(11)).foregroundStyle(Color.muted) }
                Text(code).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Color.faint)
                Spacer(minLength: 4)
                Text(value.map { Format.percent($0, lang) } ?? "—")
                    .font(.display(15)).monospacedDigit()
                    .foregroundStyle((value ?? 0) >= warnAt ? Color.warn : Color.text)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.track)
                    Capsule().fill((value ?? 0) >= warnAt ? Color.warn : color)
                        .frame(width: max(3, g.size.width * min(max(value ?? 0, 0), 1)))
                }
            }
            .frame(height: 4)
            .environment(\.layoutDirection, lang == .ar ? .rightToLeft : .leftToRight)
        }
    }
}

private struct Spark: View {
    let points: [Double]
    var body: some View {
        GeometryReader { g in
            if points.count > 1 {
                let step = g.size.width / CGFloat(points.count - 1)
                let path = Path { p in
                    for (i, v) in points.enumerated() {
                        let pt = CGPoint(x: CGFloat(i) * step, y: g.size.height * (1 - CGFloat(min(max(v, 0), 1))))
                        i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                    }
                }
                path.stroke(Color.accent, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

private struct Header: View {
    let d: WidgetData
    let lang: Lang
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "waveform.path.ecg").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.accent)
            Text(lang == .ar ? "راصد" : "Rasid").font(.mz(12, true)).foregroundStyle(Color.text)
            Spacer(minLength: 2)
            Text(d.date, style: .relative).font(.mz(9.5)).foregroundStyle(Color.faint).lineLimit(1)
                .multilineTextAlignment(.trailing)
        }
    }
}

private struct Empty: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "waveform.path.ecg").font(.system(size: 20, weight: .bold)).foregroundStyle(Color.accent)
            Text("افتح راصد ليظهر هنا").font(.mz(12)).foregroundStyle(Color.muted).multilineTextAlignment(.center)
        }
    }
}

private struct Fact: View {
    let label: String
    let value: String
    var warn = false
    var body: some View {
        HStack {
            Text(label).font(.mz(11)).foregroundStyle(Color.muted)
            Spacer(minLength: 4)
            Text(value).font(.mz(12, true)).monospacedDigit().foregroundStyle(warn ? Color.warn : Color.text).lineLimit(1)
        }
    }
}

// MARK: الأحجام

struct RasidWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        Group {
            if let d = entry.data {
                let lang = Lang(rawValue: d.lang) ?? .ar
                content(d, lang).environment(\.layoutDirection, lang == .ar ? .rightToLeft : .leftToRight)
            } else {
                Empty().environment(\.layoutDirection, .rightToLeft)
            }
        }
        .containerBackground(for: .widget) { Background() }
    }

    @ViewBuilder private func content(_ d: WidgetData, _ lang: Lang) -> some View {
        let meters = VStack(spacing: 9) {
            Meter(title: "المعالج", code: "CPU", value: d.cpu, lang: lang)
            Meter(title: "الرسوميات", code: "GPU", value: d.gpu, lang: lang)
            Meter(title: "الذاكرة", code: "RAM", value: d.ram, lang: lang, warnAt: d.pressure >= 2 ? 0 : 1.01)
        }
        switch family {
        case .systemSmall:
            VStack(alignment: .leading, spacing: 10) {
                Header(d: d, lang: lang)
                Spacer(minLength: 0)
                meters
            }
        default:
            VStack(alignment: .leading, spacing: 8) {
                Header(d: d, lang: lang)
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 6) {
                        meters
                        Spark(points: d.cpuHistory).frame(height: 18)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 7) {
                        Fact(label: term("البطارية", "Battery", lang),
                             value: d.battery.map { "\($0)٪" + (d.charging ? " ⚡︎" : d.onAC ? " ◦" : "") } ?? "—",
                             warn: (d.battery ?? 100) <= 10 && !d.onAC)
                        Fact(label: term("القرص SSD", "SSD", lang), value: d.ssd.map { Format.percent($0, lang) } ?? "—",
                             warn: (d.ssd ?? 0) >= 0.9)
                        Fact(label: term("تنزيل", "Down", lang), value: d.netDown.map { Format.rate($0) } ?? "—")
                        Fact(label: term("رفع", "Up", lang), value: d.netUp.map { Format.rate($0) } ?? "—")
                        Fact(label: term("الحرارة", "Thermal", lang),
                             value: (ThermalLevel(rawValue: d.thermal) ?? .nominal).label(lang),
                             warn: d.thermal >= 2)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

@main
struct RasidWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetStore.widgetKind, provider: Provider()) { RasidWidgetView(entry: $0) }
            .configurationDisplayName("راصد")
            .description("المعالج CPU والرسوميات GPU والذاكرة RAM — من آخر قراءة لراصد.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
