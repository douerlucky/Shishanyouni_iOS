import EventKit
import SwiftUI

struct ExamCard: View
{
    @Environment(\.colorStyle) private var colorStyle
    let exam: Exam
    let start: Date?
    let grade: Grade?
    let showGrade: () -> Void
    @State private var isAddingToCalendar = false
    @State private var showCalendarAlert = false
    @State private var calendarAlertTitle = ""
    @State private var calendarAlertMessage = ""

    var body: some View
    {
        VStack(alignment: .leading, spacing: 6)
        {
            HStack(alignment: .firstTextBaseline, spacing: 8)
            {
                VStack(alignment: .leading, spacing: 4) {
                    Text(exam.kcmc)
                        .font(.title3.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    ExamMetadata(exam: exam)
                }
                Spacer(minLength: 0)
                Button {
                    Task { await addExamToCalendar() }
                } label: {
                    Label("日历", systemImage: isAddingToCalendar ? "hourglass" : "calendar.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(colorStyle.resolve(.blue))
                        .frame(minHeight: 44, alignment: .top)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .disabled(isAddingToCalendar)
            }

            ExamTimeAndPlace(exam: exam)

            if start != nil || grade != nil {
                HStack(spacing: 6) {
                    if let start { CountdownView(start: start, end: exam.endTime) }
                    if let grade {
                        Spacer(minLength: 0)
                        Button(action: showGrade) {
                            HStack(spacing: 8) {
                                HStack(spacing: 4) {
                                    Text("成绩")
                                    Text(grade.scoreText)
                                        .foregroundStyle(grade.source == .manual ? Color.accentColor : gpaColor(grade.gpa))
                                }
                                if let gpa = grade.gradePoint {
                                    HStack(spacing: 4) {
                                        Text("绩点")
                                        Text(gpa, format: .number.precision(.fractionLength(2)))
                                            .foregroundStyle(gpaColor(gpa))
                                    }
                                }
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .frame(minHeight: 32)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("跳转到对应成绩")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alert(calendarAlertTitle, isPresented: $showCalendarAlert)
        {
            Button("好的", role: .cancel) { }
        } message: {
            Text(calendarAlertMessage)
        }
    }

    @MainActor
    private func setCalendarAlert(title: String, message: String)
    {
        calendarAlertTitle = title
        calendarAlertMessage = message
        showCalendarAlert = true
    }

    @MainActor
    private func addExamToCalendar() async
    {
        isAddingToCalendar = true
        defer
        {
            isAddingToCalendar = false
        }

        do
        {
            let store = EKEventStore()
            let granted = try await store.requestFullAccessToEvents()
            guard granted
            else
            {
                setCalendarAlert(title: "无法添加", message: "需要允许访问系统日历，才可以帮你把考试安排塞进去哦。")
                return
            }

            let (startDate, endDate) = try parseExamDateRange()
            if hasExistingEvent(in: store, startDate: startDate, endDate: endDate)
            {
                setCalendarAlert(title: "已经添加过啦", message: "系统日历里已经有这场考试，不会重复添加。")
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                return
            }

            guard let calendar = store.defaultCalendarForNewEvents
            else
            {
                setCalendarAlert(title: "添加失败", message: "没有找到可以写入的默认日历。")
                return
            }

            let event = EKEvent(eventStore: store)
            event.title = exam.kcmc
            event.startDate = startDate
            event.endDate = endDate
            event.calendar = calendar
            event.location = exam.location?.trimmingCharacters(in: .whitespacesAndNewlines)
            event.notes = "考试类型：\(exam.ksmc)"
            event.alarms = [EKAlarm(relativeOffset: -24 * 60 * 60)]

            try store.save(event, span: .thisEvent, commit: true)
            setCalendarAlert(title: "添加成功", message: "已添加到系统日历，并设置为考前 1 天提醒。")
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        catch
        {
            setCalendarAlert(title: "添加失败", message: error.localizedDescription)
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    private func parseExamDateRange() throws -> (Date, Date)
    {
        guard exam.dateText != nil else { throw CalendarAddError.invalidExamDate }
        guard let start, let end = exam.endTime, end > start
        else { throw CalendarAddError.invalidExamTime }
        return (start, end)
    }

    private func hasExistingEvent(in store: EKEventStore, startDate: Date, endDate: Date) -> Bool
    {
        let predicate = store.predicateForEvents(
            withStart: startDate.addingTimeInterval(-60),
            end: endDate.addingTimeInterval(60),
            calendars: nil
        )

        return store.events(matching: predicate).contains
        { event in
            event.title == exam.kcmc
                && abs(event.startDate.timeIntervalSince(startDate)) < 60
                && abs(event.endDate.timeIntervalSince(endDate)) < 60
        }
    }
}

private struct ExamMetadata: View
{
    @Environment(\.colorStyle) private var colorStyle
    let exam: Exam

    var body: some View
    {
        HStack(spacing: 8) {
            Text(exam.type)
                .foregroundStyle(colorStyle.resolve(.blue))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(colorStyle.resolve(.blue).opacity(0.1), in: .rect(cornerRadius: 4))
            if let credits = exam.xf, !credits.isEmpty {
                Text("\(credits) 学分").foregroundStyle(.secondary)
            }
            if exam.isPinned {
                Image(systemName: "pin.fill").foregroundStyle(.tint).accessibilityLabel("已置顶")
            }
        }
        .font(.caption)
    }
}

/// 导入结果与长图共用静态考试卡片。
struct ExamSummaryCard: View
{
    let exam: Exam

    var body: some View
    {
        VStack(alignment: .leading, spacing: 8) {
            Text(exam.kcmc).font(.headline)
            ExamMetadata(exam: exam)
            ExamTimeAndPlace(exam: exam)
        }
        .academicCard()
    }
}

/// 屏幕与长图共用考试时间、考场和座位。
struct ExamTimeAndPlace: View
{
    @Environment(\.colorStyle) private var colorStyle
    let exam: Exam

    var body: some View
    {
        VStack(alignment: .leading, spacing: 5)
        {
            Label {
                Text("\(exam.examDate)  \(exam.examTime)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.85)
            } icon: {
                Image(systemName: "calendar")
                    .foregroundStyle(colorStyle.resolve(.orange))
            }

            HStack(spacing: 15)
            {
                HStack
                {
                    Image(systemName: "mappin.and.ellipse")
                        .foregroundColor(colorStyle.resolve(.red))
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 16)
                    Text(exam.cdmc ?? "未指定场地")
                        .font(.subheadline.weight(.semibold))
                }

                HStack
                {
                    Image(systemName: "number.square")
                        .foregroundColor(colorStyle.resolve(.green))
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 18)
                    Text(exam.seatDisplayText)
                        .font(.subheadline.weight(.semibold))
                }
            }
        }
        .foregroundStyle(.secondary)
    }
}

/// 只有倒计时需要刷新。距离开考超过一小时按分钟更新，考试结束后停止。
private struct CountdownView: View
{
    let start: Date
    let end: Date?
    @State private var now = Date()

    private var badge: (text: String, icon: String, color: Color)
    {
        let seconds = Int(ceil(start.timeIntervalSince(now)))
        guard seconds > 0 else {
            guard let end else { return ("考试已开始", "clock", .secondary) }
            if now < end { return ("考试进行中", "clock.fill", .orange) }
            return ("考试已结束", "checkmark.circle.fill", .secondary)
        }

        let minutes = seconds / 60
        let hours = minutes / 60
        let days = hours / 24
        if days >= 3 { return ("还有\(days)天", "clock", .blue) }
        if days > 0 { return ("\(days)天\(hours % 24)时后", "hourglass", .blue) }
        if hours > 0 { return ("\(hours)时\(minutes % 60)分后", "hourglass", .orange) }
        let text = minutes == 0 ? "\(seconds)秒后" : "\(minutes)分\(seconds % 60)秒后"
        return (text, "timer", minutes < 30 ? .red : .orange)
    }

    var body: some View
    {
        let badge = self.badge
        Label(badge.text, systemImage: badge.icon)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(badge.color)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(badge.color.opacity(0.1), in: .rect(cornerRadius: 8))
            .padding(.top, 2)
            .task(id: start)
            {
                now = Date()
                while now < (end ?? start)
                {
                    let remaining = start.timeIntervalSince(now)
                    let delay = remaining > 3600 ? 60.0 : 1.0
                    let next = remaining > 0 ? min(delay, remaining) : (end ?? start).timeIntervalSince(now)
                    do { try await Task.sleep(for: .seconds(next)) }
                    catch { return }
                    now = Date()
                }
            }
    }
}

private enum CalendarAddError: LocalizedError
{
    case invalidExamDate
    case invalidExamTime

    var errorDescription: String?
    {
        switch self
        {
        case .invalidExamDate:
            return "考试日期格式看起来不太对，暂时没法添加到日历。"
        case .invalidExamTime:
            return "考试时间格式看起来不太对，暂时没法添加到日历。"
        }
    }
}
