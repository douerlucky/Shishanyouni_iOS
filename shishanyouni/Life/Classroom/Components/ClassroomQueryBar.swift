import SwiftUI

// MARK: - 底部浮动按钮栏

struct BottomClassroomButtonView: View
{
    @Environment(\.colorStyle) private var colorStyle
    @Binding var isLoading: Bool
    @Binding var rooms: [RoomStatus]
    @Binding var showAlert: Bool
    @Binding var alertTitle: String
    @Binding var alertMessage: String
    @Binding var errorRetryAction: (() -> Void)?

    @Binding var query: ClassroomQuery

    @State private var showPicker = false
    let classroomService: ClassroomAPI

    private var selectedWeek: Int?
    {
        CurriculumStore.shared.currentTimetable?.currentWeek(on: query.selectedDate)
    }

    private var selectedWeekday: String
    {
        let day = Weekday.number(on: query.selectedDate, calendar: Calendar.school)
        return Weekday.full[day - 1]
    }

    var body: some View
    {
        VStack(spacing: 8)
        {
            HStack(spacing: 4)
            {
                NextButton(systemImage: "chevron.left.2", size: 26)
                {
                    shiftDate(by: -7)
                }

                NextButton(systemImage: "chevron.left", size: 26)
                {
                    shiftDate(by: -1)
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

                NextButton(systemImage: "chevron.right", size: 26)
                {
                    shiftDate(by: 1)
                }

                NextButton(systemImage: "chevron.right.2", size: 26)
                {
                    shiftDate(by: 7)
                }

                Spacer(minLength: 8)

                DatePicker("", selection: $query.selectedDate, displayedComponents: .date)
                    .environment(\.timeZone, Calendar.school.timeZone)
                    .labelsHidden()
                    .tint(colorStyle.resolve(appActionBlue))
                    .frame(width: 96)
                    .scaleEffect(0.8)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 8)
            {
                TeachingBuildingSelector(title: query.displayLocation) { showPicker = true }
                    .frame(maxWidth: .infinity)

                SearchButton("搜索", action: performSearch)
            }
            .frame(maxWidth: .infinity)
        }
        .queryBottomIndicatorBar(cornerRadius: 24)
        .sheet(isPresented: $showPicker, onDismiss: {
            query.saveLocation()
            performSearch()
        }) {
            ClassroomRangePicker(query: $query)
        }
        .onChange(of: query.selectedDate) { performSearch() }
        .onAppear { performSearch() }
    }

    private func performSearch()
    {
        isLoading = true
        Task
        {
            defer { isLoading = false }
            do
            {
                rooms = try await classroomService.fetchEmptyRooms(dateStr: query.dateString, siteName: query.siteName)
                await MainActor.run
                {
                    if rooms.isEmpty
                    {
                        alertTitle = "噫！"
                        alertMessage = "没有找到数据，系统好像有问题！"
                    }
                    else
                    {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                }
            }
            catch
            {
                await MainActor.run
                {
                    alertTitle = "哎呀，出错了"
                    alertMessage = error.localizedDescription
                    errorRetryAction = { [self] in performSearch() }
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    showAlert = true
                }
            }
        }
    }

    private func shiftDate(by days: Int)
    {
        guard let date = Calendar.school.date(byAdding: .day, value: days, to: query.selectedDate)
        else { return }

        UINotificationFeedbackGenerator().notificationOccurred(.success)
        query.selectedDate = Calendar.school.startOfDay(for: date)
    }
}
