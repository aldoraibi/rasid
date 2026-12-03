// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Rasid",
    platforms: [.macOS(.v14)],
    // مكتبة RasidCore منتج مستقل حتى يستعملها مشروع Xcode (التطبيق والودجت)
    products: [.library(name: "RasidCore", targets: ["RasidCore"])],
    targets: [
        // المنطق: قراءة النظام والحسابات — بلا واجهة، قابل للاختبار
        .target(name: "RasidCore"),
        // التطبيق: شريط القوائم واللوح والإعدادات
        .executableTarget(name: "Rasid", dependencies: ["RasidCore"]),
        .testTarget(name: "RasidCoreTests", dependencies: ["RasidCore"]),
    ]
)
