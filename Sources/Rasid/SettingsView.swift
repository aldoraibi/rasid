import AppKit
import RasidCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.palette) private var pal
    @AppStorage("lang") private var lang = "ar"
    @AppStorage("interval") private var interval = 2.0
    @AppStorage("menuStats") private var menuStats = "cpu,ram,gpu,ssd,bat,net"
    @AppStorage("alertsEnabled") private var alertsEnabled = true
    @AppStorage("alertThreshold") private var alertThreshold = 50.0
    @AppStorage("menuTransparency") private var transparency = 0.8
    @AppStorage("groupHelpers") private var groupHelpers = true
    /// `false` للرسم خارج الشاشة فقط (ScrollView لا يُرسم في ImageRenderer).
    var scrolls = true
    /// زر الإغلاق داخل النافذة — لا يعتمد على أزرار شريط العنوان.
    var onClose: (() -> Void)? = nil

    /// الارتفاع لا يتجاوز الشاشة (يطابق حجم النافذة في Windows.open).
    private var height: CGFloat { min(760, (NSScreen.main?.visibleFrame.height ?? 800) - 40) }

    var body: some View {
        Group {
            if scrolls { ScrollView { content } } else { content }
        }
        .frame(width: 440, height: scrolls ? height : nil)
        .glassSheet(transparency: transparency, radius: 20)
    }

    private var content: some View {
            GlassGroup(spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    BrandLogo(size: 24)
                    Text(tr("الإعدادات", "Settings")).font(.display(24))
                    Spacer()
                    if let onClose {
                        Button(action: onClose) { Image(systemName: "xmark") }
                            .buttonStyle(GlassIcon())
                            .keyboardShortcut(.cancelAction)
                            .help(tr("إغلاق (Esc)", "Close (Esc)"))
                    }
                }

                section(tr("اللغة", "Language")) {
                    TabBar(items: Lang.allCases.map { ($0.rawValue, $0.nativeName) }, selection: $lang)
                }

                section(tr("التحديث", "Refresh")) {
                    HStack {
                        Text(tr("كل", "Every"))
                        Spacer()
                        TabBar(items: [(1.0, tr("ثانية", "1 s")), (2.0, tr("ثانيتين", "2 s")), (5.0, tr("5 ثوانٍ", "5 s"))], selection: $interval)
                    }
                    note(tr("واللوح مغلق يقرأ راصد المعالج والذاكرة فقط بهذه الفترة، ويمسح التطبيقات كل 5 ثوانٍ مهما كانت — ليبقى أخفّ من 1٪ من المعالج.",
                            "With the panel closed, Rasid reads CPU and memory at this rate and scans apps every 5 s regardless — to stay under 1% CPU."))
                }

                section(tr("شريط القوائم", "Menu bar")) {
                    Text(tr("الأرقام بجانب الحلقة، كلٌّ بعنوانه", "Numbers next to the ring, each with its label"))
                        .font(.mz(12)).foregroundStyle(pal.muted)
                    ForEach(MenuStat.allCases, id: \.self) { m in
                        toggle(m.title + "  " + m.label,
                               Binding(get: { Settings.menuStats.contains(m) }, set: { Settings.setMenuStat(m, on: $0) }))
                    }
                    note(tr("الحلقة نفسها 12 علامة تمثّل حمل المعالج، وما فوق 80٪ بلون التحذير. يتلوّن الرقم بالتحذير أيضاً عند: القرص 90٪ فأكثر، والبطارية 10٪ فأقل بلا شاحن. عرض كل كتلة ثابت فلا يهتزّ الشريط. في الأجهزة ذات النتوء قد تُخفي الكتل الكثيرة أيقونات أخرى — أطفئ ما لا تحتاجه.",
                            "The ring itself is 12 ticks of CPU load; past 80% turns warm. A number also turns warm at disk ≥ 90% or battery ≤ 10% unplugged. Each block has a fixed width so the bar never jitters. On notched Macs many blocks can hide other icons — turn off what you don't need."))
                }

                section(tr("التنبيه الذكي", "Smart alert")) {
                    toggle(tr("نبّهني عن تطبيق يستهلك المعالج طويلاً", "Alert me about an app hogging the CPU"), $alertsEnabled)
                    stepper(tr("الحد", "Threshold"), "\(Int(alertThreshold))" + tr("٪ من نواة", "% of a core"),
                            $alertThreshold, 20...200, 5).opacity(alertsEnabled ? 1 : 0.4).disabled(!alertsEnabled)
                    note(tr("يظهر سطر في اللوح وإشعار واحد فقط لكل تطبيق حين يتجاوز الحد أكثر من دقيقتين. عند أول إشعار يطلب النظام إذن الإشعارات مرة واحدة — بدونه يبقى السطر في اللوح فقط.",
                            "A line in the panel plus one notification per app once it exceeds the threshold for over two minutes. The system asks for notification permission once, at the first alert — without it, only the panel line shows."))
                }

                section(tr("التطبيقات", "Apps")) {
                    toggle(tr("اجمع العمليات المساعدة تحت تطبيقها", "Group helper processes under their app"), $groupHelpers)
                    note(tr("مثل عمليات المتصفح المتعددة: تُجمع في سطر واحد باسم التطبيق. أطفئه لترى كل عملية على حدة كما في مراقب النشاط.",
                            "E.g. a browser's many processes appear as one line under the app. Turn off to see each process separately like Activity Monitor."))
                }

                section(tr("المظهر", "Appearance")) {
                    HStack {
                        Text(tr("شفافية اللوح", "Panel transparency"))
                        Spacer()
                        Text("\(Int((transparency * 100).rounded()))٪").font(.display(16)).monospacedDigit()
                    }
                    HStack(spacing: 10) {
                        Image(systemName: "circle.fill").font(.system(size: 10)).foregroundStyle(pal.muted)
                        Slider(value: $transparency, in: 0...1).tint(.brandOn)
                        Image(systemName: "circle.dotted").font(.system(size: 11)).foregroundStyle(pal.muted)
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    note(tr("كلما زادت ظهر ما خلف اللوح أوضح، مع بقاء التمويه ليبقى النص مقروءاً.",
                            "Higher shows more of what's behind the panel, with blur kept so text stays readable."))
                }

                section(tr("النظام", "System")) {
                    toggle(tr("شغّل راصد مع تشغيل الجهاز", "Open Rasid at login"),
                           Binding(get: { model.launchAtLogin }, set: { model.launchAtLogin = $0 }))
                    note(tr("يُضاف إلى «عناصر تسجيل الدخول» بلا نافذة إذن، ويمكنك إزالته من إعدادات النظام في أي وقت.",
                            "Added to Login Items without a permission dialog; you can remove it from System Settings any time."))
                    Hairline()
                    Text(tr("راصد يقرأ من واجهات النظام مباشرة، بلا شبكة ولا جمع بيانات ولا صلاحيات إدارية.",
                            "Rasid reads system APIs directly — no network, no data collection, no admin privileges."))
                        .font(.mz(11)).foregroundStyle(pal.muted).fixedSize(horizontal: false, vertical: true)
                }

                DeveloperCredit().padding(.top, 4)
            }
            .padding(.horizontal, 20).padding(.bottom, 20).padding(.top, 22)
            // السحب من أي مكان فارغ: واجهة SwiftUI تبتلع النقر فلا يصل إلى النافذة، فنضع تحتها سطحاً يسحبها بنفسه.
            .background(WindowDragArea())
            }
    }

    // MARK: عناصر

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.mz(13.5, .bold))
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(12)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.mz(10.5)).foregroundStyle(pal.faint).fixedSize(horizontal: false, vertical: true)
    }

    private func toggle(_ label: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(label) }.toggleStyle(.switch).tint(.brandOn)
    }

    private func stepper(_ label: String, _ valueText: String, _ value: Binding<Double>,
                         _ range: ClosedRange<Double>, _ step: Double) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(rtlIsolatedIfArabic(valueText)).font(.display(16)).monospacedDigit()
            Stepper("", value: value, in: range, step: step).labelsHidden()
        }
    }

    private func rtlIsolatedIfArabic(_ s: String) -> String { Lang.current.isRTL ? rtlIsolated(s) : s }
}

/// سطح شفاف يحرّك النافذة عند السحب عليه (performDrag) — يعمل حيث لا يعمل isMovableByWindowBackground.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
