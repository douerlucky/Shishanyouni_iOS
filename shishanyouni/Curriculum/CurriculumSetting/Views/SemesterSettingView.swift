import SwiftUI

/// 课表当前学期设置。与全局偏好、学业筛选隔离，只影响课表及其联动。
struct SemesterSettingView: View
{
    @EnvironmentObject private var userinfo: userInfo
    @EnvironmentObject private var curriculum: CurriculumStore
    @State private var pendingArchiveSemester: CurriculumSemester?

    private var automaticSemester: CurriculumSemester
    {
        CurriculumSemester.inferred(on: Date())
    }

    private var enrollmentYear: Int?
    {
        guard userinfo.username.count >= 4,
              let year = Int(userinfo.username.prefix(4)),
              (2000 ... 2100).contains(year)
        else { return nil }
        return year
    }

    private var availableSemesters: [CurriculumSemester]
    {
        var result = Set(CurriculumSemester.nearbyCandidates(around: curriculum.currentYear))
        result.formUnion(curriculum.semesters.map(\.semester))
        result.insert(curriculum.currentSemester)
        return result.sorted(by: >)
    }

    var body: some View
    {
        List
        {
            Section
            {
                selectionRow(
                    title: "跟随日期自动",
                    subtitle: "当前识别为 \(automaticSemester.title)",
                    isSelected: curriculum.isUsingAutomaticSemester
                )
                {
                    curriculum.useAutomaticSemester()
                }
            }
            header:
            {
                Text("当前学期")
            }
            footer:
            {
                Text("只影响课表、首页课程、课程提醒和 Widget，不改变学业页筛选。切换后立即刷新。")
            }

            if let pending = curriculum.pendingLegacyTimetable
            {
                Section
                {
                    Text("检测到 \(pending.courseCount) 门旧版课程无法确定所属学期。请选择归档到的学期。")
                    Menu
                    {
                        ForEach(availableSemesters)
                        { semester in
                            Button(semester.title)
                            {
                                pendingArchiveSemester = semester
                            }
                        }
                    }
                    label:
                    {
                        Label("选择学期并归档", systemImage: "tray.and.arrow.down")
                    }
                    if let startDate = pending.startDate
                    {
                        Text("旧版开学日期：\(startDate.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                header:
                {
                    Text("旧课表待确认")
                }
                footer:
                {
                    Text("确认前旧课表仍保留在本地，不会被覆盖。")
                }
            }

            Section("选择学期")
            {
                ForEach(availableSemesters)
                { semester in
                    selectionRow(
                        title: semester.title,
                        subtitle: subtitle(for: semester),
                        isSelected: !curriculum.isUsingAutomaticSemester
                            && curriculum.currentSemester == semester
                    )
                    {
                        curriculum.setCurrentSemester(semester)
                    }
                }
            }
        }
        .navigationTitle("当前学期")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "确认归档学期",
            isPresented: Binding(
                get: { pendingArchiveSemester != nil },
                set: { if !$0 { pendingArchiveSemester = nil } }
            ),
            titleVisibility: .visible
        )
        {
            if let semester = pendingArchiveSemester
            {
                Button("归档到 \(semester.title)")
                {
                    curriculum.confirmPendingLegacyTimetable(in: semester)
                    pendingArchiveSemester = nil
                }
            }
            Button("取消", role: .cancel) { pendingArchiveSemester = nil }
        }
        message:
        {
            Text("确认后旧课表将归档到所选学期。")
        }
        .safeAreaInset(edge: .bottom)
        {
            Text("当前生效：\(curriculum.currentSemester.title)")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(.bar)
        }
    }

    private func subtitle(for semester: CurriculumSemester) -> String
    {
        guard let timetable = curriculum.timetable(for: semester)
        else { return "暂无课表" }

        let dateText = timetable.startDate == nil ? "未设置开学日期" : "已设置开学日期"
        return "\(timetable.courses.count) 门课程 · \(dateText)"
    }

    private func selectionRow(
        title: String,
        subtitle: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View
    {
        Button(action: action)
        {
            HStack(alignment: .center, spacing: 12)
            {
                VStack(alignment: .leading, spacing: 4)
                {
                    Text(title)
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                if isSelected
                {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#Preview
{
    NavigationStack
    {
        SemesterSettingView()
    }
    .environmentObject(userInfo())
    .environmentObject(CurriculumStore.shared)
}
