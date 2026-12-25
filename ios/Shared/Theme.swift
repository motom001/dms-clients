import SwiftUI

/// Ablago's colours, light and dark, as in `web/src/tokens.css` of motom001/dms.
enum Theme {
    static let accent = dynamic(0x1F4E79, 0x8DB8E0)
    static let onAccent = dynamic(0xFFFFFF, 0x111111)
    static let accentSoft = dynamic(0xE4EAEF, 0x1B2B3C)
    static let leaf = Color(uiColor: color(0xE8A33D))
    static let taskGround = dynamic(0xFAF0D9, 0x34291A)
    static let taskText = dynamic(0x835700, 0xE3B655)

    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        // SwiftUI also asks from the thread it draws on, so this must not belong to the main one.
        Color(uiColor: UIColor { @Sendable traits in traits.userInterfaceStyle == .dark ? color(dark) : color(light) })
    }

    private nonisolated static func color(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// The one important button of a screen.
struct MainButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 28)
            .padding(.vertical, 11)
            .padding(.horizontal, 16)
            .foregroundStyle(Theme.onAccent)
            .background(Theme.accent, in: .rect(cornerRadius: 14))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
    }
}

/// The buttons in the card "Your task": one filled, the others quiet.
struct CardButtonStyle: ButtonStyle {
    var isMain = false
    /// Side by side: no button may shrink until its word breaks.
    var isRow = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.bold())
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: isRow, vertical: false)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 8)
            .foregroundStyle(isMain ? Theme.onAccent : Theme.accent)
            .background(isMain ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.background), in: .rect(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// The tray with the sheet, drawn as in the logo.
struct Logo: View {
    var body: some View {
        Canvas { context, size in
            let unit = min(size.width, size.height) / 96
            context.scaleBy(x: unit, y: unit)
            context.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: 96, height: 96), cornerRadius: 21), with: .color(Color(red: 0.122, green: 0.306, blue: 0.475)))
            var tray = Path()
            tray.move(to: CGPoint(x: 12, y: 60))
            tray.addLine(to: CGPoint(x: 28, y: 60))
            tray.addCurve(to: CGPoint(x: 48, y: 72), control1: CGPoint(x: 32, y: 68), control2: CGPoint(x: 39, y: 72))
            tray.addCurve(to: CGPoint(x: 68, y: 60), control1: CGPoint(x: 57, y: 72), control2: CGPoint(x: 64, y: 68))
            tray.addLine(to: CGPoint(x: 84, y: 60))
            tray.addLine(to: CGPoint(x: 84, y: 76))
            tray.addArc(center: CGPoint(x: 78, y: 76), radius: 6, startAngle: .zero, endAngle: .degrees(90), clockwise: false)
            tray.addLine(to: CGPoint(x: 18, y: 82))
            tray.addArc(center: CGPoint(x: 18, y: 76), radius: 6, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
            tray.closeSubpath()
            context.fill(tray, with: .color(.white))
            context.translateBy(x: 48, y: 32)
            context.rotate(by: .degrees(-12))
            context.fill(Path(roundedRect: CGRect(x: -15, y: -20, width: 30, height: 40), cornerRadius: 4), with: .color(Theme.leaf))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel(Text(verbatim: "Ablago"))
    }
}
