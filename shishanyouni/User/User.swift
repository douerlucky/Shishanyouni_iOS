//
//  User.swift
//  shishanyouni
//
//  Created by douer_lucky on 2026/12/19.
//

import Foundation
import Combine

@MainActor
final class User: ObservableObject
{
    @Published var account: Account
    @Published private(set) var academic = Academic()
    /// 本地学业档案读取失败时的提示。非 nil 时页面必须显示错误态，不能伪装成「暂无成绩」。
    @Published private(set) var academicLoadError: String?
    /// 旧版缓存迁移时被跳过的条目数提示。
    @Published private(set) var academicLoadWarning: String?
    let curriculum = CurriculumStore.shared
    let schedule = EventStore.shared

    /// 展示和统计使用当前在校范围，持久化仍写入完整档案。
    var visibleAcademic: Academic { academic.filtered(to: account.studyPeriod) }

    /// 跨过 2 月或 9 月的边界时，学号和学制本身没有变化，也要通知学业页面。
    func refreshStudyPeriodIfNeeded()
    {
        let period = account.studyPeriod
        guard period != curriculum.studyPeriod else { return }
        objectWillChange.send()
        curriculum.updateStudyPeriod(period)
    }

    // 以下模块的类型定义完成后再接入。
    // let health = Health()
    // let life = Life()
    // let preferences = Preferences()

    private let academicStore: AcademicStore
    private var academicOwner: String?
    private var accountChanges: AnyCancellable?
    private var schoolIDChanges: AnyCancellable?

    init(account: Account = Account(), academicStore: AcademicStore = AcademicStore())
    {
        self.account = account
        self.academicStore = academicStore

        // 让观察 User 的页面也能收到学号、昵称和绑定状态等变化。
        accountChanges = $account
            .map(\.objectWillChange)
            .switchToLatest()
            .sink { [weak self] in self?.objectWillChange.send() }

        // 使用发布的新学号，不在 @Published 的 willSet 阶段回读旧值。
        schoolIDChanges = $account
            .map(\.$school_id)
            .switchToLatest()
            .removeDuplicates()
            .sink { [weak self] in self?.loadAcademic(username: $0) }
    }

    private func loadAcademic(username: String)
    {
        do {
            apply(try academicStore.loadResult(username: username), username: username)
        } catch {
            // 不把读失败的空档案写回磁盘，也不展示上一个用户的记录。
            academicOwner = nil
            academic = Academic()
            academicLoadError = error.localizedDescription
            academicLoadWarning = nil
        }
    }

    private func apply(_ result: AcademicStore.LoadResult, username: String)
    {
        academic = result.academic
        academicOwner = username
        academicLoadError = nil
        academicLoadWarning = result.migrationFailures > 0
            ? "有 \(result.migrationFailures) 条旧版学业缓存因学期信息无效未能迁移，其余记录已保留。"
            : nil
    }

    /// 读失败后重试：重新从本地存储读取当前账号的学业档案。
    func retryLoadAcademic()
    {
        loadAcademic(username: account.school_id)
    }

    /// 读失败后的找回：备份损坏数据，再按旧版缓存重放；返回可直接展示的结果文案。
    @discardableResult
    func recoverAcademic() -> String
    {
        let username = account.school_id
        do {
            let result = try academicStore.recover(username: username)
            apply(result, username: username)
            if result.academic.records.isEmpty {
                return "未找到可恢复的旧版缓存，本地学业档案已重置。损坏的原始数据已备份，请重新从学校导入。"
            }
            return "已从旧版缓存恢复 \(result.academic.records.count) 条记录。"
        } catch {
            academicLoadError = error.localizedDescription
            return "找回失败：\(error.localizedDescription)"
        }
    }

    @discardableResult
    private func updateAcademic<T>(username: String, _ update: (inout Academic) throws -> T) throws -> T
    {
        guard !username.isEmpty, username == account.school_id else { throw CancellationError() }
        if academicOwner != username { loadAcademic(username: username) }
        guard academicOwner == username else { throw AcademicStore.StoreError.readFailed }
        var next = academic
        let result = try update(&next)
        try academicStore.save(next, username: username)
        academic = next
        return result
    }

    func saveManualEntry(_ entry: ManualAcademicEntry, username: String) throws -> UUID
    {
        guard account.studyPeriod.contains(year: entry.period.year, term: entry.period.term)
        else { throw AcademicStore.StoreError.invalidPeriod }
        return try updateAcademic(username: username) { try $0.saveManualEntry(entry) }
    }

    func setPinned(_ pinned: Bool, for item: AcademicItem, username: String) throws
    {
        try updateAcademic(username: username) { try $0.setPinned(pinned, for: item) }
    }

    func setGradeIncludedInGPA(_ included: Bool, recordID: UUID, username: String) throws
    {
        try updateAcademic(username: username) { try $0.setGradeIncludedInGPA(included, recordID: recordID) }
    }

    func deleteAcademicItem(_ item: AcademicItem, username: String) throws
    {
        try updateAcademic(username: username) { try $0.delete(item) }
    }

    func saveExams(_ exams: [Exam], username: String, period: AcademicPeriod,
                   source: ExamQuerySource, at date: Date = Date()) throws
    {
        try updateAcademic(username: username) {
            try $0.importExams(exams, year: period.year, term: period.term, source: source, at: date)
        }
    }

    func saveGrades(_ grades: [Grade], username: String, period: AcademicPeriod,
                    source: GradeQuerySource, at date: Date = Date()) throws -> Set<UUID>
    {
        try updateAcademic(username: username) {
            try $0.importGrades(grades, year: period.year, term: period.term, source: source, at: date)
        }
    }

    func saveGradeComponents(_ components: [GradeComponent], for grade: Grade, username: String) throws
    {
        try updateAcademic(username: username) { try $0.saveComponents(components, for: grade) }
    }
}
