import Foundation

/// 持久化一份按学号隔离的学业档案。内存数据由 User 持有。
struct AcademicStore
{
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    enum StoreError: LocalizedError
    {
        case invalidPeriod, unavailable, missingGrade, invalidEntry, invalidTime, invalidScore, unavailableRecord, schoolRecord

        var errorDescription: String? {
            switch self {
            case .invalidPeriod: return "请选择有效的学期。"
            case .invalidEntry: return "请填写考试名称和所需信息。"
            case .invalidTime: return "结束时间需晚于开始时间，且在同一天。"
            case .invalidScore: return "请填写有效分数。满分必须大于 0，分数不能超过满分。"
            case .unavailableRecord: return "这条记录已变更，请重新打开。"
            case .schoolRecord: return "学校记录不能手动编辑，请重新导入以更新。"
            case .unavailable: return "无法读写本地学业数据，原有记录已保留。"
            case .missingGrade: return "当前课程成绩已变更，请重试。"
            }
        }
    }

    private func key(_ username: String) -> String { "academic_v1_\(username)" }

    func load(username: String) throws -> Academic
    {
        guard !username.isEmpty else { return Academic() }
        if let stored = defaults.object(forKey: key(username)) {
            guard let data = stored as? Data,
                  let academic = try? JSONDecoder().decode(Academic.self, from: data)
            else { throw StoreError.unavailable }
            return academic
        }

        let academic = migrate(username: username)
        if !academic.queries.isEmpty {
            try save(academic, username: username)
        }
        return academic
    }

    func save(_ academic: Academic, username: String) throws
    {
        guard !username.isEmpty else { throw StoreError.unavailable }
        let data = try JSONEncoder().encode(academic)
        let storageKey = key(username)
        defaults.set(data, forKey: storageKey)
        guard defaults.data(forKey: storageKey) == data else { throw StoreError.unavailable }
    }
}

// MARK: - 旧版本只读迁移

private extension AcademicStore
{
    struct LegacyCache<Item: Decodable>: Decodable
    {
        let items: [Item]
        let updatedAt: Date
    }

    /// 忽略没有账号和学期归属的 exam_cache_latest_v1。旧键始终保留作备份。
    func migrate(username: String) -> Academic
    {
        var academic = Academic()
        let values = defaults.dictionaryRepresentation()
        let examPrefix = "exam_cache_\(username)_"
        let gradePrefix = "grade_cache_\(username)_"
        let decoder = JSONDecoder()
        // 按旧时间从早到晚重放，汇总与分学期缓存重叠时保留较新的分数。
        var imports: [(date: Date, apply: (inout Academic) throws -> Void)] = []
        for key in values.keys.sorted() {
            let isExam = key.hasPrefix(examPrefix)
            guard isExam || key.hasPrefix(gradePrefix), let data = values[key] as? Data else { continue }
            let suffix = key.dropFirst(isExam ? examPrefix.count : gradePrefix.count)
                .split(separator: "_", omittingEmptySubsequences: false).map(String.init)
            guard suffix.count == 2 || suffix.count == 3 else { continue }
            let year = Int(suffix[0])
            let term = SchoolDirectAPI.localTerm(from: suffix[1]).flatMap(Int.init)
            guard (suffix[0].isEmpty || year != nil), (suffix[1] == "0" || term != nil) else { continue }

            if isExam {
                guard let year, let term, suffix.count == 3,
                      let source = ExamQuerySource(rawValue: suffix[2]),
                      let cache = try? decoder.decode(LegacyCache<Exam>.self, from: data) else { continue }
                imports.append((cache.updatedAt, { state in
                    try state.importExams(cache.items, year: year, term: term, source: source, at: cache.updatedAt)
                }))
            } else {
                guard let source = suffix.count == 3 ? GradeQuerySource(rawValue: suffix[2]) : .shishanyouni,
                      let cache = try? decoder.decode(LegacyCache<Grade>.self, from: data) else { continue }
                if let year, let term {
                    imports.append((cache.updatedAt, { state in
                        try state.importGrades(cache.items, year: year, term: term, source: source, at: cache.updatedAt)
                    }))
                } else {
                    // 全年/全部旧缓存只迁移能确认具体学期的记录，不把 0 当作第一学期。
                    var grouped: [AcademicPeriod: [Grade]] = [:]
                    for grade in cache.items {
                        let itemYear = grade.xnm?.trimmingCharacters(in: .whitespacesAndNewlines)
                        let fallbackYear = grade.xnmmc.flatMap { Int($0.prefix(4)) }
                        guard let y = year ?? itemYear.flatMap(Int.init) ?? fallbackYear,
                              let t = term ?? grade.xqm.flatMap(SchoolDirectAPI.localTerm).flatMap(Int.init)
                        else { continue }
                        let period = AcademicPeriod(year: y, term: t)
                        guard period.isValid else { continue }
                        grouped[period, default: []].append(grade)
                    }
                    for (period, items) in grouped.sorted(by: { $0.key < $1.key }) {
                        imports.append((cache.updatedAt, { state in
                            try state.importGrades(items, year: period.year, term: period.term, source: source, at: cache.updatedAt)
                        }))
                    }
                }
            }
        }
        for entry in imports.sorted(by: { $0.date < $1.date }) {
            try? entry.apply(&academic)
        }
        return academic
    }
}
