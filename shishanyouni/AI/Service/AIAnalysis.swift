import Foundation

enum AIAnalysis
{
    // MARK: - 数据收集

    /// 只统计学业中勾选的校内总评。先按学年再按学期排列，供最近学期分析使用。
    static func collectGradeData(_ courseGrades: [Grade]) -> [AISemesterGradeData]
    {
        let byYear = Dictionary(grouping: courseGrades.filter(\.countsTowardGPA)) { Int($0.xnm ?? "") ?? 0 }
        var results: [AISemesterGradeData] = []
        for year in byYear.keys.sorted() where (1000...9999).contains(year)
        {
            guard let yearGrades = byYear[year] else { continue }
            for (term, name) in [("1", "一"), ("2", "二")]
            {
                let grades = yearGrades.filter { $0.xqm == term }
                let stats = GradeStatistics(grades)
                guard stats.totalCredits > 0 else { continue }

                let label = String(format: "%02d-%02d 第%@学期", year % 100, (year + 1) % 100, name)
                results.append(AISemesterGradeData(
                    semesterLabel: label,
                    gpa: stats.gpa,
                    totalCredits: stats.totalCredits,
                    grades: grades
                ))
            }
        }
        return results
    }

    /// 读取当前学期的课表课程
    @MainActor
    static func collectCourseData() -> [Course]
    {
        CurriculumStore.shared.currentTimetable?.courses ?? []
    }

    // MARK: - 绩点分析提示词

    static func buildGPAAnalysisPrompt(semesters: [AISemesterGradeData], username: String) -> String
    {
        var lines: [String] = []
        lines.append("以下是一名华中农业大学学生（学号 \(username)）的成绩数据，请进行绩点与学业分析。")
        lines.append("要求：用简洁中文回答，3-5 个自然段。先给出整体绩点评定，再分析趋势与薄弱科目，最后给出可执行的提升建议。")

        for semester in semesters
        {
            lines.append("\n【\(semester.semesterLabel)】")
            lines.append("学期绩点：\(String(format: "%.2f", semester.gpa))，总学分：\(String(format: "%.1f", semester.totalCredits))")
            for g in semester.grades
            {
                let name = g.kcmc.isEmpty ? "未知课程" : g.kcmc
                let category = g.kcxzmc?.isEmpty == false ? g.kcxzmc! : "未分类"
                let credits = Double(g.xf) ?? 0
                lines.append("  - \(name)（\(category)，\(String(format: "%.1f", credits)) 学分）：成绩 \(g.cj)")
            }
        }

        return lines.joined(separator: "\n")
    }

    // MARK: - 课程分析提示词

    static func buildCourseAnalysisPrompt(courses: [Course], semesters: [AISemesterGradeData], username: String) -> String
    {
        var lines: [String] = []
        lines.append("以下是一名华中农业大学学生（学号 \(username)）的本学期课表与历史成绩，请进行课程学习分析。")
        lines.append("要求：用简洁中文回答，3-5 个自然段。先按课程性质（必修/选修）梳理当前课程，再结合历史成绩给出学习重点与时间安排建议。")

        if !courses.isEmpty
        {
            lines.append("\n【当前课表课程】")
            for course in courses
            {
                var info = "  - \(course.name)"
                if let teacher = course.teacher, !teacher.isEmpty { info += "（\(teacher)）" }
                if let room = course.room, !room.isEmpty { info += " \(room)" }
                info += "，每周\(CurriculumClassSchedule.periodText(start: course.start, end: course.endPeriod))，周\(course.day)"
                if let weeks = course.weeks, !weeks.isEmpty { info += "，\(weeks)" }
                lines.append(info)
            }
        }
        else
        {
            lines.append("\n【当前课表】未查询到课表数据，请提示用户先在课表页获取课程。")
        }

        if !semesters.isEmpty
        {
            lines.append("\n【历史成绩（仅列与当前课程相关的参考信息）】")
            for semester in semesters
            {
                lines.append("\(semester.semesterLabel)：学期绩点 \(String(format: "%.2f", semester.gpa))")
            }
        }

        return lines.joined(separator: "\n")
    }

    // MARK: - 对话系统提示词

    static func buildChatSystemPrompt(semesters: [AISemesterGradeData]) -> String
    {
        var summary = "你是一名贴心的大学学业助手「智学小狮」，正在为华中农业大学的学生提供帮助。回答用中文，简洁清晰，适当给出鼓励。"

        guard !semesters.isEmpty else
        {
            return summary + "\n\n（用户尚未在成绩查询中获取成绩数据，可引导用户先去查询成绩。）"
        }

        let totalCredits = semesters.reduce(0) { $0 + $1.totalCredits }
        let overallGPA = semesters.reduce(0) { $0 + $1.gpa * $1.totalCredits } / totalCredits
        let totalCourses = semesters.reduce(0) { $0 + $1.grades.count }

        summary += "\n\n当前掌握的用户学业数据："
        summary += "\n- 总绩点：\(String(format: "%.2f", overallGPA))"
        summary += "\n- 总学分：\(String(format: "%.1f", totalCredits))"
        summary += "\n- 总课程数：\(totalCourses)"

        if let latest = semesters.last
        {
            summary += "\n- 最近学期（\(latest.semesterLabel)）：绩点 \(String(format: "%.2f", latest.gpa))，学分 \(String(format: "%.1f", latest.totalCredits))"
            let latestCourses = latest.grades.prefix(10).map { g in
                let name = g.kcmc.isEmpty ? "未知课程" : g.kcmc
                return "\(name)(\(g.cj))"
            }
            summary += "\n- 最近学期部分课程成绩：\(latestCourses.joined(separator: "、"))"
        }

        return summary
    }
}
