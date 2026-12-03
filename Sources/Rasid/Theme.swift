import AppKit
import RasidCore
import SwiftUI

// MARK: هوية «منتصف الليل» — المرجع: ~/ClaudeFonts/brand/README.md

extension Color {
    init(hex: UInt32, _ opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }

    /// لون التفعيل: أزرق سماوي مشرق للمفاتيح والشرائح المفعّلة وتوهّج الشعار.
    static let brandOn = Color(hex: 0x6EA8FF)
    /// لون التحذير: تجاوز الحد.
    static let brandWarn = Color(hex: 0xFFB4A8)
}

/// لوحة الألوان «منتصف الليل».
struct Palette {
    let background = Color(hex: 0x1E2430)
    let deep = Color(hex: 0x0E131C)
    let text = Color(hex: 0xEEF2F8)
    let muted = Color(hex: 0xE2E9F5, 0.60)
    let faint = Color(hex: 0xE2E9F5, 0.34)
    let line = Color(hex: 0xBECDE6, 0.12)
    /// لون التمييز: الحلقة، الشريط الممتلئ، الزر الأساسي.
    let accent = Color(hex: 0xDCE4F0)
    static let screen = Palette()
}

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette.screen }
extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

/// الأقسام الأربعة ودرجاتها الأحادية من الفاتح للداكن.
enum Section: CaseIterable {
    case cpu, gpu, memory, power, thermal
    var color: Color {
        switch self {
        case .cpu: Color(hex: 0xDCE4F0)
        case .gpu: Color(hex: 0xC9D3E3)
        case .memory: Color(hex: 0xB7C2D4)
        case .power: Color(hex: 0x9AA7BB)
        case .thermal: Color(hex: 0x7C889E)
        }
    }
    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .gpu: "square.stack.3d.up"
        case .memory: "memorychip"
        case .power: "bolt.fill"
        case .thermal: "thermometer.medium"
        }
    }
    var title: String {
        switch self {
        case .cpu: term("المعالج", "CPU")
        case .gpu: term("الرسوميات", "GPU")
        case .memory: term("الذاكرة", "RAM")
        case .power: tr("الطاقة", "Energy")
        case .thermal: tr("الحرارة", "Thermal")
        }
    }
}

extension Font {
    /// خط ثمانية Sans للنصوص.
    static func mz(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        let name = switch weight {
        case .bold, .heavy, .black, .semibold: "thmanyahsans-Bold"
        case .medium: "thmanyahsans-Medium"
        case .light, .thin, .ultraLight: "thmanyahsans-Light"
        default: "thmanyahsans-Regular"
        }
        return .custom(name, size: size)
    }

    /// خط ثمانية Serif Display للأرقام الكبيرة.
    static func display(_ size: CGFloat, _ weight: Weight = .medium) -> Font {
        let name = switch weight {
        case .bold, .heavy, .black, .semibold: "thmanyahserifdisplay-Bold"
        case .light, .thin, .ultraLight: "thmanyahserifdisplay-Light"
        case .regular: "thmanyahserifdisplay-Regular"
        default: "thmanyahserifdisplay-Medium"
        }
        return .custom(name, size: size)
    }
}

// MARK: اللغة والاتجاه

/// يطبّق لغة الواجهة واتجاهها والخط والهوية. `.id(lang)` يعيد بناء الواجهة كاملة عند تغيير اللغة.
struct Localized: ViewModifier {
    @AppStorage("lang") private var lang = "ar"
    func body(content: Content) -> some View {
        let l = Lang(rawValue: lang) ?? .ar
        content
            .environment(\.layoutDirection, l.isRTL ? .rightToLeft : .leftToRight)
            .environment(\.locale, l.locale)
            .environment(\.palette, .screen)
            .font(.mz(13))
            .foregroundStyle(Palette.screen.text)
            .tint(Palette.screen.accent)
            .id(lang)
    }
}

extension View {
    func localized() -> some View { modifier(Localized()) }
}

// MARK: Liquid Glass

extension View {
    /// لوح زجاجي واحد يغطي النافذة كاملة. الشفافية (0–1) يختارها المستخدم:
    /// زجاج `regular` مصبوغ بـ #1E2430 بشفافية 0.25 + 0.6 × (1 − الشفافية).
    @ViewBuilder
    func glassSheet(transparency: Double = 0.8, radius: CGFloat = 20) -> some View {
        let t = min(max(transparency, 0), 1)
        let tint = Color(hex: 0x1E2430, 0.25 + 0.6 * (1 - t))
        if #available(macOS 26, *) {
            self.glassEffect(.regular.tint(tint), in: .rect(cornerRadius: radius))
        } else {
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(tint))
        }
    }

    @ViewBuilder
    func glassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(macOS 26, *) {
            let g: Glass = tint.map { .regular.tint($0) } ?? .regular
            self.glassEffect(interactive ? g.interactive() : g, in: .capsule)
        } else {
            self.background(.ultraThinMaterial, in: Capsule())
        }
    }

    /// بطاقة داخل اللوح: سطح أبيض خفيف بزاوية 12 وحدّ رفيع — لا زجاج فوق زجاج.
    func card(_ radius: CGFloat = 12) -> some View {
        self.background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.white.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Palette.screen.line, lineWidth: 1))
    }
}

/// تجمع الألواح الزجاجية حتى تتفاعل حوافها معاً (macOS 26+).
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        if #available(macOS 26, *) { GlassEffectContainer(spacing: spacing) { content } } else { content }
    }
}

// MARK: الشعار — نبضة نشاط داخل دائرة

/// خط النبض: مستوٍ، نتوء صغير، قمة حادة، هبوط، ثم عودة إلى الخط.
struct PulseShape: Shape {
    static let points: [(CGFloat, CGFloat)] = [(-0.62, 0), (-0.30, 0), (-0.20, -0.14), (-0.10, 0), (-0.02, 0),
                                               (0.08, -0.52), (0.20, 0.34), (0.28, 0), (0.62, 0)]
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        for (i, q) in Self.points.enumerated() {
            let pt = CGPoint(x: c.x + R * q.0, y: c.y + R * q.1)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}

/// شعار راصد: نبضة نشاط داخل دائرة، خطوط فقط، بتوهّج أزرق. ثابت بلا حركة.
struct BrandLogo: View {
    var size: CGFloat = 22
    var color: Color = Color(hex: 0xE4EEFF)
    var glow: Color? = .brandOn
    var body: some View {
        let lw = max(1.1, size * 0.065)
        ZStack {
            Circle().inset(by: lw * 0.4).stroke(color.opacity(0.30), lineWidth: lw * 0.8)
            PulseShape().stroke(color, style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
                .shadow(color: (glow ?? .clear).opacity(0.9), radius: size * 0.10)
                .shadow(color: (glow ?? .clear).opacity(0.5), radius: size * 0.24)
        }
        .frame(width: size, height: size)
        .environment(\.layoutDirection, .leftToRight)
    }
}

// MARK: شريط القوائم — نص حقيقي بخط النظام

/// يُرسم داخل زر الشريط بنص حقيقي (لا صورة)، فيبقى حاداً بدقّة الشاشة.
/// خط النظام هنا استثناء مقصود من خط ثمانية: له نسخة مصمّمة للأحجام الصغيرة، والشريط وحده بهذا الصغر.
final class StatusBarView: NSView {
    var content = StatusContent(bars: [], blocks: []) {
        didSet { if content != oldValue { needsDisplay = true } }
    }

    override var isFlipped: Bool { true }
    /// النقر يمرّ إلى زر الشريط تحته.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }

    static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
    static let labelFont = NSFont.systemFont(ofSize: 8.5, weight: .semibold)
    static let netFont = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
    static let barsWidth: CGFloat = 18, gap: CGFloat = 7, pad: CGFloat = 3
    static let batteryBody = NSSize(width: 23, height: 11.5)

    private static func textWidth(_ s: String, _ f: NSFont, kern: CGFloat = 0) -> CGFloat {
        (s as NSString).size(withAttributes: [.font: f, .kern: kern]).width
    }

    /// عرض ثابت لكل كتلة (بعرض أكبر قيمة ممكنة) حتى لا يهتزّ الشريط مع تغيّر الأرقام.
    static func width(of b: StatusContent.Block) -> CGFloat {
        switch b {
        case .value(let label, _, _):
            return ceil(max(textWidth("100%", valueFont), textWidth(label, labelFont, kern: 0.5))) + 2
        case .battery:
            return batteryBody.width + 2.5 + 4 + ceil(textWidth("100%", valueFont))
        case .net:
            return ceil(textWidth("↓ 999 KB/s", netFont)) + 1
        }
    }

    static func totalWidth(_ c: StatusContent) -> CGFloat {
        pad * 2 + barsWidth + c.blocks.reduce(0) { $0 + gap + width(of: $1) }
    }

    private func text(_ s: String, _ f: NSFont, _ col: NSColor, in r: NSRect, align: NSTextAlignment = .center, kern: CGFloat = 0) {
        let p = NSMutableParagraphStyle(); p.alignment = align
        (s as NSString).draw(in: r, withAttributes: [.font: f, .foregroundColor: col, .paragraphStyle: p, .kern: kern])
    }

    static func warnColor(dark: Bool) -> NSColor {
        dark ? NSColor(srgbRed: 1, green: 0.706, blue: 0.659, alpha: 1)      // #FFB4A8
             : NSColor(srgbRed: 0.878, green: 0.376, blue: 0.290, alpha: 1)  // #E0604A
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let ink = NSColor.labelColor, soft = NSColor.labelColor.withAlphaComponent(0.72)
        let warn = Self.warnColor(dark: dark)
        let midY = floor(bounds.height / 2)
        var x = Self.pad
        drawBars(x: x, midY: midY, ink: ink, warn: warn)
        x += Self.barsWidth
        for b in content.blocks {
            x += Self.gap
            let w = Self.width(of: b)
            switch b {
            case .value(let label, let value, let isWarn):
                text(label, Self.labelFont, soft, in: NSRect(x: x, y: midY - 11, width: w, height: 11), kern: 0.5)
                text(value, Self.valueFont, isWarn ? warn : ink, in: NSRect(x: x, y: midY - 2.5, width: w, height: 15))
            case .battery(let f, let state, let low):
                let body = NSRect(x: x, y: midY - Self.batteryBody.height / 2, width: Self.batteryBody.width, height: Self.batteryBody.height)
                BatteryGlyph.draw(in: body, fraction: f, state: state, low: low, ink: ink, warn: warn, dark: dark)
                let tx = body.maxX + 2.5 + 4
                text(Format.percent(f, .en), Self.valueFont, low ? warn : ink,
                     in: NSRect(x: tx, y: midY - 7.5, width: w - (tx - x), height: 15), align: .left)
            case .net(let up, let down):
                text("↑ " + up, Self.netFont, ink, in: NSRect(x: x, y: midY - 11, width: w, height: 12), align: .left)
                text("↓ " + down, Self.netFont, ink, in: NSRect(x: x, y: midY - 0.5, width: w, height: 12), align: .left)
            }
            x += w
        }
    }

    /// 8 أعمدة لتاريخ المعالج (الأحدث يميناً)، وما فوق 80٪ بلون التحذير.
    private func drawBars(x: CGFloat, midY: CGFloat, ink: NSColor, warn: NSColor) {
        let bw: CGFloat = 1.5, gap: CGFloat = 0.8, h: CGFloat = 14
        let base = midY + 7
        let vals = Array(repeating: 0, count: max(0, 8 - content.bars.count)) + content.bars.suffix(8)
        ink.withAlphaComponent(0.3).setFill()
        NSRect(x: x, y: base, width: 8 * bw + 7 * gap + 0.4, height: 0.75).fill()
        for (i, v) in vals.enumerated() {
            let bx = x + CGFloat(i) * (bw + gap)
            ink.withAlphaComponent(0.13).setFill()
            NSRect(x: bx, y: base - h, width: bw, height: h).fill()
            let full = max(0.75, h * CGFloat(v) / 28)
            let normal = min(full, h * 0.8)
            ink.setFill(); NSRect(x: bx, y: base - normal, width: bw, height: normal).fill()
            if full > normal { warn.setFill(); NSRect(x: bx, y: base - full, width: bw, height: full - normal).fill() }
        }
    }
}

/// رسمة البطارية: غلاف مفرّغ يمتلئ بقدر النسبة، وصاعقة عند الشحن، وقابس عند الاتصال بالشاحن دون شحن.
enum BatteryGlyph {
    private static var cache: [String: NSImage] = [:]

    private static func symbol(_ name: String, _ color: NSColor) -> NSImage? {
        let key = name + color.description
        if let i = cache[key] { return i }
        let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 7, weight: .heavy).applying(.init(paletteColors: [color])))
        cache[key] = img
        return img
    }

    static func draw(in body: NSRect, fraction: Double, state: PowerStats.State, low: Bool,
                     ink: NSColor, warn: NSColor, dark: Bool) {
        let outline = NSBezierPath(roundedRect: body.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
        outline.lineWidth = 1
        ink.withAlphaComponent(0.5).setStroke(); outline.stroke()
        ink.withAlphaComponent(0.5).setFill()
        NSBezierPath(roundedRect: NSRect(x: body.maxX + 1, y: body.midY - 2, width: 1.5, height: 4), xRadius: 0.75, yRadius: 0.75).fill()
        let inner = body.insetBy(dx: 2, dy: 2)
        let fill = NSRect(x: inner.minX, y: inner.minY, width: max(1.5, inner.width * CGFloat(min(max(fraction, 0), 1))), height: inner.height)
        (low ? warn : ink).setFill()
        NSBezierPath(roundedRect: fill, xRadius: 1.5, yRadius: 1.5).fill()
        let name: String? = state == .charging ? "bolt.fill" : state == .pluggedIdle ? "powerplug.fill" : nil
        guard let name else { return }
        // الرمز بلون معاكس فوق الجزء الممتلئ، وبلون الحبر فوق الفارغ — فيُقرأ في كل نسبة.
        let inverse: NSColor = dark ? .black : .white
        guard let onFill = symbol(name, inverse), let onEmpty = symbol(name, ink) else { return }
        let s = onFill.size
        let r = NSRect(x: body.midX - s.width / 2, y: body.midY - s.height / 2, width: s.width, height: s.height)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: fill).addClip()
        onFill.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: fill.maxX, y: body.minY, width: body.maxX - fill.maxX, height: body.height)).addClip()
        onEmpty.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// بلاطة حرف لعملية بلا أيقونة (خدمات النظام): أول حرف من اسمها على بلاطة بدرجة القسم.
struct LetterTile: View {
    let name: String
    var size: CGFloat = 22
    var body: some View {
        let letter = String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0x7C889E, 0.95), Color(hex: 0x7C889E, 0.55)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8))
            .overlay(Text(letter).font(.mz(size * 0.5, .bold)).foregroundStyle(Color(hex: 0xEEF2F8)))
            .frame(width: size, height: size)
    }
}

// MARK: أيقونات الأقسام

/// بلاطة مربعة مستديرة بتدرّج من درجة القسم (95٪ ← 55٪) وحدّ أبيض 22٪، ورمز SF Symbol.
struct SectionIcon: View {
    let section: Section
    var size: CGFloat = 26
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(LinearGradient(colors: [section.color.opacity(0.95), section.color.opacity(0.55)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8))
            .overlay(Image(systemName: section.symbol)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(section == .thermal ? Color(hex: 0xEEF2F8) : Color(hex: 0x141A24)))
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
    }
}

// MARK: عناصر مشتركة

struct Hairline: View {
    @Environment(\.palette) private var pal
    var body: some View { Rectangle().fill(pal.line).frame(height: 1) }
}

/// عنوان صغير.
struct Eyebrow: View {
    @Environment(\.palette) private var pal
    let text: String
    init(_ t: String) { text = t }
    var body: some View {
        Text(text).font(.mz(11, .medium)).foregroundStyle(pal.muted).kerning(Lang.current == .en ? 1.2 : 0)
            .textCase(Lang.current == .en ? .uppercase : nil)
    }
}

/// فقاعة الشرح التي تظهر عند مرور الماوس.
struct HintText: View {
    @Environment(\.palette) private var pal
    let text: String
    var warn = false
    var body: some View {
        let tint: Color = warn ? .brandWarn : .brandOn
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: warn ? "exclamationmark.triangle.fill" : "info.circle")
                .font(.system(size: 10, weight: .semibold)).foregroundStyle(tint)
            Text(text).font(.mz(10.5)).foregroundStyle(warn ? pal.text : pal.muted).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(tint.opacity(0.25), lineWidth: 0.8))
    }
}

/// زر كبسولة: الأساسي فاتح بنص داكن، والثانوي زجاج صافٍ.
struct QuietButton: ButtonStyle {
    @Environment(\.palette) private var pal
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.mz(13, primary ? .bold : .medium))
            .foregroundStyle(primary ? Color(hex: 0x1E2430) : pal.text)
            .padding(.vertical, 7).padding(.horizontal, 14)
            .glassCapsule(tint: primary ? pal.accent : nil, interactive: true)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .contentShape(Capsule())
    }
}

/// زر كبسولة زجاجية صغير مع أيقونة.
struct GlassPill: ButtonStyle {
    @Environment(\.palette) private var pal
    var warn = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.mz(12, .medium)).labelStyle(.titleAndIcon)
            .foregroundStyle(warn ? Color.brandWarn : pal.text)
            .padding(.vertical, 6).padding(.horizontal, 12)
            .glassCapsule(interactive: true)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .contentShape(Capsule())
    }
}

/// زر أيقونة دائري زجاجي 28×28.
struct GlassIcon: ButtonStyle {
    @Environment(\.palette) private var pal
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5)).foregroundStyle(pal.muted)
            .frame(width: 28, height: 28)
            .glassCapsule(interactive: true)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .contentShape(Circle())
    }
}

/// تبويب داخل كبسولة زجاجية؛ الاختيار كبسولة فاتحة تنزلق بين الخيارات.
struct TabBar<T: Hashable>: View {
    @Environment(\.palette) private var pal
    let items: [(T, String)]
    @Binding var selection: T
    var compact = false
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.0) { value, title in
                Button { withAnimation(.spring(duration: 0.3)) { selection = value } } label: {
                    Text(title).font(.mz(compact ? 11 : 13, selection == value ? .bold : .medium))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(selection == value ? Color(hex: 0x1E2430) : pal.muted)
                        .padding(.vertical, compact ? 3 : 6).padding(.horizontal, compact ? 10 : 16)
                        .background {
                            if selection == value {
                                Capsule().fill(pal.accent).matchedGeometryEffect(id: "sel", in: ns)
                            }
                        }
                        .fixedSize()
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(compact ? 3 : 4)
        .glassCapsule()
    }
}

/// خط صغير لآخر 60 ثانية — يُرسم من نقاط ثابتة، بلا حركة.
struct Sparkline: View {
    @Environment(\.palette) private var pal
    let points: [(x: Double, y: Double)]
    var color: Color
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack(alignment: .bottom) {
                Rectangle().fill(pal.line).frame(height: 1)
                if points.count > 1 {
                    Path { p in
                        for (i, pt) in points.enumerated() {
                            let q = CGPoint(x: w * pt.x, y: h - h * pt.y)
                            i == 0 ? p.move(to: q) : p.addLine(to: q)
                        }
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                    Path { p in
                        guard let f = points.first, let l = points.last else { return }
                        p.move(to: CGPoint(x: w * f.x, y: h))
                        for pt in points { p.addLine(to: CGPoint(x: w * pt.x, y: h - h * pt.y)) }
                        p.addLine(to: CGPoint(x: w * l.x, y: h))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [color.opacity(0.22), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)   // الزمن من اليسار لليمين في اللغتين، كالساعة
    }
}

/// توقيع المطوّر أسفل الواجهات — من ملفات الهوية الجاهزة.
struct DeveloperCredit: View {
    @Environment(\.palette) private var pal
    var body: some View {
        HStack(spacing: 6) {
            Text(tr("مطوّر بواسطة", "Developed by"))
            NameMarkView(height: 9, color: pal.faint)
        }
        .font(.mz(9.5, .medium))
        .foregroundStyle(pal.faint)
        .frame(maxWidth: .infinity)
        .environment(\.layoutDirection, Lang.current.isRTL ? .rightToLeft : .leftToRight)
    }
}
