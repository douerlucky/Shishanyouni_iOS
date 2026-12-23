# education-other 验收记录（task-15）

- 负责人：edu-other-fix
- 基线：`00f70b7`（共享工作区，多队友并行修改；本记录只覆盖本 ownership：`Education/Course/**`、`Education/ITC/**`、`Education/TeachingEvaluation/**`、`shishanyouniTests/EducationOther*Tests.swift`）
- 范围：`docs/audit/education-other.md` 的 AC-1..AC-13（1 P0 + 12 P1）
- 结论：**13/13 已修**（1 P0 + 12 P1，无未修、无部分）。
- 构建：`xcodebuild build -project shishanyouni.xcodeproj -scheme shishanyouni -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/dd-edu-other-fix CODE_SIGNING_ALLOWED=NO` → **BUILD SUCCEEDED**（日志 `/tmp/dd-edu-other-fix-build-final.log`）。
- 测试编译：`xcodebuild build-for-testing ... -derivedDataPath /tmp/dd-edu-other-fix CODE_SIGNING_ALLOWED=NO` → **TEST BUILD SUCCEEDED**（日志 `/tmp/dd-edu-other-fix-bft.log`）。
- 单测：新增 `shishanyouniTests/EducationOtherCourseTests.swift`（8 项）与 `shishanyouniTests/EducationOtherITCTests.swift`（10 项），共 **18 项**；在**自建的独占模拟器**（`edu-other-fix-test`，用后已 shutdown + delete，未碰共享 booted 模拟器）上 `test-without-building -only-testing` 两个 suite → **18 tests in 2 suites passed**（日志 `/tmp/dd-edu-other-fix-test.log`）。
- 未做真机/真实教务账号验证（无凭据）：CAS 登录页 HTML 形态、ITC 票据兑换细节、真实 MFA 流程需 lead 统一验收；见「风险」。

## 验收总表

| ID | 状态 | 改动文件 | 验证方式 |
|---|---|---|---|
| AC-1 (P0) | 已修 | `Education/Course/Service/CourseScheduleAdder.swift`（新）、`Education/Course/Views/CourseDetailView.swift`、`Education/Course/Components/ClassGroupCard.swift` | 单测 4 项：`resolvesTargetSemesterFromCourse`、`crossSemesterAddWritesTargetSemester`、`duplicateFilterOnlyLooksAtTargetSemester`、`addCourseToSemesterOutsideAvailableRange`；构建通过；代码点 `CourseDetailView.swift:242-312`。 |
| AC-2 (P1) | 已修 | `Education/Course/Views/CourseDetailView.swift`、`Education/Course/Service/CourseScheduleAdder.swift` | 单测 `addReportsStorageFailure`（损坏存档 → `CourseEditError.saveFailed` 抛出，不再假成功）；代码点 `performAdd`：catch 后只弹失败 + error 震动，成功才 success 震动/提示；写入改走 `saveCourseGroup`/`saveCourses` 并检查结果。 |
| AC-3 (P1) | 已修 | `Education/Course/Views/AllCourseView.swift` | 代码点：新增 `errorMessage` + 「查询失败」态（区分 未搜索 / 未找到 / 查询失败）+ 「重试」保留关键词；失败清空旧结果，`searchRequestID` 校验保留；清空搜索/切源同步清错误。构建通过。 |
| AC-4 (P1) | 已修 | `Education/Course/Views/CourseDetailView.swift` | 代码点：新增 `errorMessage` + 「课程详情加载失败」+ 重试；成功但空才显示「无班级详情」（附「重新加载」）；`.task` 取代 `.onAppear`，`fetchRequestID` + `Task.isCancelled` 丢弃迟到响应。构建通过。 |
| AC-5 (P1) | 已修 | `Education/Course/API/CourseAPI.swift` | 单测 `searchFormUsesHTTPForm`、`detailFormUsesHTTPForm`：`kch=C++ & 实验` 编码为 `C%2B%2B%20%26%20%E5%AE%9E%E9%AA%8C`，解码可还原；删 `buildBody`，`searchFormFields`/`detailFormFields` 走 `HTTPForm.data`。 |
| AC-6 (P1) | 已修 | `Education/ITC/API/ITCAPI.swift`、`Education/ITC/Views/ITCView.swift` | `loginAndFetchCourses` 改调 `SchoolAcademicAPI(serviceURL: casITCLoginURL).loginAndGetCookie(mfaCodeProvider:)`（auth-core 的 `CASLoginClient.performMFAIfNeeded` 统一 MFA）；ITCView 补 `MFACodeInputSheet` + `requestMFACode/resolveMFACode`（带 `loadRequestID` 守卫）；删掉自建 CAS 登录（原 `mfaState=` 空串路径）。构建通过；MFA 主流程由 auth-core `CASLoginFlowTests` 覆盖；ITC 真机 MFA 待 lead 验收。 |
| AC-7 (P1) | 已修 | `Education/ITC/API/ITCAPI.swift`、`Education/ITC/Models/ITCModels.swift`、`Education/ITC/Views/AssignmentsView.swift`、`AssignmentDetailView.swift` | 单测 3 项：`assignmentListLoginPageThrows`、`otherSessionExpiredResponses`、`loginPageDetectorDoesNotMatchNormalPages`。`ITCAPI.isLoginPage`（`name="execution"` / `login_slogin` / `统一身份认证`）在 `fetchCourseList`、`fetchAssignments`（含切课响应）、`fetchAssignmentDetail` 命中即抛 `ITCError.sessionExpired`（「登录已失效，请返回课程列表刷新后重试。」）；错误态 + 重试不再显示「暂无作业」。 |
| AC-8 (P1) | 已修 | `Education/ITC/Views/AssignmentDetailView.swift` | 代码点：`load(force: Bool = false)`；工具栏刷新按钮与新增 `.refreshable` 传 `force: true`；`.task { await load() }` 仅在 `questionList == nil` 时真正请求；force 刷新时保留内容 + 顶部 `isRefreshing` 小指示，失败显示内联错误。构建通过。 |
| AC-9 (P1) | 已修 | `Education/ITC/Service/AssignmentDetailLoader.swift`（新）、`Education/ITC/Views/AssignmentsView.swift` | 单测 2 项：`detailLoaderLimitsConcurrency`（12 条、`maxConcurrent: 4`：peak ≤4 且 >1、失败 1 条进 `errors`，其余进 `details`）、`detailLoaderEmptyReturnsImmediately`。`detailCache` 按 assignID 缓存（刷新只补缺失）；`detailErrors` + 行内「详情加载失败 / 重试」；`activeLoadID` 防重入；isLoadingDetails 覆盖详情阶段。 |
| AC-10 (P1) | 已修 | `Education/ITC/API/ITCAPI.swift`、`Education/ITC/Models/ITCModels.swift` | 单测 4 项：`switchFailureStopsBeforeAssignmentList`、`assignmentCourseMismatchThrows`、`assignmentListParsesMatchingCourse`。删除 `try?`：切课响应非 2xx / 登录页即抛（不再继续取作业）；解析出的作业 `courseID` 与请求不一致抛 `ITCError.courseMismatch`；正常匹配 path 照常解析。 |
| AC-11 (P1) | 已修（协作 auth-core） | `Education/Course/Service/CourseCASQuery.swift`（新）、`Education/Course/API/CourseAPI.swift`、`Education/Course/Models/CourseModels.swift`、`AllCourseView.swift`、`CourseDetailView.swift`、`TeachingEvaluationView.swift` | 接入 auth-core 的 `SchoolAcademicAPI` 30 分钟 Cookie 缓存（`CASCookieCache`，namespace `academic.byjxyt`，single-flight）：搜索/详情命中缓存不再完整重登。我的配合：两处视图统一走 `CourseCASQuery.run`；`CourseAPI.isLoginPage` 识别 200 登录页 → `AllCourseQueryError.sessionExpired` → `SchoolAcademicAPI.clearCachedCookie(username:serviceURL:)` + `loginAndGetCookie(forceRefresh: true)` 重试一次。评教 `sessionUnavailable` 时也清 `academic.jwgl` 缓存。单测 `detectsLoginPage`；缓存行为由 auth-core `AuthCoreSessionCacheTests` 覆盖。 |
| AC-12 (P1) | 已修 | `Education/ITC/Views/ITCView.swift`、`Education/ITC/Views/AssignmentsView.swift`、`Education/ITC/Views/AssignmentDetailView.swift` | 代码点：拆 `isLoading`（仅首次/无内容）与 `isRefreshing`（保留旧内容 + 顶部小 ProgressView）；刷新失败只在旧列表上方显示 orange 错误 banner + 「重试」，整屏错误只在无内容时出现；`AssignmentsView.load()` 用 `activeLoadID` 防重入。构建通过。 |
| AC-13 (P1) | 已修 | `Education/ITC/Views/ITCView.swift`、`Education/ITC/Views/AssignmentsView.swift`、`Education/ITC/Views/AssignmentDetailView.swift`、`Education/ITC/API/ITCAPI.swift` | 单测 `resetSessionClearsCookies`。ITCView `.task(id: user.account.school_id)`：账号变化先 `reset(for:)`（清 courses/error/search、`ITCAPI.shared.resetSession()`、resolve 挂起 MFA）再重载；`.onChange(of: encryptedPasswordSchool)` 同步 reset+reload（账号已切换时交给 task，避免双发）；`account != user.account.school_id` 时显示「正在切换账号…」。子页 `onChange(of: school_id)` → `dismiss()` 回课程列表。 |

## 关键实现说明

### AC-1 · 跨学期添加（P0）
- `CourseScheduleAdder.targetSemester(for:)`：用查询结果的 `xnm/xqm` 拼 `legacyTerm` 走 `CurriculumSemester(legacyTerm:)`；兼容 CAS 的 `3/12` 与狮山有你的 `1/2`。拿不到合法学期时按钮给出「无法确定这门课程所属的学期」。
- `CourseDetailView`：`addToSchedule` 用目标学期（不是 `currentSemester`）查重与写入；`Course.term` 用 `target.storageString`；每个 `ClassGroupCard` 的「添加到课表」按钮下明示「写入 <2024-2025 第二学期>」。
- 目标学期 ≠ 当前学期时弹 `confirmationDialog`：「该教学班属于「<目标学期>」，将写入该学期课表（当前课表学期是「<当前学期>」）」；按钮：`添加到<目标学期>` / `添加并切换到该学期`（仅当目标在 `availableSemesters` 内）/ 取消。选「添加并切换」先保存成功后 `curriculumStore.setCurrentSemester(target)`，成功提示里说明已切换。
- 写入 `CourseScheduleAdder.add`：目标学期在 `availableSemesters` 内 → `saveCourseGroup(parsed, replacing: nil, from: semester, to: semester)`（重复校验/写入回滚/提醒同步）；查询范围可能超出学制可选学期（AllCourseView 可查当前学年前 3 年），这类学期不在选择器里，回退 `saveCourses(existing + courses, for: semester)` 仍写入课程所属学期（不切换当前学期、不做提醒同步）。README/验收中已注明此取舍。
- 取舍：未做「同学期时段冲突提示」（AC-P2-7），也不在添加前强制确认（仅跨学期时确认）；这些不在 P0/P1 范围。

### AC-2 · 保存失败不再假成功
- `performAdd` 捕获 `CourseScheduleAdder.add` 抛出的错误 → `UINotificationFeedbackGenerator().notificationOccurred(.error)` + 「添加到课表失败：<原因>」 Alert，不再 success 震动/「已添加」。成功路径只在写入成功后提示并带目标学期名。
- 旧路径直接 `curriculumStore.saveCourses(...)` 且忽略 Bool；现在经 `saveCourseGroup`（失败抛 `CourseEditError.saveFailed`）或 `saveCourses` 返回 false 时抛 `saveFailed`，统一在 `performAdd` 里处理。

### AC-6 · ITC 登录迁到共享 CAS / MFA
- 删除 ITC 自建 CAS GET→execution→POST 登录（原实现固定 `mfaState=` 空串、无 MFA detect/短信校验）与 `finishWithTicketLocation`；改为 `SchoolAcademicAPI(serviceURL: SchoolDirectAPI.casITCLoginURL).loginAndGetCookie(username:rsaPassword:mfaCodeProvider:)`（auth-core 的 `CASLoginClient` 内 `performMFAIfNeeded`）。
- 返回的 Cookie 请求头用 `ITCAPI.parseCookieHeader` 还原成 `cookieJar`（要求 `educg_session` 存在，否则 `cookieNotFound`），后续课表/作业请求不变。
- ITCView 增加 MFA 弹窗状态（`showMFASheet/mfaMaskedPhone/mfaCode/mfaContinuation/mfaSendCodeAction`）与 `MFACodeInputSheet`；与评教一样带 `requestID` 守卫；`reset(for:)` 会 `resolveMFACode(nil)` 防止挂起。
- 前置校验：`requiresPasswordReentry` → `Account.passwordReentryGuidance`；空学号 → 绑定提示（顺带覆盖 AC-P2-4 的误导文案）。

### AC-7 / AC-10 · 会话失效与切课错误
- `ITCAPI.isLoginPage` 只看响应前 4096 字符的小写文本（同评教判据）；`fetchCourseList`、`fetchAssignments` 的切课响应/作业列表响应、`fetchAssignmentDetail` 命中即 `throw ITCError.sessionExpired`。
- `fetchAssignments`：切课 GET 不再 `try?`；非 2xx → `networkError("切换课程失败，请稍后重试。")`，不继续请求作业列表；解析完 current+history 后，任一 `assignment.courseID != courseID` → `ITCError.courseMismatch`。新增 `sessionExpired` / `courseMismatch` 两个 `ITCError` case 与文案。

### AC-8 / AC-9 / AC-12 · 作业详情刷新、限并发与刷新保留旧列表
- `AssignmentDetailView.load(force:)`：`.task { await load() }` 在 `questionList != nil` 时直接返回（不重复拉，也不卡 loading）；工具栏刷新 → `load(force: true)`；新增 `.refreshable { await load(force: true) }`。force 刷新时 `isRefreshing` 顶部小指示、保留旧内容，失败在列表内显示错误 Section。
- `AssignmentDetailLoader.load(assignments:maxConcurrent:fetch:)` 固定窗口 worker（默认 4，可注入 fetch 便于单测）；每条失败独立 `errors[assignID]`，其它成功项照常返回。
- `AssignmentsView`：详情缓存 `detailCache[assignID]`（刷新列表后只补 `cache==nil && errors==nil` 的条目）；失败行显示「详情加载失败 + 重试」；`retryDetail` 单条重拉；`activeLoadID` 在同一轮（含详情阶段）内防重入；`isLoading`（无内容）与 `isRefreshing`（有内容）拆开；失败时旧列表上方显示 banner（「刷新失败，显示的是上次加载的作业。」+ 重试）而非替换内容。
- `ITCView` 同样拆 `isLoading` / `isRefreshing`，刷新失败保留旧 `courses` 并显示 banner + 重试；`.refreshable` 与工具栏按钮共享 `loadCourses()`（`isLoading || isRefreshing` 防重入）。

### AC-11 · CAS 会话缓存配合
- auth-core 已让 `SchoolAcademicAPI.loginAndGetCookie` 走 30 分钟 TTL 的 `CASCookieCache`（namespace=`academic.byjxyt`，同账号 single-flight），命中直接返回 cookie（0 请求）。
- 我的调用方：`CourseCASQuery.run(api:username:password:mfaCodeProvider:perform:)` 统一「取 cookie → 业务请求 → 若 `AllCourseQueryError.sessionExpired` 则 `SchoolAcademicAPI.clearCachedCookie(username:serviceURL:)` + `forceRefresh: true` 重登 → 重试一次」。`CourseAPI.fetchAllCourses/fetchCourseClasses` 在 decode 前用 `isLoginPage(data)` 识别 200 登录页并抛 `sessionExpired`。AllCourseView/CourseDetailView 的 CAS 分支均改走它；`CourseCASQuery.validate(account:)` 统一空账号/空密码引导。
- 评教：`sessionUnavailable` 时除 `api = nil` 外，清 `academic.jwgl` 缓存（否则 30 分钟内会继续拿到失效 Cookie）。

### AC-13 · 账号切换重置
- `ITCAPI.resetSession()` 清空 `cookieJar`；ITCView 的 `reset(for:)` 必调它，同时清 `courses/errorMessage/searchText`、`loadRequestID` 换新、resolve 挂起 MFA；`.task(id: user.account.school_id)` 负责在账号变化时 reset + 重载。
- `.onChange(of: user.account.encryptedPasswordSchool)`：若账号已变则交给 task（避免同一轮切换双发），否则 reset + reload。
- `AssignmentsView` / `AssignmentDetailView` 增加 `@EnvironmentObject user`，`onChange(of: user.account.school_id)` → `dismiss()`，避免旧账号的作业/详情继续显示；回到 ITCView 后按新账号重载。

## 构建与测试

```text
# App 构建（最终）
xcodebuild build -project shishanyouni.xcodeproj -scheme shishanyouni \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/dd-edu-other-fix \
  CODE_SIGNING_ALLOWED=NO  →  **BUILD SUCCEEDED**

# 测试编译
xcodebuild build-for-testing ... -derivedDataPath /tmp/dd-edu-other-fix CODE_SIGNING_ALLOWED=NO
  →  **TEST BUILD SUCCEEDED**

# 自建独占模拟器（未用共享 booted；用后 shutdown + delete）上只跑我的两个 suite
xcodebuild test-without-building ... -destination 'platform=iOS Simulator,id=<edu-other-fix-test>' \
  -only-testing:shishanyouniTests/EducationOtherCourseTests \
  -only-testing:shishanyouniTests/EducationOtherITCTests
  →  **18 tests in 2 suites passed**
```

新增测试文件：
- `shishanyouniTests/EducationOtherCourseTests.swift`（8 项）：HTTPForm 编码 ×2、登录页识别、目标学期解析、跨学期写入、重复判断只在目标学期、超出学制可选范围回退、存储失败抛错。
- `shishanyouniTests/EducationOtherITCTests.swift`（10 项）：AC-7 登录页识别/抛错 ×3、cookie 头解析、AC-10 切课失败/课程不一致/正常解析 ×3、AC-9 限并发+失败保留+空列表 ×2、AC-13 resetSession。
（URLProtocol 脱敏 mock，完全离线，不发真实网络请求。）

## 附带改动（app-account AC-6 适配，经 lead / app-account-fix 指派）
- `TeachingEvaluationView`：空密码不再一律说「请先在账号页面绑定统一身份认证账号」；`user.account.requiresPasswordReentry` 时抛新增 `TeachingEvaluationViewError.passwordReentryRequired`（文案 = `Account.passwordReentryGuidance`）。
- `ITCView.loadCourses`：`requiresPasswordReentry` → 直接 `Account.passwordReentryGuidance`，不再把空密码送去 CAS 得「检查账号密码」。
- `AllCourseView` / `CourseDetailView` 的 CAS 分支：`CourseCASQuery.validate(account:)` 对空学号/空密码/需重新输入密码给出明确文案。
- `AcademicLogin.swift` 不在我的 ownership，由 academic-fix 负责（已确认）。

## 风险与待 lead 验收

1. **ITC 登录换用 SchoolAcademicAPI 后的票据/redirect 行为未真机验证**：`SchoolAcademicAPI(serviceURL: casITCLoginURL)` 默认 `followServiceRedirects: false`（与原 ITC 自建实现一致：ticket GET 后收 `educg_session`）。若真实 ITC 票据响应不是直接 Set-Cookie，而是 302 到业务页，则可能 `cookieNotFound`/`AcademicLoginFailed`；届时把 `SchoolAcademicAPI(serviceURL:...)` 的 `followServiceRedirects` 改 true 并让 auth-core 调 `isAcademicLoginPage` 判据。**真机 ITC 登录 + MFA 是首要验收入口。**
2. **登录页识别是启发式**（`name="execution"` / `login_slogin` / `统一身份认证`，前 4096 字符）：若学校返回别的 HTML（或 JSON 错误），可能不会被识别为 sessionExpired，仍可能退化成空结果；需真实响应确认。同样 `CourseAPI.isLoginPage` 也是启发式。
3. **AC-11 缓存失效**：cookie 在 30 分钟 TTL 内若提前失效，只有响应被识别为登录页时才 `clearCachedCookie` + 强制重登；否则需等 TTL 或用户重试。
4. **AC-1 超过学制范围的查询学期**：fallback `saveCourses` 不做提醒同步/`availableSemesters` 校验（该学期不在可选范围，`setCurrentSemester` 也会失败）；UI 的确认框在此时不显示「添加并切换到该学期」按钮。
5. 未在共享 booted 模拟器跑完整 `xcodebuild test`（按 lead 要求）；我只在自建独占模拟器跑了新增两个 suite，其余既有测试未重跑。
6. UI 层（错误态/提示条/确认框/手势刷新）只用构建 + 代码点验证，无 UI 测试。

## 依赖 / 协作
- AC-6/AC-11 依赖 auth-core（task-11）：`SchoolAcademicAPI` Cookie 缓存（`CASCookieCache`，namespace `academic.byjxyt` / `academic.jwgl`）、`clearCachedCookie`、`forceRefresh`、`CASLoginClient.performMFAIfNeeded`。已与 auth-core 对齐接口并按此实现；auth-core 的文件我未改动。
- 未改 `docs/audit/**`、`docs/代码审计报告.md`、`CurriculumStore.swift` 等其它 ownership 文件；对 `Account` 只读使用新 API（`requiresPasswordReentry` / `passwordReentryGuidance`），未改其文件。

## 附：改动文件清单（本 ownership）
- 改：`Education/Course/API/CourseAPI.swift`、`Education/Course/Components/ClassGroupCard.swift`、`Education/Course/Models/CourseModels.swift`、`Education/Course/Views/AllCourseView.swift`、`Education/Course/Views/CourseDetailView.swift`
- 改：`Education/ITC/API/ITCAPI.swift`、`Education/ITC/Models/ITCModels.swift`、`Education/ITC/Views/ITCView.swift`、`Education/ITC/Views/AssignmentsView.swift`、`Education/ITC/Views/AssignmentDetailView.swift`
- 改：`Education/TeachingEvaluation/Views/TeachingEvaluationView.swift`
- 新：`Education/Course/Service/CourseScheduleAdder.swift`、`Education/Course/Service/CourseCASQuery.swift`、`Education/ITC/Service/AssignmentDetailLoader.swift`
- 新：`shishanyouniTests/EducationOtherCourseTests.swift`、`shishanyouniTests/EducationOtherITCTests.swift`
