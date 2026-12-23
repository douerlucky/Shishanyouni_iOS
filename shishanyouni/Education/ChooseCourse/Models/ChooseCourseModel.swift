import Foundation
import Observation
import UIKit

/// 选课页的状态机与网络编排。
///
/// 该类型从 1,375 行的 `ChooseCourseView` 中抽出：目录加载/分页/搜索/展开、
/// 教学班准备、选课/退选提交与核验、已选列表读取、CAS 登录与 MFA 都收拢在这里。
/// View 只读取状态并调用意图方法；所有跨 `await` 的回写都由请求代号与
/// `CourseSelectionSession` 拦截，避免旧账号或旧目录的结果覆盖新状态。
@MainActor
@Observable
final class ChooseCourseModel
{
    // MARK: - 账号与登录

    private(set) var schoolID = ""
    private(set) var encryptedPasswordSchool = ""
    private(set) var accountIdentifier = ""
    private(set) var activeAccountIdentifier = ""

    /// 同一时刻只允许一个 CAS 登录任务：目录 / 已选 / 退选共用它。
    /// 否则两个 `SchoolAcademicAPI` 同时走到 MFA 时，后一个验证码请求会覆盖
    /// 前一个 continuation，导致第一个登录永不返回。
    @ObservationIgnored private var loginTask: Task<String, Error>?
    @ObservationIgnored private var loginAccountIdentifier = ""

    /// 单测可替换登录实现（验证 single-flight）；生产走 `SchoolAcademicAPI`。
    @ObservationIgnored
    var loginRunner: (@MainActor (_ schoolID: String, _ encryptedPasswordSchool: String, _ mfaCodeProvider: @escaping MFACodeProvider) async throws -> String)?

    // MARK: - 已选课程

    private(set) var selectedCourses: [SelectedCourse] = []
    /// 无法精确映射到“已选”主课的实际排课仍保留给空闲度概览，不能丢失实验/子班占用。
    private(set) var unmatchedSelectedCourseSchedules: [SelectedCourseScheduleEntry] = []
    private(set) var selectedCoursesError: String?
    private(set) var isLoadingSelectedCourses = false
    private(set) var selectedCourseOverview = CourseSelectionOverview.empty
    private(set) var selectedCoursesRequestID = UUID()
    @ObservationIgnored private var selectedCoursesLoadTask: Task<Void, Never>?

    // MARK: - 课程目录

    var catalogCategory: CourseCatalogCategory = .major
    private(set) var catalogCourses: [CourseSearchResult] = []
    private(set) var catalogError: String?
    private(set) var catalogLoadMoreError: String?
    private(set) var isLoadingCatalog = false
    private(set) var isLoadingMoreCatalog = false
    private(set) var catalogHasMore = false
    private(set) var catalogNextRangeStart = 1
    private(set) var catalogOverview = CourseSelectionOverview.empty
    /// 系统导航搜索栏的输入和已经提交给教务系统的关键词分开保存，避免每敲一个字就发请求。
    var catalogSearchText = ""
    private(set) var appliedCatalogSearch = ""
    /// 同一时刻只展开一张课程卡片；教学班详情仅在本次 Cookie 生命周期内缓存。
    private(set) var expandedCourseKey: String?
    private(set) var expandedTeachingClasses: [String: [CourseSearchResult]] = [:]
    private(set) var expandingCourseKey: String?
    private(set) var expandedCourseError: String?
    /// 目录里的教学班 token 只和本次登录会话绑定，切换类别仍可复用同一 Cookie。
    private(set) var catalogCookie: String?
    private(set) var catalogRequestID = UUID()
    /// 非 nil 表示“正在为哪一次目录版本读取教学班”。目录失效（catalogRequestID 变化）
    /// 后它天然不再相等，页面不会卡在「正在读取教学班…」；旧任务回来也不会误清新请求。
    private(set) var preparingSelectionRequestID: UUID?
    private(set) var isMutatingCourse = false
    private(set) var isRechecking = false
    private(set) var semester = SelectedCourseSemester.current()

    /// 当前目录重置后加载的页面上下文（Index + Display 的结果，不含搜索过滤参数）。
    /// 触底翻页复用它，不再每页重拉 Index + Display 两个与翻页无关的请求。
    @ObservationIgnored private var catalogContext: CourseSelectionContext?
    @ObservationIgnored private var catalogContextCategory: CourseCatalogCategory?

    // MARK: - 展示状态

    var showSelectedCourses = false
    var activeAlert: CourseActionAlert?
    var parentSelectionState: ParentSelectionState?
    var childSelectionState: ChildSelectionState?
    /// 主教学班 Sheet 关闭完成前先暂存选择，避免紧接着展示子教学班 Sheet。
    private(set) var pendingSelectionAfterParentSheet: PendingParentSelection?
    /// 子班 Sheet 关闭完成前先暂存选择，onDismiss 后再提交，避免请求和浮层关闭抢时序。
    private(set) var pendingSelectionAfterChildSheet: PendingSelection?

    // MARK: - MFA

    var showMFASheet = false
    private(set) var mfaMaskedPhone = ""
    var mfaCode = ""
    var mfaSendCodeAction: (() async -> String?)?

    @ObservationIgnored private var mfaPromptActive = false
    @ObservationIgnored private var mfaContinuation: CheckedContinuation<String?, Never>?
    @ObservationIgnored private var mfaWaiters: [CheckedContinuation<String?, Never>] = []

    /// 全屏流程（首次加载、读取教学班、提交选课）统一在页面中心提示，避免加载框跟随列表滚动到顶部。
    var loadingOverlayMessage: String?
    {
        if isMutatingCourse
        {
            return "正在提交一次请求并核验结果…"
        }
        if isRechecking
        {
            return "正在重新核验已选课程…"
        }
        if isPreparingSelection
        {
            return "正在读取教学班…"
        }
        if expandingCourseKey != nil
        {
            return "正在读取当前教学班…"
        }
        if isLoadingCatalog, catalogCourses.isEmpty
        {
            return "正在加载课程…"
        }
        return nil
    }

    /// 只有“当前目录版本”的读取教学班请求才让页面处于 busy；目录一换就自动失效。
    var isPreparingSelection: Bool
    {
        preparingSelectionRequestID == catalogRequestID
    }

    /// 标记当前目录开始读取教学班。busy 由 requestID 相等推导，目录失效后无需手工复位。
    func beginPreparingSelection()
    {
        preparingSelectionRequestID = catalogRequestID
    }

    /// 当前目录的教学班读取结束（调用方必须先确认 session 仍为当前）。
    func finishPreparingSelection()
    {
        preparingSelectionRequestID = nil
    }

    var currentCourseSession: CourseSelectionSession
    {
        CourseSelectionSession(
            accountIdentifier: accountIdentifier,
            catalogRequestID: catalogRequestID
        )
    }

    func isCurrentAccount(_ identifier: String) -> Bool
    {
        identifier == accountIdentifier && identifier == activeAccountIdentifier
    }

    func isCurrentCourseSession(_ session: CourseSelectionSession) -> Bool
    {
        session.catalogRequestID == catalogRequestID
            && isCurrentAccount(session.accountIdentifier)
    }

    // MARK: - 账号生命周期

    /// 选课页首次出现：绑定当前账号并按需加载课程目录。
    func onAppear(schoolID: String, encryptedPasswordSchool: String) async
    {
        if accountDidChange(schoolID: schoolID, encryptedPasswordSchool: encryptedPasswordSchool)
        {
            return
        }
        if catalogCourses.isEmpty, !isLoadingCatalog
        {
            ChooseCourseDebug.info("选课页首次出现，开始加载主修课程目录")
            await reloadCatalog()
        }
    }

    /// 同一学号下重新绑定或更新密码时，后续登录必须使用最新密码。
    func encryptedPasswordDidChange(_ value: String)
    {
        encryptedPasswordSchool = value
    }

    /// 账号、专业、年级、班级、选课规则和短期 token 都属于当前登录会话。
    /// 更换账号时整个选课内存状态都要失效，绝不复用上一人的任何内容。
    @discardableResult
    func accountDidChange(schoolID: String, encryptedPasswordSchool: String) -> Bool
    {
        self.schoolID = schoolID
        self.encryptedPasswordSchool = encryptedPasswordSchool
        let newIdentifier = schoolID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        accountIdentifier = newIdentifier
        guard newIdentifier != activeAccountIdentifier else { return false }

        activeAccountIdentifier = newIdentifier
        catalogCookie = nil
        selectedCoursesRequestID = UUID()
        selectedCoursesLoadTask = nil
        selectedCourses = []
        unmatchedSelectedCourseSchedules = []
        selectedCoursesError = nil
        isLoadingSelectedCourses = false
        selectedCourseOverview = .empty
        catalogOverview = .empty
        catalogSearchText = ""
        appliedCatalogSearch = ""
        parentSelectionState = nil
        childSelectionState = nil
        pendingSelectionAfterParentSheet = nil
        pendingSelectionAfterChildSheet = nil
        activeAlert = nil
        isRechecking = false
        // 旧账号的登录任务不能被新账号复用。
        loginTask = nil
        loginAccountIdentifier = ""
        // 切换账号时，旧账号的验证码绝不能继续完成登录并生成新页面可见的结果。
        if showMFASheet || mfaPromptActive
        {
            resolveMFACode(nil)
        }
        // 写请求不会因切换账号被强行中断；但不会再让旧结果更新到新账号的界面。
        if !isMutatingCourse
        {
            preparingSelectionRequestID = nil
        }

        let requestID = invalidateCatalog()
        guard !newIdentifier.isEmpty else
        {
            isLoadingCatalog = false
            return true
        }

        ChooseCourseDebug.info("检测到选课账号切换，已清除旧会话与课程缓存")
        Task
        {
            await fetchCatalogPage(
                rangeStart: 1,
                rangeEnd: CourseCatalogService.pageSize,
                reusableCookie: nil,
                reset: true,
                requestID: requestID
            )
        }
        return true
    }

    // MARK: - 目录加载与分页

    /// 清空当前目录并生成新的请求代号。旧请求即使晚返回，也不会覆盖新类别的结果。
    @discardableResult
    func invalidateCatalog() -> UUID
    {
        let requestID = UUID()
        catalogRequestID = requestID
        catalogCourses = []
        catalogError = nil
        catalogLoadMoreError = nil
        catalogHasMore = false
        catalogNextRangeStart = 1
        expandedCourseKey = nil
        expandedTeachingClasses = [:]
        expandingCourseKey = nil
        expandedCourseError = nil
        isLoadingCatalog = true
        isLoadingMoreCatalog = false
        preparingSelectionRequestID = nil
        catalogContext = nil
        catalogContextCategory = nil
        semester = SelectedCourseSemester.current()
        return requestID
    }

    /// 首次进入、切换类别或下拉刷新时都从第 1 页重新读取。
    func reloadCatalog(using reusableCookie: String? = nil) async
    {
        let requestID = invalidateCatalog()
        await fetchCatalogPage(
            rangeStart: 1,
            rangeEnd: CourseCatalogService.pageSize,
            reusableCookie: reusableCookie ?? catalogCookie,
            reset: true,
            requestID: requestID
        )
    }

    func categoryDidChange()
    {
        let requestID = invalidateCatalog()
        // onChange 不能直接等待异步函数；请求仍在同一 MainActor 状态链路中执行。
        let reusableCookie = catalogCookie
        Task
        {
            await fetchCatalogPage(
                rangeStart: 1,
                rangeEnd: CourseCatalogService.pageSize,
                reusableCookie: reusableCookie,
                reset: true,
                requestID: requestID
            )
        }
    }

    func loadMoreCatalog()
    {
        guard catalogHasMore, !isLoadingCatalog, !isLoadingMoreCatalog, !isMutatingCourse else
        {
            return
        }
        let requestID = catalogRequestID
        let rangeStart = catalogNextRangeStart
        let rangeEnd = rangeStart + CourseCatalogService.pageSize - 1
        let reusableCookie = catalogCookie
        isLoadingMoreCatalog = true
        catalogLoadMoreError = nil
        Task
        {
            await fetchCatalogPage(
                rangeStart: rangeStart,
                rangeEnd: rangeEnd,
                reusableCookie: reusableCookie,
                reset: false,
                requestID: requestID
            )
        }
    }

    private func fetchCatalogPage(
        rangeStart: Int,
        rangeEnd: Int,
        reusableCookie: String?,
        reset: Bool,
        requestID: UUID
    ) async
    {
        let requestedCategory = catalogCategory
        let requestedSemester = semester
        let requestedAccount = accountIdentifier
        let requestedKeyword = appliedCatalogSearch
        do
        {
            let cookie: String
            if let reusableCookie, !reusableCookie.isEmpty
            {
                cookie = reusableCookie
            }
            else
            {
                cookie = try await loginForCourseSelection()
            }
            // 只有 reset 后同一类别、同一账号的首页加载结果才可作为翻页上下文；
            // 失效（切换类别、刷新、换账号）后由 invalidateCatalog 一并清掉。
            let reusableContext = reset ? nil : (catalogContextCategory == requestedCategory ? catalogContext : nil)
            let page = try await CourseCatalogService.shared.loadCatalog(
                category: requestedCategory,
                rangeStart: rangeStart,
                rangeEnd: rangeEnd,
                cookie: cookie,
                semester: requestedSemester,
                keyword: requestedKeyword,
                context: reusableContext
            )

            // 类别切换后，前一个网络请求的结果只能被丢弃，不能混入新列表。
            guard requestID == catalogRequestID,
                  requestedCategory == catalogCategory,
                  isCurrentAccount(requestedAccount)
            else { return }
            var shouldContinue = page.hasMore
            if reset
            {
                catalogCourses = page.courses
                catalogOverview = page.overview
                semester = page.semester
                isLoadingCatalog = false
            }
            else
            {
                let appendedCount = appendCatalogCourses(page.courses)
                isLoadingMoreCatalog = false
                if appendedCount == 0
                {
                    // 服务端偶尔忽略区间参数并重复返回上一段；继续触底只会形成请求
                    // 风暴，因此把它视为当前目录末尾并给出可见的“已加载全部”状态。
                    shouldContinue = false
                    ChooseCourseDebug.warning("课程目录追加结果全部重复，停止继续分页")
                }
            }
            catalogContext = page.context
            catalogContextCategory = requestedCategory
            catalogCookie = cookie
            catalogHasMore = shouldContinue
            catalogNextRangeStart = page.nextRangeStart
            catalogError = nil
            catalogLoadMoreError = nil
            ChooseCourseDebug.info(
                "UI 收到课程目录：类别=\(requestedCategory.title)，本次=\(page.courses.count)，累计=\(catalogCourses.count)"
            )

            if reset
            {
                // 目录和已选列表复用同一会话；回查后，已选课程会直接显示“退选”。
                Task
                {
                    await refreshCatalogSelectionState(
                        cookie: cookie,
                        semester: page.semester,
                        session: CourseSelectionSession(
                            accountIdentifier: requestedAccount,
                            catalogRequestID: requestID
                        )
                    )
                }
            }
        }
        catch
        {
            guard requestID == catalogRequestID,
                  requestedCategory == catalogCategory,
                  isCurrentAccount(requestedAccount)
            else { return }
            if reset
            {
                isLoadingCatalog = false
                catalogError = userFacingMessage(for: error)
                catalogCookie = nil
                ChooseCourseDebug.error("课程目录加载失败：\(error.localizedDescription)")
            }
            else
            {
                isLoadingMoreCatalog = false
                catalogLoadMoreError = "加载更多失败：\(userFacingMessage(for: error))"
                // 让重试走一次完整的页面上下文加载，避免拿着过期上下文继续翻页。
                catalogContext = nil
                catalogContextCategory = nil
                ChooseCourseDebug.error("课程目录追加加载失败：\(error.localizedDescription)")
            }
        }
    }

    private func appendCatalogCourses(_ newCourses: [CourseSearchResult]) -> Int
    {
        var known = Set(catalogCourses.map(catalogIdentity))
        var appendedCount = 0
        for course in newCourses where known.insert(catalogIdentity(course)).inserted
        {
            catalogCourses.append(course)
            appendedCount += 1
        }
        return appendedCount
    }

    private func catalogIdentity(_ course: CourseSearchResult) -> String
    {
        // 目录已在 CourseCatalogService 按课程合并；分页追加时按课程卡片去重即可。
        course.catalogKey
    }

    // MARK: - 搜索

    func submitCatalogSearch()
    {
        // 写操作期间换掉 catalogRequestID 会让写入结果失去可回写的会话，必须拦住。
        guard !isMutatingCourse, !isRechecking else
        {
            ChooseCourseDebug.warning("提交或核验进行中，暂不切换搜索目录")
            return
        }
        let normalized = catalogSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized != appliedCatalogSearch else { return }
        appliedCatalogSearch = normalized
        ChooseCourseDebug.info("用户提交课程搜索：关键词长度=\(normalized.count)")
        // 若此刻正在读取教学班，invalidateCatalog 会换掉 catalogRequestID：
        // 旧的做准备请求自动失效，isPreparingSelection 也随之复位（AC-1）。
        Task { await reloadCatalog() }
    }

    func clearCatalogSearch()
    {
        catalogSearchText = ""
        guard !appliedCatalogSearch.isEmpty else { return }
        appliedCatalogSearch = ""
        ChooseCourseDebug.info("用户清除课程搜索，恢复当前类别目录")
        Task { await reloadCatalog() }
    }

    /// 从后台回到前台时只重拉展示元数据（不动目录列表 / 展开态），让倒计时与轮次保持最新。
    func refreshOverviewAfterForeground() async
    {
        guard !isLoadingCatalog, !isMutatingCourse, !isPreparingSelection, !isRechecking else { return }
        guard let cookie = catalogCookie, !cookie.isEmpty else { return }
        let requestedCategory = catalogCategory
        let requestedSemester = semester
        let session = currentCourseSession
        do
        {
            let context = try await CourseSelectionPageService.load(
                cookie: cookie,
                semester: requestedSemester,
                category: requestedCategory
            )
            guard isCurrentCourseSession(session) else { return }
            catalogOverview = context.overview
            semester = context.resolvedSemester(fallback: requestedSemester)
            catalogContext = context
            catalogContextCategory = requestedCategory
            ChooseCourseDebug.info("回到前台后已刷新选课页展示信息")
        }
        catch
        {
            ChooseCourseDebug.warning("回到前台刷新选课页展示信息失败：\(error.localizedDescription)")
        }
    }

    // MARK: - 展开教学班

    /// 首层卡片只负责展开；详情读取完成后，用户再点击某个具体教学班的“选课”。
    /// 这样不会在用户还没看清教师/时间/容量时误触写请求。
    func toggleCourseExpansion(_ course: CourseSearchResult)
    {
        let key = course.catalogKey
        if expandedCourseKey == key
        {
            expandedCourseKey = nil
            expandingCourseKey = nil
            expandedCourseError = nil
            return
        }

        expandedCourseKey = key
        expandedCourseError = nil
        guard !isMutatingCourse else { return }
        guard let catalogCookie, !catalogCookie.isEmpty else
        {
            activeAlert = .feedback(CourseActionFeedback(
                title: "课程目录会话已失效",
                message: "请下拉刷新课程目录后再展开教学班，本次没有提交选课请求。",
                kind: .warning
            ))
            return
        }

        if expandedTeachingClasses[key] != nil
        {
            return
        }

        let session = currentCourseSession
        expandingCourseKey = key
        ChooseCourseDebug.info("用户展开课程，读取教学班详情：课程号=\(course.courseCode)")
        Task
        {
            do
            {
                let classes = try await CourseCatalogService.shared.loadCurrentTeachingClasses(
                    for: course,
                    cookie: catalogCookie
                )
                await MainActor.run
                {
                    guard self.isCurrentCourseSession(session), self.expandedCourseKey == key else { return }
                    self.expandedTeachingClasses[key] = classes
                    self.expandingCourseKey = nil
                    ChooseCourseDebug.info("教学班详情读取成功：课程号=\(course.courseCode)，教学班=\(classes.count)")
                }
            }
            catch
            {
                await MainActor.run
                {
                    guard self.isCurrentCourseSession(session), self.expandedCourseKey == key else { return }
                    self.expandingCourseKey = nil
                    self.expandedCourseError = self.userFacingMessage(for: error)
                    ChooseCourseDebug.error("教学班详情读取失败：\(error.localizedDescription)")
                }
            }
        }
    }

    func retryCourseExpansion(_ course: CourseSearchResult)
    {
        let key = course.catalogKey
        guard expandedCourseKey == key else
        {
            toggleCourseExpansion(course)
            return
        }
        // 让同一张卡片从“未展开”重新走一次只读详情请求，而不是把错误状态当作折叠。
        expandedTeachingClasses[key] = nil
        expandedCourseError = nil
        expandedCourseKey = nil
        toggleCourseExpansion(course)
    }

    // MARK: - 已选状态匹配

    /// 已选状态必须精确到教学班。课程号相同并不代表教学班相同，否则选中一个班后
    /// 同一门课的其它班也会错误显示为“退选”。
    func selectedCourse(for teachingClass: CourseSearchResult) -> SelectedCourse?
    {
        SelectedCourseMatching.exactMatch(for: teachingClass, in: selectedCourses)
    }

    /// 同一门课程已选的另一个教学班：用于把它的“选课”按钮禁用并说明原因。
    func otherSelectedCourse(for teachingClass: CourseSearchResult) -> SelectedCourse?
    {
        SelectedCourseMatching.otherClassMatch(for: teachingClass, in: selectedCourses)
    }

    private func selectedCreditTotal(in courses: [SelectedCourse]) -> Double
    {
        courses.reduce(0)
        { total, course in
            let normalized = (course.displayCredit ?? "")
                .replacingOccurrences(of: "，", with: ".")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return total + (Double(normalized) ?? 0)
        }
    }

    // MARK: - 选课流程

    func beginSelection(_ course: CourseSearchResult)
    {
        ChooseCourseDebug.info("UI 点击选课：课程号=\(course.courseCode)，层级=\(course.classLevels)")
        guard let catalogCookie, !catalogCookie.isEmpty else
        {
            ChooseCourseDebug.warning("选课被拦截：课程目录会话 Cookie 不存在")
            activeAlert = .feedback(CourseActionFeedback(
                title: "课程目录会话已失效",
                message: "请下拉刷新课程目录后再选课，本次没有提交请求。",
                kind: .warning
            ))
            return
        }
        guard !isPreparingSelection, !isMutatingCourse else
        {
            ChooseCourseDebug.warning("选课点击被忽略：当前仍在读取子班或提交上一项操作")
            return
        }

        let session = currentCourseSession
        guard isCurrentCourseSession(session) else
        {
            ChooseCourseDebug.warning("选课被拦截：当前账号会话已变化，请刷新后重试")
            return
        }

        // 入口处再兜底一次：同一门课程已选其它教学班时，先退选才能再选（与
        // CourseMutationService 的“一门课程最多可选1个志愿”预检一致）。
        if let conflict = otherSelectedCourse(for: course)
        {
            ChooseCourseDebug.warning("选课被拦截：同一门课程已选其他教学班")
            activeAlert = .feedback(CourseActionFeedback(
                title: "这门课程已选其他教学班",
                message: "《\(conflict.courseName)》已选其他教学班，请先退选后再选择新的教学班。",
                kind: .warning
            ))
            return
        }

        let currentSemester = semester
        if course.hasCurrentSelectionParameters
        {
            startSelectionPreparation(
                for: course,
                cookie: catalogCookie,
                semester: currentSemester,
                session: session
            )
            return
        }

        // 目录响应通常只有课程摘要；先按用户点击的这一门课补全主教学班，避免首屏
        // 为所有课程逐一请求详情。
        beginPreparingSelection()
        ChooseCourseDebug.info("课程尚未带主教学班参数，开始按需补全")
        Task
        {
            do
            {
                let parentClasses = try await CourseCatalogService.shared.resolveCurrentParentClasses(
                    for: course,
                    cookie: catalogCookie
                )
                await MainActor.run
                {
                    guard self.isCurrentCourseSession(session) else
                    {
                        ChooseCourseDebug.info("主教学班补全结果已过期，忽略旧账号或旧目录结果")
                        return
                    }
                    self.preparingSelectionRequestID = nil
                    if parentClasses.count == 1, let parentClass = parentClasses.first
                    {
                        self.startSelectionPreparation(
                            for: parentClass,
                            cookie: catalogCookie,
                            semester: currentSemester,
                            session: session
                        )
                    }
                    else
                    {
                        ChooseCourseDebug.info("主教学班补全返回多个选项，展示主教学班 Sheet（\(parentClasses.count)项）")
                        self.parentSelectionState = ParentSelectionState(
                            course: course,
                            parentClasses: parentClasses,
                            cookie: catalogCookie,
                            semester: currentSemester,
                            session: session
                        )
                    }
                }
            }
            catch
            {
                await MainActor.run
                {
                    guard self.isCurrentCourseSession(session) else { return }
                    self.preparingSelectionRequestID = nil
                    ChooseCourseDebug.error("准备选课失败：\(error.localizedDescription)")
                    self.showErrorFeedback(error)
                }
            }
        }
    }

    /// 主教学班参数准备好后，统一进入“单层直接提交 / 多层子班 Sheet”判断。
    func startSelectionPreparation(
        for course: CourseSearchResult,
        cookie: String,
        semester: SelectedCourseSemester,
        session: CourseSelectionSession
    )
    {
        guard isCurrentCourseSession(session) else
        {
            ChooseCourseDebug.warning("选课准备被拦截：教学班参数不属于当前账号会话")
            return
        }
        guard !isPreparingSelection, !isMutatingCourse else
        {
            ChooseCourseDebug.warning("选课准备被忽略：当前仍有另一个准备或提交流程")
            return
        }
        if let conflict = otherSelectedCourse(for: course)
        {
            ChooseCourseDebug.warning("选课准备被拦截：同一门课程已选其他教学班")
            activeAlert = .feedback(CourseActionFeedback(
                title: "这门课程已选其他教学班",
                message: "《\(conflict.courseName)》已选其他教学班，请先退选后再选择新的教学班。",
                kind: .warning
            ))
            return
        }
        beginPreparingSelection()
        ChooseCourseDebug.info("开始判断课程是否需要子教学班")
        Task
        {
            do
            {
                let preparation = try await CourseMutationService.shared.prepareSelection(
                    for: course,
                    cookie: cookie,
                    semester: semester
                )
                await MainActor.run
                {
                    guard self.isCurrentCourseSession(session) else
                    {
                        ChooseCourseDebug.info("子教学班准备结果已过期，忽略旧账号或旧目录结果")
                        return
                    }
                    self.preparingSelectionRequestID = nil
                    switch preparation
                    {
                    case let .direct(teachingClass):
                        ChooseCourseDebug.info("UI 判断为单层课程，开始一次性选课提交")
                        let pending = PendingSelection(
                            course: course,
                            childClass: teachingClass,
                            cookie: cookie,
                            semester: semester,
                            session: session
                        )
                        Task { await self.submitSelection(pending) }
                    case let .needsChildSelection(childClasses):
                        ChooseCourseDebug.info("UI 判断为多层课程，展示子教学班 Sheet（\(childClasses.count)项）")
                        self.childSelectionState = ChildSelectionState(
                            course: course,
                            childClasses: childClasses,
                            cookie: cookie,
                            semester: semester,
                            session: session
                        )
                    }
                }
            }
            catch
            {
                await MainActor.run
                {
                    guard self.isCurrentCourseSession(session) else { return }
                    self.preparingSelectionRequestID = nil
                    ChooseCourseDebug.error("准备选课失败：\(error.localizedDescription)")
                    self.showErrorFeedback(error)
                }
            }
        }
    }

    func requestDropConfirmation(_ course: SelectedCourse)
    {
        guard !isMutatingCourse else
        {
            ChooseCourseDebug.warning("退选点击被忽略：当前已有写操作进行中")
            return
        }
        ChooseCourseDebug.info("UI 点击退选：课程号=\(course.courseCode ?? course.courseID)")
        activeAlert = .confirmation(.drop(course))
    }

    /// 写操作开始：作废在途的已选列表读取，防止旧快照在写成功之后回写。
    private func beginMutation()
    {
        isMutatingCourse = true
        selectedCoursesRequestID = UUID()
        selectedCoursesLoadTask = nil
        isLoadingSelectedCourses = false
    }

    func submitSelection(_ pending: PendingSelection) async
    {
        guard isCurrentCourseSession(pending.session) else
        {
            ChooseCourseDebug.warning("选课提交被拦截：待提交教学班已不属于当前账号会话")
            return
        }
        guard !isMutatingCourse else
        {
            ChooseCourseDebug.warning("选课确认被忽略：已有写操作进行中")
            return
        }
        beginMutation()
        ChooseCourseDebug.info("UI 开始执行一次性选课提交")
        do
        {
            let result = try await CourseMutationService.shared.select(
                course: pending.course,
                teachingClass: pending.childClass,
                cookie: pending.cookie,
                semester: pending.semester
            )
            // 选课请求本身不能取消；但账号或目录在等待期间变更时，绝不回写旧结果、
            // 不复用旧 Cookie 刷新新账号的课程列表。
            guard isCurrentCourseSession(pending.session) else
            {
                isMutatingCourse = false
                ChooseCourseDebug.warning("选课请求已返回，但账号或目录已切换；忽略旧会话结果")
                return
            }
            isMutatingCourse = false
            if result.succeeded
            {
                // AC-4：成功后只回查已选状态，不 invalidateCatalog——保留已翻页数、
                // 展开态、滚动位置与教学班缓存。
                showFeedback(for: result, successTitle: "选课结果")
                await refreshCatalogSelectionState(
                    cookie: pending.cookie,
                    semester: pending.semester,
                    session: pending.session
                )
            }
            else if result.status == .unknown
            {
                // AC-6：unknown 是最需要回查的状态，自动做一次只读核验后再反馈。
                await recheckAfterUnknown(
                    .selection(pending.course),
                    cookie: pending.cookie,
                    semester: pending.semester,
                    session: pending.session
                )
            }
            else
            {
                showFeedback(for: result, successTitle: "选课结果")
                if result.verified == true
                {
                    // 重复选课提示代表教务已确认该课程存在于已选列表，直接把入口更新为退选。
                    await refreshCatalogSelectionState(
                        cookie: pending.cookie,
                        semester: pending.semester,
                        session: pending.session
                    )
                }
            }
        }
        catch
        {
            guard isCurrentCourseSession(pending.session) else
            {
                isMutatingCourse = false
                ChooseCourseDebug.warning("旧会话的选课请求失败，已忽略其界面反馈")
                return
            }
            isMutatingCourse = false
            ChooseCourseDebug.error("选课提交流程异常：\(error.localizedDescription)")
            showErrorFeedback(error)
        }
    }

    func submitDrop(_ course: SelectedCourse) async
    {
        let session = currentCourseSession
        guard isCurrentCourseSession(session) else
        {
            ChooseCourseDebug.warning("退选提交被拦截：当前账号会话已变化")
            return
        }
        guard !isMutatingCourse else
        {
            ChooseCourseDebug.warning("退选确认被忽略：已有写操作进行中")
            return
        }
        beginMutation()
        ChooseCourseDebug.info("UI 开始执行一次性退选提交")
        let requestedSemester = semester
        do
        {
            // AC-7：优先复用当前目录会话的 Cookie，不再每次退选都做一次完整 CAS 登录。
            var usedCachedCookie = true
            var cookie = catalogCookie ?? ""
            if cookie.isEmpty
            {
                usedCachedCookie = false
                cookie = try await loginForCourseSelection()
            }
            guard isCurrentCourseSession(session) else
            {
                isMutatingCourse = false
                ChooseCourseDebug.warning("退选登录完成后账号已切换，本次不会提交旧账号的退选请求")
                return
            }
            var result: CourseMutationResult
            do
            {
                result = try await CourseMutationService.shared.drop(
                    course: course,
                    cookie: cookie,
                    semester: requestedSemester
                )
            }
            catch let error where usedCachedCookie && isSessionExpired(error)
            {
                // 复用的目录 Cookie 已过期：sessionExpired 只会在响应是登录页时抛出，
                // 说明退选写请求没有被受理，因此重新登录后重跑一次退选流程是安全的。
                ChooseCourseDebug.warning("复用的目录会话已过期，重新登录后再执行退选流程")
                cookie = try await loginForCourseSelection()
                guard isCurrentCourseSession(session) else
                {
                    isMutatingCourse = false
                    ChooseCourseDebug.warning("退选登录完成后账号已切换，本次不会提交旧账号的退选请求")
                    return
                }
                result = try await CourseMutationService.shared.drop(
                    course: course,
                    cookie: cookie,
                    semester: requestedSemester
                )
            }
            guard isCurrentCourseSession(session) else
            {
                isMutatingCourse = false
                ChooseCourseDebug.warning("退选请求已返回，但账号或目录已切换；忽略旧会话结果")
                return
            }
            isMutatingCourse = false
            if usedCachedCookie == false || catalogCookie != cookie
            {
                catalogCookie = cookie
            }
            if result.succeeded
            {
                showFeedback(for: result, successTitle: "退选结果")
                // AC-4：退选成功只刷新已选列表（目录的“已选”状态由它驱动），
                // 不再清空目录回到第 1 页。
                await loadSelectedCourses(cookie: cookie)
            }
            else if result.status == .unknown
            {
                await recheckAfterUnknown(
                    .drop(course),
                    cookie: cookie,
                    semester: requestedSemester,
                    session: session
                )
            }
            else
            {
                showFeedback(for: result, successTitle: "退选结果")
                if result.verified == true
                {
                    await loadSelectedCourses(cookie: cookie)
                }
            }
        }
        catch
        {
            guard isCurrentCourseSession(session) else
            {
                isMutatingCourse = false
                ChooseCourseDebug.warning("旧会话的退选请求失败，已忽略其界面反馈")
                return
            }
            isMutatingCourse = false
            ChooseCourseDebug.error("退选提交流程异常：\(error.localizedDescription)")
            showErrorFeedback(error)
        }
    }

    // MARK: - unknown 回查

    enum RecheckTarget
    {
        case selection(CourseSearchResult)
        case drop(SelectedCourse)
    }

    /// unknown 后自动做一次只读回查，再按回查结果给出反馈；仍未确认时提供「重新核验」。
    private func recheckAfterUnknown(
        _ target: RecheckTarget,
        cookie: String,
        semester: SelectedCourseSemester,
        session: CourseSelectionSession
    ) async
    {
        guard isCurrentCourseSession(session), !isRechecking, !isMutatingCourse else { return }
        let title: String
        switch target
        {
        case .selection: title = "选课结果"
        case .drop: title = "退选结果"
        }
        isRechecking = true
        let readSucceeded = await refreshCatalogSelectionState(cookie: cookie, semester: semester, session: session)
        isRechecking = false
        guard isCurrentCourseSession(session) else { return }

        let outcome: CourseRecheckOutcome
        switch target
        {
        case let .selection(course):
            outcome = CourseRecheckDecision.selection(
                readSucceeded: readSucceeded,
                isSelected: SelectedCourseMatching.contains(course: course, in: selectedCourses)
            )
        case let .drop(course):
            outcome = CourseRecheckDecision.drop(
                readSucceeded: readSucceeded,
                isStillSelected: SelectedCourseMatching.contains(course: course, in: selectedCourses)
            )
        }

        let followUp: CourseFeedbackFollowUp?
        switch outcome
        {
        case .confirmed:
            let message = target.isSelection
                ? "已重新核验：该课程已在已选课程中。"
                : "已重新核验：该课程已从已选课程中移除。"
            activeAlert = .feedback(CourseActionFeedback(title: title, message: message, kind: .success))
            notify(.success)
            return
        case .notConfirmed:
            let message = target.isSelection
                ? "已重新核验：已选列表中仍未出现该课程。请以教务网页为准；不会自动重复提交。"
                : "已重新核验：已选列表中仍包含该课程。请以教务网页为准；不会自动重复提交。"
            followUp = target.followUp
            activeAlert = .feedback(CourseActionFeedback(title: "\(title)待确认", message: message, kind: .warning, followUp: followUp))
            notify(.warning)
        case .readFailed:
            let message = "自动重新核验未能读取已选课程。请以教务网页为准；不会自动重复提交。"
            followUp = target.followUp
            activeAlert = .feedback(CourseActionFeedback(title: "\(title)待确认", message: message, kind: .warning, followUp: followUp))
            notify(.warning)
        }
    }

    /// 用户点 Alert 的「重新核验」：再做一次只读回查（不重发写请求）。
    func performFeedbackFollowUp(_ followUp: CourseFeedbackFollowUp) async
    {
        guard !isMutatingCourse, !isRechecking else { return }
        guard let cookie = catalogCookie, !cookie.isEmpty else
        {
            activeAlert = .feedback(CourseActionFeedback(
                title: "无法重新核验",
                message: "课程目录会话已失效，请下拉刷新课程目录后再试。",
                kind: .warning
            ))
            return
        }
        let session = currentCourseSession
        let currentSemester = semester
        switch followUp
        {
        case let .recheckSelection(course):
            await recheckAfterUnknown(.selection(course), cookie: cookie, semester: currentSemester, session: session)
        case let .recheckDrop(course):
            await recheckAfterUnknown(.drop(course), cookie: cookie, semester: currentSemester, session: session)
        }
    }

    // MARK: - 已选课程读取

    /// 读取已选课程；重复调用会等待正在进行的同一次读取（不会静默丢弃）。
    /// 目录已经建立的会话 Cookie 由调用方传入，避免每次刷新重做一次 CAS 登录。
    func loadSelectedCourses(cookie: String? = nil) async
    {
        if let selectedCoursesLoadTask
        {
            ChooseCourseDebug.info("已有进行中的已选课程读取，等待同一次结果")
            await selectedCoursesLoadTask.value
            return
        }
        guard !isMutatingCourse else
        {
            ChooseCourseDebug.warning("写操作进行中，暂不读取已选课程")
            return
        }
        let requestedAccount = accountIdentifier
        guard !requestedAccount.isEmpty else
        {
            ChooseCourseDebug.warning("读取已选课程被拦截：当前没有登录教务账号")
            selectedCoursesError = "请先登录教务账号后再查询已选课程。"
            return
        }

        let requestID = UUID()
        selectedCoursesRequestID = requestID
        isLoadingSelectedCourses = true
        selectedCoursesError = nil
        let fallbackSemester = semester
        let task = Task { @MainActor in
            await self.performLoadSelectedCourses(
                cookie: cookie,
                requestedAccount: requestedAccount,
                requestID: requestID,
                fallbackSemester: fallbackSemester
            )
        }
        selectedCoursesLoadTask = task
        await task.value
        if selectedCoursesRequestID == requestID
        {
            selectedCoursesLoadTask = nil
        }
    }

    private func performLoadSelectedCourses(
        cookie: String?,
        requestedAccount: String,
        requestID: UUID,
        fallbackSemester: SelectedCourseSemester
    ) async
    {
        var resolvedSemester = fallbackSemester
        var pageContext = CourseSelectionContext()
        ChooseCourseDebug.info("开始读取已选课程：\(fallbackSemester.displayName)")
        do
        {
            let currentCookie: String
            if let cookie
            {
                currentCookie = cookie
            }
            else
            {
                currentCookie = try await loginForCourseSelection()
            }
            guard isCurrentAccount(requestedAccount), requestID == selectedCoursesRequestID else { return }
            // 已选页顶部的学年/轮次/学分规则来自同一份选课页面。即使该展示请求失败，
            // 已选课程本身仍照常显示，并退回主页面已加载到的元数据。
            var overview = catalogOverview
            do
            {
                let loadedContext = try await CourseSelectionPageService.load(
                    cookie: currentCookie,
                    semester: fallbackSemester
                )
                pageContext = loadedContext
                resolvedSemester = loadedContext.resolvedSemester(fallback: fallbackSemester)
                overview = loadedContext.overview
            }
            catch
            {
                ChooseCourseDebug.warning("已选页展示元数据读取失败，将使用已有元数据：\(error.localizedDescription)")
            }
            let courses = try await SelectedCourseAPI.shared.fetchSelectedCourses(
                cookie: currentCookie,
                semester: resolvedSemester
            )
            let merged = await enrichingSelectedCourses(
                courses,
                cookie: currentCookie,
                semester: resolvedSemester,
                pageContext: pageContext
            )
            guard isCurrentAccount(requestedAccount), requestID == selectedCoursesRequestID else { return }
            selectedCourses = merged.courses
            unmatchedSelectedCourseSchedules = merged.unmatched
            semester = resolvedSemester
            selectedCourseOverview = overview.replacingSelectedCredit(with: selectedCreditTotal(in: merged.courses))
            isLoadingSelectedCourses = false
            ChooseCourseDebug.info(
                "已选课程读取成功：\(merged.courses.count) 门，未映射的真实排课=\(merged.unmatched.count) 条"
            )
        }
        catch
        {
            guard isCurrentAccount(requestedAccount), requestID == selectedCoursesRequestID else { return }
            if cookie != nil, isSessionExpired(error)
            {
                // 复用的目录 Cookie 已过期：只重新登录一次并重跑同一只读流程。
                ChooseCourseDebug.warning("复用的目录 Cookie 已过期，重新登录后重试已选课程读取")
                await performLoadSelectedCourses(
                    cookie: nil,
                    requestedAccount: requestedAccount,
                    requestID: requestID,
                    fallbackSemester: fallbackSemester
                )
                return
            }
            ChooseCourseDebug.error("已选课程读取失败：\(error.localizedDescription)")
            selectedCoursesError = userFacingMessage(for: error)
            isLoadingSelectedCourses = false
        }
    }

    /// 选课已选列表可能只给主教学班；课表接口补回实验 / 子教学班的实际节次。
    /// 补充读取失败绝不阻断已选课程或退选流程，避免一个辅助模块让整个页面不可用。
    private func enrichingSelectedCourses(
        _ courses: [SelectedCourse],
        cookie: String,
        semester: SelectedCourseSemester,
        pageContext: CourseSelectionContext = CourseSelectionContext()
    ) async -> SelectedCourseScheduleMergeResult
    {
        guard !courses.isEmpty else
        {
            return SelectedCourseScheduleMergeResult(courses: courses, unmatched: [])
        }

        do
        {
            var resolvedPageContext = pageContext
            // 目录回查路径未必已经保存过 Index/Display 上下文；仅在课程行自身也
            // 缺字段时补读当前账号页面，避免用旧账号或设备日期猜参数。
            let supplementFields = ["xkkz_id", "bklx_id", "kklxdm", "rlkz", "zyh_id", "njdm_id"]
            let pageValues = resolvedPageContext.values
            let needsPageContext = courses.contains
            { course in
                supplementFields.contains
                { field in
                    let value = course.selectionContext.values[field] ?? pageValues[field] ?? ""
                    return value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
            }
            if needsPageContext
            {
                do
                {
                    let loadedContext = try await CourseSelectionPageService.load(
                        cookie: cookie,
                        semester: semester
                    )
                    resolvedPageContext = loadedContext
                }
                catch
                {
                    ChooseCourseDebug.warning("补充实验课表时未能读取当前选课页上下文：\(error.localizedDescription)")
                }
            }
            let schedules = try await SelectedCourseScheduleAPI.shared.fetchSchedules(
                cookie: cookie,
                courses: courses,
                pageContext: resolvedPageContext
            )
            let result = SelectedCourse.mergingScheduleEntries(schedules, into: courses)
            ChooseCourseDebug.info(
                "真实课表补充完成：已挂接=\(schedules.count - result.unmatched.count) 条，未映射=\(result.unmatched.count) 条"
            )
            return result
        }
        catch
        {
            ChooseCourseDebug.warning("真实课表补充读取失败，已选课程仍可正常使用：\(error.localizedDescription)")
            return SelectedCourseScheduleMergeResult(courses: courses, unmatched: [])
        }
    }

    /// 这个回查只更新目录的显示状态；真正退选时 CourseMutationService 仍会重新登录、刷新并校验。
    /// 返回是否成功读到了最新已选列表（unknown 回查据此区分“仍未确认”与“读取失败”）。
    @discardableResult
    func refreshCatalogSelectionState(
        cookie: String,
        semester: SelectedCourseSemester,
        session: CourseSelectionSession
    ) async -> Bool
    {
        do
        {
            let current = try await SelectedCourseAPI.shared.fetchSelectedCourses(
                cookie: cookie,
                semester: semester
            )
            guard isCurrentCourseSession(session) else
            {
                ChooseCourseDebug.info("目录已选状态回查已过期，忽略旧账号或旧目录结果")
                return false
            }
            let merged = await enrichingSelectedCourses(
                current,
                cookie: cookie,
                semester: semester
            )
            guard isCurrentCourseSession(session) else { return false }
            selectedCourses = merged.courses
            unmatchedSelectedCourseSchedules = merged.unmatched
            selectedCourseOverview = catalogOverview.replacingSelectedCredit(with: selectedCreditTotal(in: merged.courses))
            ChooseCourseDebug.info("目录已选状态回查成功：\(merged.courses.count) 门")
            return true
        }
        catch
        {
            guard isCurrentCourseSession(session) else { return false }
            // 目录查询成功时，不让这项辅助读取把整页变成失败状态；点击选课前仍会强校验。
            ChooseCourseDebug.warning("目录已选状态回查失败：\(error.localizedDescription)")
            return false
        }
    }

    // MARK: - 登录与 MFA

    /// 登录 single-flight：并发调用共享同一个 in-flight Task，只弹一次 MFA。
    func loginForCourseSelection() async throws -> String
    {
        let requestedAccount = accountIdentifier
        if let loginTask, loginAccountIdentifier == requestedAccount
        {
            ChooseCourseDebug.info("复用进行中的选课登录任务（single-flight）")
            return try await loginTask.value
        }

        ChooseCourseDebug.info("开始获取本次选课会话 Cookie")
        let userID = schoolID
        let password = encryptedPasswordSchool
        let runner = loginRunner
        let task = Task<String, Error> { @MainActor [weak self] in
            guard let self else { throw CancellationError() }
            let mfaProvider: MFACodeProvider = { phone in
                await self.requestMFACode(maskedPhone: phone)
            }
            if let runner
            {
                return try await runner(userID, password, mfaProvider)
            }
            // SchoolAcademicAPI 内部保存 CAS / 教务 Cookie。每次登录都用一个新的容器，避免
            // 在切换学号后把上一位同学的负载均衡 Cookie 带入本次选课页面。
            let currentAccountQuery = SchoolAcademicAPI()
            return try await currentAccountQuery.loginAndGetCookie(
                username: userID,
                rsaPassword: password,
                mfaCodeProvider: mfaProvider
            )
        }
        loginTask = task
        loginAccountIdentifier = requestedAccount
        do
        {
            let cookie = try await task.value
            if loginAccountIdentifier == requestedAccount
            {
                loginTask = nil
                loginAccountIdentifier = ""
            }
            ChooseCourseDebug.info("选课会话 Cookie 获取成功（内容已隐藏）")
            return cookie
        }
        catch
        {
            if loginAccountIdentifier == requestedAccount
            {
                loginTask = nil
                loginAccountIdentifier = ""
            }
            throw error
        }
    }

    /// 第二次 MFA 请求不会覆盖已保存的 continuation：若已有待决验证码输入，
    /// 新来的调用排队共享同一次输入结果（切换账号时统一 resolve(nil)）。
    func requestMFACode(maskedPhone: String?) async -> String?
    {
        if mfaPromptActive
        {
            ChooseCourseDebug.info("已有待决的二次验证请求，复用同一验证码输入")
            return await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
                mfaWaiters.append(continuation)
            }
        }

        mfaPromptActive = true
        ChooseCourseDebug.info("选课登录需要二次验证，展示验证码输入 Sheet")
        mfaMaskedPhone = maskedPhone ?? ""
        mfaCode = ""
        mfaSendCodeAction = MFACodeContext.activeSendCodeAction
        await Task.yield()
        showMFASheet = true
        return await withCheckedContinuation
        { continuation in
            mfaContinuation = continuation
        }
    }

    func resolveMFACode(_ code: String?)
    {
        let normalized = code?.trimmingCharacters(in: .whitespacesAndNewlines)
        ChooseCourseDebug.info("二次验证输入结束：\(normalized?.isEmpty == false ? "已输入" : "已取消或为空")")
        showMFASheet = false
        mfaPromptActive = false
        let continuation = mfaContinuation
        mfaContinuation = nil
        let waiters = mfaWaiters
        mfaWaiters = []
        mfaSendCodeAction = nil
        continuation?.resume(returning: normalized)
        for waiter in waiters
        {
            waiter.resume(returning: normalized)
        }
    }

    // MARK: - Sheet / Alert 衔接

    func didSelectParentClass(_ parentClass: CourseSearchResult)
    {
        guard let state = parentSelectionState else { return }
        ChooseCourseDebug.info("用户在主教学班 Sheet 选择了一个选项，等待 Sheet 完全关闭后继续")
        pendingSelectionAfterParentSheet = PendingParentSelection(
            course: parentClass,
            cookie: state.cookie,
            semester: state.semester,
            session: state.session
        )
        parentSelectionState = nil
    }

    func didSelectChildClass(_ childClass: CourseChildClass)
    {
        guard let state = childSelectionState else { return }
        ChooseCourseDebug.info("用户在子教学班 Sheet 选择了一个选项，等待 Sheet 完全关闭后提交选课")
        pendingSelectionAfterChildSheet = PendingSelection(
            course: state.course,
            childClass: childClass,
            cookie: state.cookie,
            semester: state.semester,
            session: state.session
        )
        childSelectionState = nil
    }

    /// 选中子班本身就是用户的选课确认；`onDismiss` 时 Sheet 已真正离场，再提交即可稳定反馈结果。
    func submitPendingSelectionAfterChildSheet()
    {
        guard let pending = pendingSelectionAfterChildSheet else { return }
        pendingSelectionAfterChildSheet = nil
        guard isCurrentCourseSession(pending.session) else
        {
            ChooseCourseDebug.warning("子教学班 Sheet 已属于旧账号或旧目录，本次不会提交选课")
            return
        }

        guard !isMutatingCourse else
        {
            ChooseCourseDebug.warning("子班 Sheet 关闭后未提交：已有写操作进行中")
            return
        }
        ChooseCourseDebug.info("子教学班 Sheet 已关闭，开始一次性选课提交")
        Task { await submitSelection(pending) }
    }

    /// 主教学班 Sheet 只负责让用户选教学班；浮层完全关闭后再继续读取子教学班或提交。
    func submitPendingSelectionAfterParentSheet()
    {
        guard let pending = pendingSelectionAfterParentSheet else { return }
        pendingSelectionAfterParentSheet = nil
        guard isCurrentCourseSession(pending.session) else
        {
            ChooseCourseDebug.warning("主教学班 Sheet 已属于旧账号或旧目录，本次不会继续读取")
            return
        }
        guard !isMutatingCourse else
        {
            ChooseCourseDebug.warning("主教学班 Sheet 关闭后未继续：已有写操作进行中")
            return
        }
        ChooseCourseDebug.info("主教学班 Sheet 已关闭，继续判断课程层级")
        startSelectionPreparation(
            for: pending.course,
            cookie: pending.cookie,
            semester: pending.semester,
            session: pending.session
        )
    }

    // MARK: - 反馈与错误文案

    func showFeedback(for result: CourseMutationResult, successTitle: String)
    {
        let kind: CourseActionFeedback.Kind
        switch result.status
        {
        case .success:
            kind = .success
        case .rejected:
            kind = .error
        case .unknown:
            kind = .warning
        }
        activeAlert = .feedback(CourseActionFeedback(title: successTitle, message: result.message, kind: kind))
        ChooseCourseDebug.info("UI 展示\(successTitle)：状态=\(feedbackStatusName(kind))")
        notify(kind)
    }

    func showErrorFeedback(_ error: Error)
    {
        ChooseCourseDebug.error("UI 展示错误反馈：\(error.localizedDescription)")
        activeAlert = .feedback(CourseActionFeedback(title: "操作未完成", message: userFacingMessage(for: error), kind: .error))
        notify(.error)
    }

    func notify(_ kind: CourseActionFeedback.Kind)
    {
        let feedbackGenerator = UINotificationFeedbackGenerator()
        switch kind
        {
        case .success:
            feedbackGenerator.notificationOccurred(.success)
        case .warning:
            feedbackGenerator.notificationOccurred(.warning)
        case .error:
            feedbackGenerator.notificationOccurred(.error)
        }
    }

    func userFacingMessage(for error: Error) -> String
    {
        if let queryError = error as? SelectedCourseQueryError
        {
            return queryError.localizedDescription
        }
        if let selectionError = error as? CourseSelectionServiceError
        {
            return selectionError.localizedDescription
        }

        let errorInfo = error as NSError
        if errorInfo.domain == "LoginFailed" || errorInfo.domain == "NoLocationStep2"
        {
            return "教务登录失败，请检查账号信息后重试。"
        }
        return error.localizedDescription
    }

    private func isSessionExpired(_ error: Error) -> Bool
    {
        if let selectionError = error as? CourseSelectionServiceError,
           case .sessionExpired = selectionError
        {
            return true
        }
        if let queryError = error as? SelectedCourseQueryError,
           case .sessionExpired = queryError
        {
            return true
        }
        return false
    }

    private func feedbackStatusName(_ kind: CourseActionFeedback.Kind) -> String
    {
        switch kind
        {
        case .success: return "成功"
        case .warning: return "提示"
        case .error: return "错误"
        }
    }
}

private extension ChooseCourseModel.RecheckTarget
{
    var isSelection: Bool
    {
        if case .selection = self { return true }
        return false
    }

    var followUp: CourseFeedbackFollowUp
    {
        switch self
        {
        case let .selection(course): return .recheckSelection(course)
        case let .drop(course): return .recheckDrop(course)
        }
    }
}
