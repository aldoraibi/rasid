import AppKit
import SwiftUI

// MARK: أزرار النافذة داخل التطبيق
// قاعدة كل أدوات يحيى: لا شريط عنوان فوق المحتوى. الأزرار الثلاثة (إغلاق · تصغير · تكبير)
// تُرسم داخل رأس التطبيق نفسه، والنافذة تُسحب من أي مساحة فارغة فيها.

/// يخفي أزرار النظام ويجعل النافذة تتحرك بالسحب من خلفيتها.
enum WindowChrome {
    static func apply(_ w: NSWindow) {
        w.styleMask.insert(.fullSizeContentView)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        for b: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            w.standardWindowButton(b)?.isHidden = true
        }
    }
}

/// الأزرار الثلاثة بألوان macOS، ورموزها تظهر عند المرور كما في النظام.
/// الترتيب ثابت من اليسار: إغلاق، تصغير، تكبير — حتى في الواجهة العربية.
struct WindowControls: View {
    var onClose: (() -> Void)? = nil
    @State private var hover = false

    var body: some View {
        HStack(spacing: 8) {
            light(0xFF5F57, "xmark") {
                if let onClose { onClose() } else { window?.performClose(nil) }
            }
            light(0xFEBC2E, "minus") { window?.miniaturize(nil) }
            light(0x28C840, "plus") { window?.zoom(nil) }
        }
        .padding(.horizontal, 2).padding(.vertical, 4)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .environment(\.layoutDirection, .leftToRight)
        .fixedSize()
    }

    private var window: NSWindow? { NSApp.keyWindow ?? NSApp.mainWindow }

    private func light(_ hex: UInt32, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle().fill(Color(nsColor: NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                                                     green: CGFloat((hex >> 8) & 0xFF) / 255,
                                                     blue: CGFloat(hex & 0xFF) / 255, alpha: 1)))
                Circle().stroke(Color.black.opacity(0.18), lineWidth: 0.5)
                Image(systemName: symbol).font(.system(size: 7, weight: .black))
                    .foregroundStyle(Color.black.opacity(0.55))
                    .opacity(hover ? 1 : 0)
            }
            .frame(width: 13, height: 13)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

/// مساحة تُحرّك النافذة عند سحبها — توضع خلف المحتوى، فكل فراغ في التطبيق مقبض للسحب.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.zoom(nil) } else { window?.performDrag(with: event) }
        }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
