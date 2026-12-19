import SwiftUI

enum LigentsMotion {
    static let hover = Animation.easeOut(duration: 0.1)
    static let press = Animation.easeOut(duration: 0.075)
    static let reveal = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.18)
}

// Animate only the feedback surface. Live account information never inherits
// a hover animation, and moving across the list doesn't update sibling rows.
struct FeedbackButtonStyle: ButtonStyle {
    enum Surface { case icon, row, disclosure, day }
    let surface: Surface

    func makeBody(configuration: Configuration) -> some View {
        FeedbackLabel(label: configuration.label, pressed: configuration.isPressed, surface: surface)
    }

    private struct FeedbackLabel: View {
        let label: ButtonStyleConfiguration.Label
        let pressed: Bool
        let surface: Surface
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduced
        @Environment(\.colorSchemeContrast) private var contrast
        @State private var hovered = false

        var body: some View {
            let icon = surface == .icon
            let inset: CGFloat = surface == .disclosure ? 6 : 0
            let radius: CGFloat = surface == .row ? 8 : 6
            let fill = pressed ? 0.14 : hovered && enabled ? 0.075 : 0
            label
                .frame(width: icon ? 26 : nil, height: icon ? 26 : nil)
                .padding(inset)
                .contentShape(Rectangle())
                .background {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Color.primary.opacity(contrast == .increased ? fill * 1.6 : fill))
                        .animation(reduced || pressed ? nil : LigentsMotion.hover, value: fill)
                }
                .scaleEffect(pressed && icon && !reduced ? 0.94 : 1)
                .animation(reduced ? nil : LigentsMotion.press, value: pressed)
                .onHover { hovered = $0 }
                .onDisappear { hovered = false }
                .opacity(enabled ? 1 : 0.5)
                .padding(-inset)
        }
    }
}

struct DisclosureChevron: View {
    let expanded: Bool

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .rotationEffect(.degrees(expanded ? 90 : 0))
            .frame(width: 14, height: 16)
            .accessibilityHidden(true)
    }
}

extension View {
    func disclosureFeedback(_ expanded: Bool) -> some View {
        buttonStyle(FeedbackButtonStyle(surface: .disclosure))
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
    }
}
