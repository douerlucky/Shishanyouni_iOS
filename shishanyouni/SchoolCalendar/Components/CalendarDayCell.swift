import SwiftUI

struct DayCell: View {
    @Environment(\.colorStyle) private var colorStyle
    let dayInfo: DayInfo
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 1) {
            ZStack {
                if isSelected {
                    Circle()
                        .fill(colorStyle.resolve(.blue))
                        .componentBackgroundOpacity()
                        .frame(width: 30, height: 30)
                } else if dayInfo.isToday {
                    Circle()
                        .stroke(colorStyle.resolve(.blue), lineWidth: 1.5)
                        .frame(width: 30, height: 30)
                }

                Text("\(dayInfo.day)")
                    .font(.system(size: 14, weight: dayInfo.isToday ? .semibold : .regular))
                    .foregroundColor(isSelected
                        ? .white
                        : (dayInfo.isCurrentMonth ? (dayInfo.isToday ? colorStyle.resolve(.blue) : .primary) : .secondary.opacity(0.4)))
                    .appTextOpacity()
            }

            HStack(spacing: 3) {
                if dayInfo.hasSchoolEvent {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 5, height: 5)
                }
                if dayInfo.hasPersonalEvent {
                    Circle()
                        .fill(Color.purple)
                        .frame(width: 5, height: 5)
                }
            }
            .frame(height: 8)
        }
        .frame(height: 44)
        .contentShape(Rectangle())
    }
}
