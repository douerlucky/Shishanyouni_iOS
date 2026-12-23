# 审计：Education/ChooseCourse（选课 / 退课 / 已选 / 空闲度）

> 审计人：choose-course（task-6）。基线：当前工作区。本报告只写 `docs/audit/choose-course.md`，未改动任何源码。

## 范围、方法与未覆盖

- **范围**：`shishanyouni/Education/ChooseCourse/**` 全部 25 个 Swift 文件、7,301 行（`wc -l`）。Views 5 个 2,036 行（ChooseCourseView.swift 1,375、CourseAvailabilityOverviewView.swift 238、CourseCatalogView.swift 199、SelectedCourseView.swift 136、SelectedCourseListScreen.swift 88）；Service 6 个 2,023 行（CourseMutationService.swift 616、CourseCatalogService.swift 522、CourseSelectionParsing.swift 436、CourseAvailabilityService.swift 195、ChooseCourseDebug.swift 156、CourseSelectionPageService.swift 98）；Models 6 个 1,814 行；Components 4 个 943 行；API 4 个 485 行。
- **方法**：25 个文件逐个通读；沿用户路径走查（首屏目录 → 分类 → 搜索 → 翻页 → 展开教学班 → 主班/子班 Sheet → 提交 → 核验 → 已选科目 → 退选 → 空闲度 → 切账号 / MFA）；对状态位、guard、`Task` 交错逐条推演；用 `grep` 交叉核对调用点与未使用符号。
- **旁证**：`docs/code-organization.md`（:73、:99、:152）、`README.md`、`CHANGELOG.md`；`MFACodeInputSheet.swift`、`MFACodeContext.swift`、`SchoolAcademicAPI.swift`（登录/MFA 段）、`NetworkService.swift`、`SchoolCalendar.swift`、`Weekday.swift`、`HomeView.swift`（入口与授权）、`AuthorizationModels.swift`、`Button.swift`（按钮样式）、`shishanyouniTests/CourseSelectionAPIContractTests.swift`。
- **未覆盖**：未在模拟器/真机运行，未跑 Xcode 测试，未接触真实教务响应；性能数字是按代码数出的请求数，不是 Instruments 实测。CAS/MFA 登录全流程只读了相关段。`preferenceSync` 空参数在服务端的真实语义、`syts`/`syxs` 是否总返回、搜索模板是否忽略 `filter_list` 均**待确认**（见文末）。

## Top findings（P1）

| ID | 级别 | 类别 | 标题 | 证据（file:line） | 一句话建议 |
|---|---|---|---|---|---|
| AC-1 | P1 | 状态机 | 读教学班期间目录被重载后 `isPreparingSelection` 永不复位，页面永久卡在「正在读取教学班…」 | `shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:1002-1019,1074-1092,505-522,65-68,144` | 会话校验失败的早退分支也要复位 busy；或把 busy 状态绑定到 `catalogRequestID`。 |
| AC-2 | P1 | 并发/登录 | 两个登录流程并发时 `mfaContinuation` 被覆盖，第一个登录永不返回、loading 不消失 | `shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:1341-1364,1264-1279,190-201` | 登录 single-flight（共享 in-flight Task），`requestMFACode` 重入时复用/排队，不要覆盖 continuation。 |
| AC-3 | P1 | 时间正确性 | 「倒计时」不随时间变化（静态 `syts/syxs` 优先于日期），截止时间还按设备时区解析 | `shishanyouni/Education/ChooseCourse/Models/CourseCatalogModels.swift:576-599,533-534,689`；`shishanyouni/Education/ChooseCourse/Components/CourseCatalogComponents.swift:25-39` | 有 `selectionEndDate` 就以它 + Asia/Shanghai 实时重算；静态值只当 fallback。 |
| AC-4 | P1 | UX | 一次选/退课成功就把整个目录清空回第 1 页：滚动位置、展开态、已翻页全丢 | `shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:1175-1179,1243-1247,505-522,526-536` | 成功后只刷新已选状态（`refreshCatalogSelectionState` 已有），不要 `invalidateCatalog` 清列表。 |
| AC-5 | P1 | UX | 同一门课已选 A 班后，B 班仍显示可点的「选课」，点击必然被「一门课程最多可选1个志愿！」拒绝 | `shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:706-723`；`shishanyouni/Education/ChooseCourse/Components/CourseCatalogComponents.swift:168-196`；`shishanyouni/Education/ChooseCourse/Service/CourseMutationService.swift:283-290,64-73` | 做课程级已选态：其他教学班禁用并提示「已选其他教学班，需先退选」。 |
| AC-6 | P1 | 可靠性 | `unknown`（服务端已受理但核验失败）后不再回查，界面停在旧状态，只弹「请手动刷新确认」 | `shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:1175-1188,1241-1247`；`shishanyouni/Education/ChooseCourse/Service/CourseMutationService.swift:118-131,266-279` | unknown 后自动做一次只读核验/刷新，再给出「仍未确认，请以教务网页为准」，Alert 里给「重新核验」。 |
| AC-7 | P1 | 性能/登录 | 「已选科目」的刷新/重试/从概览返回都重新做完整 CAS 登录；打开时还有按钮 + `.task` 双触发 | `shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:232-233,386-393,1264-1279,190-195,368-372`；`shishanyouni/Education/ChooseCourse/Views/SelectedCourseListScreen.swift:82-86` | 刷新闭包复用 `catalogCookie`；只保留一个触发源；加载中再次刷新改为 await 同一 task。 |
| AC-8 | P1 | 性能 | 每次触底加载 10 门课都重新拉 Index + Display 页面壳：3 个请求/页，其中 2 个与翻页无关 | `shishanyouni/Education/ChooseCourse/Service/CourseCatalogService.swift:73-77,94`；`shishanyouni/Education/ChooseCourse/Service/CourseSelectionPageService.swift:14-16,52-53`；`shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:556-579` | 会话内按账号+类别缓存 context/overview，翻页只发 catalog；页大小 10 → 20+。 |
| AC-9 | P1 | 可靠性 | 已选页在 `isMutatingCourse` 期间仍可刷新；与退选成功后的刷新竞态，可能把已退课程写回列表 | `shishanyouni/Education/ChooseCourse/Views/SelectedCourseListScreen.swift:68-81`；`shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:368-372,1243-1247` | 把 `isMutatingCourse` 传进已选页禁用刷新，或 mutation 后让在途 `selectedCoursesRequestID` 失效。 |
| AC-10 | P1 | 可维护性 | ChooseCourseView.swift 1,375 行 / 38 个 `@State` / 36 个私有方法：状态机与网络编排全在一个 View | `shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:4-56,285-1375` | 抽 `@MainActor @Observable` 的 ChooseCourseModel 管状态与意图方法，View 只渲染；分步拆分。 |
| AC-11 | P1 | 可维护性 | 7,301 行只有 3 个端点契约测试；结果分类、退选规则解析、文本/时间解析全无测试 | `shishanyouniTests/CourseSelectionAPIContractTests.swift:1-39`；`shishanyouni/Education/ChooseCourse/Service/CourseMutationService.swift:324-357,379-446` | 把纯函数提为 internal/static，补夹具响应的 table-driven 单测。 |

> 本区未确认到 P0 级（重复写课表 / 错选 / 数据丢失）问题：写请求不重试、提交前后都做了核验。

## 详细发现

### A. 用户操作逻辑与状态机

#### AC-1 读教学班期间被重载，`isPreparingSelection` 永不复位（P1，状态机）

- **现状**：`beginSelection` 把 `isPreparingSelection = true`（`shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:1002`），`startSelectionPreparation` 同理（:1074）。`await` 回来后的会话失效分支 `guard isCurrentCourseSession(session) else { … return }` 直接 return，**没有**复位（:1014-1018、:1042-1050、:1087-1091、:1117-1120）；`invalidateCatalog()`（:505-522）清了目录/展开/请求代号，也没清这个 flag。`loadingOverlayMessage`（:65-68）和 `.disabled(isMutatingCourse || isPreparingSelection)`（:144）都依赖它。
- **触发**：读教学班期间（`beginSelection` 补全主班要 1 次请求、多层课程还要 2 次）用户在 `.searchable` 提交新关键词（搜索栏挂在 ZStack 外层 :153-169，不在被 disabled 的 List 上）→ `submitCatalogSearch`（:851-858）→ `reloadCatalog` → `invalidateCatalog` 换掉 `catalogRequestID` → 旧 task 命中 guard 直接 return → flag 永远 true。
- **后果**：页面常驻「正在读取教学班…」遮罩，List 全禁用，「已选科目」也禁用了；再切分类/搜索都不会复位，只能退出页面重进。
- **建议**：所有 guard 返回前复位对应 busy（或用 `defer`）；更彻底的是把 preparing 表达为 `preparingRequestID == catalogRequestID`，并在 `invalidateCatalog` 统一清理；读教学班期间把 `.searchable` 也禁用。
- **影响面/成本**：单个 View 内的小改，无数据迁移。**置信度**：中高（代码路径推演；`.searchable` 在 List `.disabled` 时仍可提交需真机确认，但任何其他会换 `catalogRequestID` 的入口同样会触发）。

#### AC-2 两个登录流程并发 → `mfaContinuation` 被覆盖，登录悬挂（P1，并发/登录）

- **现状**：`requestMFACode`（`shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:1341-1354`）把 continuation 存进单一 `@State mfaContinuation`（:1352），没有「已有未决请求」保护；`resolveMFACode`（:1356-1364）只 resume 最后一个。`loginForCourseSelection` 每次新建 `SchoolAcademicAPI()` 并完整重登（:1264-1279，:1269）。
- **触发**：首屏 `fetchCatalogPage` 的登录正在等 MFA 时，顶栏「已选科目」按钮仍可点（:190-201 只按 `isMutatingCourse || isPreparingSelection` 禁用，这两个此时都是 false；loading 遮罩在内容区，不挡导航栏）。它的 `loadSelectedCourses(cookie:)` 拿到的 `catalogCookie` 还是 nil（:638 成功后才赋值）→ :392 再走一次 `loginForCourseSelection()`。两个登录（两个 `SchoolAcademicAPI` 实例）都到 `requestMFACode` → 第二次赋值覆盖第一次 → 第一次的 `withCheckedContinuation` 永不 resume。
- **后果**：目录的 `isLoadingCatalog` 永远 true（`loadingOverlayMessage` :73-76 的「正在加载课程…」不消失）；对应登录 Task 永挂。只能退出页面。
- **建议**：把登录做成 single-flight（存一个 `Task<String, Error>`，两个调用共用）；`requestMFACode` 若发现 `mfaContinuation != nil` 应复用当前请求或排队而不是覆盖；登录期间禁用所有会再次触发登录的入口。
- **影响面/成本**：改 `loginForCourseSelection` + 一处状态；牵涉共享登录 helper 时为中等。**置信度**：中高。

#### AC-3 倒计时不会走，且截止时间用了设备时区（P1，时间正确性）

- **现状**：`CourseSelectionOverview.countdownText(at:)`（`shishanyouni/Education/ChooseCourse/Models/CourseCatalogModels.swift:576-599`）先看页面一次性的 `remainingDays` / `remainingHours`（:533-534，来自 `syts`/`syxs`）；只要 > 0 就**直接返回文本，不使用传入的 date**。`CourseSelectionHeaderCard` 的 `TimelineView(.periodic(by: 60))`（`shishanyouni/Education/ChooseCourse/Components/CourseCatalogComponents.swift:25-39`）虽然每分钟重绘，文本却不会变——「还剩 1 天」在截止后仍是「还剩 1 天」，直到下拉刷新。只有两者为 0/缺失才走 `selectionEndDate` 分支（:588-597）。
- **时区**：`dateValue` 写 `formatter.timeZone = .current`（:689），项目约定学校时间统一 `Calendar.school` = Asia/Shanghai（`shishanyouni/Core/Constants/SchoolCalendar.swift:6-11`、`docs/code-organization.md:73`）。设备时区不在中国时截止时间会整体偏移；`SelectedCourseSemester.current(... calendar: .current)`（`shishanyouni/Education/ChooseCourse/Models/SelectedCourseModels.swift:442-455`）同理。
- **建议**：只要解析到 `selectionEndDate` 就以它为唯一真值并用 Asia/Shanghai 计算（分钟级 `TimelineView`）；`syts/syxs` 仅在无日期时作为「页面加载时剩余」的 fallback；`scenePhase` 回到前台时重拉一次 overview。
- **影响面/成本**：一个 struct + 一处 Calendar，改动小、影响所有用户看到的时间信息。**置信度**：高（若真实页面不返回 syts/syxs 则「冻结」不成立，时区问题仍在；见待确认）。

#### AC-4 选/退课成功后整目录重置：滚动位置 / 展开态 / 已翻页全丢（P1，UX）

- **现状**：`submitSelection` 成功后 `await reloadCatalog(using: pending.cookie)`（`shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:1175-1179`）；`submitDrop` 成功同理（:1243-1247）。`reloadCatalog`（:526-536）→ `invalidateCatalog()` 把 `catalogCourses=[]`、`expandedCourseKey=nil`、`expandedTeachingClasses=[:]`、`catalogNextRangeStart=1`、`isLoadingCatalog=true`（:505-522），然后固定重读 1–10（:529-534）。
- **为什么是问题**：用户往往已翻 3–5 页、展开多个教学班比较；一次选课后回到第 1 页、卷轴回顶、比较对象消失，还要重新触底加载（又与 AC-8 的三请求/页叠加）。抢课期要连续选多门，成本被反复放大。
- **建议**：成功后只更新受影响教学班/课程的已选状态（`refreshCatalogSelectionState` :814-848 已是现成的轻回查）；若必须重载，等新数据到了再替换数组、不要先清空，并保留已加载区间与展开态。
- **影响面/成本**：只改 View 的刷新策略，无模型/存储变更。**置信度**：高。

#### AC-5 同课程其他教学班仍显示「选课」→ 必然被「最多1个志愿」拒绝（P1，UX）

- **现状**：`selectedCourse(for:)` 只按 `teachingClassID` / `selectionToken` 精确匹配（`shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:706-723`）。已选 A 班时 B 班返回 nil → `TeachingClassSelectionCard.actionTitle` 仍是「选课」且可点（`shishanyouni/Education/ChooseCourse/Components/CourseCatalogComponents.swift:168-196`）。但 `CourseMutationService.select` 的预检 `contains(course:in:)` 只比 courseID/courseCode（`shishanyouni/Education/ChooseCourse/Service/CourseMutationService.swift:283-290`），命中即返回「一门课程最多可选1个志愿！」（:64-73）。
- **后果**：用户看到可点的选课按钮，走完主班/子班 Sheet（多层课还要先选子班）才被拒；规则本身没错，但预告错了。
- **建议**：给 `TeachingClassSelectionCard` 传「本课程已选」状态：其它班禁用并写「已选其他教学班，需先退选」；或在 `beginSelection` 入口先做同课程检查直接给提示；如允许换班，给「切换教学班」（先退再选）引导。
- **影响面/成本**：展示层 + 入口 guard，小改。**置信度**：高（前提是正方规则确为「一门课最多 1 个志愿」，与代码里的服务端文案一致；若学校允许多志愿，则 `contains` 预检本身是误拒，需按规则确认）。

#### AC-6 `unknown` 结果不自动回查，界面停在旧状态（P1，可靠性）

- **现状**：`submitSelection` 只在 `result.succeeded`（success 且 verified==true）时 `reloadCatalog`，在 `verified==true` 时 `refreshCatalogSelectionState`（`shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:1175-1188`）；`submitDrop` 只在 succeeded 时刷新（:1243-1247）。`.unknown`（服务端已受理，但已选列表未出现/核验读取失败；`shishanyouni/Education/ChooseCourse/Service/CourseMutationService.swift:118-131,266-279`）**不触发任何回查**，界面仍显示旧列表/旧的「选课」按钮。
- **为什么是问题**：unknown 恰恰是最需要重新读状态的情况；文案只说「请手动刷新确认」，没有按钮，用户不知道去哪刷。
- **建议**：unknown 后自动做一次只读回查（`loadSelectedCourses` + `refreshCatalogSelectionState`），再弹「已重新核验：仍未确认，请以教务网页为准」；可在 Alert 或结果条上加「重新核验」。
- **影响面/成本**：几行分支，请求 +1–3 次；不改写入语义。**置信度**：高。

### B. 性能与可靠性

#### AC-7 「已选科目」的刷新会重新 CAS 登录；打开时还有两处触发（P1，性能/登录）

- **现状**：`SelectedCourseListScreen` 的 `onRetry` / `onRefresh` 是 `{ await loadSelectedCourses() }`（`shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:232-233`），`cookie` 走默认 nil → `loadSelectedCourses` 调 `loginForCourseSelection()` 全量 CAS 登录（:386-393、:1264-1279）。下拉刷新、重试、从空闲度概览返回后的 `.task`（`shishanyouni/Education/ChooseCourse/Views/SelectedCourseListScreen.swift:82-86`）都会重新登录；`submitDrop` 也先重登（:1223）。
- **重复触发**：点「已选科目」时按钮已启动 `Task { await loadSelectedCourses(cookie: catalogCookie) }`（:190-195），新页 `.task` 又 `onRefresh()`；靠 `guard !isLoadingSelectedCourses`（:368-372）把第二次**静默丢掉**——一旦两者没重叠，就会再来一轮（并且是没有 cookie 的那一轮，要重登）。
- **量级**：按代码顺序，一次退选成功约 15–20 个串行 HTTP 请求（CAS 登录、PageService 3 次、已选 3 次、dropCheck、drop、preferenceSync、补充课表、再刷新…）；其中不少是重复的页面壳和重复登录。
- **建议**：把 cookie/会话对象传进刷新闭包并短时复用（过期再登）；删掉两处触发之一（只留 `.task`）；「加载中再刷新」改为 await 现有 task 而不是丢弃。
- **影响面/成本**：改闭包签名与一处 `Task`，中等。**置信度**：高。

#### AC-8 触底加载每页都重拉 Index + Display 页面壳（P1，性能）

- **现状**：`loadMoreCatalog`（`shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift:556-579`）→ `fetchCatalogPage(reset:false)` → `CourseCatalogService.loadCatalog`（:604）。`loadCatalog` 一开头必调 `CourseSelectionPageService.load(...)`（`shishanyouni/Education/ChooseCourse/Service/CourseCatalogService.swift:73-77`），它依次发 Index GET（`shishanyouni/Education/ChooseCourse/Service/CourseSelectionPageService.swift:14`）和 Display POST（:52），然后才发目录 POST（:94）。
- **为什么是问题**：同一类别翻页时 context/overview 不会变；每次触底 10 门 = 3 个请求，其中 2 个是纯重复的页面壳；多页浏览时请求量 ×3，也更慢、更容易在中间失败。页大小还被硬编码为 10（:565、:529）。
- **建议**：reset 时缓存 `CourseSelectionContext`（按 account + category + catalogRequestID），load more 直接复用；`loadCatalog` 增加 context 入参；页大小提到 20–30。
- **影响面/成本**：Service 签名 + 一个 `@State` 缓存，小改。**置信度**：高（请求数按代码数得）。

#### AC-9 已选页在写操作期间仍可刷新 → 旧列表回写（P1，可靠性）

- **现状**：`SelectedCourseListScreen` 的刷新按钮只 `.disabled(isLoading)`（`shishanyouni/Education/ChooseCourse/Views/SelectedCourseListScreen.swift:74`），`.refreshable`（:78）也不看写操作；`isMutatingCourse` 没有传进这个屏。`submitDrop` 设 `isMutatingCourse=true`（:1218）后用户仍可通过下拉启动 `loadSelectedCourses()`（它一开始就 `isLoadingSelectedCourses=true`，:374）。
- **竞态**：drop 成功后的 `await loadSelectedCourses(cookie: cookie)`（:1243-1247）会撞上 `guard !isLoadingSelectedCourses else { return }`（:368-372）被静默跳过；在途的那次读取可能是退选前的快照，返回后回写 `selectedCourses`（:423-425）→ 刚退掉的课程又出现，`selectedCourseOverview` 也被旧值覆盖。
- **建议**：把 `isMutatingCourse` 传进 `SelectedCourseListScreen`，写操作期间禁用刷新按钮与 `.refreshable`；或 mutation 成功后递增 `selectedCoursesRequestID` 让在途读取作废，再发起新读；`loadSelectedCourses` 的「加载中」改为 await 现有任务。
- **影响面/成本**：传一个 Bool + 请求代号处理；**置信度**：中高（时序推演，窗口窄）。

### C. 可读性与可维护性

#### AC-10 ChooseCourseView.swift 1,375 行 / 38 个 `@State`：状态机全在一个 View（P1，可维护性）

- **现状**：`shishanyouni/Education/ChooseCourse/Views/ChooseCourseView.swift` 1,375 行；`@State` 38 个（:9-56），`private func` 36 个，涵盖目录/分页/搜索/展开/主班-子班 Sheet/选课/退选/登录/MFA/Alert 的全部编排。业务判定散落：`selectedCourse(for:)`（:706-723）、`selectedCreditTotal`（:950-959）、`userFacingMessage`（:1322-1339）等都在 View 里；`CourseMutationService` 的结果分类是私有方法（`CourseMutationService.swift:324-357`）。
- **为什么是问题**：busy 状态有 5–6 个（`isPreparingSelection`、`isMutatingCourse`、`isLoadingCatalog`、`isLoadingMoreCatalog`、`isLoadingSelectedCourses`、`expandingCourseKey`），每个 `await` 后的 early return 都要记得复位——AC-1/2/9 都是这种结构的产物；View 也无法单测。
- **建议**：抽 `@MainActor @Observable final class ChooseCourseModel` 持有 session/catalog/selection 状态，暴露意图方法（`load`、`search`、`toggleExpansion`、`beginSelection`、`drop`），把 requestID 失效与 Task 生命周期收在一处；View 拆成 Header/Picker/List/Sheets；登录与 MFA 协调下沉到可复用 helper。可分 2–3 步做。
- **影响面/成本**：大重构，但接口边界清楚；建议先抽请求与状态机，再动视图。**置信度**：高。

#### AC-11 7,301 行只有 3 个契约测试，核心规则全无测试（P1，可维护性）

- **现状**：选课模块在 `shishanyouniTests` 里只有 `CourseSelectionAPIContractTests.swift`（39 行，3 个 `@Test`：写请求 retry=0、读请求 retry=1、method/格式）。而 `mutationResult`（`shishanyouni/Education/ChooseCourse/Service/CourseMutationService.swift:324-357`）、`dropCheckDecision`（:379-446）、`sanitizedMessage`（:547-597）、`CourseSelectionHTML.context/catalogRules`（`CourseSelectionParsing.swift:6-218`）、`CourseScheduleParser`（`CourseAvailabilityService.swift:7-187`）、`CourseSelectionOverview.countdownText`（`CourseCatalogModels.swift:576-599`）都是私有方法，没有任何直接测试。
- **为什么是问题**：这些正是把教务脏响应翻译成「是否写课表 / 给用户看什么」的规则；模板字段一改只能靠线上反馈。已有复杂分支（`0,<id>,59`、`1\r\n`、`flag=-1`、单双周…）没有任何回归保护。
- **建议**：把纯函数提为 internal/static，用夹具字符串写 table-driven `@Test`：`flag=-1/0/1`、`0,<hex>,59`、`1\r\n`、含「失败」的中文、`weeks("4-6周(双),7-9周(单)")`、时区日期、`hasMore` 边界、`contains` 与 `selectedCourse(for:)`。
- **影响面/成本**：只增测试与可见性，不改行为。**置信度**：高。

### 系统性问题

- **状态机长在 View 里、靠人肉复位**：6 个 busy 标志分散在 1,375 行 View，每个 `await` 后的 guard 都要求作者记得复位（AC-1、AC-2、AC-9）。建议把「请求代号 + busy」收进一个模型，`invalidate` 一并清理，并加「会话切换后无残留 busy」的测试。
- **登录无 single-flight**：`loginForCourseSelection` 每次新建 `SchoolAcademicAPI()` 完整重登（:1264-1279），被目录、已选、退选多条路径调用。应共享一个会话协调器：同一时刻只有一个登录 Task，cookie 在有效期内复用；MFA 状态只允许一份待决 continuation。
- **教务文本解析复制 5 处**：`displayText` 的 HTML 清洗在 `CourseSelectionParsing.swift:319-329`、`SelectedCourseModels.swift:137-146`、`SelectedCourseScheduleModels.swift:253-262`、`CourseCatalogComponents.swift:295-303`、`CourseAvailabilityService.swift:46-58` 各写一份；教师名拆 `/` 在 4 处（`SelectedCourseModels.swift:38-49`、`SelectedCourseScheduleModels.swift:44-49`、`CourseCatalogComponents.swift:305-313`、`CourseSelectionParsing.swift:331-343`）；学分通常化在 3 处（`ChooseCourseView.swift:950-959`、`SelectedCourseView.swift:22-31`、`CourseCatalogModels.swift:633-639`）；`creditText` 两份（`CourseCatalogModels.swift:652-656` vs `SelectedCourseComponents.swift:67-71`）。仓内 ITC / Grade 也有同类实现——建议出 `AcademicText` 公共小工具并统一测试。
- **时间源不统一**：`Calendar.current` / `.current` 时区（`CourseCatalogModels.swift:689`、`SelectedCourseModels.swift:442`）与项目 `Calendar.school`（Asia/Shanghai）约定并存（`docs/code-organization.md:73`）。建议学校相关日期一律走 `Calendar.school`。
- **协议字段是裸字符串**：`CourseSelectionContext.responseFields` 60 余个 key 把协议字段与展示元数据混在一张字典里（`CourseCatalogModels.swift:361-374`），取值靠字符串（`value("xkkz_id")`）。这是逆向协议的现实，但可把写请求必需字段收成常量并在 context 初始化时断言，减少拼写漂移。

## D. 可新增功能 / UX 增强（小而可行）

1. **选课时间冲突预检**（高价值，成本中）：`CourseScheduleParser` 已能把 `sksj` 解析为周/星期/节次（`shishanyouni/Education/ChooseCourse/Service/CourseAvailabilityService.swift:7-187`），已选课程有 `availabilitySchedules`（`SelectedCourseModels.swift:255-268`），候选教学班有 `classTime`（`CourseCatalogModels.swift:47,366`）。在 `TeachingClassSelectionCard` 或选课确认时标「与《X》第 N 周 周X 第a-b节冲突」，可直接复用 `CourseAvailabilityData`。
2. **学分缺口一句话**（低成本）：`CourseSelectionOverview` 已有 `minimumCredit` / `maximumCredit` / `earnedCredit`（:510-512、563-572），但卡片只写「选课要求：a–b 学分」（`SelectedCourseComponents.swift:54`）。可直接加「还差 X 学分达到最低」「已超过最高 X 学分」并让圆环变色；目录卡片的学分可用于实时估算。
3. **轮次倒计时/截止提醒**（低成本）：`selectionEndDate`（:518）与 `roundName` 已有但只显示文本。可加本地通知「距离本轮结束还有 1 小时」；`iskxk == 0` 的「未开放」状态（`CourseSelectionPageService.swift:20-24`）可单独做空态并给「开放提醒」。
4. **目录「已选」角标 + 筛选 chips**（低成本）：目前首层课程卡片只显示课程名/课程号/学分/教学班数（`CourseCatalogComponents.swift:126-148`），已选状态要展开才看得到。可加「已选」徽标，并加「只看已选 / 只看有余量 / 隐藏已满」本地筛选（数据都在 `courses`/`selectedCourseFor` 里）。
5. **最近选课记录**（低成本）：`CourseMutationResult` 有 status/message/verified（`CourseMutationModels.swift:3-17`），但结果只弹一次 Alert（`ChooseCourseView.swift:1281-1297`）。可存最近 N 条（时间、课程、教学班、结果，**不存 token**），尤其便于 unknown 后回看与核对。
6. **空闲度概览接真正「当前周」+ 空格反查**（成本中）：`CourseAvailabilityOverviewView` 每次打开都在第 1 周（:26、`CourseAvailabilityModels.swift:64-68`），没有用课表的当前教学周；可以接 `CurriculumStore` 的周次把初始周设为当前周，并让空闲格展示该时段可选的课程（用 `classTime` 匹配）。

## 做得好的地方（值得保留）

- **写入安全**：写请求 `retryCount == 0`（`shishanyouni/Education/ChooseCourse/API/CourseSelectionAPI.swift:47-55`）；选课前重读已选列表（`CourseMutationService.swift:58-73`）、提交后二次核验（:101-132）；退选前先 `dropCheck`（:190-212），并重读当前已选、看 `dropAllowed` 与 token（:143-171）；unknown 明确不自动重发（:118-131）。这些设计避免了最常见的重复提交/错选事故。
- **会话隔离**：`CourseSelectionSession` 携带 account + catalogRequestID（`CourseSelectionViewState.swift:40-46`），几乎所有异步回写都 guard（如 `ChooseCourseView.swift:614-617,750-754,826-836,915`）；切账号会清空所有状态并取消 MFA（:758-810）；token 只在内存，Debug 日志脱敏（`ChooseCourseDebug.swift:147-155`）。
- **脏响应容错**：`mutationResult` 处理 JSON fragment / 标量 / `flag=-1` / `0,<hex>,59` / HTML，清洗长 hex token（`CourseMutationService.swift:324-597`）；辅助课表读取失败不阻断主流程（:441-500）；分页重复返回有刹车（`ChooseCourseView.swift:630-636`）；`totalResult=0` 有按满段判断的兜底（`CourseCatalogService.swift:229-244`）。
- **体验细节**：先展开教学班比较、再看具体班级的按钮（`CourseCatalogComponents.swift:50-51`），退选有二次确认（`ChooseCourseView.swift:331-348`）；分类用原生 Picker、按钮都有 accessibilityLabel；空态/错误态/重试齐；参数全部取自当次页面而非硬编码（`CourseSelectionPageService.swift:44-61`）；注释翔实、解释「为什么」。

## 快速小优化清单（5–10 条）

1. `CourseSearchResult.id` 现为 `UUID()`（`CourseCatalogModels.swift:31`），每次解析都变；改用已有 `catalogKey`（:140-143）可让 List diff 稳定。
2. `CourseSelectionOverview.dateValue` 每次调用新建 DateFormatter（:684-693）；`CourseScheduleParser.captureGroups` 每条文本新建 `NSRegularExpression`（`CourseAvailabilityService.swift:136-147`）→ 改 static 缓存。
3. `appendCatalogCourses` 每次 `Set(catalogCourses.map(...))`（`ChooseCourseView.swift:686-696`）→ 维护一个持久 `catalogSeenKeys`，翻页去重 O(n²) → O(n)。
4. 搜索无结果空态（`CourseCatalogView.swift:88-90`）加「清除搜索」按钮；`.searchable` 在 `isPreparingSelection` 时也禁用（见 AC-1）。
5. 加载遮罩补 `.accessibilityAddTraits(.isModal)` 并隐藏底层（`CourseSelectionComponents.swift:37-39`）。
6. `SelectedCreditOverviewCard` 的 `.font(.system(size:22))` 与 `SelectedCourseRow` 的 `size:18`（`SelectedCourseComponents.swift:29-31,107`）改语义字体以支持动态字体；卡宽 322 改自适应（`CourseCatalogComponents.swift:291`）。
7. 删除不可达的 `loadMoreError && courses.isEmpty` 分支（`CourseCatalogView.swift:77-80`）与死代码（见 P2 AC-16）。
8. `loadSelectedCourses` 失败时保留旧列表 + 顶部提示，而不是用 error 状态顶掉整屏（见 P2 AC-14）。
9. 已选页刷新按钮 `isLoading` 时把图标换成 `ProgressView`；同时 `isMutatingCourse` 期间禁用（见 AC-9）。
10. `invalidateCatalog` 不要顺手把 `semester` 重置为设备日期推算（`ChooseCourseView.swift:520`），等新 page 返回再更新——否则切换分类/刷新时「已选课程 · 学期」标题会闪现错误学期。

## P2 / 待确认清单

| ID | 级别 | 类别 | 发现 | 证据 |
|---|---|---|---|---|
| AC-12 | P2 | 可维护 | 重复的 HTML 清洗 / 教师名 / 学分 / creditText（见「系统性问题」） | `CourseSelectionParsing.swift:319-343`; `SelectedCourseModels.swift:137-146,38-49`; `SelectedCourseScheduleModels.swift:253-278`; `CourseCatalogComponents.swift:295-313`; `ChooseCourseView.swift:950-959`; `SelectedCourseView.swift:22-31`; `CourseCatalogModels.swift:652-656`; `SelectedCourseComponents.swift:67-71` |
| AC-13 | P2 | 文案 | 缺字段错误把协议字段名直接给用户：「选课页缺少必要上下文（rwlx、rlkz…）」；应泛化，字段名只进 Debug 日志 | `CourseCatalogModels.swift:737-738`；`CourseMutationService.swift:80-85,183-188,214-220` |
| AC-14 | P2 | UX | 已选页刷新失败时`errorMessage` 分支先于列表（`SelectedCourseView.swift:79-96`），把此前已成功加载的 `selectedCourses`（未清空，`ChooseCourseView.swift:431-438`）整屏顶掉；建议旧列表 + 警告条 | `SelectedCourseView.swift:79-96` |
| AC-15 | P2 | UX | 首层课程卡片没有「已选」标记，必须逐个展开才知是否已选（`selectedCourseFor` 只传给展开后的教学班卡片） | `CourseCatalogComponents.swift:126-148,111-118` |
| AC-16 | P2 | 可维护 | 死代码：`CourseCatalogService.search` 无任何调用；`CourseCapacityStatus.buttonForeground` 无引用（注释还声称它保证黄底黑字）；`loadMoreError && courses.isEmpty` 分支不可达 | `CourseCatalogService.swift:9-46`；`CourseCatalogModels.swift:219-224`；`CourseCatalogView.swift:77-80` |
| AC-17 | P2 | 无障碍 | 动态字体：`SelectedCreditOverviewCard` 的 22pt、`SelectedCourseRow` 的 18pt 为 `.system(size:)` 固定字号，不随 Dynamic Type；教学班卡宽固定 322；遮罩非模态 | `SelectedCourseComponents.swift:29-31,107`；`CourseCatalogComponents.swift:291`；`CourseSelectionComponents.swift:37-39` |
| AC-18 | P2 | 空闲度 | 每次打开都停在第 1 周（`initialWeek`）；周数下限写死 20，即使课程只到第 8 周也显示「共 20 周」；无周次文本时也默认 1–20 周全占满 | `CourseAvailabilityOverviewView.swift:26,124-127`；`CourseAvailabilityModels.swift:21,64-68`；`CourseAvailabilityService.swift:121` |
| AC-19 | P2 | 搜索（待确认） | 客户端过滤后本页 0 条但 `hasMore=true` 时，空态无任何继续加载入口（`onReachEnd` 只在有行时的 `onAppear`）；用户会被「没有找到匹配课程」误导 | `CourseCatalogService.swift:99-109`；`CourseCatalogView.swift:81-98,119-130` |
| AC-20 | P2 | 可靠性（待确认） | 退选成功后以空 `zypxs`/`jxb_ids` 调 `preferenceSync`（:239）；注释称模仿网页但未见依据。若服务端把空值当「清空志愿顺序」会有副作用，建议抓包核实 | `CourseMutationService.swift:235-248` |
| AC-21 | P2 | 可靠性 | 大量手动 `Task { }`（如 `ChooseCourseView.swift:905,1004,1076,1143`）不随页面消失取消，离页后仍在跑网络并写 `@State`（session guard 能挡数据，但浪费请求） | `ChooseCourseView.swift:905-931,1004-1052,1076-1127` |
| AC-22 | P2 | 状态 | 学号被清空（登出）后 `resetAccountBoundStateIfNeeded` 走 `newIdentifier.isEmpty` 分支（:792-796），页面只显示「暂时没有可选课程」；没有「请先登录教务账号」引导（已选页有 :362-366） | `ChooseCourseView.swift:792-796,362-366`；`CourseCatalogView.swift:81-98` |

## 待确认（需要真机/抓包）

- AC-1 的触发依赖 `.searchable` 在 List `disabled` 时仍能提交；即使不能，任何在 preparing 期间换掉 `catalogRequestID` 的路径同效。建议真机试：点「选课」后立即在搜索框回车。
- AC-5 的前提是「一门课程最多 1 个教学班/志愿」；代码里的服务端文案与 `contains` 都按此写。若教务允许多志愿，则 `contains` 预检需要改。
- AC-3 的「冻结」以 `syts`/`syxs` 确实有值为前提（注释称来自 Display 页）；若模板不返回，则走到 `selectionEndDate` 分支（但 `.current` 时区问题仍在）。请核对一次真实响应。
- AC-19 取决于模板是否忽略 `filter_list`（代码注释称部分会）；若服务端总是按关键词过滤，则不会出现『本页 0 条 + hasMore』。
- AC-20 需抓包确认 `preferenceSync` 的真实语义（空 `zypxs` 是否等价于自动重排）。
- 未验证真实响应中 `countdownText`/`xkjssj` 等候选截止字段的优先级与格式；`dateValue` 把 8 位 `yyyyMMdd` 数字当 Unix 秒（:673-676）可能误判为已过期，属于待确认的边界。

## 建议的修复顺序

1. **先止血**：AC-1（卡死）、AC-2（登录悬挂）、AC-3（错的时间信息）。
2. **再顺路径**：AC-4（成功后重置）、AC-6（unknown 回查）、AC-5（同课程已选态）、AC-7/AC-8（请求预算）。
3. **再做结构**：AC-10 抽 Model + AC-11 补测试，随后 AC-9 的竞态会自然被状态模型收编。

