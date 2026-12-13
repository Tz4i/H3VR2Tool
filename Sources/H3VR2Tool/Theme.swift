import SwiftUI

/// Range-crate palette: olive base, gunmetal panels, khaki markings, mustard for the one main action, ketchup for danger.
enum Theme {
    static let base = Color(hex: 0x1F241B)
    static let panel = Color(hex: 0x2B2E2C)
    static let panelHi = Color(hex: 0x363A37)
    static let line = Color(hex: 0x474B42)
    static let khaki = Color(hex: 0xD8CFAE)
    static let khakiDim = Color(hex: 0x9C957C)
    static let mustard = Color(hex: 0xE3A72F)
    static let ketchup = Color(hex: 0xC0432F)
    static let okGreen = Color(hex: 0x9DB760)
    static let meat = Color(hex: 0xC97A6B)
    static let metal = Color(hex: 0xA3ABAE)

    /// Equipment-marking face for display words and big numbers.
    static func display(_ size: CGFloat) -> Font { .custom("DINCondensed-Bold", size: size) }
    static func number(_ size: CGFloat) -> Font { .custom("DINCondensed-Bold", size: size).monospacedDigit() }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}

// MARK: - Building blocks

struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.display(34)).foregroundStyle(Theme.khaki)
                    .padding(.bottom, -6)   // DIN Condensed sits high; pull the subtitle up to it
                Text(subtitle).font(.callout).foregroundStyle(Theme.khakiDim)
            }
            Spacer()
            trailing
        }
        .padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 12)
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String) { self.init(title: title, subtitle: subtitle) { EmptyView() } }
}

struct Panel<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line, lineWidth: 1))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.base)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Theme.mustard.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 4))
            .opacity(enabled ? 1 : 0.35)
            .saturation(enabled ? 1 : 0)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var danger = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(danger ? Theme.ketchup : Theme.khaki)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(configuration.isPressed ? Theme.panelHi : .clear, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(danger ? Theme.ketchup.opacity(0.6) : Theme.line, lineWidth: 1))
            .opacity(enabled ? 1 : 0.35)
    }
}

/// Diagonal hazard stripes, as stencilled on ammo-crate lids.
struct HazardStripes: View {
    var stripe: CGFloat = 12
    var body: some View {
        Canvas { ctx, size in
            var x: CGFloat = -size.height
            while x < size.width + size.height {
                var p = Path()
                p.move(to: CGPoint(x: x, y: size.height))
                p.addLine(to: CGPoint(x: x + size.height, y: 0))
                p.addLine(to: CGPoint(x: x + size.height + stripe, y: 0))
                p.addLine(to: CGPoint(x: x + stripe, y: size.height))
                p.closeSubpath()
                ctx.fill(p, with: .color(Theme.base))
                x += stripe * 2
            }
        }
        .background(Theme.mustard)
    }
}

/// Segmented meter, one tick per level (used for upgrade levels and capacity).
struct TickMeter: View {
    let value: Int
    let max: Int
    var color: Color = Theme.mustard
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<Swift.max(max, 1), id: \.self) { i in
                Rectangle().fill(i < value ? color : Theme.line).frame(width: 7, height: 12)
            }
        }
        .accessibilityLabel("\(value) of \(max)")
    }
}

struct Badge: View {
    let text: String
    var color: Color = Theme.khakiDim
    var body: some View {
        Text(text).font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .overlay(Capsule().strokeBorder(color.opacity(0.6), lineWidth: 1))
    }
}

extension View {
    /// Themed background for List/Form pages.
    func themedScroll() -> some View {
        self.scrollContentBackground(.hidden).background(Theme.base)
    }
}
