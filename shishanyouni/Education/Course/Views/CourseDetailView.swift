import SwiftUI

struct CourseDetailView: View
{
    let course: CourseInfo
    @EnvironmentObject var user: User
    @EnvironmentObject private var curriculumStore: CurriculumStore
    @State private var groupedClasses: [String: [CourseClassInfo]] = [:]
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var fetchRequestID = UUID()
    @State private var pendingAddition: PendingAddition?
    @State private var showAddAlert = false
    @State private var addAlertMessage = ""
    @State private var showMFASheet = false
    @State private var mfaMaskedPhone = ""
    @State private var mfaCode = ""
    @State private var mfaContinuation: CheckedContinuation<String?, Never>?
    @State private var mfaSendCodeAction: (() async -> String?)?

    private let scheduleQuery = SchoolAcademicAPI()

    var body: some View
    {
        ZStack
        {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()

            if isLoading
            {
                VStack
                {
                    ProgressView()
                    Text("正在拉取教学班信息...").font(.caption).foregroundColor(.secondary).padding(.top, 8)
                }
            }
            else if let errorMessage
            {
                VStack(spacing: 16)
                {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 50))
                        .foregroundColor(.orange)
                    VStack(spacing: 6)
                    {
                        Text("课程详情加载失败")
                            .font(.headline)
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                    Button("重试") { Task { await fetchData() } }
                        .nativeGlassButtonStyle(prominent: true)
                }
            }
            else if groupedClasses.isEmpty
            {
                VStack(spacing: 20)
                {
                    Image(systemName: "info.circle")
                        .font(.system(size: 50))
                        .foregroundColor(.secondary)
                    VStack(spacing: 8)
                    {
                        Text("无班级详情")
                            .font(.headline)
                        Text("该课程在该学期可能暂无安排")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    Button("重新加载") { Task { await fetchData() } }
                        .nativeGlassButtonStyle(prominent: true)
                }
            }
            else
            {
                ScrollView
                {
                    VStack(spacing: 16)
                    {
                        // 顶部课程简报
                        VStack(alignment: .leading, spacing: 8)
                        {
                            Text(course.kcmc)
                                .font(.title2.bold())
                                .textSelection(.enabled)
                            HStack
                            {
                                if course.querySource == .cas, let displayCode = course.displayCode
                                {
                                    Text(displayCode)
                                        .monospaced()
                                        .foregroundColor(.secondary)
                                        .textSelection(.enabled)
                                }
                                Text(course.kkbmmc ?? course.teacherName ?? "未知单位")
                                    .foregroundColor(.secondary)
                            }
                            .font(.subheadline)
                            if course.querySource == .shishanyouni
                            {
                                if let className = course.className, !className.isEmpty
                                {
                                    Text(className)
                                        .font(.footnote)
                                        .foregroundColor(.secondary)
                                        .lineLimit(2)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .background(Color(uiColor: .secondarySystemGroupedBackground))
                        .cornerRadius(12)
                        .padding(.horizontal)

                        // 教学班列表 (按 jxb_id 分组)
                        ForEach(groupedClasses.keys.sorted(), id: \.self)
                        { jxbId in
                            if let classInfos = groupedClasses[jxbId], let first = classInfos.first
                            {
                                ClassGroupCard(
                                    jxbmc: first.jxbmc,
                                    infos: classInfos,
                                    showHeader: course.querySource == .cas,
                                    targetSemesterTitle: CourseScheduleAdder.targetSemester(for: course)?.title,
                                    onAddToSchedule: { infos in
                                        addToSchedule(infos)
                                    }
                                )
                                    .padding(.horizontal)
                            }
                        }

                        Spacer(minLength: 30)
                    }
                    .padding(.vertical)
                }
            }
        }
        .navigationTitle("课程详情")
        .navigationBarTitleDisplayMode(.automatic)
        .task { await fetchData() }
        .alert("添加到课表", isPresented: $showAddAlert)
        {
            Button("好的", role: .cancel) {}
        } message: {
            Text(addAlertMessage)
        }
        .confirmationDialog(
            "该课程属于其他学期",
            isPresented: Binding(
                get: { pendingAddition != nil },
                set: { if !$0 { pendingAddition = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingAddition
        ) { pending in
            if curriculumStore.availableSemesters.contains(pending.semester)
            {
                Button("添加到\(pending.semester.title)") { performAdd(pending, switchSemester: false) }
                Button("添加并切换到该学期") { performAdd(pending, switchSemester: true) }
            }
            else
            {
                Button("添加到\(pending.semester.title)") { performAdd(pending, switchSemester: false) }
            }
            Button("取消", role: .cancel) { pendingAddition = nil }
        } message: { pending in
            Text("该教学班属于「\(pending.semester.title)」，将写入该学期课表（当前课表学期是「\(curriculumStore.currentSemester.title)」）。")
        }
        .sheet(isPresented: $showMFASheet)
        {
            MFACodeInputSheet(
                maskedPhone: mfaMaskedPhone,
                code: $mfaCode,
                onSendCode: $mfaSendCodeAction,
                onCancel: { resolveMFACode(nil) },
                onConfirm: { resolveMFACode(mfaCode.trimmingCharacters(in: .whitespacesAndNewlines)) }
            )
        }
    }

    @MainActor
    private func fetchData() async
    {
        let requestID = UUID()
        fetchRequestID = requestID
        errorMessage = nil
        isLoading = true

        do
        {
            let results: [CourseClassInfo]
            switch course.querySource
            {
            case .cas:
                try CourseCASQuery.validate(account: user.account)
                let username = user.account.school_id
                let password = user.account.encryptedPasswordSchool
                results = try await CourseCASQuery.run(
                    api: scheduleQuery,
                    username: username,
                    password: password,
                    mfaCodeProvider: { phone in
                        await requestMFACode(maskedPhone: phone)
                    },
                    perform: { cookie in
                        try await CourseAPI.shared.fetchCourseClasses(
                            cookie: cookie,
                            xnm: course.xnm,
                            xqm: course.xqm,
                            kch_id: course.kch_id
                        )
                    }
                )
                guard fetchRequestID == requestID, !Task.isCancelled else { return }
            case .shishanyouni:
                guard let classCode = course.classCode, !classCode.isEmpty else
                {
                    throw AllCourseQueryError.apiError("缺少 classCode，无法查询狮山有你课程详情。")
                }
                results = try await CourseAPI.shared.fetchCourseClassesFromShishanyouni(classCode: classCode)
            }

            guard fetchRequestID == requestID, !Task.isCancelled else { return }
            // 根据 jxb_id 分类
            groupedClasses = Dictionary(grouping: results, by: { $0.jxb_id })
            isLoading = false
        }
        catch
        {
            guard fetchRequestID == requestID, !Task.isCancelled else { return }
            print("详情查询失败: \(error)")
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    private func addToSchedule(_ infos: [CourseClassInfo])
    {
        let parsedCourses = infos.compactMap { makeScheduleCourse(from: $0) }
        guard !parsedCourses.isEmpty
        else
        {
            addAlertMessage = "这个教学班的星期、节次或周次解析失败，暂时不能加入课表。"
            showAddAlert = true
            return
        }

        // 写入学期由查询结果自带的 xnm/xqm 决定，而不是当前课表学期。
        guard let semester = CourseScheduleAdder.targetSemester(for: course)
        else
        {
            addAlertMessage = "无法确定这门课程所属的学期，暂时不能加入课表。"
            showAddAlert = true
            return
        }

        let existing = curriculumStore.timetable(for: semester)?.courses ?? []
        let coursesToAdd = CourseScheduleAdder.newCourses(parsedCourses, existing: existing)
        guard !coursesToAdd.isEmpty else
        {
            addAlertMessage = "这个教学班已经在 \(semester.title) 的课表里啦。"
            showAddAlert = true
            return
        }

        let pending = PendingAddition(semester: semester, courses: coursesToAdd)
        if semester == curriculumStore.currentSemester
        {
            performAdd(pending, switchSemester: false)
        }
        else
        {
            pendingAddition = pending
        }
    }

    @MainActor
    private func performAdd(_ pending: PendingAddition, switchSemester: Bool)
    {
        pendingAddition = nil
        do
        {
            try CourseScheduleAdder.add(pending.courses, to: pending.semester, in: curriculumStore)
        }
        catch
        {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            addAlertMessage = "添加到课表失败：\(error.localizedDescription)"
            showAddAlert = true
            return
        }

        var switched = false
        if switchSemester, pending.semester != curriculumStore.currentSemester
        {
            switched = curriculumStore.setCurrentSemester(pending.semester)
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        addAlertMessage = "已添加「\(course.kcmc)」的 \(pending.courses.count) 条上课安排到 \(pending.semester.title) 课表。"
        if switchSemester
        {
            addAlertMessage += switched
                ? "当前学期已切换到 \(pending.semester.title)。"
                : "未能切换当前学期，课程已保存在对应学期。"
        }
        showAddAlert = true
    }

    private func makeScheduleCourse(from info: CourseClassInfo) -> Course?
    {
        guard let day = resolvedDay(for: info),
              let periods = resolvedPeriods(for: info)
        else { return nil }

        let weekNumbers = resolvedWeeks(for: info)
        guard !weekNumbers.isEmpty else { return nil }

        let weekList = Array(weekNumbers).sorted()
        return Course(
            id: "rub_\(UUID().uuidString)",
            name: course.kcmc,
            day: day,
            start: periods.lowerBound,
            step: periods.upperBound - periods.lowerBound + 1,
            room: normalizedOptional(info.cdmc),
            teacher: normalizedOptional(info.xm ?? course.teacherName),
            weekList: weekList,
            weeks: normalizedOptional(info.zcd) ?? weekText(from: weekList),
            term: CourseScheduleAdder.targetSemester(for: course)?.storageString,
            colorRandom: stableColorIndex(for: course.kcmc),
            customColorHex: nil,
            isManual: true,
            assessmentMethod: nil
        )
    }

    private func resolvedDay(for info: CourseClassInfo) -> Int?
    {
        if let dayNumber = info.dayNumber { return dayNumber }
        guard let text = info.xqjmc else { return nil }
        if text.contains("一") { return 1 }
        if text.contains("二") { return 2 }
        if text.contains("三") { return 3 }
        if text.contains("四") { return 4 }
        if text.contains("五") { return 5 }
        if text.contains("六") { return 6 }
        if text.contains("日") || text.contains("天") { return 7 }
        return nil
    }

    private func resolvedPeriods(for info: CourseClassInfo) -> ClosedRange<Int>?
    {
        if let start = info.startPeriod, let end = info.endPeriod
        {
            return start ... end
        }

        guard let text = info.jc else { return nil }
        let numbers = extractNumbers(from: text)
        guard let first = numbers.first else { return nil }
        return first ... (numbers.dropFirst().first ?? first)
    }

    private func resolvedWeeks(for info: CourseClassInfo) -> Set<Int>
    {
        if let weekNumbers = info.weekNumbers, !weekNumbers.isEmpty
        {
            return Set(weekNumbers)
        }
        return parseWeeks(from: info.zcd ?? "")
    }

    private func parseWeeks(from text: String) -> Set<Int>
    {
        var result = Set<Int>()
        let segments = text.replacingOccurrences(of: "，", with: ",").split(separator: ",")
        for rawSegment in segments
        {
            let segment = String(rawSegment)
            let numbers = extractNumbers(from: segment)
            guard let first = numbers.first else { continue }
            let isEven = segment.contains("双")
            let isOdd = segment.contains("单")

            if let last = numbers.dropFirst().first
            {
                for week in first ... last where (!isEven || week % 2 == 0) && (!isOdd || week % 2 == 1)
                {
                    result.insert(week)
                }
            }
            else if (!isEven || first % 2 == 0) && (!isOdd || first % 2 == 1)
            {
                result.insert(first)
            }
        }
        return result
    }

    private func extractNumbers(from text: String) -> [Int]
    {
        let regex = try? NSRegularExpression(pattern: #"\d+"#)
        let range = NSRange(text.startIndex ..< text.endIndex, in: text)
        return regex?.matches(in: text, range: range).compactMap
        { match in
            guard let swiftRange = Range(match.range, in: text) else { return nil }
            return Int(text[swiftRange])
        } ?? []
    }

    private func normalizedOptional(_ value: String?) -> String?
    {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    private func weekText(from weekList: [Int]) -> String
    {
        weekList.sorted().map { "\($0)" }.joined(separator: ",") + "周"
    }

    private func stableColorIndex(for name: String) -> Int
    {
        name.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 32 }
    }

}

private struct PendingAddition: Identifiable
{
    let id = UUID()
    let semester: CurriculumSemester
    let courses: [Course]
}

extension CourseDetailView
{
    @MainActor
    private func requestMFACode(maskedPhone: String?) async -> String?
    {
        mfaMaskedPhone = maskedPhone ?? ""
        mfaCode = ""
        mfaSendCodeAction = MFACodeContext.activeSendCodeAction
        await Task.yield()
        showMFASheet = true
        return await withCheckedContinuation
        { continuation in
            mfaContinuation = continuation
        }
    }

    @MainActor
    private func resolveMFACode(_ code: String?)
    {
        showMFASheet = false
        mfaContinuation?.resume(returning: code)
        mfaContinuation = nil
        mfaSendCodeAction = nil
    }
}
