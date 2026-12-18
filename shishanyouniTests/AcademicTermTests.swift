import Foundation
import Testing
@testable import shishanyouni

struct AcademicTermTests
{
    @Test("学期单向转换时拒绝全年、空值和已转换的学校码")
    func directTermCodes() throws
    {
        #expect(try SchoolDirectAPI.academicTermCode(from: "1") == "3")
        #expect(try SchoolDirectAPI.academicTermCode(from: "2") == "12")
        for invalid in ["", "0", "3", "12", "99"]
        {
            #expect(throws: (any Error).self) {
                try SchoolDirectAPI.academicTermCode(from: invalid)
            }
            #expect(throws: (any Error).self) {
                try AcademicCurriculumAPI.makeRequest(cookie: "test", year: "2025", term: invalid)
            }
        }
    }

    @Test("成绩组成优先使用记录的学期，兼容旧缓存，全年缺少学期时不猜测")
    func gradeDetailUsesRecordTerm() throws
    {
        for (stored, expected) in [("1", "3"), ("2", "12"), ("3", "3"), ("12", "12")]
        {
            #expect(try GradeAPI.detailTermCode(recordTerm: stored, fallbackTerm: "0") == expected)
        }
        #expect(try GradeAPI.detailTermCode(recordTerm: "2", fallbackTerm: "1") == "12")
        #expect(try GradeAPI.detailTermCode(recordTerm: nil, fallbackTerm: "2") == "12")
        #expect(throws: GradeQueryError.self) {
            try GradeAPI.detailTermCode(recordTerm: nil, fallbackTerm: "0")
        }
    }

    @Test("直连课表使用本地学期，保留旧版课程 ID")
    func importsLocalTermsPreservingIDs() throws
    {
        let data = Data(#"{"kbList":[{"jxb_id":"id","kcmc":"A","xqj":"1","jcs":"1-2","zcd":"1周"}],"sjkList":[{"sjkcgs":"B/1周"}]}"#.utf8)
        for (term, code) in [("1", "3"), ("2", "12")]
        {
            let courses = try AcademicCurriculumImporter.parseCourses(from: data, year: "2025", term: term)
            #expect(courses.count == 2)
            #expect(courses.allSatisfy { $0.term == "2025-\(term)" })
            let oldSemester = "2025-\(code)"
            let idPrefix = "8:academic|\(oldSemester.utf8.count):\(oldSemester)|"
            #expect(courses.allSatisfy { $0.id.hasPrefix(idPrefix) })
        }
    }

    @Test("相同学期的新旧课程合组，跨学期和未知值保持独立")
    func groupsLegacyTerms() throws
    {
        func course(_ term: String) throws -> Course
        {
            let json = """
            {"id":"\(term)","name":"A","day":1,"start":1,"step":2,"weekList":[1],
             "term":"\(term)","colorRandom":0,"isManual":false}
            """
            return try JSONDecoder().decode(Course.self, from: Data(json.utf8))
        }

        let courses = try ["2025-3", "2025-1", "2025-12", "2025-2", "2026-2", "2025-0"].map(course)
        let groups = courses.groupedForCourseManagement()
        #expect(groups.count == 4)
        #expect(groups.first { $0.id.term == "2025-1" }?.courses.count == 2)
        #expect(groups.first { $0.id.term == "2025-2" }?.courses.count == 2)
        #expect(courses.first?.id == "2025-3")
    }
}
