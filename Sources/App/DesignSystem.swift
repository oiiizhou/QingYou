import SwiftUI
import AppKit

/// 操作强调色、状态和表面分别管理，避免按工具类别堆颜色。
enum QingYouStyle {
    static let icon: NSImage = {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) { return image }
        return NSApp.applicationIconImage ?? NSImage(size: NSSize(width: 32, height: 32))
    }()
    static let accent = adaptive(0x006AD9, dark: 0x59A8FF)
    static let success = adaptive(0x178749, dark: 0x45CF80)
    static let canvas = adaptive(0xF5F6F9, dark: 0x1B1D21)
    static let surface = adaptive(0xFFFFFF, dark: 0x25272C)
    static let tray = adaptive(0xE8F3FF, dark: 0x202F40)
    static let imageInk = adaptive(0x0BA984, dark: 0x109D83)
    static let pdfInk = adaptive(0xED5C4B, dark: 0xE45952)
    static let preview = adaptive(0xE5E9EF, dark: 0x16181B)
    static let input = adaptive(0xF2F2F7, dark: 0x353538)
    static let sidebar = adaptive(0xF0F2F4, dark: 0x1F2125)
    static let border = adaptive(0xCBD2DB, dark: 0x51565E).opacity(0.6)
    static let hover = Color.primary.opacity(0.05)
    static let selection = accent.opacity(0.11)
    static let radius: CGFloat = 12
    static let sidebarWidth: CGFloat = 206

    private static func adaptive(_ light: UInt32, dark: UInt32) -> Color {
        Color(NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double((value >> 16) & 255) / 255,
                           green: Double((value >> 8) & 255) / 255,
                           blue: Double(value & 255) / 255, alpha: 1)
        })
    }
}

struct WorkspaceBackground: View {
    var body: some View { QingYouStyle.canvas }
}

/// 统一卡片边界，不叠加阴影、模糊光晕或浮起位移。
struct Surface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(QingYouStyle.surface, in: RoundedRectangle(cornerRadius: QingYouStyle.radius))
            .overlay(RoundedRectangle(cornerRadius: QingYouStyle.radius)
                .strokeBorder(QingYouStyle.border, lineWidth: 1))
    }
}

struct SidebarNavigationItem: View {
    let title: String
    let symbol: String
    let selected: Bool
    var note: String? = nil
    var ink: Color = QingYouStyle.accent
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 20).foregroundStyle(ink)
                Text(title).font(.system(size: 13, weight: selected ? .medium : .regular))
                Spacer(minLength: 0)
                if let note { Text(note).font(.caption).monospacedDigit().foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 12).frame(height: 38)
            .foregroundStyle(.primary)
            .background(selected ? QingYouStyle.surface.opacity(0.9) : (hovering ? QingYouStyle.hover : .clear),
                        in: RoundedRectangle(cornerRadius: 10))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: selected)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SidebarBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        ZStack {
            QingYouStyle.sidebar
            if !reduceTransparency { SidebarMaterial().opacity(0.78) }
        }
    }
}

private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
