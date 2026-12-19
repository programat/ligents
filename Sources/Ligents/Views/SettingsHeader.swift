import SwiftUI

struct SettingsHeader<Actions: View>: View {
    let title: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 14, weight: .semibold)).fixedSize()
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { actions }
                VStack(alignment: .trailing, spacing: 6) { actions }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, SettingsLayout.horizontalPadding)
        .padding(.vertical, 8)
        .frame(minHeight: SettingsWindowMetrics.headerHeight)
    }
}
