//
//  AcademicModel.swift
//  shishanyouni
//
//  Created by douer_lucky on 2026/12/19.
//

import Foundation

enum AcademicKind: String, Codable
{
    case course          // 校内课程
    case other           // 其他考试，例如四六级
}

enum AcademicSource: String, Codable
{
    case direct          // 学校直连
    case shishanyouni    // 狮山有你
    case manual          // 手动添加
}

enum AcademicQueryKind: String, Codable, CaseIterable
{
    case exam, grade

    var title: String { self == .exam ? "考试" : "成绩" }
}

/// 同一用户下，每个学期、业务和数据源各保留最后一次成功查询的时间。
struct AcademicQuery: Codable, Equatable
{
    let year: Int
    let term: Int
    let kind: AcademicQueryKind
    let source: AcademicSource
    var updatedAt: Date
}

struct Academic: Codable
{
    var records: [AcademicRecord] = []
    var queries: [AcademicQuery] = []

    var exams: [Exam] { records.flatMap(\.exams) }
    var courseGrades: [Grade] { records.filter { $0.kind == .course }.compactMap(\.grade) }
    var otherGrades: [Grade] { records.filter { $0.kind == .other }.compactMap(\.grade) }

    mutating func setPinned(_ pinned: Bool, for item: AcademicItem) throws
    {
        guard let index = records.firstIndex(where: { $0.id == item.record.id }) else {
            throw AcademicStore.StoreError.unavailableRecord
        }
        switch item {
        case .exam(_, let exam):
            guard let session = records[index].exams.firstIndex(where: { $0.id == exam.id }) else {
                throw AcademicStore.StoreError.unavailableRecord
            }
            records[index].exams[session].isPinned = pinned
        case .grade:
            guard records[index].grade != nil else { throw AcademicStore.StoreError.missingGrade }
            records[index].grade?.isPinned = pinned
        }
    }

    mutating func setGradeIncludedInGPA(_ included: Bool, recordID: UUID) throws
    {
        guard let index = records.firstIndex(where: { $0.id == recordID }),
              records[index].kind == .course, records[index].grade != nil
        else { throw AcademicStore.StoreError.missingGrade }
        records[index].grade?.includedInGPA = included
    }

    /// 只移除选中的场次或总评，保留同一门课的其余内容和学期查询时间。
    mutating func delete(_ item: AcademicItem) throws
    {
        guard let index = records.firstIndex(where: { $0.id == item.record.id }) else {
            throw AcademicStore.StoreError.unavailableRecord
        }
        switch item {
        case .exam(_, let exam):
            guard let session = records[index].exams.firstIndex(where: { $0.id == exam.id }) else {
                throw AcademicStore.StoreError.unavailableRecord
            }
            records[index].exams.remove(at: session)
        case .grade:
            guard records[index].grade != nil else { throw AcademicStore.StoreError.unavailableRecord }
            records[index].grade = nil
        }
        if records[index].exams.isEmpty && records[index].grade == nil { records.remove(at: index) }
    }

    /// 限制展示和统计范围，调整学制不会清除历史记录或查询时间。
    func filtered(to period: StudyPeriod) -> Academic
    {
        Academic(
            records: records.filter { period.contains(year: $0.year, term: $0.term) },
            queries: queries.filter { period.contains(year: $0.year, term: $0.term) }
        )
    }

    func lastQuery(kind: AcademicQueryKind, year: Int?, term: Int?, source: AcademicSource? = nil) -> Date?
    {
        queries.filter {
            $0.kind == kind && (year == nil || year == $0.year)
                && (term == nil || term == 0 || term == $0.term)
                && (source == nil || source == $0.source)
        }.map(\.updatedAt).max()
    }
}

/// 长按时确定操作对象，确认删除时不再依赖页面所选分段。
enum AcademicItem
{
    case exam(AcademicRecord, Exam)
    case grade(AcademicRecord)

    var isPinned: Bool {
        switch self {
        case .exam(_, let exam): return exam.isPinned
        case .grade(let record): return record.grade?.isPinned == true
        }
    }

    var record: AcademicRecord {
        switch self {
        case .exam(let record, _), .grade(let record): return record
        }
    }
}

struct AcademicRecord: Identifiable, Codable
{
    let id: UUID
    var name: String             // 课程名称 kcmc
    var year: Int                // 学年起始年份
    var term: Int                // 1 第一学期，2 第二学期
    var kind: AcademicKind       // 校内课程、其他考试

    var courseCode: String?      // 课程号 kch
    var teachingClassID: String? // 教学班号 jxb_id
    var credits: Double?         // 学分 xf

    var exams: [Exam] = []       // 考试安排
    var grade: Grade?            // 总评成绩
}

// MARK: - 考试场次

struct Exam: Identifiable, Codable
{
    var id: String {
        if let localID { return localID.uuidString }
        if let rowID { return String(rowID) }
        return "\(kcmc)_\(ksmc)_\(kssj)"
    }

    // row_id 仅表示接口中的行序号，归档后用本地场次 ID。
    var localID: UUID?
    var isPinned = false
    private let rowID: Int?
    var kch: String?
    var jxb_id: String?
    let kcmc: String
    let ksmc: String
    let kssj: String
    var cdmc: String?
    var zwh: String?
    var xf: String?
    let jxbmc: String?
    let bj: String?
    // 使用原归档键存放来源，手动记录不属于任何可请求的接口。
    private var sourceCode: String
    var querySource: ExamQuerySource? {
        get { ExamQuerySource(rawValue: sourceCode) }
        set { sourceCode = newValue?.rawValue ?? AcademicSource.manual.rawValue }
    }
    var source: AcademicSource { querySource?.academicSource ?? .manual }
    var type: String { ksmc }
    var location: String? { cdmc }
    var seatNumber: String? { zwh }

    private enum CodingKeys: String, CodingKey {
        case localID, isPinned, kch, jxb_id
        case rowID = "row_id"
        case kcmc
        case ksmc
        case kssj
        case cdmc
        case zwh
        case xf
        case jxbmc
        case bj
        case sourceCode = "querySource"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        localID = try container.decodeIfPresent(UUID.self, forKey: .localID)
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        rowID = try? container.decode(Int.self, forKey: .rowID)
        kch = try container.decodeIfPresent(String.self, forKey: .kch)
        jxb_id = try container.decodeIfPresent(String.self, forKey: .jxb_id)
        kcmc = try container.decode(String.self, forKey: .kcmc)
        ksmc = try container.decode(String.self, forKey: .ksmc)
        kssj = try container.decode(String.self, forKey: .kssj)
        cdmc = try container.decodeIfPresent(String.self, forKey: .cdmc)
        zwh = try container.decodeIfPresent(String.self, forKey: .zwh)
        xf = try container.decodeIfPresent(String.self, forKey: .xf)
        jxbmc = try container.decodeIfPresent(String.self, forKey: .jxbmc)
        bj = try container.decodeIfPresent(String.self, forKey: .bj)
        sourceCode = try container.decodeIfPresent(String.self, forKey: .sourceCode) ?? ExamQuerySource.cas.rawValue
    }

    init(from item: ShishanyouniExamItem) {
        rowID = nil
        kch = item.kch
        jxb_id = item.jxb_id
        kcmc = item.kcmc
        ksmc = item.ksmc
        kssj = item.kssj
        cdmc = item.cdmc.flatMap { $0.isEmpty ? nil : $0 }
        zwh = nil
        xf = item.xf
        jxbmc = nil
        bj = item.bj.flatMap { $0.isEmpty ? nil : $0 }
        sourceCode = ExamQuerySource.shishanyouni.rawValue
    }

    init(manualName name: String, start: Date, end: Date, location: String?, seat: String?)
    {
        localID = UUID()
        rowID = nil
        kcmc = name
        ksmc = "其他考试"
        let startText = Self.timeFormatter.string(from: start)
        let endText = Self.timeFormatter.string(from: end)
        kssj = "\(startText.prefix(10))(\(startText.suffix(5))-\(endText.suffix(5)))"
        cdmc = location
        zwh = seat
        jxbmc = nil
        bj = nil
        sourceCode = AcademicSource.manual.rawValue
    }

    var examDate: String
    {
        kssj.components(separatedBy: "(").first ?? kssj
    }

    var examTime: String
    {
        guard let opening = kssj.lastIndex(of: "(") else { return "" }
        return kssj[kssj.index(after: opening)...].replacingOccurrences(of: ")", with: "")
    }

    var startTime: Date? { time(at: 0) }
    var endTime: Date? { time(at: 1) }
    var dateText: String? {
        let date = examDate
        guard let range = date.range(of: #"\d{4}-\d{1,2}-\d{1,2}"#, options: .regularExpression) else { return nil }
        return String(date[range])
    }

    private func time(at index: Int) -> Date? {
        guard let dateText else { return nil }
        let normalizedTime = examTime
            .replacingOccurrences(of: "－", with: "-")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
        let parts = normalizedTime
            .components(separatedBy: "-")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard parts.indices.contains(index) else { return nil }
        return Self.timeFormatter.date(from: "\(dateText) \(parts[index])")
    }

    /// 教务返回的 `kssj` 是学校当地时间（Asia/Shanghai），不随设备时区变化。
    /// 倒计时、排序和系统日历都消费这里解析出的绝对时刻，必须固定用 `Calendar.school`。
    static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar.school
        formatter.timeZone = Calendar.school.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    var seatDisplayText: String {
        if let zwh, !zwh.isEmpty {
            return "座位: \(zwh)"
        }

        return "暂无座位号"
    }
}

// MARK: - 总评与成绩组成

struct Grade: Identifiable, Codable
{
    var recordID: UUID?
    var id: String { recordID?.uuidString ?? jxb_id }
    var jxb_id: String { teachingClassID ?? "" }
    var teachingClassID: String?

    var kcmc: String       // 课程名称
    var kcxzmc: String?    // 课程性质（必修 / 选修）
    var xf: String         // 学分
    let cj: String         // 成绩
    var jd: String         // 绩点
    let khfsmc: String?    // 考核方式（考试 / 考查）
    let kcgsmc: String?    // 课程归属名称
    let xm: String?        // 学生姓名
    let bj: String?        // 班级
    var kch: String?       // 课程号
    let jsxm: String?      // 教师姓名
    let kkbmmc: String?    // 开课部门
    let xnmmc: String?     // 学年名称（如 2025-2026）
    let xqmmc: String?     // 学期名称
    let detail: String?
    var bfzcj: String?     // 百分制成绩

    // 学号标识供直连明细使用。新查询的 xqm 统一为 1/2，旧缓存可能缺失或保留学校码。
    var xh_id: String?
    var xnm: String?
    var xqm: String?

    /// 旧版缓存没有来源字段，默认按“狮山有你”处理，避免旧成绩突然被当成教务系统成绩。
    private var sourceCode: String?
    var querySource: GradeQuerySource? {
        get { sourceCode.flatMap(GradeQuerySource.init(rawValue:)) }
        set { sourceCode = newValue?.rawValue }
    }

    var components: [GradeComponent]?
    var fullScore: String?
    var isPinned: Bool?
    // 旧档案没有勾选记录，校内成绩默认计入，手动成绩始终不计入。
    var includedInGPA: Bool?
    var countsTowardGPA: Bool { source != .manual && includedInGPA != false }

    var scoreText: String {
        if let fullScore, !fullScore.isEmpty { return "\(cj)/\(fullScore)" }
        return cj
    }

    /// 只有总评的响应不算已导入组成。预览和补查使用同一判定。
    var detailComponents: [GradeComponent] {
        (components ?? []).filter { !$0.isOverallScore && !$0.name.isEmpty && !$0.scoreText.isEmpty }
    }

    /// 明细接口需要成绩本身的教学班号，不能用排考推断出的班号替代。
    var canQueryComponents: Bool {
        guard source != .manual, !jxb_id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let year = xnm.flatMap(Int.init),
              let term = xqm.flatMap(SchoolDirectAPI.localTerm).flatMap(Int.init)
        else { return false }
        return AcademicPeriod(year: year, term: term).isValid
    }

    var score: String { cj }
    var gradePoint: Double? { Double(jd) }
    var source: AcademicSource { effectiveQuerySource?.academicSource ?? .manual }

    private enum CodingKeys: String, CodingKey
    {
        case teachingClassID = "jxb_id"
        case recordID, kcmc, kcxzmc, xf, cj, jd, khfsmc, kcgsmc, xm, bj, kch, jsxm
        case kkbmmc, xnmmc, xqmmc, detail, bfzcj, xh_id, xnm, xqm, components, fullScore, isPinned, includedInGPA
        case sourceCode = "querySource"
    }

    init(manualScore: String, for record: AcademicRecord)
    {
        recordID = record.id
        kcmc = record.name
        cj = manualScore
        xf = ""
        jd = ""
        khfsmc = nil
        kcgsmc = nil
        xm = nil
        bj = nil
        jsxm = nil
        kkbmmc = nil
        xnmmc = nil
        xqmmc = nil
        detail = nil
        xnm = String(record.year)
        xqm = String(record.term)
        sourceCode = AcademicSource.manual.rawValue
    }

    var effectiveQuerySource: GradeQuerySource?
    {
        sourceCode == AcademicSource.manual.rawValue ? nil : querySource ?? .shishanyouni
    }
}

/// 教务系统成绩组成项，例如“平时成绩 / 期中成绩 / 期末成绩”。
struct GradeComponent: Identifiable, Equatable, Codable
{
    let name: String
    let percentageText: String?
    let scoreText: String

    var id: String { "\(name)|\(percentageText ?? "")|\(scoreText)" }

    var percentageValue: Double?
    {
        guard let percentageText else { return nil }
        let number = percentageText.filter { $0.isNumber || $0 == "." }
        return Double(number)
    }

    var scoreValue: Double?
    {
        let number = scoreText.filter { $0.isNumber || $0 == "." }
        return Double(number)
    }

    /// 把百分制分数转换成圆环中 0...1 的填充比例。
    var normalizedScore: Double
    {
        min(max((scoreValue ?? 0) / 100, 0), 1)
    }

    var isOverallScore: Bool
    {
        name.contains("总评") || name.contains("总成绩")
    }
}
