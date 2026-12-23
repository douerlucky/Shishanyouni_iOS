import Foundation
import SwiftUI

/// 需要读取校园账号信息的功能范围。
///
/// 授权按功能、按账号分别记录，避免用户同意一个功能后，其他功能也被
/// 静默放行；切换账号后也会自然回到未授权状态。
enum FeatureAuthorizationScope: String, CaseIterable, Identifiable
{
    case grades
    case exams
    case teachingEvaluation
    case leave
    case nanhuRun
    case chooseCourse
    case itc
    case allCourses
    case physicalTest
    case electricity
    case libraryReservation
    case aiAssistant

    var id: String { rawValue }

    var displayName: String
    {
        switch self
        {
        case .grades: return "成绩查询"
        case .exams: return "考试查询"
        case .teachingEvaluation: return "学生评教"
        case .leave: return "请假申请"
        case .nanhuRun: return "环湖跑查询"
        case .chooseCourse: return "选课"
        case .itc: return "ITC平台"
        case .allCourses: return "全校课程查询"
        case .physicalTest: return "体测查询"
        case .electricity: return "电费查询"
        case .libraryReservation: return "图书馆预约"
        case .aiAssistant: return "智学助手"
        }
    }

    var systemImage: String
    {
        switch self
        {
        case .grades: return "graduationcap.fill"
        case .exams: return "pencil.line"
        case .teachingEvaluation: return "text.bubble.fill"
        case .leave: return "envelope.badge.fill"
        case .nanhuRun: return "figure.run"
        case .chooseCourse: return "checklist"
        case .itc: return "chevron.left.forwardslash.chevron.right"
        case .allCourses: return "mail.and.text.magnifyingglass"
        case .physicalTest: return "figure.run.square.stack.fill"
        case .electricity: return "gauge.with.needle.fill"
        case .libraryReservation: return "building.columns.fill"
        case .aiAssistant: return "sparkles"
        }
    }

    var tint: Color
    {
        switch self
        {
        case .grades: return .red
        case .exams: return .orange
        case .teachingEvaluation: return .blue
        case .leave: return .orange
        case .nanhuRun: return .teal
        case .chooseCourse: return .yellow
        case .itc: return .green
        case .allCourses: return .indigo
        case .physicalTest: return .blue
        case .electricity: return .purple
        case .libraryReservation: return .cyan
        case .aiAssistant: return .purple
        }
    }

    /// 授权页必须明确说明账号信息会被送到哪里查询。
    var sourceDescription: String
    {
        switch self
        {
        case .grades:
            return "总评可通过“狮山有你”或学校“\(SchoolServiceName.teachingSystem)”查询。成绩组成会直接访问学校“\(SchoolServiceName.teachingSystem)”。"
        case .allCourses:
            return "默认通过“狮山有你”接口查询；进入后可切换为直接访问“\(SchoolServiceName.academicPlatform)”。"
        case .exams:
            return "考试安排可通过“狮山有你”或学校“\(SchoolServiceName.academicPlatform)”查询。"
        case .nanhuRun:
            return "默认直接访问“\(SchoolServiceName.sportsCloud)”查询；进入后可切换为“狮山有你”接口。"
        case .leave:
            return "本功能直接访问学校学工系统，查询并提交你的请假申请。"
        case .teachingEvaluation, .chooseCourse, .physicalTest, .itc, .electricity, .libraryReservation:
            return "本功能会直接访问学校相关系统查询或办理，不经过狮山有你接口代查。"
        case .aiAssistant:
            return "使用智学助手时，会把相关成绩、课表内容发送给 DeepSeek 用于生成分析；不会发送学号。请在首次发送前确认数据范围。"
        }
    }

    /// 这些功能已有校园通行证限制；授权 Sheet 必须在付费墙之后出现。
    var requiresCampusPass: Bool
    {
        switch self
        {
        case .chooseCourse, .itc, .physicalTest, .libraryReservation:
            return true
        default:
            return false
        }
    }
}
