import Foundation
import Testing
@testable import shishanyouni

struct AcademicStoreTests
{
    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func exam(_ kind: String = "期末", code: String? = "001", section: String? = nil,
                      seat: String? = nil) throws -> Exam
    {
        var item = ["kcmc": "高等数学", "ksmc": kind, "kssj": "2026-06-15(08:00-10:00)", "cdmc": "A101"]
        item["kch"] = code
        item["jxb_id"] = section
        item["zwh"] = seat
        return try JSONDecoder().decode(Exam.self, from: JSONEncoder().encode(item))
    }

    private func grade(_ score: String = "90", code: String? = "001", section: String? = "A") throws -> Grade
    {
        var item = ["kcmc": "高等数学", "cj": score, "xf": "3", "jd": "4"]
        item["kch"] = code
        item["jxb_id"] = section
        return try JSONDecoder().decode(Grade.self, from: JSONEncoder().encode(item))
    }

    private func manualGrade(_ score: String, name: String = "六级",
                             period: AcademicPeriod = AcademicPeriod(year: 2025, term: 2)) -> ManualAcademicEntry
    {
        var entry = ManualAcademicEntry(period: period, hasExam: false)
        entry.name = name
        entry.score = score
        return entry
    }

    @Test("狮山有你返回字符串状态码时，空列表可被识别为成功的查询")
    func stringStatusCode() throws
    {
        let json = Data(#"{"code":"2","success":true,"data":[]}"#.utf8)
        let exams = try JSONDecoder().decode(ShishanyouniExamResponse.self, from: json)
        let grades = try JSONDecoder().decode(ShishanyouniGradeResponse.self, from: json)
        #expect(exams.isSuccess && exams.data?.isEmpty == true)
        #expect(grades.success == true && grades.data?.isEmpty == true)
    }

    @Test("先查成绩或先查考试都得到一份总评、两个场次，跨来源刷新保留座位和组成")
    func orderAndEnrichment() throws
    {
        for gradeFirst in [false, true] {
            var data = Academic()
            let result = try grade()
            if gradeFirst {
                try data.importGrades([result], year: 2025, term: 2, source: .teachingSystem, at: start)
            }
            try data.importExams([exam("期中"), exam(seat: "08")], year: 2025, term: 2, source: .cas, at: start)
            let ids = data.exams.map(\.id)
            if !gradeFirst {
                try data.importGrades([result], year: 2025, term: 2, source: .teachingSystem, at: start)
            }
            let components = [GradeComponent(name: "期中", percentageText: "30%", scoreText: "80")]
            let stored = try #require(data.courseGrades.first)
            try data.saveComponents(components, for: stored)
            let json = #"{"code":2,"data":[{"kch":"001","kcmc":"高等数学","ksmc":"期末","kssj":"2026-06-15(08:00-10:00)"}]}"#
            let response = try JSONDecoder().decode(ShishanyouniExamResponse.self, from: Data(json.utf8))
            try data.importExams((response.data ?? []).map(Exam.init(from:)), year: 2025, term: 2, source: .shishanyouni, at: start)
            try data.importGrades([result], year: 2025, term: 2, source: .shishanyouni, at: start)

            let restored = try JSONDecoder().decode(Academic.self, from: JSONEncoder().encode(data))
            #expect(restored.records.count == 1)
            #expect(restored.records.first?.courseCode == "001")
            #expect(restored.records.first?.teachingClassID == "A")
            #expect(restored.courseGrades.first?.recordID == restored.records.first?.id)
            #expect(restored.exams.map(\.id) == ids)
            #expect(Set(ids).count == 2)
            #expect(restored.exams.last?.zwh == "08")
            #expect(restored.exams.last?.cdmc == "A101")
            #expect(restored.courseGrades.first?.components == components)
            #expect(restored.queries.count == 4)
        }
    }

    @Test("成绩组成用成绩本身的教学班，支持旧学期码，缺少标识和手动成绩不发起请求")
    func gradeDetailContext() throws
    {
        var data = Academic()
        try data.importExams([exam(section: "A")], year: 2025, term: 2, source: .cas, at: start)
        try data.importGrades([grade(section: nil)], year: 2025, term: 2, source: .shishanyouni, at: start)
        #expect(data.records.first?.teachingClassID == "A")
        #expect(data.courseGrades.first?.canQueryComponents == false)

        try data.importGrades([grade(section: "A")], year: 2025, term: 2, source: .teachingSystem, at: start + 1)
        var course = try #require(data.courseGrades.first)
        #expect(course.canQueryComponents)
        let before = data.queries
        let details = [GradeComponent(name: "平时", percentageText: "20%", scoreText: "90")]
        try data.saveComponents(details, for: course)
        #expect(data.queries == before && data.courseGrades.first?.components == details)
        course.xqm = "12"
        #expect(course.canQueryComponents)
        course.xqm = "0"
        #expect(!course.canQueryComponents)
        course.xqm = "2"
        course.teachingClassID = "  "
        #expect(!course.canQueryComponents)

        try data.saveManualEntry(manualGrade("550"))
        #expect(data.otherGrades.first?.canQueryComponents == false)
    }

    @Test("各学期、查询类型、数据源独立计时，空结果保留已导入数据")
    func timestamps() throws
    {
        var data = Academic()
        try data.importExams([exam()], year: 2025, term: 1, source: .cas, at: start)
        try data.importGrades([grade()], year: 2025, term: 1, source: .teachingSystem, at: start + 1)
        try data.importGrades([], year: 2025, term: 1, source: .shishanyouni, at: start + 2)
        try data.importExams([], year: 2025, term: 2, source: .cas, at: start + 3)
        try data.importExams([], year: 2025, term: 1, source: .cas, at: start + 4)
        try data.importExams([], year: 2024, term: 2, source: .cas, at: start + 5)
        #expect(data.exams.count == 1)
        #expect(data.courseGrades.count == 1)
        #expect(data.queries.count == 5)
        #expect(data.lastQuery(kind: .grade, year: 2025, term: 1, source: .direct) == start + 1)
        #expect(data.lastQuery(kind: .grade, year: 2025, term: 1) == start + 2)
        #expect(data.lastQuery(kind: .grade, year: 2025, term: 2) == nil)
        #expect(data.lastQuery(kind: .exam, year: 2025, term: 2) == start + 3)
        #expect(data.lastQuery(kind: .exam, year: 2025, term: 1) == start + 4)
        #expect(data.lastQuery(kind: .exam, year: nil, term: nil) == start + 5)
        #expect(throws: AcademicStore.StoreError.self) {
            try data.importGrades([], year: 2025, term: 0, source: .shishanyouni, at: start)
        }
    }

    @Test("同名、不同班、不同学期、课程号冲突均不误连")
    func conflictingIdentifiers() throws
    {
        var data = Academic()
        try data.importGrades([grade(), grade(section: "B")], year: 2025, term: 1, source: .teachingSystem, at: start)
        try data.importExams([exam(), exam("期中", section: "B")], year: 2025, term: 1, source: .cas, at: start)
        #expect(data.records.first { $0.teachingClassID == "A" }?.exams.count == 0)
        #expect(data.records.first { $0.teachingClassID == "B" }?.exams.count == 1)
        #expect(data.records.first { $0.teachingClassID == nil }?.grade == nil)
        try data.importExams([exam(code: "002", section: "A")], year: 2025, term: 1, source: .cas, at: start)
        try data.importExams([exam()], year: 2025, term: 2, source: .cas, at: start)
        #expect(data.records.count == 5)
        #expect(data.records.last?.grade == nil)
    }

    @Test("后续出现第二个教学班时撤回仅靠课程号的跳转，补齐班号后恢复")
    func laterConflict() throws
    {
        var data = Academic()
        try data.importExams([exam()], year: 2025, term: 2, source: .shishanyouni, at: start)
        let id = data.exams.first?.id
        try data.importGrades([grade()], year: 2025, term: 2, source: .teachingSystem, at: start)
        #expect(data.records.count == 1)
        try data.importGrades([grade("88", section: "B")], year: 2025, term: 2, source: .teachingSystem, at: start + 1)
        #expect(data.records.first { !$0.exams.isEmpty }?.grade == nil)
        #expect(data.courseGrades.count == 2)
        try data.importExams([exam(section: "B", seat: "08")], year: 2025, term: 2, source: .cas, at: start + 2)
        #expect(data.records.count == 2)
        #expect(data.records.first { !$0.exams.isEmpty }?.grade?.cj == "88")
        #expect(data.exams.first?.id == id)

        var reverse = Academic()
        try reverse.importGrades([grade(section: nil)], year: 2025, term: 2, source: .shishanyouni, at: start)
        try reverse.importExams([exam(section: "A"), exam("期中", section: "B")], year: 2025, term: 2, source: .cas, at: start)
        #expect(reverse.records.first { $0.grade != nil }?.exams.isEmpty == true)
        #expect(reverse.exams.count == 2)
    }

    @Test("旧考试补到课程号后复用原场次和座位，成绩更正不沿用旧组成")
    func fillMissingCode() throws
    {
        var data = Academic()
        try data.importExams([exam(code: nil, seat: "A08")], year: 2025, term: 2, source: .cas, at: start)
        let id = data.exams.first?.id
        try data.importGrades([grade()], year: 2025, term: 2, source: .teachingSystem, at: start)
        #expect(data.records.count == 2)
        let legacy = data
        let before = try #require(data.courseGrades.first)
        try data.saveComponents([GradeComponent(name: "总评", percentageText: nil, scoreText: "90")], for: before)
        try data.importExams([exam()], year: 2025, term: 2, source: .shishanyouni, at: start + 1)
        #expect(data.records.count == 1)
        #expect(data.exams.count == 1)
        #expect(data.exams.first?.id == id)
        #expect(data.exams.first?.seatNumber == "A08")
        #expect(data.changes(since: legacy).records.isEmpty)
        #expect(data.sections(for: .exam).first?.examRows().first?.record.grade?.id == before.id)
        try data.importGrades([grade("92")], year: 2025, term: 2, source: .shishanyouni, at: start + 2)
        #expect(data.courseGrades.first?.score == "92")
        #expect(data.courseGrades.first?.components == nil)
        #expect(throws: AcademicStore.StoreError.self) { try data.saveComponents([], for: before) }
    }

    @Test("相同分数的小数位变化不算改分，不应丢失成绩组成或重复展示")
    func equivalentNumbers() throws
    {
        var data = Academic()
        let components = [GradeComponent(name: "期末", percentageText: "60%", scoreText: "90")]
        try data.importGrades([grade()], year: 2025, term: 2, source: .teachingSystem, at: start)
        let old = try #require(data.courseGrades.first)
        try data.saveComponents(components, for: old)
        let before = data

        var refreshed = try grade("90.0")
        refreshed.jd = "4.00"
        refreshed.xf = "3.0"
        try data.importGrades([refreshed], year: 2025, term: 2, source: .shishanyouni, at: start + 1)
        #expect(data.changes(since: before).records.isEmpty)
        #expect(data.courseGrades.first?.components == components)
        #expect(data.courseGrades.first?.id == old.id)

        try data.importGrades([grade("良好")], year: 2025, term: 2, source: .teachingSystem, at: start + 2)
        #expect(data.changes(since: before).courseGrades.first?.cj == "良好")
        #expect(data.courseGrades.first?.components == nil)
    }

    @Test("已识别的同一场考试更换考场时更新原卡片，缺少标识的同名考试仍分别保留")
    func roomChange() throws
    {
        for code in ["001", nil] {
            var data = Academic()
            var session = try exam(code: code, seat: "12")
            try data.importExams([session], year: 2025, term: 2, source: .cas, at: start)
            let before = data
            session.cdmc = "A201"
            session.zwh = "06"
            try data.importExams([session], year: 2025, term: 2, source: .cas, at: start + 1)
            #expect(data.exams.count == (code == nil ? 2 : 1))
            let changes = data.changes(since: before)
            #expect(changes.exams.count == 1)
            #expect(changes.exams.first?.location == "A201")
            if code != nil {
                #expect(changes.exams.first?.id == before.exams.first?.id)
                session.cdmc = "A301"
                session.zwh = nil
                try data.importExams([session], year: 2025, term: 2, source: .shishanyouni, at: start + 2)
                #expect(data.exams.count == 1 && data.exams.first?.seatNumber == nil)
            }
        }
    }

    @Test("缺少标识的成绩重复导入不会累加，不凭同名关联排考")
    func identifierlessRows() throws
    {
        var data = Academic()
        let rows = try [grade(code: nil, section: nil), grade(code: nil, section: nil)]
        for _ in 0..<2 {
            try data.importGrades(rows, year: 2025, term: 1, source: .shishanyouni, at: start)
        }
        try data.importExams([exam(code: nil)], year: 2025, term: 1, source: .cas, at: start)
        #expect(data.courseGrades.count == 2)
        #expect(data.records.count == 3)
    }

    @Test("接口重复返回相同课程号且没有教学班时，成绩更正仍更新原记录")
    func duplicateCourseWithoutClass() throws
    {
        var data = Academic()
        let row = try grade("70", section: nil)
        try data.importGrades([row, row], year: 2025, term: 2, source: .shishanyouni, at: start)
        let id = try #require(data.courseGrades.first?.recordID)
        #expect(data.courseGrades.count == 1)
        try data.importGrades([grade("80", section: nil)], year: 2025, term: 2, source: .teachingSystem, at: start)
        #expect(data.courseGrades.map(\.score) == ["80"])
        #expect(data.courseGrades.first?.recordID == id)
    }

    @Test("旧版按学号迁移，识别学校学期码，按行拆全年，跳过无法归属的全局最近考试")
    func migrateLegacy() throws
    {
        struct Legacy<T: Encodable>: Encodable { let items: [T]; let updatedAt: Date }
        let suite = "academic-tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AcademicStore(defaults: defaults)
        let encoder = JSONEncoder()
        var old = try grade()
        old.xnm = "2025"
        old.xqm = "12"
        let legacy = try encoder.encode(Legacy(items: [old, grade(section: "unknown")], updatedAt: start))
        defaults.set(legacy, forKey: "grade_cache_2025Demo__0_teachingSystem")
        let recent = try encoder.encode(Legacy(items: [grade("93")], updatedAt: start + 1))
        defaults.set(recent, forKey: "grade_cache_2025Demo_2025_2")
        let oldExam = try encoder.encode(Legacy(items: [exam(seat: "01")], updatedAt: start + 2))
        defaults.set(oldExam, forKey: "exam_cache_2025Demo_2025_12_cas")
        defaults.set(oldExam, forKey: "exam_cache_latest_v1")
        defaults.set(Data("invalid".utf8), forKey: "exam_cache_2025Demo_2024_1_cas")
        #expect(try store.load(username: "someone-else").records.isEmpty)
        #expect(try store.load(username: "").records.isEmpty)
        let migrated = try store.load(username: "2025Demo")
        #expect(migrated.records.count == 1)
        #expect(migrated.courseGrades.first?.xqm == "2")
        #expect(migrated.courseGrades.first?.score == "93")
        #expect(migrated.exams.first?.seatNumber == "01")
        #expect(migrated.lastQuery(kind: .grade, year: 2025, term: 2, source: .direct) == start)
        #expect(migrated.lastQuery(kind: .grade, year: 2025, term: 2, source: .shishanyouni) == start + 1)
        #expect(migrated.lastQuery(kind: .exam, year: 2025, term: 2) == start + 2)
        let again = try store.load(username: "2025Demo")
        #expect(again.records.map(\.id) == migrated.records.map(\.id))
        #expect(defaults.data(forKey: "grade_cache_2025Demo__0_teachingSystem") == legacy)
        defaults.set(Data("invalid".utf8), forKey: "academic_v1_2025Demo")
        #expect(throws: AcademicStore.StoreError.self) { try store.load(username: "2025Demo") }
    }

    @Test("全部和全学年查询只覆盖学制内已经开始的学期")
    func studyPeriodQueries() throws
    {
        // 2026–2027 学年第一学期。
        let december = Date(timeIntervalSince1970: 1_797_638_400)
        let username = "2023000000000"
        let study = StudyPeriod(username: username, date: december)
        let all = try AcademicImportRange().semesters(in: study)
        #expect(all.map { "\($0.year)-\($0.term)" } == [
            "2023-1", "2023-2", "2024-1", "2024-2", "2025-1", "2025-2", "2026-1"
        ])
        let current = try AcademicImportRange(year: 2026).semesters(in: study)
        #expect(current.map(\.term) == [1])
        let completed = try AcademicImportRange().semesters(in: StudyPeriod(username: username, duration: 2, date: december))
        #expect(completed.count == 4)
        #expect(completed.last == AcademicPeriod(year: 2024, term: 2))
        for (year, term) in [(2026, 2), (2027, 1), (2022, 1), (2024, 3)]
        {
            #expect(throws: (any Error).self) {
                try AcademicImportRange(year: year, term: term).semesters(in: study)
            }
        }
    }

    @Test("调整学制仅改变学业展示和统计范围，保留原始数据与查询时间")
    func visibleStudyPeriod() throws
    {
        var data = Academic()
        let user = "2023000000000"
        try data.importExams([exam()], year: 2024, term: 1, source: .cas, at: start)
        try data.importGrades([grade()], year: 2025, term: 2, source: .teachingSystem, at: start + 1)
        try data.importGrades([grade()], year: 2026, term: 2, source: .teachingSystem, at: start + 2)
        let short = data.filtered(to: StudyPeriod(username: user, duration: 2, date: start))
        #expect(short.exams.count == 1)
        #expect(short.courseGrades.isEmpty)
        #expect(short.queries.count == 1)
        let long = data.filtered(to: StudyPeriod(username: user, duration: 5, date: start))
        #expect(long.courseGrades.count == 1)
        #expect(long.lastQuery(kind: .grade, year: nil, term: nil) == start + 1)
        #expect(data.records.count == 3 && data.queries.count == 3)
    }

    @Test("一键导入先考试后成绩，限流后立即停下，重试只补未完成的学期")
    @MainActor func sequentialQueries() async throws
    {
        let importer = OneTimeImport()
        let periods = try AcademicImportRange().semesters(in: StudyPeriod(username: "202300000", date: start))
        var data = Academic()
        var calls: [OneTimeImport.Item] = []
        do {
            try await importer.process(semesters: periods, kind: nil) { item in
                calls.append(item)
                if calls.count == 10 { throw GradeQueryError.httpStatus(429) }
                if item.kind == .exam {
                    try data.importExams([], year: item.period.year, term: item.period.term, source: .cas, at: start)
                } else {
                    try data.importGrades([], year: item.period.year, term: item.period.term, source: .teachingSystem, at: start)
                }
            }
            Issue.record("限流时应停止整轮导入")
        } catch {
            #expect(error.localizedDescription.contains("频繁"))
        }
        #expect(calls.map(\.kind) == Array(repeating: .exam, count: 7) + Array(repeating: .grade, count: 3))
        #expect(data.queries.count == 9 && importer.completed.count == 9 && importer.total == 14)
        #expect(importer.canResume)
        let failed = calls.last
        calls = []
        try await importer.process(semesters: periods, kind: nil) { calls.append($0) }
        #expect(calls.count == 5 && calls.first == failed && calls.allSatisfy { $0.kind == .grade })
        #expect(importer.completed.count == 14 && importer.current == nil)
        #expect(!importer.canResume)
        importer.reset()
        #expect(importer.completed.isEmpty && importer.total == 0)
    }

    @Test("主动停止后保留已完成项，继续时不会跳过未保存的学期")
    @MainActor func resumeAfterStop() async throws
    {
        let job = OneTimeImport()
        let first = AcademicPeriod(year: 2025, term: 1)
        let second = AcademicPeriod(year: 2025, term: 2)
        let task = Task {
            try await job.process(semesters: [first, second], kind: .exam) { item in
                if item.period == second {
                    withUnsafeCurrentTask { $0?.cancel() }
                    try Task.checkCancellation()
                }
            }
        }
        do {
            _ = try await task.value
            Issue.record("停止后不应该进入成功状态")
        } catch is CancellationError {}
        #expect(job.canResume && job.completed.map(\.period) == [first])
        var retried: [AcademicPeriod] = []
        try await job.process(semesters: [first, second], kind: .exam) { retried.append($0.period) }
        #expect(retried == [second] && !job.canResume)
    }

    @Test("高级选项仅导入指定类型和学期，未开放的学期不影响后续项")
    @MainActor func selectedImports() async throws
    {
        let importer = OneTimeImport()
        for kind in AcademicQueryKind.allCases {
            importer.reset()
            var calls: [OneTimeImport.Item] = []
            try await importer.process(semesters: [AcademicPeriod(year: 2025, term: 2)], kind: kind) { calls.append($0) }
            #expect(calls == [.init(kind: kind, period: AcademicPeriod(year: 2025, term: 2))])
        }
        importer.reset()
        let periods = [AcademicPeriod(year: 2025, term: 1), AcademicPeriod(year: 2025, term: 2)]
        let unopened = try await importer.process(semesters: periods, kind: nil) { item in
            if item.kind == .exam && item.period.term == 1 { throw ExamQueryError.apiError("该学期未开放") }
        }
        #expect(unopened == ["25–26 一 · 考试"])
        #expect(importer.completed.count == 3 && importer.total == 4)
    }

    @Test("结果只显示本轮新增或更新，重复、旧成绩、空结果和手动记录均不混入")
    func importedChanges() throws
    {
        var data = Academic()
        try data.saveManualEntry(manualGrade("500"))
        try data.importExams([exam()], year: 2025, term: 2, source: .cas, at: start)
        try data.importGrades([grade()], year: 2025, term: 2, source: .teachingSystem, at: start)
        let baseline = data
        try data.importExams([exam()], year: 2025, term: 2, source: .shishanyouni, at: start + 1)
        try data.importGrades([grade()], year: 2025, term: 2, source: .shishanyouni, at: start + 2)
        try data.importGrades([], year: 2024, term: 2, source: .teachingSystem, at: start + 3)
        #expect(data.changes(since: baseline).records.isEmpty)
        try data.importGrades([grade("92"), grade("92")], year: 2025, term: 2, source: .teachingSystem, at: start + 4)
        let corrected = data.changes(since: baseline)
        #expect(corrected.exams.isEmpty && corrected.otherGrades.isEmpty)
        #expect(corrected.courseGrades.map(\.score) == ["92"])
        #expect(data.courseGrades.first?.recordID == baseline.courseGrades.first?.recordID)
        let beforeExams = data
        try data.importExams([exam("期中"), exam("期中"), exam()], year: 2025, term: 2, source: .cas, at: start + 5)
        let exams = data.changes(since: beforeExams)
        #expect(exams.exams.map(\.ksmc) == ["期中"] && exams.courseGrades.isEmpty)
        #expect(data.exams.count == 2 && data.courseGrades.count == 1)
    }

    @Test("全部学期按学年、学期倒序折叠，考试和成绩各自跳过空组")
    func semesterSections() throws
    {
        var data = Academic()
        for term in [1, 2] {
            try data.importGrades([grade()], year: 2025, term: term, source: .teachingSystem, at: start)
        }
        try data.importExams([exam("期中"), exam()], year: 2025, term: 2, source: .cas, at: start)
        try data.importExams([exam()], year: 2026, term: 1, source: .cas, at: start)
        try data.importGrades([], year: 2024, term: 1, source: .shishanyouni, at: start)
        let grades = data.sections(for: .grade)
        let exams = data.sections(for: .exam)
        #expect(grades.map(\.id.title) == ["25–26 二", "25–26 一"])
        #expect(exams.map(\.id.title) == ["26–27 一", "25–26 二"])
        #expect(data.sections(for: .grade, year: 2025, term: 0).count == 2)
        #expect(data.sections(for: .grade, year: 2025, term: 1).map(\.id.title) == ["25–26 一"])
        #expect(data.sections(for: .exam, year: 2025, term: 1).isEmpty)
        let linked = try #require(exams.last?.examRows())
        #expect(linked.count == 2)
        #expect(linked.allSatisfy { $0.record.id == grades.first?.courseGrades.first?.recordID })
    }

    @Test("手动考试和成绩均可先录入，明确关联后重启、学校重查不丢失")
    func manualEntryRoundTrip() throws
    {
        let suite = "manual-academic-tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AcademicStore(defaults: defaults)
        let period = AcademicPeriod(year: 2025, term: 2)
        let date = try #require(try exam().startTime)
        for gradeFirst in [false, true] {
            var data = Academic()
            var draft = ManualAcademicEntry(period: period, hasExam: !gradeFirst)
            draft.name = " 高等数学 "
            draft.start = date
            draft.end = date + 7200
            draft.score = gradeFirst ? " 525 " : ""
            let id = try data.saveManualEntry(draft)
            let first = try #require(data.records.first)
            let examID = first.exams.first?.id
            var edit = ManualAcademicEntry(period: period, record: first)
            edit.hasExam = true
            edit.start = date
            edit.end = date + 7200
            edit.location = " A101 "
            edit.seat = " 08 "
            edit.score = " 525 "
            edit.fullScore = "710"
            edit.isPinned = true
            let linked = try data.saveManualEntry(edit)
            if let examID { #expect(data.exams.first?.id == examID) }
            #expect(id == linked && data.records.count == 1)
            #expect(data.queries.isEmpty && data.courseGrades.isEmpty)
            #expect(data.sections(for: .grade).compactMap(\.schoolGrades).isEmpty)
            #expect(data.sections(for: .exam).flatMap(\.records).allSatisfy { $0.kind == .other })
            let sessionID = try #require(data.exams.first?.id)
            try data.importGrades([grade()], year: 2025, term: 2, source: .teachingSystem, at: start)
            try data.importExams([exam()], year: 2025, term: 2, source: .cas, at: start)
            try store.save(data, username: "owner")
            let restored = try store.load(username: "owner")
            #expect(try store.load(username: "someone-else").records.isEmpty)
            #expect(restored.records.count == 2 && restored.queries.count == 2)
            let record = try #require(restored.records.first { $0.id == id })
            let other = try #require(record.grade)
            let item = try #require(record.exams.first)
            #expect(record.kind == .other && record.name == "高等数学")
            #expect(item.source == .manual && item.querySource == nil)
            #expect(item.id == sessionID && item.startTime == date && item.endTime == date + 7200)
            #expect(item.location == "A101" && item.seatNumber == "08")
            #expect(other.source == .manual && other.querySource == nil && other.recordID == id)
            #expect(other.isPinned == true && other.scoreText == "525/710")
            #expect(other.score == "525" && other.gradePoint == nil && other.effectiveQuerySource == nil)
            #expect(other.xnm == "2025" && other.xqm == "2")
            #expect(restored.courseGrades.map(\.score) == ["90"])
            #expect(restored.otherGrades.map(\.score) == ["525"])
            #expect(restored.sections(for: .exam).first?.examRows().filter { $0.record.kind == .course }.count == 1)
        }
    }

    @Test("学校记录不可编辑，旧档案解码兼容，不能复活已删除的草稿")
    func lockedAndStaleRecords() throws
    {
        let period = AcademicPeriod(year: 2025, term: 2)
        var data = Academic()
        try data.importExams([exam()], year: 2025, term: 2, source: .cas, at: start)
        try data.importGrades([grade()], year: 2025, term: 2, source: .teachingSystem, at: start)
        let school = try #require(data.records.first)
        #expect(school.grade?.isPinned == nil && school.grade?.fullScore == nil)
        let forged = ManualAcademicEntry(period: period, record: school)
        #expect(throws: AcademicStore.StoreError.self) { try data.saveManualEntry(forged) }
        let a = try data.saveManualEntry(manualGrade("合格"))
        let b = try data.saveManualEntry(manualGrade("520"))
        #expect(a != b)
        let record = try #require(data.records.last)
        let stale = ManualAcademicEntry(period: period, record: record)
        try data.delete(.grade(record))
        #expect(throws: AcademicStore.StoreError.self) { try data.saveManualEntry(stale) }
        #expect(data.otherGrades.map(\.cj) == ["合格"] && data.queries.count == 2)
        #expect(data.exams.count == 1 && data.courseGrades.count == 1)
    }

    @Test("本地删除仅移除指定场次或总评，重查可恢复，不改查询时间")
    func deleteSchoolItem() throws
    {
        var data = Academic()
        try data.importExams([exam("期中"), exam()], year: 2025, term: 2, source: .cas, at: start)
        try data.importGrades([grade()], year: 2025, term: 2, source: .teachingSystem, at: start)
        let record = try #require(data.records.first)
        let midterm = try #require(record.exams.first)
        let final = try #require(record.exams.last)
        let queries = data.queries
        try data.delete(.exam(record, midterm))
        #expect(data.exams.map(\.id) == [final.id] && data.courseGrades.count == 1)
        #expect(throws: AcademicStore.StoreError.self) { try data.delete(.exam(record, midterm)) }
        try data.delete(.grade(record))
        #expect(data.courseGrades.isEmpty && data.exams.map(\.id) == [final.id])
        #expect(throws: AcademicStore.StoreError.self) { try data.delete(.grade(record)) }
        #expect(data.queries == queries)
        try data.importGrades([grade()], year: 2025, term: 2, source: .shishanyouni, at: start + 1)
        try data.importExams([exam("期中"), exam()], year: 2025, term: 2, source: .cas, at: start + 2)
        #expect(data.records.count == 1 && data.records.first?.id == record.id)
        #expect(data.exams.count == 2 && data.courseGrades.count == 1)
        let restored = try #require(data.records.first)
        let refreshedQueries = data.queries
        for exam in restored.exams { try data.delete(.exam(restored, exam)) }
        #expect(data.exams.isEmpty && data.courseGrades.count == 1)
        try data.delete(.grade(restored))
        #expect(data.records.isEmpty && data.queries == refreshedQueries)
    }

    @Test("单场考试可置顶，学期仍保留原场次，跨来源重导和重启保留标记")
    func pinnedSchoolExam() throws
    {
        var data = Academic()
        let midterm = try exam("期中")
        #expect(!midterm.isPinned)
        try data.importExams([midterm, exam()], year: 2025, term: 2, source: .cas, at: start)
        try data.importGrades([grade()], year: 2025, term: 2, source: .teachingSystem, at: start)
        let original = data
        let record = try #require(data.records.first)
        let session = try #require(record.exams.first)
        try data.setPinned(true, for: .exam(record, session))
        #expect(data.queries == original.queries && data.changes(since: original).records.isEmpty)
        try data.importExams([exam("期中"), exam()], year: 2025, term: 2, source: .shishanyouni, at: start + 10)
        var restored = try JSONDecoder().decode(Academic.self, from: JSONEncoder().encode(data))
        let semester = try #require(restored.sections(for: .exam).first)
        #expect(semester.examRows(pinnedOnly: true).map(\.exam.id) == [session.id])
        #expect(semester.examRows().count == 2 && restored.exams.count == 2)
        #expect(restored.courseGrades.first?.isPinned != true)
        try restored.setPinned(false, for: .exam(record, session))
        #expect(restored.exams.allSatisfy { !$0.isPinned })
        try restored.delete(.exam(record, session))
        #expect(throws: AcademicStore.StoreError.self) {
            try restored.setPinned(true, for: .exam(record, session))
        }
        #expect(restored.exams.count == 1 && restored.courseGrades.count == 1)
    }

    @Test("手动考试的置顶与成绩独立，编辑和删除成绩不会取消考试置顶")
    func pinnedManualExam() throws
    {
        var data = Academic()
        var draft = manualGrade("535")
        draft.hasExam = true
        try data.saveManualEntry(draft)
        let original = try #require(data.records.first)
        let exam = try #require(original.exams.first)
        try data.setPinned(true, for: .exam(original, exam))
        var edited = ManualAcademicEntry(period: draft.period, record: data.records.first)
        edited.name = "大学英语六级"
        try data.saveManualEntry(edited)
        let record = try #require(data.records.first)
        #expect(record.grade?.isPinned != true)
        #expect(record.exams.first?.isPinned == true && record.exams.first?.id == exam.id)
        try data.delete(.grade(record))
        #expect(data.exams.first?.isPinned == true && data.otherGrades.isEmpty)
    }

    @Test("没有组成、空明细和仅含总评时都使用原成绩预览，只有真实分项才算已导入")
    func cachedGradeBreakdown() throws
    {
        var item = try grade()
        let overall = GradeComponent(name: "总评", percentageText: "100%", scoreText: "90")
        let blank = GradeComponent(name: "平时", percentageText: "20%", scoreText: "")
        let detail = GradeComponent(name: "期末", percentageText: "80%", scoreText: "88")
        #expect(item.detailComponents.isEmpty)
        item.components = []
        #expect(item.detailComponents.isEmpty)
        item.components = [overall, blank]
        #expect(item.detailComponents.isEmpty)
        item.components = [overall, detail]
        #expect(item.detailComponents == [detail])
    }

    @Test("学业搜索按场次、名称、课程号和学期过滤，清空后保留完整记录")
    func academicSearch() throws
    {
        var data = Academic()
        var midterm = try exam("期中")
        midterm.cdmc = "C202"
        try data.importExams([midterm, exam()], year: 2025, term: 2, source: .cas, at: start)
        try data.importGrades([grade()], year: 2025, term: 2, source: .teachingSystem, at: start)
        try data.importGrades([grade()], year: 2024, term: 1, source: .teachingSystem, at: start)
        var other = manualGrade("561", name: "CET-6")
        other.hasExam = true
        try data.saveManualEntry(other)
        #expect(data.sections(for: .exam, search: "期中").first?.examRows().map(\.exam.id) == [data.exams[0].id])
        #expect(data.sections(for: .exam, search: " c202 ").first?.examRows().count == 1)
        #expect(data.sections(for: .exam, search: "数学").first?.examRows().count == 2)
        #expect(data.sections(for: .grade, search: "001").count == 2)
        #expect(data.sections(for: .grade, year: 2024, term: 1, search: "数学").count == 1)
        #expect(data.sections(for: .grade, search: "cet").first?.manualGrades.count == 1)
        #expect(data.sections(for: .exam, search: "CET").first?.examRows().count == 1)
        #expect(data.sections(for: .grade, search: "物理").isEmpty)
        #expect(data.sections(for: .exam, search: "  ").first?.examRows().count == 3)
        #expect(data.exams.count == 3 && data.courseGrades.count == 2)
    }

    @Test("手动成绩置顶后仍在所属学期，只有置顶项的学期也保留")
    func manualGradesBySemester() throws
    {
        var data = Academic()
        try data.importGrades([grade()], year: 2025, term: 2, source: .teachingSystem, at: start)
        try data.saveManualEntry(manualGrade("540"))
        var pinned = manualGrade("610", name: "四级")
        pinned.isPinned = true
        try data.saveManualEntry(pinned)
        pinned.period = AcademicPeriod(year: 2024, term: 1)
        try data.saveManualEntry(pinned)
        let sections = data.sections(for: .grade)
        #expect(sections.count == 2)
        #expect(sections.first?.manualGrades.map(\.name) == ["六级", "四级"])
        #expect(sections.first?.courseGrades.count == 1 && sections.first?.records.count == 3)
        #expect(sections.flatMap(\.manualGrades).filter { $0.grade?.isPinned == true }.count == 2)
        let earlier = try #require(sections.last?.manualGrades.first)
        #expect(earlier.grade?.isPinned == true && earlier.grade?.countsTowardGPA == false)
        try data.setPinned(false, for: .grade(earlier))
        #expect(data.sections(for: .grade).last?.manualGrades.first?.grade?.isPinned == false)
        #expect(throws: AcademicStore.StoreError.self) {
            try data.setGradeIncludedInGPA(true, recordID: earlier.id)
        }
    }

    @Test("校内成绩置顶和 GPA 勾选按修读记录保存，切换学期、学校改分和重载后仍独立")
    func gradePreferences() throws
    {
        let suite = "grade-preferences.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AcademicStore(defaults: defaults)
        var data = Academic()
        try data.importExams([exam()], year: 2025, term: 2, source: .cas, at: start)
        for term in 1...2 {
            try data.importGrades([grade()], year: 2025, term: term, source: .shishanyouni, at: start)
        }
        let record = try #require(data.sections(for: .grade, year: 2025, term: 2).first?.records.first)
        #expect(record.grade?.countsTowardGPA == true && record.grade?.includedInGPA == nil)
        let original = data
        try data.setPinned(true, for: .grade(record))
        try data.setGradeIncludedInGPA(false, recordID: record.id)
        #expect(data.changes(since: original).records.isEmpty && data.queries == original.queries)
        #expect(data.exams.first?.isPinned == false)
        try data.importGrades([grade("93")], year: 2025, term: 2, source: .teachingSystem, at: start + 1)
        try store.save(data, username: "owner")
        var restored = try AcademicStore(defaults: defaults).load(username: "owner")
        #expect(try store.load(username: "different").records.isEmpty)
        let otherTerm = try #require(restored.sections(for: .grade, year: 2025, term: 1).first?.courseGrades.first)
        #expect(otherTerm.countsTowardGPA && otherTerm.isPinned != true)
        let sameTerm = try #require(restored.sections(for: .grade, year: 2025, term: 2).first?.courseGrades.first)
        #expect(sameTerm.recordID == record.id && sameTerm.isPinned == true && !sameTerm.countsTowardGPA)
        #expect(sameTerm.cj == "93")
        let selected = restored.sections(for: .grade).compactMap(\.selectedGrades)
        #expect(selected.flatMap(\.courseGrades).map(\.id) == [otherTerm.id])
        let analysis = AIAnalysis.collectGradeData(restored.courseGrades)
        #expect(analysis.flatMap(\.grades).map(\.id) == [otherTerm.id])
        #expect(analysis.first?.gpa == otherTerm.gpa)
        try restored.setGradeIncludedInGPA(true, recordID: record.id)
        #expect(restored.courseGrades.filter(\.countsTowardGPA).count == 2)
        #expect(restored.sections(for: .grade, search: "数学").flatMap(\.records).count == 2)
        try restored.setPinned(false, for: .grade(record))
        #expect(restored.courseGrades.allSatisfy { $0.isPinned != true })
        try restored.delete(.grade(record))
        #expect(throws: AcademicStore.StoreError.self) { try restored.setPinned(true, for: .grade(record)) }
        #expect(throws: AcademicStore.StoreError.self) {
            try restored.setGradeIncludedInGPA(false, recordID: record.id)
        }
    }

    @Test("成绩组成只补缺失项，逐门保存，限流停止后从原课程继续")
    @MainActor func importGradeComponents() async throws
    {
        let job = OneTimeImport()
        var data = Academic()
        let batch = try [grade(), grade("84", code: "002", section: "B"), grade("72", code: "003", section: "C")]
        let ids = try data.importGrades(batch + [batch[0]], year: 2025, term: 2, source: .shishanyouni, at: start)
        #expect(ids.count == 3)
        let detail = [GradeComponent(name: "平时", percentageText: "20%", scoreText: "82")]
        try data.saveComponents(detail, for: data.courseGrades[0])
        try data.saveManualEntry(manualGrade("550"))
        let before = data.queries
        var calls: [String] = []
        do {
            try await job.processComponents(data.courseGrades + data.otherGrades) { grade in
                calls.append(grade.jxb_id)
                if grade.jxb_id == "C" { throw GradeQueryError.httpStatus(429) }
                try data.saveComponents(detail, for: grade)
            }
            Issue.record("限流应中断明细查询")
        } catch GradeQueryError.httpStatus(429) {}
        #expect(calls == ["B", "C"] && job.canResume && job.savedComponents == 1)
        #expect(job.componentProgress?.done == 1 && job.componentProgress?.total == 2)
        var restored = try JSONDecoder().decode(Academic.self, from: JSONEncoder().encode(data))
        try await job.processComponents(restored.courseGrades) { grade in
            calls.append(grade.jxb_id)
            try restored.saveComponents(detail, for: grade)
        }
        #expect(calls == ["B", "C", "C"] && !job.canResume && job.savedComponents == 2)
        #expect(restored.courseGrades.allSatisfy { $0.components == detail })
        #expect(restored.queries == before)
        job.reset()
        try await job.processComponents(restored.courseGrades) { _ in Issue.record("不能重复查询已有明细") }
        #expect(job.componentSummary == nil)
        try restored.importGrades([grade("93")], year: 2025, term: 2, source: .teachingSystem, at: start + 3)
        try await job.processComponents(restored.courseGrades) { grade in
            #expect(grade.jxb_id == "A")
            try restored.saveComponents(detail, for: grade)
        }
        #expect(job.savedComponents == 1 && restored.courseGrades.allSatisfy { $0.components == detail })
    }

    @Test("重新导入会刷新已有组成，中断续查只处理本轮未完成的课程")
    @MainActor func refreshGradeComponents() async throws
    {
        let job = OneTimeImport()
        var data = Academic()
        try data.importGrades([grade(), grade(code: "002", section: "B")],
                              year: 2025, term: 2, source: .teachingSystem, at: start)
        let old = [GradeComponent(name: "平时", percentageText: "20%", scoreText: "82")]
        let new = [GradeComponent(name: "平时", percentageText: "20%", scoreText: "90")]
        for grade in data.courseGrades { try data.saveComponents(old, for: grade) }
        let before = data
        var calls: [String] = []
        do {
            try await job.processComponents(data.courseGrades, refresh: true) { grade in
                calls.append(grade.jxb_id)
                if grade.jxb_id == "B" { throw GradeQueryError.httpStatus(429) }
                try data.saveComponents(new, for: grade)
            }
            Issue.record("限流应中断刷新")
        } catch GradeQueryError.httpStatus(429) {}
        #expect(data.courseGrades.map(\.components) == [new, old])
        #expect(data.changes(since: before).courseGrades.map(\.jxb_id) == ["A"])
        try await job.processComponents(data.courseGrades, refresh: true) { grade in
            calls.append(grade.jxb_id)
            try data.saveComponents(new, for: grade)
        }
        #expect(calls == ["A", "B", "B"])
        #expect(job.savedComponents == 2 && data.courseGrades.allSatisfy { $0.components == new })
        #expect(data.changes(since: before).courseGrades.count == 2)
        job.reset()
        let updated = data
        try await job.processComponents(data.courseGrades, refresh: true) { grade in
            try data.saveComponents(new, for: grade)
        }
        #expect(job.savedComponents == 2 && data.changes(since: updated).records.isEmpty)
    }

    @Test("无教学班号或未提供明细的课程不阻止后续课程")
    @MainActor func unavailableGradeComponents() async throws
    {
        let job = OneTimeImport()
        var data = Academic()
        try data.importGrades([grade(section: nil), grade(code: "002", section: "B"), grade(code: "003", section: "C")],
                              year: 2025, term: 1, source: .teachingSystem, at: start)
        var calls: [String] = []
        try await job.processComponents(data.courseGrades) { grade in
            calls.append(grade.jxb_id)
            if grade.jxb_id == "B" { throw GradeQueryError.invalidDetailHTML }
        }
        #expect(calls == ["B", "C"] && job.savedComponents == 1)
        #expect(job.componentSummary?.contains("2 门课暂无可用明细") == true)
    }

    @Test("旧版手动总评没有满分和置顶字段时仍能查看与补录")
    func legacyManualGrade() throws
    {
        var data = Academic()
        let id = try data.saveManualEntry(manualGrade("合格"))
        // 省略新增的两个可选字段，模拟旧版存档。
        data.records[0].grade?.isPinned = nil
        let legacy = try JSONEncoder().encode(data)
        var restored = try JSONDecoder().decode(Academic.self, from: legacy)
        let item = try #require(restored.records.first)
        #expect(item.id == id && item.grade?.source == .manual && item.grade?.scoreText == "合格")
        var draft = ManualAcademicEntry(period: item.period, record: item)
        #expect(!draft.isPinned && draft.fullScore.isEmpty && !draft.hasExam)
        draft.isPinned = true
        try restored.saveManualEntry(draft)
        #expect(restored.records.count == 1 && restored.otherGrades.first?.isPinned == true)
    }

    @Test("手动修改保持标识和学期一致，置顶不重复，删除只影响所选部分")
    func editPinDelete() throws
    {
        for kind in AcademicQueryKind.allCases {
            var data = Academic()
            var entry = manualGrade("510")
            entry.hasExam = true
            let id = try data.saveManualEntry(entry)
            let original = try #require(data.records.first)
            var edit = ManualAcademicEntry(period: original.period, record: original)
            edit.period = AcademicPeriod(year: 2024, term: 1)
            edit.name = "大学英语六级"
            edit.score = "600"
            edit.fullScore = "710"
            edit.isPinned = true
            try data.saveManualEntry(edit)
            let saved = try #require(data.records.first)
            #expect(saved.id == id && saved.grade?.recordID == id && saved.exams.first?.id == original.exams.first?.id)
            #expect(saved.exams.first?.kcmc == edit.name && saved.grade?.kcmc == edit.name)
            #expect(saved.grade?.xnm == "2024" && saved.grade?.xqm == "1")
            #expect(saved.grade?.scoreText == "600/710")
            let section = try #require(data.sections(for: .grade).first)
            #expect(section.schoolGrades == nil && section.manualGrades.count == 1)
            let examItem = AcademicItem.exam(saved, try #require(saved.exams.first))
            try data.delete(kind == .exam ? examItem : .grade(saved))
            #expect(data.records.count == 1 && data.queries.isEmpty)
            #expect(data.exams.isEmpty == (kind == .exam))
            #expect(data.otherGrades.isEmpty == (kind == .grade))
            try data.delete(kind == .exam ? .grade(saved) : examItem)
            #expect(data.records.isEmpty)
        }
    }

    @Test("手动录入拒绝无效时间、满分和空输入")
    func manualEntryValidation() throws
    {
        var data = Academic()
        let date = try #require(try exam().startTime)
        for end in [date - 60, date, date + 10, date + 86_400] {
            var draft = manualGrade("610")
            draft.hasExam = true
            draft.start = date
            draft.end = end
            #expect(throws: AcademicStore.StoreError.self) { try data.saveManualEntry(draft) }
        }
        for (name, score, max) in [(" ", "500", ""), ("六级", "\n", ""), ("六级", "712", "710"),
                                   ("六级", "12", "0"), ("六级", "-1", ""), ("六级", "合格", "100")] {
            var draft = manualGrade(score, name: name)
            draft.fullScore = max
            #expect(throws: AcademicStore.StoreError.self) { try data.saveManualEntry(draft) }
        }
        #expect(data.records.isEmpty && data.queries.isEmpty)
    }

    @Test("勾选影响统计和导出的课程，其他考试只展示分数，空学期不导出")
    func gradeSelection() throws
    {
        var data = Academic()
        let period = AcademicPeriod(year: 2025, term: 2)
        try data.importGrades([grade("90"), grade("75", code: "002", section: "B")],
                              year: 2025, term: 2, source: .shishanyouni, at: start)
        try data.importGrades([grade()], year: 2025, term: 1, source: .teachingSystem, at: start)
        try data.saveManualEntry(manualGrade("625", period: period))
        for record in data.records.filter({ $0.kind == .course }).dropFirst() {
            try data.setGradeIncludedInGPA(false, recordID: record.id)
        }
        let selected = data.sections(for: .grade).compactMap(\.selectedGrades)
        #expect(selected.map(\.id) == [period])
        #expect(selected.flatMap(\.manualGrades).compactMap { $0.grade?.cj } == ["625"])
        let stats = GPAnalysisViewModel(sections: selected)
        #expect(stats.overall.courseCount == 1 && stats.overall.totalCredits == 3 && stats.overall.gpa == 4)
        #expect(stats.semesters.map(\.period.title) == ["25–26 二"])
        #expect(data.courseGrades.count == 3)
    }

    @Test("分析沿用学业分组，按时间正序排列，跳过仅有其他成绩的学期")
    func analysisUsesSections() throws
    {
        var data = Academic()
        try data.importGrades([grade("70")], year: 2025, term: 2, source: .teachingSystem, at: start)
        try data.importGrades([grade("95")], year: 2024, term: 1, source: .shishanyouni, at: start)
        try data.saveManualEntry(manualGrade("620", period: AcademicPeriod(year: 2025, term: 1)))
        let sections = data.sections(for: .grade)
        let analysis = GPAnalysisViewModel(sections: sections)
        #expect(analysis.semesters.map(\.period.title) == ["24–25 一", "25–26 二"])
        #expect(analysis.overall.courseCount == 2 && analysis.overall.totalCredits == 6)
        #expect(analysis.overall.averageScore == 82.5)
        #expect(analysis.distribution.map(\.count) == [1, 0, 1, 0, 0])
        for record in data.records where record.kind == .course {
            try data.setGradeIncludedInGPA(false, recordID: record.id)
        }
        let none = GPAnalysisViewModel(sections: data.sections(for: .grade).compactMap(\.selectedGrades))
        #expect(none.semesters.isEmpty && none.overall.courseCount == 0)
    }

    @Test("默认导入全部学期，可指定学期，不允许脱离学年单独选择第一、第二学期")
    func querySelection() throws
    {
        let study = StudyPeriod(username: "202300000", date: start)
        let selected = AcademicImportRange(year: 2025, term: 2)
        #expect(AcademicImportRange().title == "全部学期")
        #expect(try selected.semesters(in: study) == [AcademicPeriod(year: 2025, term: 2)])
        #expect(throws: AcademicStore.StoreError.self) {
            try AcademicImportRange(term: 2).semesters(in: study)
        }
    }

    @Test("查询滚轮支持全年、仅有第一学期的学年和学制缩短")
    func changeQueryYear()
    {
        let study = StudyPeriod(username: "202300000", duration: 5, date: start)
        var range = AcademicImportRange()
        range.selectYear(2025, in: study)
        #expect(range.year == 2025 && range.term == nil)
        range.term = 2
        range.selectYear(2026, in: study)
        #expect(range.year == 2026 && range.term == 1)
        range.selectYear(2026, in: StudyPeriod(username: "202300000", duration: 2, date: start))
        #expect(range.year == 2024 && range.term == 2)
        range.selectYear(nil, in: study)
        #expect(range == AcademicImportRange())
    }

    @Test("考试时间兼容学校返回的星期注记和不同横线，缺少时间时不推测")
    func examTimes() throws
    {
        let reference = try exam()
        for time in ["2026-06-15(星期一)(08:00－10:00)", "2026-06-15(08:00 — 10:00)", "2026-06-15(08:00–10:00)", "2026-06-15"] {
            let json = ["kcmc": "高等数学", "ksmc": "期末", "kssj": time]
            let decoded = try JSONDecoder().decode(Exam.self, from: JSONEncoder().encode(json))
            #expect(decoded.examDate == "2026-06-15")
            if time == "2026-06-15" {
                #expect(decoded.startTime == nil && decoded.endTime == nil && decoded.examTime.isEmpty)
            } else {
                #expect(decoded.startTime == reference.startTime && decoded.endTime == reference.endTime)
            }
        }
    }

    @Test("同一学期未开始的场次由近到远，已开始的按时间倒序")
    func examOrder() throws
    {
        var data = Academic()
        let period = AcademicPeriod(year: 2025, term: 2)
        let date = try #require(try exam().startTime)
        for hours in [-3, 5, -1, 2] {
            let time = date + Double(hours * 3600)
            var entry = ManualAcademicEntry(period: period)
            entry.name = String(hours)
            entry.start = time
            entry.end = time + 1800
            try data.saveManualEntry(entry)
        }
        let section = try #require(data.sections(for: .exam).first)
        #expect(section.examRows(now: date).map(\.record.name) == ["2", "5", "-1", "-3"])
    }

    @Test("选历史学期手动录入时，默认日期落在对应学期")
    func manualPeriodChoices()
    {
        let study = StudyPeriod(username: "2023000000000", duration: 5, date: start)
        let periods = AcademicPeriod.options(in: study)
        #expect(periods.count == 7 && periods.first?.title == "26–27 一")
        let calendar = Calendar(identifier: .gregorian)
        for period in periods {
            let date = period.initialExamStart(now: start)
            let inferred = StudyPeriod.currentSemester(on: date, calendar: calendar)
            #expect(inferred.year == period.year && inferred.term == period.term)
            #expect(calendar.component(.hour, from: date) == 9)
        }
    }
}
