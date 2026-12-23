import Foundation
import Combine

/// 先按所选来源导入考试和总评，再通过教务系统补齐成绩组成。每次保存后才进入下一项。
@MainActor
final class OneTimeImport: ObservableObject
{
    enum Mode {
        case records
        case recordsWithComponents
        case refreshComponents
    }

    struct Item: Hashable
    {
        let kind: AcademicQueryKind
        let period: AcademicPeriod

        var title: String { "\(period.title) · \(kind.title)" }
    }

    @Published private(set) var current: Item?
    @Published private(set) var completed: Set<Item> = []
    /// 学校明确返回「学期未开放」的项：本轮已经处理过（跳过），不能让它把 canResume 拖成恒真。
    @Published private(set) var unavailable: Set<Item> = []
    private(set) var total = 0
    private var original: Academic?

    @Published private(set) var componentProgress: (course: String, done: Int, total: Int)?
    private var gradeIDs = Set<UUID>()
    private var skippedComponents = Set<String>()
    private var savedComponentIDs = Set<String>()
    var savedComponents: Int { savedComponentIDs.count }

    /// 已完成 + 已跳过的未开放项数；进度条据此走到 100%。
    var processedCount: Int { completed.count + unavailable.count }
    var hasUnavailable: Bool { !unavailable.isEmpty }
    var unavailableTitles: [String] { unavailable.map(\.title).sorted() }

    var canResume: Bool { componentProgress != nil || (processedCount > 0 && processedCount < total) }

    var componentSummary: String? {
        guard savedComponents > 0 || !skippedComponents.isEmpty else { return nil }
        var text = "已保存 \(savedComponents) 门课的成绩组成。"
        if !skippedComponents.isEmpty { text += "另有 \(skippedComponents.count) 门课暂无可用明细。" }
        return text
    }

    func reset()
    {
        original = nil
        current = nil
        completed.removeAll()
        unavailable.removeAll()
        total = 0
        componentProgress = nil
        gradeIDs.removeAll()
        skippedComponents.removeAll()
        savedComponentIDs.removeAll()
    }

    func changes(in academic: Academic) -> Academic
    {
        guard let original else { return Academic() }
        return academic.changes(since: original)
    }

    func run(user: User, source: AcademicSource, kind: AcademicQueryKind?, range: AcademicImportRange,
             mode: Mode, login: AcademicLogin, mfa: ShishanyouniV3MFAProvider?) async throws
    {
        let username = user.account.school_id
        let study = user.account.studyPeriod
        guard !username.isEmpty else { throw ShishanyouniV3Error.loginRequired }
        guard source != .manual else { throw ShishanyouniV3Error.invalidParameters }
        guard mode == .records || source == .direct else {
            throw ShishanyouniV3Error.business("狮山有你无法导入成绩组成，请选择学校直连。")
        }
        let semesters = try range.semesters(in: study)
        if original == nil { original = user.academic }
        var cookies: [AcademicQueryKind: String] = [:]
        func checkAccount() throws {
            try Task.checkCancellation()
            guard user.account.school_id == username, user.account.studyPeriod == study else { throw CancellationError() }
        }

        func session(for kind: AcademicQueryKind) async throws -> String {
            if let cookie = cookies[kind] { return cookie }
            let cookie = try await login.login(kind, username: username,
                                               password: user.account.encryptedPasswordSchool,
                                               requiresPasswordReentry: user.account.requiresPasswordReentry)
            try checkAccount()
            guard !cookie.isEmpty else { throw GradeQueryError.sessionUnavailable }
            cookies[kind] = cookie
            return cookie
        }

        // 续查沿用已跳过的未开放项；主动重新开始（或重新检查未开放学期）则重新尝试它们。
        prepareForRun()
        componentProgress = nil
        _ = try await process(semesters: semesters, kind: kind) { item in
            try checkAccount()

            let year = String(item.period.year)
            let term = String(item.period.term)
            let password = user.account.encryptedPasswordShishanyouni
            switch item.kind {
            case .exam:
                let exams: [Exam]
                if source == .direct {
                    let cookie = try await session(for: .exam)
                    exams = try await ExamAPI().fetchExams(cookie: cookie, xnm: year, term: term)
                } else {
                    exams = try await ExamAPI().fetchExamsFromShishanyouni(
                        username: username, encryptedPassword: password, xnm: year, xqm: term, mfa: mfa
                    )
                }
                try checkAccount()
                try user.saveExams(exams, username: username, period: item.period,
                                   source: source == .direct ? .cas : .shishanyouni)
            case .grade:
                let grades: [Grade]
                if source == .direct {
                    let cookie = try await session(for: .grade)
                    grades = try await GradeAPI().fetchGradesFromTeachingSystem(cookie: cookie, xnm: year, term: term)
                } else {
                    grades = try await GradeAPI().fetchSemesterGrades(
                        username: username, encryptedPassword: password, xnm: year, xqm: term, mfa: mfa
                    )
                }
                try checkAccount()
                let saved = try user.saveGrades(grades, username: username, period: item.period,
                                                source: source == .direct ? .teachingSystem : .shishanyouni)
                gradeIDs.formUnion(saved)
            }
        }

        if mode != .records && kind != .exam {
            let grades = user.academic.records.filter { gradeIDs.contains($0.id) }.compactMap(\.grade)
            try await processComponents(grades, refresh: mode == .refreshComponents) { grade in
                try checkAccount()
                let cookie = try await session(for: .grade)
                let result = try await GradeAPI().fetchGradeComponents(for: grade, cookie: cookie, account: username)
                try checkAccount()
                try user.saveGradeComponents(result, for: grade, username: username)
            }
        }
        if !unavailable.isEmpty {
            throw ShishanyouniV3Error.business(unavailableTitles.joined(separator: "、") + "未开放。")
        }
    }

    /// 主动开始新一轮导入时重新检查未开放学期；硬错误后的续查不重试已跳过的项。
    func prepareForRun()
    {
        if !canResume { unavailable.removeAll() }
    }

    /// 仅在本次 Sheet 中续查未完成项。主动重新导入时仍会检查学校是否更正了成绩。
    @discardableResult
    func process(semesters: [AcademicPeriod], kind: AcademicQueryKind?,
                 perform: (Item) async throws -> Void) async throws -> [String]
    {
        let kinds = kind.map { [$0] } ?? [.exam, .grade]
        let plan = kinds.flatMap { kind in semesters.map { Item(kind: kind, period: $0) } }
        total = plan.count
        var unavailable: [String] = []
        for item in plan where !completed.contains(item) && !self.unavailable.contains(item) {
            try Task.checkCancellation()
            current = item
            do {
                try await perform(item)
                completed.insert(item)
            } catch {
                try Task.checkCancellation()
                let message = error.localizedDescription
                guard message.contains("学期"), message.contains("未开放") else { throw error }
                self.unavailable.insert(item)
                unavailable.append(item.title)
            }
        }
        current = nil
        return unavailable
    }

    /// 强制重查也只刷新一次，断点续查时跳过本轮已处理的课程。
    func processComponents(_ grades: [Grade], refresh: Bool = false, perform: (Grade) async throws -> Void) async throws
    {
        let pending = grades.filter {
            $0.source != .manual && (refresh || $0.detailComponents.isEmpty)
                && !savedComponentIDs.contains($0.id) && !skippedComponents.contains($0.id)
        }
        let total = savedComponents + skippedComponents.count + pending.count
        var requested = false
        for grade in pending {
            componentProgress = (grade.kcmc, savedComponents + skippedComponents.count, total)
            try Task.checkCancellation()
            guard grade.canQueryComponents else { skippedComponents.insert(grade.id); continue }
            // 明细接口一次只能查一门，串行并留出间隔。限流、断网、登录失效均交给用户续查。
            if requested { try await Task.sleep(for: .milliseconds(250)) }
            requested = true
            do {
                try await perform(grade)
                savedComponentIDs.insert(grade.id)
            } catch GradeQueryError.invalidDetailHTML {
                skippedComponents.insert(grade.id)
            }
        }
        componentProgress = nil
    }
}
