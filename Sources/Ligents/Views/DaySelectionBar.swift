import SwiftUI

struct DaySelectionBar: View {
    let selectedWeekdays: Set<Int>
    let onToggle: (Int) -> Void

    private let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]
    private let pillWidth: CGFloat = 38

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                weekdayButtons
            }
            .fixedSize(horizontal: true, vertical: false)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: pillWidth, maximum: pillWidth), spacing: 6, alignment: .leading)],
                alignment: .leading,
                spacing: 6
            ) {
                weekdayButtons
            }
        }
    }

    @ViewBuilder
    private var weekdayButtons: some View {
        ForEach(weekdayOrder, id: \.self) { weekday in
            let selected = selectedWeekdays.contains(weekday)
            Button { onToggle(weekday) } label: {
                Text(shortWeekday(weekday))
                    .font(.callout.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                    .frame(width: pillWidth, height: 28)
                    .background(selected ? Color.accentColor.opacity(0.14) : .primary.opacity(0.045),
                                in: .rect(cornerRadius: 6))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(selected ? Color.accentColor.opacity(0.4) : .clear)
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(FeedbackButtonStyle(surface: .day))
            .accessibilityLabel(Calendar.autoupdatingCurrent.standaloneWeekdaySymbols[weekday - 1])
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    private func shortWeekday(_ weekday: Int) -> String {
        let symbols = Calendar.autoupdatingCurrent.shortStandaloneWeekdaySymbols
        let index = max(0, min(symbols.count - 1, weekday - 1))
        return String(symbols[index].prefix(2))
    }
}
