import Foundation

/// ما يراه ودجت راصد: لقطة صغيرة يكتبها التطبيق في حاوية مجموعة التطبيقات، ويقرؤها الودجت.
/// الودجت لا يقيس شيئاً بنفسه (هو داخل صندوق رمل)؛ كل الأرقام من راصد.
public struct WidgetData: Codable, Equatable, Sendable {
    public var date: Date
    public var lang: String
    public var cpu: Double
    public var gpu: Double?
    public var ram: Double
    public var ramUsed: UInt64
    public var ramTotal: UInt64
    public var pressure: Int
    public var battery: Int?
    public var charging: Bool
    public var onAC: Bool
    public var ssd: Double?
    public var netDown: Double?
    public var netUp: Double?
    public var thermal: Int
    /// آخر قراءات المعالج (الأقدم أولاً) لرسم صغير.
    public var cpuHistory: [Double]

    public init(date: Date, lang: String, cpu: Double, gpu: Double?, ram: Double, ramUsed: UInt64, ramTotal: UInt64,
                pressure: Int, battery: Int?, charging: Bool, onAC: Bool, ssd: Double?, netDown: Double?,
                netUp: Double?, thermal: Int, cpuHistory: [Double]) {
        self.date = date; self.lang = lang; self.cpu = cpu; self.gpu = gpu; self.ram = ram
        self.ramUsed = ramUsed; self.ramTotal = ramTotal; self.pressure = pressure; self.battery = battery
        self.charging = charging; self.onAC = onAC; self.ssd = ssd; self.netDown = netDown; self.netUp = netUp
        self.thermal = thermal; self.cpuHistory = cpuHistory
    }

    public static let placeholder = WidgetData(
        date: Date(), lang: "ar", cpu: 0.18, gpu: 0.07, ram: 0.62, ramUsed: 10 << 30, ramTotal: 16 << 30,
        pressure: 1, battery: 84, charging: false, onAC: true, ssd: 0.55, netDown: 1_200_000, netUp: 90_000,
        thermal: 0, cpuHistory: [0.1, 0.14, 0.2, 0.16, 0.22, 0.3, 0.18, 0.15, 0.2, 0.18])
}

/// مكان الملف المشترك: حاوية مجموعة التطبيقات بمعرّف يبدأ برقم الفريق (شرط macOS للمجموعات بلا ملف تزويد).
public enum WidgetStore {
    public static let groupID = "ZXM8856G97.local.rasid"
    public static let widgetKind = "RasidWidget"

    public static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)?
            .appendingPathComponent("widget.json")
    }

    public static func save(_ d: WidgetData) {
        guard let url = fileURL else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        if let data = try? enc.encode(d) { try? data.write(to: url, options: .atomic) }
    }

    public static func load() -> WidgetData? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(WidgetData.self, from: data)
    }
}
