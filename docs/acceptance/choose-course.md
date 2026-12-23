# choose-course 验收记录（task-14）

- 负责人：choose-course-fix
- 基线：`00f70b7`（共享工作区，多队友并行修改；本记录只覆盖 `docs/audit/choose-course.md` 的 AC-1..AC-11）
- 范围：**ChooseCourse 全部 11 条 P1**（该报告没有 P0）
- ownership：仅 `shishanyouni/Education/ChooseCourse/**` + 新增 `shishanyouniTests/ChooseCourse*Tests.swift` + `docs/acceptance/choose-course.md`。
  未改 `docs/audit/**`、`docs/代码审计报告.md`、`User/Account/SchoolDirect`、`Curriculum` 等其它 ownership 文件。
- 构建：`xcodebuild build-for-testing -project shishanyouni.xcodeproj -scheme shishanyouni -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/dd-choose-course-fix CODE_SIGNING_ALLOWED=NO`
  → **TEST BUILD SUCCEEDED**（app target + shishanyouniTests 均编译通过；日志 /tmp/choose-course-bft3.log（最后一次，密码同步小改后重跑；此前 bft2 也成功））。
  此前几次 `xcodebuild build` 失败都来自别的模块的在途文件（`ImageCropperView.swift` 的 `+`、`LeaveFormModel.swift` 缺 return），与本包无关。
- 测试执行：本机 `test-without-building`（专用 iPhone 17e）两次都遇 `Mach error -308 (ipc/mig) server died`（当时同时 6 台 booted 模拟器），按 lead 指示不再起模拟器，**未在本地执行**；33 个 `@Test` 留给 lead 在 booted 17 Pro 统一跑。
  建议命令：`xcodebuild test -scheme shishanyouni -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:shishanyouniTests/ChooseCourseRulesTests -only-testing:shishanyouniTests/ChooseCourseParsingTests -only-testing:shishanyouniTests/ChooseCourseModelTests`
- 新增测试：`ChooseCourseRulesTests.swift`（16）、`ChooseCourseParsingTests.swift`（12）、`ChooseCourseModelTests.swift`（5），共 33 个 `@Test`。

## 验收总表

| ID | 状态 | 改动文件 | 验证方式 |
|---|---|---|---|
| AC-1 | 已修 | `ChooseCourseModel.swift`（新）、`ChooseCourseView.swift` | 代码点：`isPreparingSelection { preparingSelectionRequestID == catalogRequestID }`；`beginPreparingSelection()` / `finishPreparingSelection()`；`invalidateCatalog()` 换 requestID 并清 preparing；所有 `await` 后的会话 guard 早退不再需要手工复位。测试：`invalidatingCatalogResetsPreparingBusy`、`accountChangeInvalidatesCatalogSession`。构建通过。 |
| AC-2 | 已修 | `ChooseCourseModel.swift`、`ChooseCourseView.swift` | 代码点：`loginForCourseSelection()` 用 `loginTask` + `loginAccountIdentifier` 做 single-flight（失败/成功都释放；换账号不复用旧任务）；`requestMFACode` 用 `mfaPromptActive` + `mfaWaiters` 复用同一次验证码输入，不再覆盖 `mfaContinuation`；`resolveMFACode` 统一 resume 主 continuation + 所有 waiter；换账号 `resolveMFACode(nil)`。测试：`concurrentMFAPromptsShareOneCode`、`loginIsSingleFlight`、`failedLoginReleasesSingleFlight`。构建通过。 |
| AC-3 | 已修 | `CourseCatalogModels.swift`、`SelectedCourseModels.swift`、`ChooseCourseModel.swift`、`ChooseCourseView.swift` | 代码点：`countdownText(at:)` 先看 `selectionEndDate`（按传入 date 实时重算），`syts/syxs` 只作无日期 fallback；`dateValue` 的 DateFormatter 时区改 `Calendar.school.timeZone`（Asia/Shanghai），并支持 8/14 位 `yyyyMMdd[HHmmss]`；`SelectedCourseSemester.current` 默认 `calendar: .school`；view `scenePhase == .active` → `refreshOverviewAfterForeground()` 只重拉 overview。测试：`countdownRecalculatesFromDeadline`、`countdownFallsBackToStaticSnapshot`、`deadlineParsesInSchoolTimeZone`、`semesterFallbackUsesSchoolCalendar`。构建通过。 |
| AC-4 | 已修 | `ChooseCourseModel.swift` | 代码点：`submitSelection` 成功 → 只 `refreshCatalogSelectionState`；`submitDrop` 成功 → 只 `loadSelectedCourses`；**不再调用 `reloadCatalog` / `invalidateCatalog`**，保留 `catalogCourses`、`catalogHasMore`、`catalogNextRangeStart`、`expandedCourseKey`、`expandedTeachingClasses` 与滚动位置。构建通过；无独立自动化断言（状态路径由 `ChooseCourseModel` 单测与代码点覆盖）。 |
| AC-5 | 已修 | `SelectedCourseMatching.swift`（新）、`CourseCatalogComponents.swift`、`CourseCatalogView.swift`、`ChooseCourseModel.swift` | 代码点：新增 `otherSelectedCourse(for:)`（`SelectedCourseMatching.otherClassMatch`，按 courseID/courseCode 同课程、排除精确命中本班的记录）；`TeachingClassSelectionCard` 增 `otherSelectedCourse`：标题「已选其他教学班」、按钮禁用、下方 caption「已选其他教学班，需先退选」、accessibilityHint；`beginSelection` / `startSelectionPreparation` 入口再做同课程 guard 并弹 Alert。测试：`exactMatchIsPerTeachingClass`、`exactMatchFallsBackToSelectionToken`、`otherClassMatchBlocksSiblingTeachingClass`、`courseLevelContainment`。构建通过。 |
| AC-6 | 已修 | `ChooseCourseModel.swift`、`CourseSelectionViewState.swift`、`ChooseCourseView.swift` | 代码点：`submitSelection` / `submitDrop` 的 `.unknown` 分支走 `recheckAfterUnknown`（→ `refreshCatalogSelectionState` 只读回查，`CourseRecheckDecision` 分类 confirmed / notConfirmed / readFailed → 已重新核验文案）；未确认时 `CourseActionFeedback.followUp` 驱动 Alert 的「重新核验」按钮 → `performFeedbackFollowUp`（只读，不重发写请求）；`isRechecking` 期间显示「正在重新核验已选课程…」。测试：`recheckDecisionTable`（+ 结论分类）。构建通过。 |
| AC-7 | 已修 | `ChooseCourseModel.swift`、`ChooseCourseView.swift`、`SelectedCourseListScreen.swift` | 代码点：删掉「已选科目」按钮里的 `Task { loadSelectedCourses }`，只保留 destination 的 `.task → onRefresh` 一个触发源；`onRetry/onRefresh` 显式传 `catalogCookie`（`{ await model.loadSelectedCourses(cookie: model.catalogCookie) }`）不再默认 nil 重登；`loadSelectedCourses` 用 `selectedCoursesLoadTask` 做合并——加载中再刷新 `await` 同一个 task；`submitDrop` 优先复用 `catalogCookie`，仅 `sessionExpired` 时重登一次重跑；`loadSelectedCourses` 在 Cookie 过期时也会重登一次。构建通过。 |
| AC-8 | 已修 | `CourseCatalogService.swift`、`CourseCatalogModels.swift`、`ChooseCourseModel.swift` | 代码点：`CourseCatalogService.pageSize = 20`；`loadCatalog(context:)` 新增可复用 context；`CourseCatalogPage.context`；model 在 reset 成功时缓存 `catalogContext`（按 requestID 生命周期，`invalidateCatalog` 清空），`loadMoreCatalog` 只发 1 个目录请求（不再 Index + Display）；loadMore 失败清缓存让重试走全量。页大小自适应：`catalogHasMore` 按实际返回数覆盖判定（total 已知按 total；未知按满 10 条），`catalogNextRangeStart` 按 returnedCount 推进，避免服务端压回 10 条时漏页。测试：`hasMoreUsesTotalAndActualCoverage`、`hasMoreFallsBackToFullPageHeuristic`、`nextRangeStartAdvancesByReturnedCount`。构建通过。 |
| AC-9 | 已修 | `SelectedCourseListScreen.swift`、`ChooseCourseModel.swift`、`ChooseCourseView.swift` | 代码点：`SelectedCourseListScreen` 新增 `isMutating`，刷新按钮 `.disabled(isLoading \|\| isMutating)`，`.refreshable` 加 `guard !isMutating`；model `beginMutation()` 在写开始即 `selectedCoursesRequestID = UUID()`、`selectedCoursesLoadTask = nil`、`isLoadingSelectedCourses = false`，在途旧读取的 guard 全部失效不会回写；mutation 结束后再发起新的读取。`loadSelectedCourses` 在 `isMutatingCourse` 时直接 return。构建通过。 |
| AC-10 | 已修 | `ChooseCourseModel.swift`（新，1,612 行）、`ChooseCourseView.swift`（1,375 → 245 行） | 代码点：新 `@MainActor @Observable final class ChooseCourseModel` 持有全部 38 个 `@State` 的状态（目录/分页/搜索/展开/已选/准备/写入/登录/MFA/Sheet/Alert），并提供全部意图方法（`onAppear`、`reloadCatalog`、`loadMoreCatalog`、`toggleCourseExpansion`、`beginSelection`、`submitSelection`、`submitDrop`、`performFeedbackFollowUp`、`requestMFACode`、`resolveMFACode`…）。View 只剩 1 个 `@State private var model` + `@Bindable` 绑定 + `alertContent`（245 行），不再含网络/状态机。可在 `@MainActor` 单测里直接驱动（见 ChooseCourseModelTests）。构建通过。 |
| AC-11 | 已修 | `CourseMutationService.swift`、`CourseMutationModels.swift`、`CourseCatalogService.swift`、`SelectedCourseMatching.swift`、`CourseSelectionViewState.swift`、`ChooseCourseParsingTests.swift`（新）等 3 个测试文件 | 代码点：`mutationResult` / `dropCheckDecision` / `sanitizedMessage` / `responseIndicatesSuccess` / `responseIndicatesRejection` / `isRejectedBusinessFlag` 提为 internal static（`DropCheckDecision` 移到 `CourseMutationModels.swift`）；`catalogHasMore` / `catalogNextRangeStart` static internal；`CourseSelectionOverview.dateValue` internal static；`SelectedCourseMatching`、`CourseRecheckDecision` 纯函数。33 个 table-driven/test `@Test` 覆盖 flag=-1/0/1、`0,<hex>,59`、`1\r\n`、中文失败、HTML/长 hex 清理、dropCheck 标量/对象、HTML context/catalogRules、sksj 周次（含 `4-6周(双),7-9周(单)`）、倒计时/时区、分页边界、匹配规则、MFA single-flight。构建通过（`@Test` 数量已编译校验）。 |
| 总计 | **11 / 11 已修** | — | — |

## 逐条说明（根因 → 改法 → 取舍/风险）

### AC-1 读教学班期间目录被重载 → busy 永不复位

- 根因：`isPreparingSelection` 是独立 Bool，`beginSelection` 的 4 个 `await` 后 session guard 早退时没有复位；`invalidateCatalog()` 也不清它。触发后 `loadingOverlayMessage` 常驻、List/已选按钮永久禁用。
- 改法：把 busy 改成「属于哪一次目录版本」的推导值——`preparingSelectionRequestID: UUID?`，`isPreparingSelection` 计算为 `preparingSelectionRequestID == catalogRequestID`。`invalidateCatalog()` 换 `catalogRequestID` 时 busy 自动变 false；旧 task 回来 `isCurrentCourseSession(session)` 为 false 直接 return，不会清掉新请求的 busy。保留 `beginPreparingSelection()`/`finishPreparingSelection()` 为显式入口。
- 取舍：没有给 `.searchable` 加 `.disabled`（navigationBarDrawer 的搜索框不保证被生效，且禁用会让用户输入丢失）。改为：读教学班期间仍可提交搜索 → `submitCatalogSearch` → `reloadCatalog` → `invalidateCatalog` → busy 自动复位，旧的准备任务自动作废（只读，无副作用）。写操作/回查期间 `submitCatalogSearch` 直接 guard 拦住，避免写结果失去可回写的 session。
- 复验步骤：点选课进入「正在读取教学班…」立即在搜索框回车 → 旧准备被丢弃，目录重新加载，遮罩消失、List 可点。

### AC-2 并发登录覆盖 mfaContinuation → 登录悬挂

- 根因：`loginForCourseSelection` 每次 new `SchoolAcademicAPI` 完整重登；两个流程同时到 MFA 时第二个 `mfaContinuation = continuation` 覆盖第一个，第一个 `withCheckedContinuation` 永不 resume。
- 改法（都在 ownership 内，不改 User/Account）：
  1. `loginTask: Task<String, Error>?` + `loginAccountIdentifier`：同一账号的并发 `loginForCourseSelection()` 共享同一个 in-flight Task（single-flight）；成功/失败都会清空，下次可重登；换账号不复用旧任务（`accountDidChange` 清 `loginTask` 并 `resolveMFACode(nil)`）。
  2. MFA 也做成「共享同一次输入」：`requestMFACode` 在 `Task.yield()` 之前就置 `mfaPromptActive = true`（避免 yield 窗口的竞态）；已有待决请求时新调用加入 `mfaWaiters` 而不是覆盖 continuation；`resolveMFACode` 同时 resume `mfaContinuation` 和所有 waiter，并清空状态。
  3. 提供 internal `loginRunner` 注入点（仅单测）验证 single-flight。
- 取舍：没有跨模块共享 CAS 缓存（auth-core 的 CQ-5 范围）；本包通过 single-flight + `catalogCookie` 复用达到「同一页面同一时刻只登录一次」。
- 复验步骤：首屏登录等 MFA 时点「已选科目」→ 不会二次弹 MFA；MFA 确认后目录与已选页都拿到同一个 cookie 并正常返回。

### AC-3 倒计时冻结 + 截止时间设备时区

- 根因：`countdownText(at:)` 先判 `syts/syxs`（页面一次性静态快照）返回，`TimelineView` 每分钟重绘也永远同一段文字；`dateValue` 的 DateFormatter 用 `.current` 时区；`SelectedCourseSemester.current` 默认 `.current` 日历。
- 改法：`countdownText` 把 `selectionEndDate` 放到第一位，用传入 date 实时算天/小时，过期显示「本轮选课已结束」；`syts/syxs` 只在无 deadline 时作 fallback，最后才 serverCountdownText。`dateValue` 用 `Calendar.school.timeZone`（Asia/Shanghai），并先处理 8/14 位纯数字日期（原先把 `20260901` 当 Unix 秒 → 1970 已过期）；`SelectedCourseSemester.current` 默认 `calendar: .school`；view 在 `scenePhase == .active` 时调 `refreshOverviewAfterForeground()`（只 load 一次 page context 更新 `catalogOverview`/`semester`，不动目录/展开态）。
- 取舍/风险：若真实教务响应完全不返回任何截止时间字段，仍只能显示静态 `syts/syxs`（这是审计「待确认」的前提；本次未改其语义）。`refreshOverviewAfterForeground` 每次回前台多 3 个只读请求，失败只记日志不影响页面。

### AC-4 成功一次就清空整目录

- 根因：`submitSelection` / `submitDrop` 成功后 `await reloadCatalog(using:)` → `invalidateCatalog()` 清空 courses/展开/range 并从第 1 页重读。
- 改法：`submitSelection` 成功只 `refreshCatalogSelectionState(cookie:semester:session:)`（已选状态回查 → 更新 `selectedCourses`/`unmatched`/`selectedCourseOverview`）；`submitDrop` 成功只 `loadSelectedCourses(cookie:)`。**都保留** `catalogCourses`、分页进度、`expandedCourseKey`、`expandedTeachingClasses`、`catalogNextRangeStart`、滚动位置。
- 取舍：不再整目录重拉，若有服务端侧的其他目录字段变化（如余量）不会即时刷新——但「已选/退选」状态由回查覆盖；用户仍可下拉刷新整页。
- 风险：成功后的回查若失败，提示仍为成功（`result` 已核验成功），已选入口可能晚一拍更新；下拉刷新可恢复。

### AC-5 同课程其他教学班仍可点「选课」

- 根因：`selectedCourse(for:)` 只按 teachingClassID / selectionToken 精确匹配；B 班返回 nil → 显示可点「选课」；但 `CourseMutationService.select` 的预检 `contains(course:in:)` 按 courseID/courseCode 就拒绝「一门课程最多可选1个志愿！」。
- 改法：新增 `SelectedCourseMatching`（`exactMatch` 精确到班、`otherClassMatch` 同课程其它班、`isSameCourse`/`contains` 与预检同口径、`normalizedIdentifier`）；model 增 `otherSelectedCourse(for:)`；`CourseCatalogView` → `CourseSearchResultRow` → `TeachingClassSelectionCard` 新增 `otherSelectedCourse` 入参：未选本班但同课程有已选 → 按钮标题「已选其他教学班」、禁用、下方 caption「已选其他教学班，需先退选」、accessibilityHint；`beginSelection`/`startSelectionPreparation` 入口再 guard 弹 Alert。
- 取舍：没有做「一键切换教学班（自动先退再选）」（审计也提到该选项）；避免自动写操作，按「先退选再改选」的保守路径。前提与代码中的服务端文案一致：一门课最多 1 个志愿。
- 顺带：`CourseMutationService.contains(course:in:)` 与退选匹配改为复用 `SelectedCourseMatching`（同一口径可测）。

### AC-6 unknown 后不回查

- 根因：`.unknown` 分支没有任何回查；`unknown` 恰是最需要重读已选列表的状态；文案只写「请手动刷新确认」。
- 改法：`submitSelection` / `submitDrop` 的 `.unknown` → `recheckAfterUnknown`：`isRechecking = true`（overlay 文案「正在重新核验已选课程…」）→ `refreshCatalogSelectionState` → `CourseRecheckDecision.selection/drop(readSucceeded:isSelected:)` 三态：`.confirmed`（选课已在已选/退选已移除 → 成功提示）、`.notConfirmed`（「已重新核验：…仍未…请以教务网页为准；不会自动重复提交。」）、`.readFailed`。未确认时 `CourseActionFeedback.followUp` 驱动 Alert 多一个「重新核验」（primaryButton）→ `performFeedbackFollowUp` 再走一次只读回查；完全不重发写请求。
- 取舍：自动回查用轻量 `refreshCatalogSelectionState`（已选查询 + 补充课表），不重拉目录；回查读取失败按「未能核验」提示，不臆测成功/失败。
- 风险：`refreshCatalogSelectionState` 会把 `selectedCourses` 覆盖为本次返回；若网络异常被 catch，返回 false → `.readFailed` 保留原界面并提示。

### AC-7 已选页刷新重新 CAS 登录 + 双触发

- 根因：`onRetry`/`onRefresh` 是 `{ await loadSelectedCourses() }`（cookie nil → 重新 login）；「已选科目」按钮已起一个 `Task` 再叠加 destination `.task`，靠 `isLoadingSelectedCourses` 静默丢第二个；`submitDrop` 也先 login。
- 改法：`SelectedCourseListScreen` 的 `.task → onRefresh` 保留为唯一触发源（按钮只 `showSelectedCourses = true`，删除其 `Task`）；`onRetry` 也走同一 `loadSelectedCourses(cookie: catalogCookie)`；`loadSelectedCourses` 用 `selectedCoursesLoadTask` 合并——加载中再刷新会 `await` 同一个 task（不再静默丢）；`loadSelectedCourses` 把 `selectedCoursesLoadTask` 在完成后清空；`submitDrop` 优先复用 `catalogCookie`，若返回 `sessionExpired`（只会在响应是登录页时抛出，说明写请求未受理）才重登一次重跑；`loadSelectedCourses` 拿复用 cookie 遇 `sessionExpired` 也重登一次（递归 cookie nil）。
- 取舍：刷新时依然会 `CourseSelectionPageService.load` 拉展示元数据（其权重由 AC-8 的 context 复用缓解）；「过期再登」用 cookie 过期 fallback 实现。
- 复验步骤：进入已选页 → 不再重新走 CAS 登录/MFA（只发已选相关请求）；打开时只刷新一次；加载中点刷新会等同一轮结果。

### AC-8 每页 3 请求（Index + Display + 目录）

- 根因：`loadCatalog` 每次必调 `CourseSelectionPageService.load`（Index GET + Display POST）→ 再目录 POST；`loadMoreCatalog` 也走同一路；页大小硬编码 10；`nextRangeStart = rangeEnd + 1` 在服务端压回 10 条时会漏页。
- 改法：
  - `CourseCatalogService.pageSize = 20`、`minimumFullPageSize = 10`。
  - `loadCatalog(..., context: CourseSelectionContext? = nil)`：有 context 跳过 `CourseSelectionPageService.load`；`CourseCatalogPage.context` 返回「不含搜索过滤参数」的 base context。
  - model：reset 成功后缓存 `catalogContext`/`catalogContextCategory`；`invalidateCatalog()` 清空；`loadMoreCatalog` 把缓存 context 传给 loadCatalog（不传以 keyword 修改过的），reset 仍只 load 一次 Index+Display。loadMore 失败清缓存 → 重试会重新 load context。`submitCatalogSearch` 仍按 keyword 走 reset（会重拉 context，一次是必要的）。
  - 自适应分页：`catalogHasMore(payload:returnedCount:requestedStart:requestedEnd:)`：有 total 用 `total > requestedStart + returnedCount - 1`；无 total 用「返回 ≥ min(请求条数, 10)」；`catalogNextRangeStart` 按实际 returnedCount 推进（`min(requestedEnd, lastCovered) + 1`）。这样即使学校把页大小限制回 10 条，也不会 1–20 拿到 10 条后跳到 21 漏页。
- 取舍：reset/下拉刷新/切类别仍会重拉 Index+Display（截止时间/规则需要最新）；只有「触底翻页」复用 context → 从 3 请求/页降到 1 请求/页（页大小 20）。
- 风险：页大小 20 依赖学校接受 `kspage=1&jspage=20`（审计建议 20+）；若被压回 10，自适应逻辑保障不漏页，但仍是每页 1 个目录请求直到覆盖。

### AC-9 写期间可刷新 → 旧列表回写

- 根因：`SelectedCourseListScreen` 只看 `isLoading`，`isMutatingCourse` 未传入；`.refreshable` 无视写操作；`loadSelectedCourses` 的 `isLoadingSelectedCourses` guard 会把 mutation 后的刷新静默跳过；在途读可能把退选前的旧快照写回。
- 改法：`SelectedCourseListScreen` 新增 `isMutating`：刷新按钮 `.disabled(isLoading || isMutating)`，`.refreshable` 里 `guard !isMutating`；model 新增 `beginMutation()`：`isMutatingCourse = true` 同时 `selectedCoursesRequestID = UUID()`（作废在途读取）、`selectedCoursesLoadTask = nil`、`isLoadingSelectedCourses = false`；`loadSelectedCourses` 在 `isMutatingCourse` 时 return；mutation 结束后统一发起新的读取（select 走 `refreshCatalogSelectionState`，drop 走 `loadSelectedCourses`）。在途读取在 `await` 后都按 requestID guard，不会再写 `selectedCourses`。
- 取舍：`.refreshable` 不会弹错误提示（只 return），符合「写操作期间不刷新」；发生 mutation 时已有 loading 被清掉，写结束后重新加载。
- 复验步骤：退选请求在网络中时下拉已选页 → 不发起新读取；退选成功后列表是回查后的新结果，旧读回来也不会回写已退课程。

### AC-10 1,375 行 View / 38 @State → 抽 ChooseCourseModel

- 改法（「可管理的一次抽取」）：新 `@MainActor @Observable final class ChooseCourseModel`（1,612 行）持有 **全部** 状态与网络编排：账号/登录（single-flight、MFA）、目录加载/分页/搜索/展开、教学班准备、选课/退选提交、unknown 回查、已选读取、Sheet 状态/AIert（`activeAlert`）。View（245 行）只：
  - `@State private var model = ChooseCourseModel()` + 局部 `@Bindable var model = model` 给 `searchable/category/alert/sheet/navigation` 绑定；
  - 渲染 `CourseCatalogView` / `SelectedCourseListScreen`，闭包只调 model 的意图方法（`model.beginSelection` 等）；
  - `alertContent` 把 confirmation / feedback(含 followUp) 映射到 Alert 按钮并 `Task { await model… }`。
  - 所有状态都是 `private(set)`，View 只能读；另 .onChange(of: user.account.encryptedPasswordSchool) → model.encryptedPasswordDidChange(_:) 让同账号改密码后登录用最新密码。
- 量化：`@State` 38 → 1；`private func` 36 → 1（`alertContent`）；View 1,375 → 245 行；逻辑 1,612 行在 `ChooseCourseModel.swift`（可在 `@MainActor` 单测里直接驱动：`ChooseCourseModelTests` 5 个）。
- 取舍：没有再继续把 model 拆成多个子对象/服务（如 CatalogModel、SelectionModel），也未把 view 拆成 Header/Picker/List 子文件——本次目标是把状态机从 View 搬走并使 busy/请求代号/登录可管理；如后续要做，可在 model 的 `MARK` 分节上继续拆。
- 风险：`@Observable` 依赖 iOS 17（工程 deployment target 17.0）；大面积 View 重写带来的回归靠 build-for-testing + 现有行为点逐条比对。AC-1..9 的修复都在新 model 内实现。

### AC-11 纯函数可测 + table-driven 单测

- 提为可测：`CourseMutationService` 的 `mutationResult`、`dropCheckDecision`、`sanitizedMessage`、`responseIndicatesSuccess`、`responseIndicatesRejection`、`isRejectedBusinessFlag`（`DropCheckDecision` 由 private nested 移为 `CourseMutationModels.swift` 的 internal enum）；`CourseCatalogService.catalogHasMore`/`catalogNextRangeStart` 为 static；`CourseSelectionOverview.dateValue` internal static；新增 `SelectedCourseMatching`、`CourseRecheckDecision`、`CourseRecheckOutcome`、`CourseFeedbackFollowUp` 枚举。
- 测试（33 个，3 个文件）：
  - `ChooseCourseRulesTests.swift`（16）：`flag=-1`+`0,<hex>,59` → 「该教学班已无余量，不可选！」；`flag=0`/中文失败/最多1志愿 → rejected；`1\r\n` / `flag=1` / `success=true` / 成功文案 → success；模糊响应 → unknown + 「请手动刷新确认」；`success=false` → rejected；空 msg 本地化文案；HTML 清理/长 hex token 隐藏；`dropCheckDecision` 表（1/true/success/flag/data/[1] vs 0/false/[0] vs garbage/-1/未知）；`SelectedCourseMatching`（精确到班/token fallback/同课程其它班/课程级 contains）；`CourseRecheckDecision` 6 例；分页 hasMore/nextRangeStart 边界表。
  - `ChooseCourseParsingTests.swift`（12）：HTML input/JS 字面量/jg_id 归一；presentation metadata；queryCourse 五类规则 + 去重；sksj 多段/单双周逐片段/默认 20 周/单双周整行/星期天/无地点/无效文本；倒计时实时重算；无 deadline 的 fallback；Asia/Shanghai 时区 + 8/14 位日期；`SelectedCourseSemester.current` 学校日历；`courseName/displayText/teacherName`。
  - `ChooseCourseModelTests.swift`（5）：AC-1 目录失效 busy 自动复位（+账号切换会话失效）；AC-2 并发 MFA 共享一次输入（不再覆盖 continuation）、登录 single-flight、登录失败释放。
- 未做：没有给网络 service 加 URLProtocol stub，所以 `submitSelection`/`submitDrop` 的整条网络状态机没有自动化测试（AC-4/6/7/9 用代码点 + 纯函数单测覆盖）；`CourseSelectionAPI` 的 3 个既有契约测试未改。

## 构建 / 测试证据

- `xcodebuild build-for-testing … -derivedDataPath /tmp/dd-choose-course-fix CODE_SIGNING_ALLOWED=NO` → `** TEST BUILD SUCCEEDED **`（`/tmp/choose-course-bft2.log`）。
- 早前 `xcodebuild build` 的失败原因（都不是本包）：`Core/UIComponents/ImageCropperView.swift` 的孤立 `+`（core-quality-fix 修掉）、`Life/Leave/Models/LeaveFormModel.swift:81` missing return（life-fix 修掉）。
- 本地 `test-without-building`（-destination iPhone 17e）：`TEST EXECUTE FAILED`，`The operation couldn't be completed. (Mach error -308 - (ipc/mig) server died)` —— 当时同时 6 台 booted 模拟器；按 lead 指示停跑，转交 lead 在 booted iPhone 17 Pro 统一跑。
- 建议 lead 跑的 only-testing：`ChooseCourseRulesTests`、`ChooseCourseParsingTests`、`ChooseCourseModelTests`。

## 遗留 / 风险 / 未做（P1 范围外）

- AC-12..AC-22 是 P2，不在本次范围（例如重复文本清理、缺字段协议名、已选页错误态、动态字体、空闲度周次等）；未动。
- 真机/抓包才能确认的前提未验证（与审计相同）：(a) 真实响应是否返回 `xkjssj` 等 deadline；(b) 学校是否接受 20 条页大小（自适应逻辑已兜底 10 条）；(c) 「一门课最多 1 志愿」为现行规则（与服务端文案/预检一致）；(d) 写请求会否在 `sessionExpired` 时已受理（代码认为登录页响应=未受理，才允许重新登录后重跑退选）。
- 新单测尚未本地执行（见上）；若 lead 跑出失败，优先看 `ChooseCourseModelTests.concurrentMFAPromptsShareOneCode`（Task.yield 时序）与 `scheduleParser` 的周次断言。
- 全量改动文件：见 `git status` 中 `shishanyouni/Education/ChooseCourse/**` 的 10 个 modified + 2 个 new（`ChooseCourseModel.swift`、`SelectedCourseMatching.swift`）+ 3 个测试文件 + 本验收文档。