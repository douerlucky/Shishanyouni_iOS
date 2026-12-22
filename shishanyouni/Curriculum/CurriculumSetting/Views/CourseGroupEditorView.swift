import SwiftUI

struct CourseGroupEditorView: View
{
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var iapStore: IAPStore
    @EnvironmentObject private var store: CurriculumStore
    let context: CourseEditorContext
    let onSemesterChange: (CurriculumSemester) -> Void

    @State private var semester: CurriculumSemester
    @State private var saveError: String?
    @State private var confirmMove = false
    @State private var courseName = ""
    @State private var courseShortName = ""
    @State private var location = ""
    @State private var teacherName = ""
    @State private var assessmentMethod = ""
    @State private var courseType: CurriculumCourseType = .regular
    @State private var selectedColor: Color = .blue
    @State private var hasCustomColor = false
    @State private var timeSlots: [CourseTimeSlotDraft] = []
    @State private var weekPickerSlotID: UUID?
    @State private var pendingDeleteSlotID: UUID?
    @State private var showSubscription = false
    @AppStorage(PreferenceKey.showCampusPassFeatures) private var showCampusPassFeatures = true
    @AppStorage(PreferenceKey.showNoonPeriod) private var showNoonPeriod = false
    @AppStorage(PreferenceKey.showEveningPeriod) private var showEveningPeriod = false

    /// 与课表网格共用同一顺序：1–4 节后显示中午，5–8 节后显示晚上。
    private let periods = CurriculumClassSchedule.displayOrder

    private var existingGroup: CourseGroup? { context.group }
    private var semesterWeeks: ClosedRange<Int> { store.weeks(for: semester) }

    private var selectablePeriods: [Int]
    {
        periods.filter
        {
            switch $0
            {
            case CurriculumClassSchedule.noonPeriod: return showNoonPeriod && iapStore.hasActiveSubscription
            case CurriculumClassSchedule.eveningPeriod: return showEveningPeriod && iapStore.hasActiveSubscription
            default: return true
            }
        }
    }

    init(context: CourseEditorContext, onSemesterChange: @escaping (CurriculumSemester) -> Void)
    {
        self.context = context
        self.onSemesterChange = onSemesterChange
        _semester = State(initialValue: context.semester)

        if let group = context.group
        {
            _courseType = State(initialValue: group.courseType)
            _courseName = State(initialValue: group.name)
            _courseShortName = State(initialValue: group.courses.first?.shortName ?? "")
            _location = State(initialValue: group.room ?? "")
            _teacherName = State(initialValue: group.teacher ?? "")
            _assessmentMethod = State(initialValue: group.assessmentMethod ?? "")
            _timeSlots = State(initialValue: group.courses.map(CourseTimeSlotDraft.init))

            if let hex = group.courses.first?.customColorHex,
               let color = Color(hex: hex)
            {
                _selectedColor = State(initialValue: color)
                _hasCustomColor = State(initialValue: true)
            }
        }
    }

    var body: some View
    {
        NavigationStack
        {
            Form
            {
                Section("课程信息")
                {
                    TextField("课程名称", text: $courseName)

                    if existingGroup?.isManual == false {
                        LabeledContent("所属学期") {
                            Label(semester.title, systemImage: "lock.fill")
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("学校导入的课程，所属学期已锁定，\(semester.title)")
                        }
                    } else {
                        Picker("所属学期", selection: $semester) {
                            ForEach(store.availableSemesters) { item in
                                Text(item.title).tag(item)
                            }
                        }
                        .pickerStyle(.menu)
                    }

                    Picker("课程类型", selection: $courseType)
                    {
                        ForEach(CurriculumCourseType.allCases) { type in Text(type.title).tag(type) }
                    }

                    if showCampusPassFeatures
                    {
                        abbreviationEditor
                    }

                    TextField("教室（可选）", text: $location)
                    TextField("教师（可选）", text: $teacherName)

                    Picker("课程考查形式", selection: $assessmentMethod)
                    {
                        Text("未指定").tag("")
                        Text("考查").tag("考查")
                        Text("考试").tag("考试")
                    }

                    HStack
                    {
                        Text("课程颜色")
                        Spacer()

                        if hasCustomColor
                        {
                            Button("重置") { hasCustomColor = false }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        ColorPicker(
                            "课程颜色",
                            selection: $selectedColor,
                            supportsOpacity: false
                        )
                        .labelsHidden()
                        .onChange(of: selectedColor)
                        {
                            hasCustomColor = true
                        }
                    }
                }

                Section(courseType == .regular ? "上课时间段" : "课程周次")
                {
                    ForEach($timeSlots)
                    { $slot in
                        timeSlotEditor(slot: $slot)
                    }

                    Button
                    {
                        addTimeSlot()
                    }
                    label:
                    {
                        Label(courseType == .regular ? "添加时间段" : "添加周次安排", systemImage: "plus.circle.fill")
                    }
                }
            }
            .navigationTitle(existingGroup == nil ? "手动添加课程" : "编辑课程")
            .onChange(of: semester, initial: true) { old, _ in
                guard existingGroup == nil else { return }
                if timeSlots.isEmpty {
                    timeSlots = [CourseTimeSlotDraft(
                        weekday: context.day, startPeriod: context.period,
                        endPeriod: CurriculumClassSchedule.defaultEndPeriod(for: context.period),
                        weeks: Set(semesterWeeks)
                    )]
                } else {
                    // 只让新建时默认的整学期周次跟随学期变更，保留手选周次。
                    let previous = Set(store.weeks(for: old))
                    for index in timeSlots.indices where timeSlots[index].weeks == previous {
                        timeSlots[index].weeks = Set(semesterWeeks)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar
            {
                ToolbarItem(placement: .cancellationAction)
                {
                    Button("取消") { dismiss() }
                }

                ToolbarItem(placement: .confirmationAction)
                {
                    Button(existingGroup == nil ? "添加" : "保存") {
                        if existingGroup != nil && semester != context.semester { confirmMove = true }
                        else { saveCourseGroup() }
                    }
                    .disabled(!isFormValid)
                }
            }
            .confirmationDialog("确认更改所属学期", isPresented: $confirmMove, titleVisibility: .visible) {
                Button("移至\(semester.title)") { saveCourseGroup() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将「\(courseName)」的全部时段和上课提醒从\(context.semester.title)移至所选学期。")
            }
            .alert("无法保存课程", isPresented: Binding(
                get: { saveError != nil }, set: { if !$0 { saveError = nil } }
            )) { Button("好的", role: .cancel) {} } message: { Text(saveError ?? "") }
            .sheet(isPresented: weekPickerIsPresented)
            {
                if let slotID = weekPickerSlotID
                {
                    CourseWeekPickerSheet(selectedWeeks: weeksBinding(for: slotID), semesterWeeks: semesterWeeks)
                }
            }
            .alert("删除时间段", isPresented: deleteSlotAlertIsPresented)
            {
                Button("取消", role: .cancel)
                {
                    pendingDeleteSlotID = nil
                }

                Button(deleteConfirmationTitle, role: .destructive)
                {
                    deleteSelectedTimeSlot()
                }
            }
            message:
            {
                Text(deleteConfirmationMessage)
            }
            .sheet(isPresented: $showSubscription)
            {
                SubscriptionView()
            }
        }
    }

    /// 未开通时仍显示一个可点击的入口，避免把付费功能伪装成不可用的普通输入框。
    @ViewBuilder
    private var abbreviationEditor: some View
    {
        if iapStore.hasActiveSubscription
        {
            TextField("课程简称（可选）", text: $courseShortName)

            Text("填写后，课表、提醒和小组件将优先显示简称；留空则显示完整课程名。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        else
        {
            Button
            {
                showSubscription = true
            }
            label:
            {
                HStack
                {
                    Label("课程简称", systemImage: "lock.fill")
                    Spacer()
                    Text("校园通行证")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
            }
            .foregroundStyle(.primary)
        }
    }

    @ViewBuilder
    private func timeSlotEditor(slot: Binding<CourseTimeSlotDraft>) -> some View
    {
        let number = (timeSlots.firstIndex { $0.id == slot.wrappedValue.id } ?? 0) + 1

        VStack(alignment: .leading, spacing: 16)
        {
            HStack
            {
                Label(courseType == .regular ? "时间段 \(number)" : "周次安排 \(number)",
                      systemImage: courseType == .regular ? "clock.fill" : "calendar")
                    .font(.headline)

                Spacer()

                // 新建课程至少保留一个时间段；已有课程的最后一段则会升级为“删除整门课程”。
                if timeSlots.count > 1 || existingGroup != nil
                {
                    Button(role: .destructive)
                    {
                        pendingDeleteSlotID = slot.wrappedValue.id
                    }
                    label:
                    {
                        Image(systemName: "trash")
                    }
                    .nativeGlassButtonStyle()
                    .tint(.red)
                    .controlSize(.small)
                }
            }

            if courseType == .regular
            {
                HStack(spacing: 10)
                {
                    timePicker("星期", selection: slot.weekday, options: Array(1 ... 7)) { Weekday.title(for: $0) ?? "—" }
                    timePicker("开始节次", selection: Binding(
                        get: { slot.wrappedValue.startPeriod },
                        set: { updateStartPeriod($0, for: slot) }
                    ), options: periods)
                    timePicker("结束节次", selection: slot.endPeriod,
                               options: CurriculumClassSchedule.validEndPeriods(for: slot.wrappedValue.startPeriod))
                }
            }

            Button
            {
                weekPickerSlotID = slot.wrappedValue.id
            }
            label:
            {
                HStack(spacing: 12)
                {
                    VStack(alignment: .leading, spacing: 3)
                    {
                        Text(courseType == .regular ? "上课周次" : "课程周次")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(slot.wrappedValue.weeksText)
                            .font(.body.weight(.medium))
                            .lineLimit(1)
                            .foregroundStyle(.primary)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 40)
                .contentShape(Rectangle())
            }
            .nativeGlassButtonStyle(shape: .roundedRectangle(radius: 12), fillsWidth: true)

            if courseType == .regular && !CurriculumClassSchedule.isValidCourseRange(
                start: slot.wrappedValue.startPeriod,
                end: slot.wrappedValue.endPeriod
            )
            {
                Text("中午和晚上时段只能单独选择")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(.vertical, 4)
    }

    private func timePicker(
        _ title: String, selection: Binding<Int>, options: [Int],
        name: @escaping (Int) -> String = CurriculumClassSchedule.displayName(for:)
    ) -> some View
    {
        VStack(spacing: 3)
        {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Picker(title, selection: selection)
            {
                ForEach(options, id: \.self) { value in Text(name(value)).tag(value) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
        }
        .frame(maxWidth: .infinity)
    }

    /// 开始节次变更时，保证结束节次仍处于允许范围。
    private func updateStartPeriod(
        _ period: Int,
        for slot: Binding<CourseTimeSlotDraft>
    )
    {
        slot.wrappedValue.startPeriod = period

        let validEnds = CurriculumClassSchedule.validEndPeriods(for: period)
        if !validEnds.contains(slot.wrappedValue.endPeriod)
        {
            slot.wrappedValue.endPeriod = CurriculumClassSchedule.defaultEndPeriod(for: period)
        }
    }

    private var isFormValid: Bool
    {
        !courseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !timeSlots.isEmpty
            && timeSlots.allSatisfy
            {
                (courseType == .other || CurriculumClassSchedule.isValidCourseRange(
                    start: $0.startPeriod,
                    end: $0.endPeriod
                )) && !$0.weeks.isEmpty
            }
    }

    private var weekPickerIsPresented: Binding<Bool>
    {
        Binding(
            get: { weekPickerSlotID != nil },
            set: { isPresented in
                if !isPresented
                {
                    weekPickerSlotID = nil
                }
            }
        )
    }

    private var deleteSlotAlertIsPresented: Binding<Bool>
    {
        Binding(
            get: { pendingDeleteSlotID != nil },
            set: { isPresented in
                if !isPresented
                {
                    pendingDeleteSlotID = nil
                }
            }
        )
    }

    private var deleteConfirmationTitle: String
    {
        timeSlots.count == 1 && existingGroup != nil ? "删除整门课程" : "删除"
    }

    private var deleteConfirmationMessage: String
    {
        if timeSlots.count == 1
        {
            return existingGroup == nil
                ? "新课程至少需要保留一个时间段。"
                : "这是最后一个时间段，删除后将删除整门课程和该课程的提醒。"
        }

        return "将删除这个时间段；其他时间段和提醒不受影响。"
    }

    private func weeksBinding(for slotID: UUID) -> Binding<Set<Int>>
    {
        Binding(
            get:
            {
                timeSlots.first(where: { $0.id == slotID })?.weeks ?? []
            },
            set:
            {
                guard let index = timeSlots.firstIndex(where: { $0.id == slotID })
                else { return }
                timeSlots[index].weeks = $0
            }
        )
    }

    private func addTimeSlot()
    {
        let reference = timeSlots.last
        let start = reference.flatMap
        { previous in selectablePeriods.first { $0 > previous.endPeriod } }
            ?? selectablePeriods.first
            ?? 1

        timeSlots.append(
            CourseTimeSlotDraft(
                weekday: reference?.weekday ?? 1,
                startPeriod: start,
                endPeriod: CurriculumClassSchedule.defaultEndPeriod(for: start),
                weeks: reference?.weeks ?? Set(semesterWeeks)
            )
        )
    }

    private func deleteSelectedTimeSlot()
    {
        guard let slotID = pendingDeleteSlotID else { return }
        pendingDeleteSlotID = nil

        // 新建模式不能留下一个空的课程表单；用户可直接取消返回。
        guard timeSlots.count > 1 else
        {
            if existingGroup != nil
            {
                persist([], in: context.semester)
            }
            return
        }

        timeSlots.removeAll { $0.id == slotID }
    }

    private func saveCourseGroup()
    {
        let name = courseName.trimmingCharacters(in: .whitespacesAndNewlines)
        // 未开通时不允许新增或修改简称，但保留用户此前已保存的数据。
        let shortName = iapStore.hasActiveSubscription
            ? normalizedOptionalText(courseShortName)
            : existingGroup?.courses.first?.shortName
        let room = normalizedOptionalText(location)
        let teacher = normalizedOptionalText(teacherName)
        let customColorHex = hasCustomColor ? selectedColor.toHex() : nil
        let colorRandom = existingGroup?.representative.colorRandom ?? CoursePalette.randomIndex()
        let updatedCourses = timeSlots.map
        { slot in
            let weeks = slot.weeks.sorted()
            let source = slot.source

            return Course(
                id: source?.id ?? "manual_\(UUID().uuidString)",
                name: name,
                shortName: shortName,
                day: courseType == .regular ? slot.weekday : 0,
                start: courseType == .regular ? slot.startPeriod : 0,
                step: courseType == .regular ? slot.endPeriod - slot.startPeriod + 1 : 0,
                room: room,
                teacher: teacher,
                weekList: weeks,
                weeks: weeks.map(String.init).joined(separator: ",") + "周",
                term: source?.term,
                colorRandom: colorRandom,
                customColorHex: customColorHex,
                isManual: source?.isManual ?? existingGroup?.isManual ?? true,
                // 考查形式属于整门课程，所有时间段保持一致。
                assessmentMethod: normalizedOptionalText(assessmentMethod),
                priority: source?.priority,
                courseType: courseType
            )
        }

        persist(updatedCourses, in: semester)
    }

    private func persist(_ courses: [Course], in destination: CurriculumSemester)
    {
        do {
            try store.saveCourseGroup(courses, replacing: existingGroup, from: context.semester, to: destination)
            if destination != context.semester { onSemesterChange(destination) }
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func normalizedOptionalText(_ text: String) -> String?
    {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
