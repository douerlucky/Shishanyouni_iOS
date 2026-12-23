import Foundation
import SwiftUI
import Testing
@testable import shishanyouni

/// 学业审计 P0/P1 回归：AC-1..AC-5；另含 AC-6 的空密码引导回归。
struct AcademicAuditFixTests
{
    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func makeExam(_ kssj: String = "2026-06-15(08:00-10:00)") throws -> Exam
    {
        let json = ["kcmc": "高等数学", "ksmc": "期末", "kssj": kssj]
        return try JSONDecoder().decode(Exam.self, from: JSONEncoder().encode(json))
    }

    private func grade(_ score: String = "90", name: String = "高等数学", code: String? = "001",
                       section: String? = "A") throws -> Grade
    {
        var json = ["kcmc": name, "cj": score, "xf": "3", "jd": "4"]
        json["kch"] = code
        json["jxb_id"] = section
        return try JSONDecoder().decode(Grade.self, from: JSONEncoder().encode(json))
    }

    private func schoolDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int,
                            _ minute: Int = 0) -> Date
    {
        Calendar.school.date(from: DateComponents(year: year, month: month, day: day,
                                                   hour: hour, minute: minute))!
    }

    // MARK: - AC-1 统计范围与搜索词解耦

    @Test("AC-1 统计范围只按学期筛选，不随列表搜索词收窄")
    func statisticsScopeIgnoresSearch() throws
    {
        var data = Academic()
        try data.importGrades([
            try grade("90", name: "高等数学", code: "001"),
            try grade("80", name: "大学物理", code: "002", section: "B")
        ], year: 2025, term: 2, source: .shishanyouni, at: start)
        try data.importGrades([try grade("70", name: "线性代数", code: "003")],
                              year: 2024, term: 1, source: .shishanyouni, at: start)

        let all = AcademicScope(period: nil)
        #expect(all.title == "全部学期")
        #expect(all.caption == "统计范围：全部学期")
        let allSections = all.sections(in: data, kind: .grade)
        #expect(GPAnalysisViewModel(sections: allSections.compactMap(\.selectedGrades)).overall.courseCount == 3)

        // 搜索只收窄列表展示：如果把它传给分析/长图，总绩点会被静默缩成单科。
        let searched = data.sections(for: .grade, search: "高等数学")
        #expect(searched.flatMap(\.courseGrades).count == 1)
        let searchedVM = GPAnalysisViewModel(sections: searched.compactMap(\.selectedGrades))
        #expect(searchedVM.overall.courseCount == 1)

        let term = AcademicScope(period: AcademicPeriod(year: 2025, term: 2))
        #expect(term.title == "25–26 二")
        #expect(term.caption == "统计范围：25–26 二")
        let termVM = GPAnalysisViewModel(sections: term.sections(in: data, kind: .grade).compactMap(\.selectedGrades))
        #expect(termVM.overall.courseCount == 2)
        #expect(termVM.semesters.map(\.period) == [AcademicPeriod(year: 2025, term: 2)])
    }

    @Test("AC-1 成绩单长图头部仍可渲染并带有范围说明")
    @MainActor func exportViewRendersScopeCaption() throws
    {
        var data = Academic()
        try data.importGrades([try grade()], year: 2025, term: 2, source: .shishanyouni, at: start)
        let scope = AcademicScope(period: AcademicPeriod(year: 2025, term: 2))
        let sections = scope.sections(in: data, kind: .grade).compactMap(\.selectedGrades)
        let view = AcademicExportView(kind: .grade, sections: sections, scope: scope,
                                      totalCourseCount: 1,
                                      exportedAt: Date(timeIntervalSince1970: 0))
        #expect(view.scope.caption == "统计范围：25–26 二")
        let image = try #require(ImageRenderer(content: view).cgImage)
        #expect(image.width > 0 && image.height > 0)
    }

    // MARK: - AC-2 未开放学期不再让 canResume 恒真

    @Test("AC-2 未开放学期计入已处理，canResume 不再恒真")
    @MainActor func unavailableSemestersDoNotStallResume() async throws
    {
        let importer = OneTimeImport()
        let periods = [AcademicPeriod(year: 2025, term: 1), AcademicPeriod(year: 2025, term: 2)]
        let unopened = try await importer.process(semesters: periods, kind: nil) { item in
            if item.period.term == 1 { throw ExamQueryError.apiError("该学期未开放") }
        }
        #expect(unopened == ["25–26 一 · 考试", "25–26 一 · 成绩"])
        #expect(importer.completed.count == 2 && importer.total == 4)
        #expect(importer.unavailable.count == 2 && importer.processedCount == 4)
        #expect(importer.hasUnavailable && !importer.canResume)

        // 未开放项已处理完：此时再续查不会原地重试同一批项。
        var retried: [OneTimeImport.Item] = []
        try await importer.process(semesters: periods, kind: nil) { retried.append($0) }
        #expect(retried.isEmpty)

        // 主动重新开始（「重新检查未开放学期」）时才会重新尝试。
        importer.prepareForRun()
        #expect(importer.unavailable.isEmpty && importer.completed.count == 2)
        var rechecked: [OneTimeImport.Item] = []
        try await importer.process(semesters: periods, kind: nil) { rechecked.append($0) }
        #expect(rechecked.map(\.period) == [periods[0], periods[0]])
        #expect(importer.unavailable.isEmpty && !importer.canResume)
    }

    @Test("AC-2 限流续查只补未完成项，不重试已跳过的未开放项")
    @MainActor func resumeSkipsUnavailableItems() async throws
    {
        let importer = OneTimeImport()
        let first = AcademicPeriod(year: 2025, term: 1)
        let second = AcademicPeriod(year: 2025, term: 2)
        let periods = [first, second]
        var calls: [OneTimeImport.Item] = []
        do {
            try await importer.process(semesters: periods, kind: nil) { item in
                calls.append(item)
                if item.period == first { throw ExamQueryError.apiError("该学期未开放") }
                if item == .init(kind: .exam, period: second) { throw GradeQueryError.httpStatus(429) }
            }
            Issue.record("限流应中断本轮导入")
        } catch {
            #expect(error.localizedDescription.contains("频繁"))
        }
        #expect(calls.count == 2)
        #expect(importer.unavailable == [.init(kind: .exam, period: first)])
        #expect(importer.completed.isEmpty && importer.total == 4 && importer.canResume)

        // 硬错误后的续查沿用已跳过的未开放项，从头重试不会重发它。
        importer.prepareForRun()
        #expect(importer.unavailable.count == 1)
        calls = []
        _ = try await importer.process(semesters: periods, kind: nil) { item in
            calls.append(item)
            if item.period == first { throw ExamQueryError.apiError("该学期未开放") }
        }
        #expect(calls == [.init(kind: .exam, period: second),
                          .init(kind: .grade, period: first),
                          .init(kind: .grade, period: second)])
        #expect(importer.processedCount == 4 && !importer.canResume)
        #expect(importer.unavailable == [.init(kind: .exam, period: first),
                                         .init(kind: .grade, period: first)])
    }

    // MARK: - AC-3 读失败上报与找回

    @Test("AC-3 读失败抛 readFailed 且不覆盖原数据，找回先备份再重放旧缓存")
    func readFailureDoesNotOverwriteAndRecovers() throws
    {
        let suite = "academic-audit-recovery.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AcademicStore(defaults: defaults)
        let username = "202500001"
        let broken = Data("not-an-academic-archive".utf8)
        defaults.set(broken, forKey: "academic_v1_\(username)")

        #expect(throws: AcademicStore.StoreError.self) { try store.load(username: username) }
        #expect(defaults.data(forKey: "academic_v1_\(username)") == broken)

        // 旧版缓存仍可用于找回。
        struct Legacy<T: Encodable>: Encodable { let items: [T]; let updatedAt: Date }
        var old = try grade("88")
        old.xnm = "2025"
        old.xqm = "2"
        let legacy = try JSONEncoder().encode(Legacy(items: [old], updatedAt: start))
        defaults.set(legacy, forKey: "grade_cache_\(username)_2025_2_teachingSystem")

        let result = try store.recover(username: username)
        #expect(result.academic.courseGrades.map(\.score) == ["88"])
        #expect(result.migrationFailures == 0)

        let backups = defaults.dictionaryRepresentation().keys
            .filter { $0.hasPrefix("academic_v1_backup_\(username)_") }
        #expect(backups.count == 1)
        let backupKey = try #require(backups.first)
        #expect(defaults.data(forKey: backupKey) == broken)
        // 恢复后的档案可正常读取。
        #expect(try store.load(username: username).courseGrades.map(\.score) == ["88"])
    }

    @Test("AC-3 旧版缓存迁移失败会被计数而不是 try? 静默吞掉")
    func migrationFailuresAreCounted() throws
    {
        let suite = "academic-audit-migration.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AcademicStore(defaults: defaults)
        let username = "202500002"
        struct Legacy<T: Encodable>: Encodable { let items: [T]; let updatedAt: Date }

        // 1800 学年不是有效学期：这条旧缓存会在 importExams 抛出 invalidPeriod。
        let bad = try JSONEncoder().encode(Legacy(items: [try makeExam()], updatedAt: start))
        defaults.set(bad, forKey: "exam_cache_\(username)_1800_1_cas")
        var old = try grade("92")
        old.xnm = "2025"
        old.xqm = "2"
        defaults.set(try JSONEncoder().encode(Legacy(items: [old], updatedAt: start)),
                     forKey: "grade_cache_\(username)_2025_2_teachingSystem")

        let result = try store.loadResult(username: username)
        #expect(result.migrationFailures == 1)
        #expect(result.academic.courseGrades.map(\.score) == ["92"])
    }

    @Test("AC-3 User 上报读失败错误态，可重试，也可备份后从旧版缓存找回")
    @MainActor func userSurfacesLoadErrorAndRecovers() throws
    {
        let suite = "academic-audit-user.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AcademicStore(defaults: defaults)
        let username = "audit\(UUID().uuidString.prefix(8))"
        defaults.set(Data("invalid".utf8), forKey: "academic_v1_\(username)")

        let account = Account()
        account.school_id = username
        let user = User(account: account, academicStore: store)
        #expect(user.academicLoadError?.contains("读取失败") == true)
        #expect(user.academic.records.isEmpty)
        #expect(user.academicLoadWarning == nil)

        // 原数据没被清掉：重试仍然失败，但不会把错误态丢掉。
        user.retryLoadAcademic()
        #expect(user.academicLoadError != nil)
        #expect(defaults.data(forKey: "academic_v1_\(username)") == Data("invalid".utf8))

        // 修好存储后重试即可恢复并清除错误态。
        var good = Academic()
        try good.importGrades([try grade("91")], year: 2025, term: 2, source: .teachingSystem, at: start)
        try store.save(good, username: username)
        user.retryLoadAcademic()
        #expect(user.academicLoadError == nil)
        #expect(user.academic.courseGrades.map(\.score) == ["91"])

        // 再次损坏后走找回：备份坏数据并重放旧版缓存。
        defaults.set(Data("invalid".utf8), forKey: "academic_v1_\(username)")
        user.retryLoadAcademic()
        #expect(user.academicLoadError != nil)
        struct Legacy<T: Encodable>: Encodable { let items: [T]; let updatedAt: Date }
        var old = try grade("86")
        old.xnm = "2025"
        old.xqm = "2"
        defaults.set(try JSONEncoder().encode(Legacy(items: [old], updatedAt: start)),
                     forKey: "grade_cache_\(username)_2025_2_teachingSystem")
        let note = user.recoverAcademic()
        #expect(note.contains("恢复"))
        #expect(user.academicLoadError == nil)
        #expect(user.academic.courseGrades.map(\.score) == ["86"])
    }

    // MARK: - AC-4 考试时间统一用 Calendar.school

    @Test("AC-4 考试时间固定按学校时区解析，不随设备时区漂移")
    func examTimeUsesSchoolCalendar() throws
    {
        let parsed = try makeExam()
        #expect(parsed.startTime == Date(timeIntervalSince1970: 1_781_481_600))
        #expect(parsed.startTime == schoolDate(2026, 6, 15, 8))
        #expect(parsed.endTime == schoolDate(2026, 6, 15, 10))
        #expect(Exam.timeFormatter.timeZone == TimeZone(identifier: "Asia/Shanghai")!)
        #expect(Exam.timeFormatter.timeZone == Calendar.school.timeZone)

        // 同样的墙钟时间若按非东八区日历解释会落在另一个绝对时刻；
        // 修复后解析结果必须始终是上海时刻，与设备在哪个时区无关。
        var losAngeles = Calendar(identifier: .gregorian)
        losAngeles.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let wallClockInLA = losAngeles.date(from: DateComponents(year: 2026, month: 6, day: 15,
                                                                  hour: 8, minute: 0))!
        #expect(parsed.startTime != wallClockInLA)
    }

    @Test("AC-4 手动考试按学校时区校验同一天并写入学校时间")
    func manualExamUsesSchoolCalendar() throws
    {
        let period = AcademicPeriod(year: 2025, term: 2)
        let begin = schoolDate(2026, 6, 15, 7)
        let finish = schoolDate(2026, 6, 15, 23, 30)
        var draft = ManualAcademicEntry(period: period, hasExam: true)
        draft.name = "校历时区测试"
        draft.start = begin
        draft.end = finish
        var data = Academic()
        try data.saveManualEntry(draft)
        let saved = try #require(data.exams.first)
        #expect(saved.kssj.hasPrefix("2026-06-15"))
        #expect(saved.startTime == begin && saved.endTime == finish)

        // 上海是跨天（应拒绝）；在洛杉矶却是同一天。
        var overnight = ManualAcademicEntry(period: period, hasExam: true)
        overnight.name = "跨天"
        overnight.start = schoolDate(2026, 6, 15, 23)
        overnight.end = schoolDate(2026, 6, 16, 1)
        #expect(throws: AcademicStore.StoreError.self) { try data.saveManualEntry(overnight) }
    }

    @Test("AC-4 手动录入默认考试时间落在学校时区 09:00")
    func initialExamStartUsesSchoolCalendar()
    {
        let now = schoolDate(2026, 12, 20, 12)
        #expect(AcademicPeriod(year: 2025, term: 2).initialExamStart(now: now) == schoolDate(2026, 2, 1, 9))
        let current = AcademicPeriod.current(on: now)
        let currentStart = current.initialExamStart(now: now)
        #expect(Calendar.school.component(.hour, from: currentStart) == 9)
        #expect(Calendar.school.isDate(currentStart, inSameDayAs: now))
    }

    // MARK: - AC-5 无可计入 GPA 的课程时不再显示 0.00

    @Test("AC-5 无可计入课程或学分为 0 时给出空态文案而不是 0.00")
    func gpaEmptyStateTexts() throws
    {
        let empty = GradeStatistics([])
        #expect(!empty.hasGPA)
        #expect(empty.gpaText == "—")
        #expect(empty.gpaEmptyTitle == "尚未勾选计入 GPA 的课程")
        #expect(empty.includedCourseText(total: 5) == "0 / 5 门")

        let included = GradeStatistics([try grade("90")])
        #expect(included.hasGPA && included.gpaText == "4.00" && included.gpaEmptyTitle == nil)
        #expect(included.includedCourseText(total: 5) == "1 / 5 门")

        var zeroCredit = try grade("90")
        zeroCredit.xf = "0"
        let zero = GradeStatistics([zeroCredit])
        #expect(zero.courseCount == 1 && zero.totalCredits == 0)
        #expect(!zero.hasGPA && zero.gpaText == "—")
        #expect(zero.gpaEmptyTitle == "已计入课程的学分为 0，无法计算 GPA")
    }

    @Test("AC-5 全部取消勾选后汇总统计为空态")
    func allUncheckedLeavesNoIncludedGrades() throws
    {
        var data = Academic()
        try data.importGrades([try grade("90"), try grade("80", code: "002", section: "B")],
                              year: 2025, term: 2, source: .shishanyouni, at: start)
        for record in data.records where record.kind == .course {
            try data.setGradeIncludedInGPA(false, recordID: record.id)
        }
        let included = data.sections(for: .grade).flatMap(\.courseGrades).filter(\.countsTowardGPA)
        let stats = GradeStatistics(included)
        #expect(included.isEmpty)
        #expect(stats.gpaText == "—")
        #expect(stats.gpaEmptyTitle == "尚未勾选计入 GPA 的课程")
        #expect(stats.includedCourseText(total: 2) == "0 / 2 门")
    }

    // MARK: - AC-6 空密码引导（app-account AC-6 适配）

    @Test("AC-6 已绑定但本次启动无学校密码时提示重新输入，而不是请先绑定")
    @MainActor func passwordReentryGuidance() async
    {
        let login = AcademicLogin()
        do {
            _ = try await login.login(.exam, username: "202500001", password: "",
                                      requiresPasswordReentry: true)
            Issue.record("空密码应抛出引导错误")
        } catch {
            #expect(error.localizedDescription == Account.passwordReentryGuidance)
        }
        do {
            _ = try await login.login(.exam, username: "202500001", password: "")
            Issue.record("空密码应抛出引导错误")
        } catch {
            #expect(error.localizedDescription.contains("请先绑定"))
        }
    }
}
