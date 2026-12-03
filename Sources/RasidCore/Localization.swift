import Foundation

/// لغة الواجهة: العربية (الافتراضية) أو الإنجليزية. تُحفظ في UserDefaults بالمفتاح "lang".
public enum Lang: String, CaseIterable, Sendable {
    case ar, en

    public static var current: Lang {
        Lang(rawValue: UserDefaults.standard.string(forKey: "lang") ?? "ar") ?? .ar
    }

    public var locale: Locale { Locale(identifier: rawValue) }
    public var isRTL: Bool { self == .ar }
    public var nativeName: String { self == .ar ? "العربية" : "English" }
}

/// نص بلغتين حسب لغة الواجهة الحالية.
public func tr(_ ar: String, _ en: String, _ lang: Lang = .current) -> String {
    lang == .ar ? ar : en
}

/// يعزل النص العربي المختلط بالأرقام (مثل «12.4 غ.ب») في اتجاه من اليمين لليسار
/// عبر محارف Unicode الخفية RLI … PDI، فيُقرأ صحيحاً أينما وُضع.
public func rtlIsolated(_ s: String) -> String { "\u{2067}" + s + "\u{2069}" }

/// اسم عربي ومعه المصطلح الإنجليزي المعروف (CPU، GPU، RAM، SSD) ليُعرف القسم من النظرة الأولى.
/// بالعربية: «المعالج CPU» والمصطلح معزول باتجاه يسار-يمين. بالإنجليزية: المصطلح وحده.
public func term(_ ar: String, _ code: String, _ lang: Lang = .current) -> String {
    lang == .ar ? ar + " \u{2066}" + code + "\u{2069}" : code
}

// MARK: تنسيق الأرقام

public enum Format {
    /// «42٪» أو «42%».
    public static func percent(_ fraction: Double, _ lang: Lang = .current) -> String {
        let p = Int((fraction * 100).rounded())
        return lang == .ar ? "\(p)٪" : "\(p)%"
    }

    /// حجم بالبايت: «12.4 غ.ب» / «512 م.ب» — الوحدات كما يكتبها macOS العربي.
    public static func bytes(_ b: UInt64, _ lang: Lang = .current) -> String {
        let gb = Double(b) / 1_073_741_824
        let text: String
        if gb >= 1 {
            text = String(format: "%.1f", gb) + (lang == .ar ? " غ.ب" : " GB")
        } else {
            let mb = Double(b) / 1_048_576
            text = String(format: mb >= 10 ? "%.0f" : "%.1f", mb) + (lang == .ar ? " م.ب" : " MB")
        }
        return lang == .ar ? rtlIsolated(text) : text
    }

    /// «3 س 20 د» أو «3h 20m» من عدد الدقائق.
    public static func minutes(_ mins: Int, _ lang: Lang = .current) -> String {
        let h = mins / 60, m = mins % 60
        let (hs, ms) = lang == .ar ? (" س", " د") : ("h", "m")
        let text = h == 0 ? "\(m)\(ms)" : (m == 0 ? "\(h)\(hs)" : "\(h)\(hs) \(m)\(ms)")
        return lang == .ar ? rtlIsolated(text) : text
    }

    /// سرعة شبكة: «850 KB/s» أو «1.2 MB/s» — وحدات عشرية (1000) كما في macOS. بثلاثة أرقام على الأكثر.
    public static func rate(_ bytesPerSecond: Double) -> String {
        let units = ["B/s", "KB/s", "MB/s", "GB/s"]
        var v = max(bytesPerSecond, 0), i = 0
        while v >= 999.5 && i < units.count - 1 { v /= 1000; i += 1 }
        let num = (i == 0 || v >= 9.95) ? String(format: "%.0f", v) : String(format: "%.1f", v)
        return num + " " + units[i]
    }

    /// «6.4 واط» أو «6.4 W».
    public static func watts(_ w: Double, _ lang: Lang = .current) -> String {
        let text = String(format: "%.1f", w) + (lang == .ar ? " واط" : " W")
        return lang == .ar ? rtlIsolated(text) : text
    }
}
