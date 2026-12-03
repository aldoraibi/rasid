import Foundation
import RasidCore
import WidgetKit

/// يمرّر آخر الأرقام إلى الودجت: يكتب ملفاً صغيراً كل 15 ثانية، ويطلب تحديث الودجت كل دقيقة.
/// النظام هو من يقرر متى يعيد رسم الودجت فعلاً (له حصة تحديث يومية)، فقد يتأخر الرقم عن الواقع.
@MainActor
final class WidgetBridge {
    private var lastWrite: TimeInterval = -1000
    private var lastReload: TimeInterval = -1000

    func push(_ s: Snapshot) {
        guard s.ready, s.now - lastWrite >= 15 else { return }
        lastWrite = s.now
        let m = s.memory
        let hist = s.cpuTotal.normalized(now: s.now, span: 120, maxValue: 1).map(\.y)
        WidgetStore.save(WidgetData(
            date: Date(), lang: Lang.current.rawValue,
            cpu: s.cpu.total, gpu: s.gpu,
            ram: m?.usedFraction ?? 0, ramUsed: m?.used ?? 0, ramTotal: m?.total ?? 0,
            pressure: m?.pressure.rawValue ?? 0,
            battery: s.power.hasBattery ? s.power.percent : nil,
            charging: s.power.isCharging, onAC: s.power.onAC,
            ssd: s.storage?.usedFraction, netDown: s.net?.down, netUp: s.net?.up,
            thermal: s.thermal.rawValue,
            cpuHistory: Array(hist.suffix(40))))
        if s.now - lastReload >= 60 {
            lastReload = s.now
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetStore.widgetKind)
        }
    }
}
