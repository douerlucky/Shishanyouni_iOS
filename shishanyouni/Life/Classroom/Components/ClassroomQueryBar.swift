import SwiftUI

// MARK: - 底部浮动按钮栏

struct BottomClassroomButtonView: View
{
    @Environment(\.colorStyle) private var colorStyle
    @ObservedObject var viewModel: ClassroomViewModel

    @State private var showPicker = false

    private var selectedWeek: Int?
    {
        CurriculumStore.shared.currentTimetable?.currentWeek(on: viewModel.query.selectedDate)
    }

    private var selectedWeekday: String
    {
        let day = Weekday.number(on: viewModel.query.selectedDate, calendar: Calendar.school)
        return Weekday.full[day - 1]
    }

    var body: some View
    {
        VStack(spacing: 8)
        {
            HStack(spacing: 4)
            {
                // CQ-7：四个图标按钮补 VoiceOver 文案，尺寸从 26pt 撑到 44pt 命中区。
                NextButton(systemImage: "chevron.left.2", size: 44, label: "上一周")
                {
                    viewModel.shiftDate(by: -7)
                }

                NextButton(systemImage: "chevron.left", size: 44, label: "前一天")
                {
                    viewModel.shiftDate(by: -1)
                }

                VStack(spacing: 1)
                {
                    if let selectedWeek
                    {
                        Text("第 \(selectedWeek) 周")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(colorStyle.resolve(appActionBlue))
                    }
                    Text(selectedWeekday)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(minWidth: 70)

                NextButton(systemImage: "chevron.right", size: 44, label: "后一天")
                {
                    viewModel.shiftDate(by: 1)
                }

                NextButton(systemImage: "chevron.right.2", size: 44, label: "下一周")
                {
                    viewModel.shiftDate(by: 7)
                }

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 8)
            {
                TeachingBuildingSelector(title: viewModel.query.displayLocation) { showPicker = true }
                    .frame(maxWidth: .infinity)

                DatePicker("", selection: $viewModel.query.selectedDate, displayedComponents: .date)
                    .environment(\.timeZone, Calendar.school.timeZone)
                    .labelsHidden()
                    .tint(colorStyle.resolve(appActionBlue))
                    .frame(width: 96)
                    .scaleEffect(0.8)
                    .accessibilityLabel("选择查询日期")

                SearchButton("搜索", action: { viewModel.search() })
            }
            .frame(maxWidth: .infinity)
        }
        .queryBottomIndicatorBar(cornerRadius: 24)
        .sheet(isPresented: $showPicker, onDismiss: {
            viewModel.saveLocation()
            viewModel.search()
        }) {
            ClassroomRangePicker(query: $viewModel.query)
        }
    }
}