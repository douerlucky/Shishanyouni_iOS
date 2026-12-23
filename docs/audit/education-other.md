# 审计：Education 其他（Course 全校课程查询 / ITC 教学作业 / TeachingEvaluation 教学评价）

- 审计人：edu-other（共享任务 task-7）
- 基线：`00f70b7`（2026-12-22）；只读审查，未改任何源代码/测试/配置。
- 范围：`shishanyouni/Education/Course/**`（8 文件，1,507 行）、`shishanyouni/Education/ITC/**`（8 文件，1,602 行）、`shishanyouni/Education/TeachingEvaluation/**`（4 文件，883 行），共 20 个 Swift 文件、3,992 行。
- 方法：先读 `docs/code-organization.md` 的目录职责与“表单统一用 HTTPForm”约定，再逐文件通读全部 3,992 行；对每条疑点回读跨模块上下文（`CurriculumStore`、`CurriculumModels`、`CurriculumSemester`、`SchoolAcademicAPI`、`SchoolDirectAPI`、`HTTPForm`、`NetworkService`、`MFACodeInputSheet`、`Weekday`、`StudyPeriod`、`HomeView`、`MainTabView`），并对照 `TeachingEvaluationTests`、`APIModelTests` 的实际断言。
- 未覆盖：没有模拟器/真机与真实教务账号，不能验证真实 HTML 结构、CAS 是否强制 MFA、`schoolYear` 字段格式与运行时性能（Instruments）；未构建/运行测试；未审其他 Education 模块（其他队友负责）；本地未提交的签名/开学日期改动按指示不纳入。
- 结论：Course 的“查询→详情→加入课表”主链路在**跨学期**场景会把课写错学期，且多条失败路径把错误伪装成“无结果/无详情”；ITC 是本次范围内风险最集中的模块（自建 CAS 登录缺 MFA、会话过期显示“暂无作业”、详情刷新按钮失效、详情 N+1 请求无上限）；TeachingEvaluation 的会话/账号/分页守卫做得相对完整，主要是少量 UX 与收尾问题。

## Top findings

| ID | 级别 | 类别 | 标题 | 证据 |
|---|---|---|---|---|
| AC-1 | P0 | 数据正确性 | 「添加到课表」永远写入当前学期，与正在查询的学期无关 | `CourseDetailView.swift:197,212,238-239`；`AllCourseView.swift:20-23,176-200` |
| AC-2 | P1 | 可靠性 | 课表写入失败仍提示「已添加」并震动成功 | `CourseDetailView.swift:211-215`；`CurriculumStore.swift:197-216,698-725` |
| AC-3 | P1 | UX / 错误处理 | 课程搜索失败被吞，界面显示成「未找到相关课程」 | `AllCourseView.swift:274-282,49-68` |
| AC-4 | P1 | UX / 错误处理 | 课程详情加载失败显示「无班级详情」，无重试入口 | `CourseDetailView.swift:178-182,34-50` |
| AC-5 | P1 | 正确性 | 直连课程查询用 `urlQueryAllowed` 拼表单，含 `+`/`&` 的关键词被破坏 | `CourseAPI.swift:170-175`；`HTTPForm.swift:6-17` |
| AC-6 | P1 | 可靠性 / 登录 | ITC 自建 CAS 登录完全绕过 MFA 检测 | `ITCAPI.swift:67-151,123`；`SchoolAcademicAPI.swift:179-318,380` |
| AC-7 | P1 | UX / 错误处理 | ITC 会话失效的 200 登录页被解析成「暂无作业」/空白详情 | `ITCAPI.swift:232-261,300-325`；`AssignmentsView.swift:39-49` |
| AC-8 | P1 | UX / 正确性 | 作业详情页的刷新按钮被 `questionList != nil` 守卫短路，永远不刷新 | `AssignmentDetailView.swift:135-141,94-103`；`AssignmentsView.swift:211-224` |
| AC-9 | P1 | 性能 / 可靠性 | 进作业列表后对所有作业无上限并发拉详情，失败全静默 | `AssignmentsView.swift:173-225,197` |
| AC-10 | P1 | 可靠性 | 切课请求 `try?` 吞错，失败时可能把上一门课的作业当成本课 | `ITCAPI.swift:227-244,276-282` |
| AC-11 | P1 | 性能 / 登录 | 直连课程每次搜索、每次进详情都完整重登 CAS，可能重复触发 MFA | `AllCourseView.swift:246-252`；`CourseDetailView.swift:150-156`；`SchoolAcademicAPI.swift:324-325` |
| AC-12 | P1 | UX | 刷新时整页被 ProgressView 替换，失败后旧列表丢失 | `ITCView.swift:29-53,118-143`；`AssignmentsView.swift:18-38,147-171` |
| AC-13 | P1 | 账号隔离 | ITC 不随账号切换重置：旧账号课程列表 + 全局 cookieJar；评教已有守卫 | `ITCView.swift:5-16,112-143`；`ITCAPI.swift:7`；`TeachingEvaluationView.swift:73-85,249-260` |

> AC-1 是唯一 P0：它会产生落到错误学期的持久化数据。其余 P1 按用户影响从大到小排。P2 见 A、B 两节末尾的「P2（A 类）」「P2（B 类）」列表（AC-P2-1…AC-P2-24、26、27）及 C 节的维护性条目。

## A. 用户操作逻辑与状态处理

### AC-1（P0）「添加到课表」永远写入当前学期，与正在查询的学期无关
- **证据**：`CourseDetailView.swift:197` 取 `curriculumStore.currentSemester`，`:212` 用这个 semester 调 `saveCourses`；但该条 `Course` 的 `term` 在 `:238` 由 `course.xnm/xqm` 算出，来源是查询结果的学期。查询学期由用户在 `AllCourseView.swift:20-23, 176-200` 任选（当前学年前 3 年到当前学年，最多 8 个学期）。
- **现状**：用户把学期切到 2024–2025 第二学期，搜到课、进详情点「添加到课表」，课被追加进 2026–2027 第一学期的 `SemesterTimetable`；而 `Course.term` 仍写 `2024-2`。详情页头部也没有显示“将写入哪个学期”。
- **为什么是问题**：课表页按学期索引读取，用户会以为加到了正在看的学期；`CourseGroupKey.term`（`CurriculumModels.swift:199-209`）与所在 `SemesterTimetable` 不一致，`所有课程` 的分组/去重、跨学期移动和后续重导匹配都可能对不上；只能手动移回。
- **建议**：由 `course.xnm/xqm` 解出目标 `CurriculumSemester`（可复用 `CurriculumSemester(legacyTerm:)`，`CurriculumSemester.swift:45-56`），在按钮/Alert 中明示目标学期并写入该学期；若目标不是 `currentSemester`，提供“同时切换到该学期”的选项；写路径复用 `saveCourseGroup` 的校验/提醒同步。补一条跨学期添加的单测。
- **影响面**：只有查询学期 ≠ 当前学期时触发（CAS 学期选择器、狮山有你跨学期结果都可能）；迁移无成本，改动集中在 `addToSchedule`。**置信度：高**（代码路径直接）。

### AC-3（P1）课程搜索失败被吞，界面显示成「未找到相关课程」
- **证据**：`AllCourseView.swift:274-282` 的 `catch` 只 `print` 后 `isLoading = false`，视图没有 `errorMessage` 状态（`AllCourseView.swift:7-22`）。随后的空态 `:49-68` 一律显示 `searchText.isEmpty ? 全校课程查询 : 未找到相关课程` 和提示文案。
- **现状**：断网、超时、CAS 登录失败、MFA 取消、`shishanyouni` 的 code 22 MFA 错误（`CourseAPI.swift:52,103` 会抛 `ShishanyouniAPIError.needMFA`）都落到同一个“未找到相关课程 + 换个关键词试试”。用户无法知道是失败还是真没结果，也没有重试按钮。
- **建议**：加 `@State errorMessage`，失败分支写 `error.localizedDescription`，空态区分“未搜索 / 无结果 / 查询失败”，失败时提供“重试”（保留关键词）；`requestID` 校验不变。
- **影响面**：所有 CAS 直连搜索失败场景；改动只在本文件。**置信度：高**。

### AC-4（P1）课程详情加载失败显示「无班级详情」，无重试入口
- **证据**：`CourseDetailView.swift:178-182` catch 只 `print` + `isLoading = false`；`:34-50` 空态直接说「无班级详情 · 该课程在该学期可能暂无安排」。`fetchData` 只在 `.onAppear` 调一次（`:118-121`）。
- **现状**：网络错误、登录失败或 `classCode` 缺失（`:164-168`）都显示成“暂无安排”，用户会误以为该课程没开课；只能退出页面再进（还不一定成功）。
- **建议**：加 `errorMessage` 状态与失败态（说明 + 重试按钮）；成功但 `groupedClasses.isEmpty` 才显示“暂无安排”；重试直接调 `fetchData`。顺带给 `fetchData` 加可取消的 `.task` 与请求 id，避免重复进入时旧响应覆盖。
- **影响面**：仅本文件；用户信任度影响较大。**置信度：高**。

### AC-7（P1）ITC 会话失效的 200 登录页被解析成「暂无作业」/空白详情
- **证据**：`ITCAPI.fetchAssignments`（`ITCAPI.swift:232-243`）只检查 2xx 与 UTF-8，再按 `fas fa-clock` / `fas fa-history` 找区块（`:248-259`），找不到就返回两个空数组；`fetchAssignmentDetail`（`:307-325`）同理返回 `nil/[]`。`isLoggedIn` 只看 cookieJar 里有没有 `educg_session` 这个 key（`:25`），不查是否过期。
- **现状**：`educg_session` 过期后，学校返回 HTTP 200 的 CAS 登录页。列表解析为空 → `AssignmentsView.swift:39-49` 显示「暂无作业」；详情解析为空 → 只显示作业名/截止时间，没有题目，也没有错误。用户不会意识到需要退出重新登录。
- **建议**：在 `fetchAssignments` / `fetchAssignmentDetail` 的响应里识别登录页（`name="execution"`、统一身份认证、`login_slogin` 等，参照 `TeachingEvaluationAPI.swift:129-133`），抛 `ITCError.notLoggedIn`；UI 提示“登录已失效，请返回课程列表刷新”。列表失败时保留原内容并给重试，而不是“暂无作业”。
- **影响面**：所有长时间停留/后台回来后的 ITC 使用；改动在 API 的两个响应处 + 文案。**置信度：高**（解析路径确定；登录页 HTML 形态待真机确认）。

### AC-8（P1）作业详情页的刷新按钮被 `questionList != nil` 守卫短路，永远不刷新
- **证据**：`AssignmentDetailView.load()` 开头 `guard detailAssignment.questionList == nil else { isLoading = false; return }`（`AssignmentDetailView.swift:137-141`），而工具栏刷新按钮 `:94-103` 和 `.task`（`:104`）都调它。`AssignmentsView.load()` 的 `loadDetailsForAll` 已把每个作业的 `questionList` 合并进列表模型（`AssignmentsView.swift:211-224`），再经 NavigationLink 传入详情（`:62-66`）。
- **现状**：用户从列表进入详情时 `questionList` 通常已经非空 → `.task` 直接返回、点「刷新」也直接返回，永远是旧数据；只有列表详情阶段失败（nil）的作业才会真的请求。刷新按钮是“假按钮”。
- **建议**：把守卫改为只在首次无数据时跳过，或 `load(force: Bool = false)`；工具栏刷新/下拉刷新传 `force: true`；`.task` 只在 `questionList == nil` 时调用。
- **影响面**：所有作业详情；改动 5 行内。**置信度：高**。

### AC-12（P1）刷新时整页被 ProgressView 替换，失败后旧列表丢失
- **证据**：`ITCView.loadCourses()` 一进来就 `isLoading = true`（`ITCView.swift:120`），body 首先判断 `if isLoading` 显示全屏 ProgressView（`:29-33`），错误分支 `:34-52` 又把整个列表换掉。`.refreshable`（`:88`）与下拉刷新同用。`AssignmentsView` 同样：`:149` 置 `isLoading`，`:18-38` 用它替换内容。
- **现状**：下拉刷新/点右上角刷新时，已加载的列表瞬间消失、滚动位置丢失；若刷新失败（网络抖动），用户本来能看的列表也没了，只剩错误页。`ITCView` 甚至没有“保留旧列表”的分支（`errorMessage` 优先于 `courses`）。
- **建议**：拆 `isLoading`（首次加载）与 `isRefreshing`（保留旧内容 + 顶部小指示）；失败时只在已有内容上方显示错误 banner/重试，不清空 `courses`；`errorMessage` 分支放在 `!courses.isEmpty` 之后。
- **影响面**：ITC 两页；小改。**置信度：高**。

### AC-13（P1）ITC 不随账号切换重置：旧课程列表 + 全局 cookieJar
- **证据**：`ITCView` 没有 `.task(id:)` / `.onChange(of: user.account.school_id)`，也没有 `.id(...)`（`ITCView.swift:5-16,112-115`）；`ITCAPI` 是 `static let shared` 且 `cookieJar` 是可变成员（`ITCAPI.swift:5-7`）。对比 `TeachingEvaluationView.swift:73-85,249-260,317-321` 用 `account` + `isCurrent` 防串号；`HomeView.swift:381-418` 只给 `AcademicView`/`AIAssistantView` 加了 `.id(school_id)`。
- **现状**：从首页进 ITC → 切到「我的」换账号 → 回首页 Tab（NavigationStack 状态通常保留）→ ITC 仍显示上一个账号的课程列表；点进去 `fetchAssignments` 用旧 cookie 拉到的仍是旧账号作业。`ITCView` 的 `loadCourses` 用的是新 `user`，但不触发；列表不会变。
- **建议**：与评教一致：`.task(id: user.account.school_id)` 里在账号变更时清空 `courses`/`errorMessage` 并重新加载；`ITCAPI` 提供 `resetSession()` 在账号切换/登出时调用；或给 `ITCView().id(user.account.school_id)`。
- **影响面**：多账号/切换账号用户；与隐私有关（作业数据）。**置信度：中高**（切换账号后导航栈是否保留需真机确认，但代码层确实没有防护）。

### P2（A 类）用户逻辑 / 提示 / 无障碍
- **AC-P2-1 学期选择 sheet 没有取消，Picker 直接绑定状态**：`AllCourseView.swift:162-205,176-194` 的 Picker 绑定 `$selectedYear/$selectedTerm`，滑动即生效；下滑关闭（无取消按钮）后旧结果仍在、但年限标签/下一次查询已换成新学年 → “结果属于哪个学期”对不上。建议给 sheet 用临时副本，确认后才提交；或关闭时清空结果。
- **AC-P2-2 切换数据源清空结果却不重搜**：`AllCourseView.swift:327-334` 把 `courses=[]`、`searchRequestID` 换新，但 `searchText` 非空时空态仍显示「未找到相关课程」（`:61-67`）——实际没有查。建议切换后自动用新 source 重查，或把空态文案改成“切换后点搜索”。
- **AC-P2-3 过期请求仍会弹 MFA 弹窗**：`AllCourseView.swift:249-251` 调 `requestMFACode`，但 `:340-351` 没校验 `requestID`；用户提交 CAS 搜索后清空搜索/切数据源（`:114-123,327-334`），旧登录晚到的 MFA 请求仍把 sheet 弹出来，确认后结果又被丢弃。`TeachingEvaluationView.swift:348-350` 有 `guard requestID == request`，照抄即可。
- **AC-P2-4 ITC 未登录时没有前置提示**：`ITCView.swift:123-128` 直接把空 `school_id` / 空密码送 CAS，得到的是「登录失败，请检查账号密码」。评教在 `TeachingEvaluationView.swift:277-280` 有 `schoolAccountRequired` 的明确文案。
- **AC-P2-5 评教手动登录后 Cookie 被丢弃且不刷新**：`TeachingEvaluationView.swift:331-337` 的 `openManualLogin()` 置 `refreshAfterBrowser = false`、`api == nil`；`:109-116` 的 `onFinish` 因 `context.api == nil` 不回写 cookie，`browserDidDismiss`（`:340-345`）直接 return。用户在网页里登录/评教完回来，评教统计仍是旧值，下一次“重试”仍走会失败的自动登录。建议至少回写 Cookie 并 reload；或文案说明这是“在网页里完成评教”。
- **AC-P2-6 评教 WebView 加载失败后没有重试**：`TeachingEvaluationBrowser.swift:18-25` 只显示错误文字；`:162-180` 只把失败写进 `state.errorMessage`；工具栏只有“返回网页/完成”（`:34-47`），“返回网页”在首个页面失败时还是 disabled（`:38-40`）。只能退出重来。建议在 banner 加“重新加载”（`webView.reload()`）。
- **AC-P2-7 添加课程前没有冲突/目标学期提示**：`CourseDetailView.swift:186-216` 直接写入，不检查同学期时段冲突，也不确认；添加成功只在 Alert 里报“已添加”。项目已有 `CurriculumClassSchedule.resolveConflicts`（`CurriculumClassSchedule.swift:105-131`）可复用。
- **AC-P2-8 固定字号与图标按钮无障碍**：`AllCourseComponents.swift:17,39,52,87`、`ClassGroupCard.swift:23,43,62,79,104,111`、`AssignmentComponents.swift:15,25,46,49,114`、`ITCCourseCard.swift:35` 用 `.system(size:)`，不随 Dynamic Type 缩放；`ITCView.swift:103-107`、`AssignmentsView.swift:117-121`、`AssignmentDetailView.swift:98-101` 的刷新按钮是纯图标、无 `accessibilityLabel`；`AssignmentProgressRing` 没有 `accessibilityLabel("已完成 X/Y 题")`。`ddlColor` 只用红色表“已截止”（`AssignmentComponents.swift:68-74`）没有文字。
- **AC-P2-9 部分时段解析失败会被静默丢掉**：`CourseDetailView.swift:188` 用 `compactMap`，`:189` 只判 `parsedCourses.isEmpty`；一个教学班 3 条安排中 1 条星期/节次解析失败，就只加 2 条并提示“已添加 N 条”。建议比对 `parsedCourses.count != infos.count` 时在 Alert 里明确“有 N 条时段无法识别，未加入”。
- **AC-P2-10 周次/节次解析的边界**：`CourseDetailView.swift:296` 的 `for week in first ... last` 与 `:270` 的 `first ... (numbers.dropFirst().first ?? first)` 在数字倒序（如“16-1周”）时会触发 ClosedRange 运行时 trap；`:248` 的 `dayNumber` 直接返回不校验 1...7（异常 day=0/8 会生成 `hasScheduledTime == false` 的课并报成功）。建议 `min/max` 或先 guard `first <= last`，并对 day 做 `(1...7).contains` 校验。
- **AC-P2-11 课程搜索固定 50 条、无翻页**：`CourseAPI.swift:21-26` 写死 `queryModel.showCount=50`、`currentPage=1`，`DirectCourseSearchResponse` 也没解 total。关键词宽泛时可能被静默截断且无提示（服务端是否正好上限 50 待确认）。建议读取 total 并提示“仅显示前 50 条/缩小关键词”，或加分页。
- **AC-P2-12 评教列表用下标当 id**：`TeachingEvaluationView.swift:176` 用 `id: \.offset`；刷新后列表顺序变化会复用错行身份（当前行无状态，暂未表现为 bug）。模型 `TeachingEvaluation` 无 `id`；建议用 `teachingClassID` 等稳定键并 `Identifiable`。
- **AC-P2-13 评教分页串行且无进度**：`TeachingEvaluationAPI.swift:47-72` 的 1...50 页是逐页 await；每页 100 条、无 total 时只能靠 50 页兜底。可选按 total 并发 / 显示“已加载 n/total”。另外 `load()` 的 total 分支不校验 `evaluations.count` 与 total 的重复记录（跨页重复只会被相邻页比较抓到）。
- **AC-P2-14 DateFormatter 每次 body 新建且用设备时区**：`AssignmentComponents.swift:68-74` 的 `ddlColor` 在每张卡片 body 里 `DateFormatter()`，并用设备时区解析学校时间（`yyyy-MM-dd HH:mm:ss`）；跨时区设备上逾期变红会偏。改 `static` formatter + `Calendar.school` 时区。
- **AC-P2-15 ITC 颜色“固定”实际不稳定**：`ITCCourseCard.swift:7-15` 用 `course.courseID.hashValue`，Swift 每进程随机种子 → 每次启动换色（注释却写“固定的色调”）。用已有 `CoursePalette.index(for:)` 或 UTF-8 稳定哈希。
- **AC-P2-16 题目 id 用题名可重复**：`ITCModels.swift:60` `id { name }`，`AssignmentDetailView.swift:70` 用它做 ForEach id；同题名（如“判断题”“第1题”）会 duplicate id，SwiftUI 行更新/滚动会异常。用 `sectionType + 序号` 或解析时生成 index。
- **AC-P2-17 逐条正则现编**：`ITCAPI.swift:577-584` 的 `firstMatch` 每次调用（每道题约 11 次，`:449-522`）都 `NSRegularExpression(pattern:)`；`parseQuestions` 每块再建 3 条。配合 AC-9 的 N 个详情全量并发，解析开销成倍放大。建议把正则提为 `static let` 或预编译表。
- **AC-P2-18 区块锚点必须同时存在**：`ITCAPI.swift:248-259` 要求页面同时有 `fas fa-clock` 与 `fas fa-history` 才解析 current；缺一个（新开课无历史、模板改版）当前列表直接为空且不报错。两段应各自独立解析。**待确认**现存 HTML 是否始终含两个锚点。
- **AC-P2-19 ITC cookieJar 的并发与状态**：`ITCAPI.swift:7,49-52,181-225` 的 `cookieJar` 是无锁可变字典，`AssignmentsView` 的 TaskGroup 会并发调用 `makeRequest/getCookieHeader` 读它，重新登录时又写它（`loginAndFetchCourses:69`）。Swift 6 严格并发下也不合规。建议清掉并发读/写路径或给 ITCAPI 加 actor/MainActor 串行。
- **AC-P2-20 嵌套 NavigationStack（待真机确认）**：`AllCourseView.swift:37-39` 与 `ITCView.swift:25-26` 在视图内又包了一层 `NavigationStack`，但它们是被 `HomeView.swift:393-394,415-416` 的 `navigationDestination` 推进 `MainTabView.swift:74-78` 已有的 NavigationStack 中的；同级的 `AcademicView`、`TeachingEvaluationView` 都没有。iOS 嵌套导航栈可能造成双导航栏/返回按钮异常。建议去掉内层 `NavigationStack`。

## B. 性能与可靠性

### AC-2（P1）课表写入失败仍提示「已添加」并震动成功
- **证据**：`CourseDetailView.swift:212-215`：`curriculumStore.saveCourses(savedCourses, for: semester)` 的 `Bool` 返回值没有接，紧接着 `UINotificationFeedbackGenerator().notificationOccurred(.success)` 和“已添加…”。`CurriculumStore.swift:197-216` 的 `saveCourses` 在 `writeTimetable` 失败时返回 false；`writeSemesters`（`:698-725`）在 `storageReadFailed`（存档解码失败，`:494-497`）或编码/回读校验失败时会回滚并返回 false。
- **现状**：本地课表数据损坏/回读失败时，用户点什么“添加到课表”都显示成功并震动，但其实一个字节也没写。同类页面 `AcademicYearSettingsView.swift:134-136` 是检查返回值的正确做法。顺便，这条路径绕开了 `saveCourseGroup` 的 `availableSemesters`/重复/回滚守卫（`:231-265`），只用自己的 `isSameScheduleCourse`（`:336-345`）。
- **建议**：`guard curriculumStore.saveCourses(...) else { addAlertMessage = "课表保存失败，请稍后重试。"; showAddAlert = true; return }`，成功才震动；优先把写入收敛到 `saveCourseGroup`（或抽一个 `addManualCourses` service 方法）并补测试。
- **影响面**：存储异常时最严重（假成功）；普通路径无感。**置信度：高**。

### AC-5（P1）直连课程查询用 `urlQueryAllowed` 拼表单，含 `+`/`&` 的关键词被破坏
- **证据**：`CourseAPI.swift:170-175` 的 `buildBody` 对 key/value 只做 `addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)`；`.urlQueryAllowed` 包含 `&`、`=`、`+` 等子分隔符。项目规范 `docs/code-organization.md:118` 要求“相同规则的 URL 表单统一使用 HTTPForm”，`HTTPForm.swift:6-17` 用的是 `alphanumerics + -._~`。
- **现状**：搜「C++程序设计」时表单里出现 `kch=C++程序设计`，服务端按 form-urlencoded 把 `+` 解成空格；搜含 `&` 的关键词会多出一个字段。该类课程名在工科学校并不罕见。其它字段（xnm/term）是纯数字，暂不受影响。
- **建议**：删掉 `buildBody`，改用 `HTTPForm.data([("xnm", xnm), ("xqm", try SchoolDirectAPI.academicTermCode(from: term)), ...])`（保留 `_search`、`nd` 等参数与顺序）。顺带把重复的 `setupHeaders` 与 `AcademicCurriculumAPI` 等方法对照，能共用就共用。
- **影响面**：仅 CAS 直连搜索；改动局限 `CourseAPI`，可写一条 `+`/`&`/空格的表单单测。**置信度：高**（Foundation 集合事实）。

### AC-6（P1）ITC 自建 CAS 登录完全绕过 MFA 检测
- **证据**：`ITCAPI.swift:67-151` 自己拼 CAS GET→execution→POST 的表单，`:123` 的 `mfaState=` 永远是空串，没有调用 `mfaDetectURL` / `securephone` 初始化与验证。同一 CAS 的正式实现 `SchoolAcademicAPI.swift:179-318` 有 `performMFAIfNeeded`，并在 `:380` 把 `mfaState` 写进提交；`TeachingEvaluationView.swift:288-298` 就是用它并提供 `mfaCodeProvider`。`ITCAPI` 也没有 `MFACodeInputSheet`/`mfaContinuation` 相关状态（对比 `AllCourseView.swift:340-360`）。
- **现状**：对开启统一身份认证短信验证的账号，ITC 的 CAS POST 很可能拿到 200 的登录/验证页 → `:138-141` 固定抛「统一身份认证登录失败，请检查账号密码」，用户反复输密码也进不去。
- **建议**：ITC 登录改用 `SchoolAcademicAPI(serviceURL: SchoolDirectAPI.casITCLoginURL)` + `loginAndGetCookie(mfaCodeProvider:)`，并复用其他页面的 MFA sheet；把 ITC 的手写登录/CAS 请求删掉。若要保留自建，至少补 `performMFAIfNeeded` 的等价逻辑。
- **影响面**：只影响 ITC 登录；**是否真的被强制 MFA 待真机确认**（CAS 是否对 itc 服务启用同一策略），但代码层与同仓库已支持 MFA 的实现不一致是确定的。**置信度：中高**。

### AC-9（P1）进作业列表后对所有作业无上限并发拉详情，失败全静默
- **证据**：`AssignmentsView.loadDetailsForAll()`（`AssignmentsView.swift:173-225`）在列表加载完后，把 `currentAssignments + historyAssignments` 的**每一条**都 `group.addTask` 调 `fetchAssignmentDetailForList`（`:181-209`），没有并发上限、没有取消、没有重试；失败只 `print` 并返回 nil（`:197-198`），随后静默保留原行。
- **现状**：一门课历史作业 30–60 条很常见，一次进入列表就发 30–60 个详情请求，还要逐个跑全量 HTML 正则解析（AC-P2-17）；`URLSession` 会排队但整屏数据的等待时间很长，弱网/服务器限流时大量详情失败并无声地让卡片缺截止时间/进度/得分。`isLoadingDetails` 期间用户仍可下拉刷新 → 又触发一轮全量（`load()` 无重入守卫，`:147-171`）。
- **建议**：只为 `current` 或可见行加载详情（`LazyVStack` 行上 `.task`），或限并发 4–6；失败的行显示小重试；`load()` 加 `isLoading || isLoadingDetails` 的防重入；把详情按 `assignID` 缓存，刷新时增量。
- **影响面**：ITC 列表体验与流量；改动集中在 `AssignmentsView`。**置信度：高**。

### AC-10（P1）切课请求 `try?` 吞错，失败时可能把上一门课的作业当成本课
- **证据**：`ITCAPI.swift:227`：`_ = try? await session.data(for: makeRequest("...courseID=..."))` 要先把服务端“当前课程”切过去；结果和状态码都丢弃。随后 `:229-232` 才 GET 作业列表。作业链接里的 `courseID` 又被正则解出来放进 `ITC_Assignment.courseID`（`:276-282`），`AssignmentDetailView` 再拿它请求详情（`AssignmentDetailView.swift:148-151`）。
- **现状**：`fetchAssignments` 依赖服务端会话的“当前课程”这一隐式状态。切换请求失败/返回非 2xx/被重定向（`session` 的 delegate 拒绝所有重定向，`:27-30`）时，作业列表可能仍是上一个 courseID 的内容；导航标题却是新课程名。用户会把旧课作业当成本课作业查看（`courseID` 校验只看登录）。
- **建议**：检查切课响应的 2xx/失败就抛错，不要继续；解析出 `cID` 后校验 `cID == courseID`，不一致抛 `ITCError.parseFailed`；界面提供失败重试。长期看应改用不依赖服务端当前课程的请求方式（若有）。
- **影响面**：切课失败/会话异常时；**置信度：中高**（依赖学校端如何维护“当前课程”，需真实会话确认）。

### AC-11（P1）直连课程每次搜索、每次进详情都完整重登 CAS，可能重复触发 MFA
- **证据**：`AllCourseView.performSearch` 每次 CAS 搜索都 `scheduleQuery.loginAndGetCookie(...)`（`AllCourseView.swift:246-252`）；每次进 `CourseDetailView` 又用自己新 `SchoolAcademicAPI` 重登（`CourseDetailView.swift:150-156`）；`SchoolAcademicAPI.loginAndGetCookie` 开头 `cookieJar.removeAll()`（`SchoolAcademicAPI.swift:324-325`），并且每次新建 session（`:26-32`）。对比评教登录成功后会缓存 `api`（`TeachingEvaluationView.swift:282-307`）。
- **现状**：一次“搜索 → 查看详情”= 2 次完整 CAS 登录（GET 登录页 + MFA detect + POST + 多次跳转）。弱网时慢；开了短信验证的账号有被反复要求验证码的风险（每次都是全新的 CAS 会话）。
- **建议**：把 CAS 的 Cookie 按 namespace+username 做有 TTL 的缓存会话（仓库里已有 `CASCookieCache`（`User/Account/SchoolDirect/Service/CASCookieCache.swift`，当前无调用），可直接接），`AllCourseView` 与 `CourseDetailView` 共享同一个 `SchoolAcademicAPI`/会话；仅在 401/登录页时重登。
- **影响面**：所有 CAS 直连课程查询；需要改共享的 SchoolAcademicAPI 生命周期（medium）。**置信度：高**（重登是确定的；重复 MFA 是可能后果）。

### P2（B 类）性能 / 可靠性
- **AC-P2-21 首次无守卫的 `.onAppear` 抓取**：`CourseDetailView.swift:118-121` 在 `onAppear` 直接 `fetchData()`，没有 request id / Task 取消；返回再进或 SwiftUI 重渲染时可能多次发请求，后到的旧响应会覆盖新结果。改 `.task(id:)` + request id。
- **AC-P2-22 评教 notice 只去了一部分 HTML 实体**：`TeachingEvaluationView.swift:123-126` 只做 `<...>` 替换与 `&nbsp;`；`&amp;` 等会原样显示。可先解码已知实体或用 `AttributedString`。
- **AC-P2-23 评教 summary 与 list 是两次独立请求**：`TeachingEvaluationAPI.swift:42-52` 先 summary 再分页，中途数据可能不一致（如正好有提交），无害但会出现“待评 1 但列表全已提交”；可接受，刷新即可。
- **AC-P2-24 评教页无筛选/搜索**：`TeachingEvaluationView.swift:167-191` 全量平铺（`pending` 在前只是按 server 顺序），列表长了要滑很久；可按 `displayStatus` 分组/筛选（见 D）。
- **AC-P2-26 评教的 `onDisappear` 取消请求后返回不自动刷新**：`:86-91` 把 requestID 换新并置 isLoading=false；`.task(id:)`（`:73-80`）回来时只看 `snapshot == nil`，已有缓存就不 reload。跨 Tab 回来数据可能旧；可接受的缓存选择，但要告知或加时间戳。
- **AC-P2-27 空账号时 `AllCourseView`/`CourseDetailView` 也会走 CAS 登录**：没有像评教那样的 `schoolAccountRequired` 前置错误；`SchoolAcademicAPI` 会拿空用户名去登录，最终错误被吞（AC-3）或显示“无班级详情”（AC-4）。

## C. 可读性与可维护性

### 现状与建议（按影响排序）
1. **业务解析全塞在 View 里，且无测试**：`CourseDetailView.swift:218-345` 约 120 行周次/节次/星期解析、`isSameScheduleCourse`、颜色哈希都在 View 内；`AssignmentsView.swift:173-235` 的 `loadDetailsForAll`/`merge` 也在 View 内。这些是纯函数，应移到 `Course/Service` 与 `ITC/Service` 并补单测。当前 `shishanyouniTests` 只有 `CourseInfo` 解码和 `TeachingEvaluation` 解析测试（`APIModelTests.swift:144-160`，`TeachingEvaluationTests.swift`），**ITC 的 HTML 解析、周次解析（parseWeeks）、`CourseClassInfo → Course` 的转换都没有测试**。
2. **死代码 / 未用字段**：`Course/Components/WeekButton.swift:8-32` 整个视图无人调用（全文只有自身 Preview）；`ITC/Components/AssignmentComponents.swift:127-143` 的 `ScorePill` 是 private 且无人使用，还引用了 Health 模块的全局 `getScoreColor`（`Health/Components/PhysicalTestComponents.swift:11`）——删掉它可断开一条跨模块耦合；`ITCModels.swift:74-77` 的 `isReportType` 无人使用；`ITC_Assignment.isCurrent` 只被赋值、从不读取（`:16`）。
3. **全局通用命名**：`ITCCourseCard.swift:3` 定义 `struct CourseCard`（文件名带 ITC、类型名不带）、`QuestionCard.swift:3` 的 `QuestionCard`、`AllCourseComponents.swift:79` 的 `TagView` 都在同一 App target 里，未来很容易与别的模块重名。建议 `ITCCourseCard`、`ITCQuestionCard` 等带前缀；同时 `AssignmentCard` 也有同名风险（已查当前无冲突）。
4. **重复的 MFA 弹窗样板**：`AllCourseView.swift:206-215,340-360`、`CourseDetailView.swift:128-137,350-372`、`TeachingEvaluationView.swift:92-101,348-368` 各写一份 `mfaMaskedPhone/mfaCode/mfaContinuation/mfaSendCodeAction` + `withCheckedContinuation`；全仓库 11 个视图重复该模式。只有评教加了 `requestID` 守卫与 `onDisappear` 的 `resolveMFACode(nil)`；AllCourse/CourseDetail 没有。建议抽一个 `@Observable MFACodePresenter` + ViewModifier。
5. **HTTP 表单编码不统一**：`CourseAPI.buildBody`（`CourseAPI.swift:170-175`）没走 `HTTPForm`（AC-5）；`setupHeaders`（`:159-168`）与 `SchoolAcademicAPI` 的 CAS 头也高度重复。
6. **print 日志**：`AllCourseView.swift:276`、`CourseDetailView.swift:180`、`AssignmentsView.swift:197`、`ITCAPI.swift:442` 仍用 `print` 记错误/解析数量（虽然现有代码库普遍如此）。至少 `print` 会带用户错误 context（仅 error 描述，不含凭据）；建议统一 logger 并仅在 Debug 输出。
7. **`ITCAPI` 单类 585 行包办登录 + 抓取 + 7 个 HTML 解析器**：可按 `ITCLoginAPI` / `ITCContentParser` 拆，解析方法做成纯静态可测试函数（`parseQuestions(from:)` 目前是 private、依赖 instance）。`parseQuestions` 的策略注释很好，保留了。
8. **注释与行为不一致**：`ITCCourseCard.swift:7` 写“根据课程名哈希分配固定色调”，实际用 `courseID.hashValue`（随机种子，AC-P2-15）；`ITCModels.swift:62-63` 写“有「评判结果」字样才是编程题”，代码判据是 `!testData.isEmpty`（`:63`）；注释容易误导后续维护。

## D. 可新增的功能 / UX 增强（贴合现有数据）

1. **ITC 作业截止提醒 + 首页待办聚合（小而高价值）**：`ITC_Assignment.ddlTime` 已有（`ITCAPI.swift:345-349` 解析），列表已有当前/历史区分。可对「当前作业」按截止时间排序、显示“还剩 X 天/已截止”，并对 24 小时内到期的作业发本地通知（复用课表提醒的 `UNUserNotificationCenter` 路径）；首页“最近事项”可列 1–2 条。无需新接口。
2. **课程搜索 → 课表的闭环**：搜索结果卡片/教学班卡片显示“已加入课表”状态（`isSameScheduleCourse` 已能判断），添加前用 `CurriculumClassSchedule.resolveConflicts` 做冲突预览、添加后给“查看课表 / 撤销”；另可加“仅看当前学期”“按学院（kkbmmc）/课程性质筛选”和最近关键词（`CourseInfo` 字段已齐）。
3. **ITC 作业筛选与本地缓存**：用 `hasSubmitted`/`finalScore` 已有字段做“仅未提交 / 已截止 / 已评分”分段；把上一次的 `ITC_Assignment` 列表按学号缓存到本地，弱网可读；进入列表先显示缓存再后台刷新。
4. **评教待办提醒与直达**：`TeachingEvaluationSummary.pendingCount` 已有汇总，可在首页/提醒里提示“还有 N 项评教未完成”；`evaluationRow` 的未评行已经能打开浏览器，可进一步尝试带课程参数直达对应评教页（需先确认教务 web 是否支持）。另可加按“未评/已保存/已提交”筛选（`displayStatus` 已有）。
5. **课程详情分享/复制**：把「课程名 + 教师 + 星期/节次 + 教室 + 周次」拼成一段文本复制或分享（`CourseClassInfo` 数据已齐），方便发给同学；顺带解决 `Text` 不可整段复制的问题（现在只有课程名可选中）。
6. **评教/课程查询的空态引导**：评教 `ContentUnavailableView` 可加“在教务网页登录”“重试”之外的操作说明（当前只列按钮）；课程搜索首次进来可给几个热门示例关键词（“高数”“C++”“体育”），降低 `去搜索` 的停顿。

## 快速小优化（1 小时内可做，按性价比）
1. `CourseAPI.swift:170-175`：`buildBody` 改 `HTTPForm.data`，并用 `[String]` 顺序数组（AC-5）。
2. `AllCourseView.swift:274-282`：加 `errorMessage`，空态区分错误并给“重试”（AC-3）。
3. `CourseDetailView.swift:178-182`：加 `errorMessage` + Retry，空态只在真正空时显示（AC-4）。
4. `AssignmentDetailView.swift:137-141`：`load(force: true)`，刷新按钮/`.task` 分工（AC-8）。
5. `CourseDetailView.swift:212`：接 `saveCourses` 的 Bool，失败不要震动/不要报“已添加”（AC-2）。
6. `ITCView.swift` / `AssignmentsView.swift`：拆 `isRefreshing`，刷新不清空旧列表（AC-12）。
7. `ITCView.swift:112-115`：`.task(id: user.account.school_id)` 重置 + 重载（AC-13）。
8. 3 个刷新按钮（`ITCView.swift:103-107`、`AssignmentsView.swift:117-121`、`AssignmentDetailView.swift:98-101`）补 `accessibilityLabel("刷新")`。
9. `AssignmentComponents.swift:68-74`：DateFormatter 改 `static` 并固定 `Calendar.school`。
10. `AllCourseView.swift:327-334`：切换数据源后自动用新 source 重查（或把空态文案改成“点击搜索”）。

## 系统性问题（跨模块，建议 Lead 合并时单列）
1. **直连教务登录被复刻多份**：ITC 的 `ITCAPI.loginAndFetchCourses` 是一份缺 MFA 的 CAS 登录；`SchoolAcademicAPI.loginAndGetCookie` 是支持 MFA 的正式实现（TeachingEvaluation 等在用）。建议统一到 `SchoolAcademicAPI` + 一个按账号缓存的会话（`CASCookieCache` 已存在但无调用）。这同时解释 AC-6、AC-11。
2. **MFA 等待样板重复 10+ 处、清理不一致**：`mfaContinuation` 分配与 resume 散落在各 View；评教有 `requestID` 守卫 + `onDisappear` 清理，Course 两页没有（AC-P2-3、AC-P2-4）。应抽公共 presenter/modifier。
3. **HTML/文本解析无测试且规则散落**：`ITCAPI` 的 7 个正则解析、`CourseDetailView.parseWeeks`、`TeachingEvaluationAPI.parse*` 中只有评教有单测；ITC 全靠真实页面回归。建议至少为 ITC 的题目/列表/周次提供脱敏 HTML fixture 做快照测试。
4. **“错误仅 print”的旧模式仍在**：AllCourseView/CourseDetailView/AssignmentsView 的 catch 只 print + 重置 loading；与评教较完整的 `errorMessage` 状态不一致。建议全模块统一错误模型（`LocalizedError` → 用户可读文案 + 重试）。

## 做得好的地方
- `AllCourseView` 的 `searchRequestID`（`:11,231-232,266`）正确丢弃清除搜索/切换数据源后的迟到响应；`.onChange` 清空搜索时同步清结果（`:114-123`），并用 `StudyPeriod.currentSemester` 生成可查年份（`:29-35`，修掉了文档里提到的写死年份）。
- `TeachingEvaluationView` 的竞态与账号隔离做得最完整：`requestID` + `account` + `password` 的 `isCurrent`（`:317-321`）、`onDisappear` 取消并给 MFA continuation 返回 nil（`:86-91`）、账号切换 reset（`:249-260`）、错误后保留旧 snapshot（`:142-159`）、session 失效时清空 `api`（`:312`）。`TeachingEvaluationAPI` 还有登录页/重复页检测（`:54-57,129-133`）和 Cookie 隔离单测（`TeachingEvaluationTests.swift:84-97`）。
- ITC 的 `parseQuestions` 按题型 block + `<th>N.</th>` 切题，避免了不同题号重复导致的错位（`ITCAPI.swift:364-444`），注释说明了依据；初载错误态都有“重试”按钮（`ITCView.swift:34-52`、`AssignmentsView.swift:23-38`）。
- `CourseDetailView` 的解析同时兼容数值字段和文本回退（`:246-307`），且用 `isSameScheduleCourse` 做了重复添加判断（`:336-345`）；`CourseInfo` 用 `querySource` 区分两套数据源并按 `classCode` 处理 id（`CourseModels.swift:63-72`）。
- 评教 web 页用 `WKWebsiteDataStore.nonPersistent()`（`TeachingEvaluationBrowser.swift:56,86`）、完成后把 WebView Cookie 回写并触发 `reload`（`TeachingEvaluationView.swift:102-118,340-345`）、对非本域 Cookie 过滤（`TeachingEvaluationAPI.swift:83-97`），安全边界考虑周到。
- 无障碍方面，评教页用了语义字号（`.headline/.subheadline/.caption`）和 `.accessibilityElement(children: .combine)`（`TeachingEvaluationView.swift:201-216`）；AllCourseView 的工具栏按钮有 `accessibilityLabel`（`:135,159`），这两处是范围内较好的示例。
