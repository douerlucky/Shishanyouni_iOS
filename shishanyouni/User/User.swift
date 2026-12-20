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
            academic = try academicStore.load(username: username)
            academicOwner = username
        } catch {
            // 不把读失败的空档案写回磁盘，也不展示上一个用户的记录。
            academicOwner = nil
            academic = Academic()
        }
    }

    @discardableResult
    private func updateAcademic<T>(username: String, _ update: (inout Academic) throws -> T) throws -> T
    {
        guard !username.isEmpty, username == account.school_id else { throw CancellationError() }
        if academicOwner != username { loadAcademic(username: username) }
        guard academicOwner == username else { throw AcademicStore.StoreError.unavailable }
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
