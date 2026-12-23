import Foundation
import Testing
@testable import shishanyouni

@Suite("教育其他 · 全校课程（AC-1/2/5/11）")
@MainActor
struct EducationOtherCourseTests
{
    // MARK: - AC-5 表单编码

    @Test("课程搜索表单改用 HTTPForm：+、&、空格不会被当成 form 分隔符")
    func searchFormUsesHTTPForm() throws
    {
        let fields = try CourseAPI.searchFormFields(
            xnm: "2024", term: "2", kch: "C++ & 实验", timestamp: "1700000000000"
        )
        #expect(fields.contains { $0.0 == "xnm" && $0.1 == "2024" })
        #expect(fields.contains { $0.0 == "xqm" && $0.1 == "12" })
        #expect(fields.contains { $0.0 == "queryModel.showCount" && $0.1 == "50" })
        #expect(fields.contains { $0.0 == "queryModel.sortOrder" && $0.1 == "asc" })

        let body = String(decoding: HTTPForm.data(fields), as: UTF8.self)
        #expect(body.contains("kch=C%2B%2B%20%26%20%E5%AE%9E%E9%AA%8C"))
        #expect(!body.contains("kch=C++"))

        // 按 form-urlencoded 逐段解码可还原原关键词（+ 不会被解成空格）。
        let pairs = body.split(separator: "&").map {
            $0.split(separator: "=", maxSplits: 1).map(String.init)
        }
        let kch = pairs.first { $0.first == "kch" }
        #expect(kch?.last?.removingPercentEncoding == "C++ & 实验")
    }

    @Test("课程详情表单同样使用 HTTPForm")
    func detailFormUsesHTTPForm()
    {
        let body = String(
            decoding: HTTPForm.data(CourseAPI.detailFormFields(xnm: "2024", xqm: "12", kch_id: "kb+1&2")),
            as: UTF8.self
        )
        #expect(body == "xnm=2024&xqm=12&kch_id=kb%2B1%262")
    }

    @Test("课程接口返回的 200 登录页会被识别")
    func detectsLoginPage()
    {
        #expect(CourseAPI.isLoginPage(Data("<html><form><input name=\"execution\" value=\"e\"></form></html>".utf8)))
        #expect(CourseAPI.isLoginPage(Data("请使用统一身份认证登录".utf8)))
        #expect(!CourseAPI.isLoginPage(Data(#"{"items":[]}"#.utf8)))
    }

    // MARK: - AC-1 目标学期解析

    @Test("目标学期来自查询结果的 xnm/xqm，而不是当前课表学期")
    func resolvesTargetSemesterFromCourse()
    {
        let cas = makeCourseInfo(xnm: "2024", xqm: "12")
        #expect(CourseScheduleAdder.targetSemester(for: cas) == CurriculumSemester(year: 2024, term: 2))
        #expect(CourseScheduleAdder.targetSemester(for: cas)?.title == "2024-2025 第二学期")

        let shishanyouni = makeCourseInfo(xnm: "2025", xqm: "1")
        #expect(CourseScheduleAdder.targetSemester(for: shishanyouni) == CurriculumSemester(year: 2025, term: 1))

        #expect(CourseScheduleAdder.targetSemester(for: makeCourseInfo(xnm: "", xqm: "1")) == nil)
        #expect(CourseScheduleAdder.targetSemester(for: makeCourseInfo(xnm: "2025", xqm: "9")) == nil)
    }

    // MARK: - AC-1 跨学期写入

    @Test("跨学期添加写入查询结果所属学期，而不是 currentSemester")
    func crossSemesterAddWritesTargetSemester() throws
    {
        let suite = "EducationOtherCourseTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let today = date(2026, 10, 1)
        let store = CurriculumStore(
            defaults: defaults,
            migrateLegacy: false,
            now: { today },
            currentTimetableSync: { _, _, _ in }
        )
        let current = CurriculumSemester(year: 2026, term: 1)
        let target = CurriculumSemester(year: 2024, term: 2)
        #expect(store.setCurrentSemester(current))
        #expect(store.currentSemester == current)

        let info = makeCourseInfo(xnm: "2024", xqm: "12")
        let resolved = try #require(CourseScheduleAdder.targetSemester(for: info))
        #expect(resolved == target)
        let course = makeScheduleCourse(id: "manual-1", name: info.kcmc, term: resolved.storageString)

        try CourseScheduleAdder.add([course], to: resolved, in: store)

        #expect(store.currentSemester == current)
        #expect(store.timetable(for: target)?.courses.map(\.id) == ["manual-1"])
        #expect(store.timetable(for: target)?.courses.first?.term == "2024-2")
        #expect(store.timetable(for: current) == nil)

        // 写成后可以切换到目标学期，课程就在当前课表里。
        #expect(store.setCurrentSemester(target))
        #expect(store.currentSemester == target)
        #expect(store.currentTimetable?.courses.map(\.id) == ["manual-1"])
    }

    @Test("重复判断只针对目标学期：当前学期的同名课程不阻挡跨学期添加")
    func duplicateFilterOnlyLooksAtTargetSemester() throws
    {
        let suite = "EducationOtherCourseTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let today = date(2026, 10, 1)
        let store = CurriculumStore(
            defaults: defaults, migrateLegacy: false, now: { today }, currentTimetableSync: { _, _, _ in }
        )
        let current = CurriculumSemester(year: 2026, term: 1)
        let target = CurriculumSemester(year: 2024, term: 2)
        #expect(store.setCurrentSemester(current))

        let currentSame = makeScheduleCourse(id: "current-same", name: "高等数学", term: current.storageString)
        #expect(store.saveCourses([currentSame], for: current))

        // 目标学期还没有这门课，当前学期的同名课程不应挡住跨学期添加。
        let incoming = makeScheduleCourse(id: "incoming", name: "高等数学", term: target.storageString)
        #expect(CourseScheduleAdder.newCourses([incoming], existing: store.timetable(for: target)?.courses ?? []).count == 1)
        try CourseScheduleAdder.add([incoming], to: target, in: store)
        #expect(store.timetable(for: target)?.courses.map(\.id) == ["incoming"])
        #expect(store.timetable(for: current)?.courses.map(\.id) == ["current-same"])

        // 目标学期已有同一教学班时才会被过滤。
        let duplicate = makeScheduleCourse(id: "duplicate", name: "高等数学", term: target.storageString)
        let remaining = CourseScheduleAdder.newCourses([duplicate], existing: store.timetable(for: target)?.courses ?? [])
        #expect(remaining.isEmpty)
    }

    @Test("AC-2：课表存储不可写时添加会抛错，供界面提示失败而不是「已添加」")
    func addReportsStorageFailure() throws
    {
        let suite = "EducationOtherCourseTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data("not-json".utf8), forKey: CurriculumStore.storageKey)

        let today = date(2026, 10, 1)
        let store = CurriculumStore(
            defaults: defaults, migrateLegacy: false, now: { today }, currentTimetableSync: { _, _, _ in }
        )
        let target = CurriculumSemester(year: 2024, term: 2)
        let course = makeScheduleCourse(id: "manual-fail", name: "高等数学", term: target.storageString)

        do
        {
            try CourseScheduleAdder.add([course], to: target, in: store)
            Issue.record("课表存储损坏时不应假装保存成功")
        }
        catch let error as CurriculumStore.CourseEditError
        {
            guard case .saveFailed = error else
            {
                Issue.record("错误类型不符：\(error)")
                return
            }
        }
        #expect(store.timetable(for: target) == nil)
    }

    @Test("查询学期超出学制可选范围时仍按课程归属写入该学期")
    func addCourseToSemesterOutsideAvailableRange() throws
    {
        let suite = "EducationOtherCourseTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let today = date(2026, 10, 1)
        let store = CurriculumStore(
            defaults: defaults, migrateLegacy: false, now: { today }, currentTimetableSync: { _, _, _ in }
        )
        #expect(store.setCurrentSemester(CurriculumSemester(year: 2026, term: 1)))

        let older = CurriculumSemester(year: 2021, term: 2)
        #expect(!store.availableSemesters.contains(older))
        let course = makeScheduleCourse(id: "manual-old", name: "旧课程", term: older.storageString)
        try CourseScheduleAdder.add([course], to: older, in: store)

        #expect(store.timetable(for: older)?.courses.map(\.id) == ["manual-old"])
        #expect(store.currentSemester == CurriculumSemester(year: 2026, term: 1))
    }

    // MARK: - 辅助

    private func makeCourseInfo(xnm: String, xqm: String) -> CourseInfo
    {
        CourseInfo(
            row_id: "row-1", kch_id: "kch-1", kch: "001", kcmc: "高等数学",
            kkbmmc: "理学院", kclbmc: nil, xnm: xnm, xqm: xqm, kcxzmc: nil
        )
    }

    private func makeScheduleCourse(id: String, name: String, term: String?) -> Course
    {
        Course(
            id: id, name: name, shortName: nil, day: 1, start: 1, step: 2,
            room: "三教A101", teacher: "张老师", weekList: [1, 2], weeks: "1,2周",
            term: term, colorRandom: 0, customColorHex: nil, isManual: true,
            assessmentMethod: nil
        )
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date
    {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = 12
        return Calendar.school.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }
}
