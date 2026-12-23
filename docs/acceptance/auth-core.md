# 认证共享修复验收（auth-core · task-11）

> 范围：`docs/audit/core-quality.md` 的 **CQ-5 / CQ-6**，`docs/audit/app-account.md` 的 **AC-14**，以及共享会话缓存对 **AC-11 / AC-5 / LF-15 / AC-7** 的支撑（对应修复由 edu-other-fix / health-fix / life-fix / choose-course-fix 各自完成）。
> 基线：`00f70b7`；共享工作区，未做 `git checkout` / `stash` / `commit`；未改 `docs/audit/**`、`docs/代码审计报告.md`。
> ownership：`shishanyouni/User/Account/SchoolDirect/**`（含新建 Service 文件）；`Health/API/GymCloudAPI.swift` 与 `Life/Electricity/API/ElectricityAPI.swift` 只改登录 / MFA / Cookie 缓存段。未改任何 View。

## 状态总表

| ID | 状态 | 改动文件 | 验证方式 |
|---|---|---|---|
| CQ-5 | **已修** | `SchoolDirect/API/SchoolAcademicAPI.swift`、`SchoolDirect/Service/CASCookieCache.swift`、`SchoolDirect/Service/CASLoginClient.swift`、`SchoolDirect/Service/CASLoginFlight.swift`、`shishanyouniTests/AuthCoreSessionCacheTests.swift`、`shishanyouniTests/CASLoginFlowTests.swift` | 单测（缓存命中 0 请求、TTL 过期清空重登、手动失效、forceRefresh、失败清缓存、single-flight）+ `xcodebuild build` + `build-for-testing` + 代码点 |
| CQ-6 | **已修（API 层）**；View 层 MFA sheet 胶水不在 ownership（见遗留 1） | `SchoolDirect/Service/CASLoginClient.swift`（新增）、`SchoolDirect/Service/CASLoginFlight.swift`（新增）、4 个 API 文件 | 代码点：全仓 `performMFAIfNeeded` 仅 1 处；4 个 API 的 execution 解析 / 登录表单 / MFA / Cookie 提取统一成 1 份；单测（教务 7 条既有 CAS 测试 + 新增 9 条） |
| AC-14（app-account） | **已修** | `SchoolAcademicAPI.swift`、`SchoolIdentityAPI.swift`、`CASLoginClient.swift` | 单测：`CASLoginFlowTests` 7/7 通过（含短信 MFA / 缺 state / 200 登录页）；`AuthCoreSessionCacheTests` 9/9 通过 |
| AC-11（education-other） | **已修（缓存支撑）** | `SchoolAcademicAPI.swift` 等 + edu-other-fix 的 `Education/Course/Service/CourseCASQuery.swift` | 代码点：AllCourseView / CourseDetailView 经 `CourseCASQuery` 调 `loginAndGetCookie`，30 分钟 TTL 内命中缓存 0 请求；业务判 `sessionExpired` → `clearCachedCookie` → `forceRefresh: true` 重登重试 |
| AC-5（health-ai-widgets） | **已修（缓存支撑）** | `Health/API/GymCloudAPI.swift`（登录/MFA/Cookie 段）+ health-fix 的 View 改动 | 单测：gym 二次登录 0 请求、共享 MFA 短信流程通过；代码点：`loginAndGetRunCookie` 30 分钟 TTL 复用 `PHPSESSID + userKey` |
| LF-15（life） | **已修（缓存 + single-flight 支撑）** | `Life/Electricity/API/ElectricityAPI.swift`（登录/MFA/Cookie 段）+ life-fix 的 `ElectricityViewModel` 接线 | 单测：电费二次登录 0 请求、过期后重登；life-fix 的 `ElectricityViewModel` 已接 `ElectricityAPI.clearCachedToken(username:)` |
| AC-7（choose-course） | **已修（缓存支撑）** | `SchoolAcademicAPI.swift` 的 `academic.byjxyt` 缓存 + choose-course-fix 的 `catalogCookie` 重用 | 代码点：选课与全校课程检索共用同一 byjxyt namespace 的 30 分钟缓存；choose-course-fix 的 `catalogCookie` 复用逻辑 + `loginTask` 单飞 |

---

## 1. 修复内容

### 1.1 新增共享 CAS 登录层：`CASLoginClient`（CQ-6 / AC-14）

新文件 `shishanyouni/User/Account/SchoolDirect/Service/CASLoginClient.swift`（535 行）是 4 个 API 共用的唯一 CAS 登录实现：

- **登录页 / execution**：`fetchLoginPage()`（:209）——GET service 登录页、提取 Cookie、已有 CAS 登录态时返回 `alreadyAuthenticated(location:)`、否则 `executionValue(from:)`（:239）解析 `name="execution"`。
- **登录表单**：`submitLogin(username:password:execution:mfaState:)`（:258）——拼 `username/password/captcha/currentMenu/failN/mfaState/execution/_eventId/geolocation/submit1/fpVisitorId` 表单，统一把响应归类为 `.redirect(statusCode:location:)` / `.rejected(data:)`（HTTP 200 登录页）/ `.unexpectedStatus(_)`。
- **短信 MFA**：`performMFAIfNeeded(...)`（:320）——唯一实现：detect → 校验 `state` / `need` / `mfaTypeSecurePhone` → initByType → `mfaCodeProvider` + `sendCodeAction` → verify。日志前缀由 `configuration.logTag` 区分（Schedule / Login / Gym / Electricity），不再复制 4 份。
- **Cookie 策略**：`CookiePolicy.byName`（身份校验 / 体测 / 电费）与 `.domainAndPath`（教务的 domain+path 过滤、`includeAllPaths` 根路径优先、过期/secure 判断）都保留；`extractCookies` / `cookieSnapshot` / `cookieHeader` 各 1 份（:89 / :120 / :167）。
- **教务 / ITC 票据兑换**：`finishLoginWithTicketLocation(_:)`（:466）——沿用教务原逻辑（最多 10 跳，`followServiceRedirects` 可配；检测登录页并抛 `AcademicLoginFailed`）。
- **超时**：共享 `URLSession` 统一 `timeoutIntervalForRequest = 30`（CQ-3 Follow-up A 建议；此前直连登录请求是默认 60s）。

四个服务只保留「URL / Cookie 策略 / 登录后的票据与解析」差异：

| API | service URL | Cookie 策略 | 登录后处理 | logTag / UA |
|---|---|---|---|---|
| `SchoolAcademicAPI` | `serviceURL` 可配（byjxyt 默认 / jwgl / 学工 / ITC） | `.domainAndPath` | `finishLoginWithTicketLocation`（可配 `followServiceRedirects`） | Schedule；chrome / compact |
| `SchoolIdentityAPI` | `casPortalLoginURL` | `.byName` | 不换票：302 → `.success`，200 → `.failure(message:)` | Login；chrome / chrome |
| `GymCloudAPI` | `casGymLoginURL` | `.byName` | 两跳票据：ticket → Location → 最终页 → `PHPSESSID + userKey` | Gym；compact / compact |
| `ElectricityAPI` | `casElectricityLoginURL` | `.byName` | 保留原 step 3–5 token 探测（Location / 响应头 / 响应体 / `/mobile` / Cookie JWT） | Electricity；compact / chrome + Accept 头 |

去重结果（`git show HEAD:<file> | wc -l` vs 现文件）：

| 文件 | 基线 | 现在 |
|---|---:|---:|
| `SchoolAcademicAPI.swift` | 428 | 147 |
| `SchoolIdentityAPI.swift` | 284 | 63 |
| `GymCloudAPI.swift`（含未动业务解析） | 424 | 305 |
| `ElectricityAPI.swift`（含未动业务解析） | 621 | 541 |
| 共享 `CASLoginClient.swift` + `CASLoginFlight.swift` | — | 535 + 32 |

`performMFAIfNeeded` 定义全仓 4 → 1；`extractCookies` 定义 4 → 1（Electricity 仅留转发私有包装）；execution 解析 / 登录表单 / MFA 三处 API 级复制全部收敛到 `CASLoginClient`。

### 1.2 教务会话缓存（CQ-5 / AC-11 / AC-7）

`SchoolAcademicAPI.loginAndGetCookie(username:rsaPassword:mfaCodeProvider:forceRefresh:)`（`SchoolAcademicAPI.swift:58`）：

1. 先查 `CASCookieCache.load(namespace:username:)`；有效条目直接拼回 Cookie 请求头返回（**0 请求**）。
2. 未命中（或 TTL 过期，`loadEntry` 已自动删除过期条目）→ `clearCachedCookie` → 清 `loginClient` Cookie → 完整 CAS 登录 → 成功后 `CASCookieCache.save`（只存返回给业务系统的 Cookie，不含 CAS 域 Cookie）。
3. TTL = `CASCookieCache.defaultTTL = 30 * 60`（`CASCookieCache.swift:36`）。
4. namespace 按 service URL 隔离：`academic.byjxyt` / `academic.jwgl` / `academic.studentAffairs` / `academic.itc`（`cacheNamespace(forServiceURL:)`，:31），再加 username 维度，切学号不会串 Cookie。
5. 失效入口：`SchoolAcademicAPI.clearCachedCookie(username:serviceURL:)`（:44）/ 实例 `invalidateCachedCookie(username:)`（:49）/ 登录时 `forceRefresh: true`（默认 false，签名向后兼容，9 个既有调用点零改动）。
6. 同一（namespace, username）并发调用由 `CASLoginFlight`（actor，`CASLoginFlight.swift`）合并为一次登录；flight 内二次查缓存，避免「刚登录完又重登」。

`CASCookieCache`（`Service/CASCookieCache.swift`）扩展（原有 `load/save/clear` 保留）：`Entry` 增加可选 `token`（给电费），`loadEntry` / `saveEntry` 供 token 场景；`clearAll()` 供退出登录 / 测试清理；过期读取即删除。

### 1.3 体测 / 环湖跑会话缓存（AC-5 支撑）

`GymCloudAPI.loginAndGetRunCookie(...)`（`GymCloudAPI.swift:85`）内部接同一套 30 分钟缓存（namespace `gym`）：
- 命中：校验 `PHPSESSID` + `userKey` 都存在后直接返回 `PHPSESSID=...; userKey=...`（**0 请求**）；`onAppear` 再次调用不再完整重登 / 不再弹 MFA。
- 未命中：清缓存 → `CASLoginClient` 登录 → 原两跳票据 → 成功后保存 name→value Cookie 快照。
- `GymCloudAPI.clearCachedRunCookie(username:)`（:26）供业务 401/未登录时失效；`GymCloudAPI(sessionConfiguration:)` 新 init 便于测试（默认 init 仍可用）。

### 1.4 电费会话缓存（LF-15 支撑）

`ElectricityAPI.loginAndGetToken(...)`（`ElectricityAPI.swift:232`）接同一套 30 分钟缓存（namespace `electricity`）：
- 命中：`CASCookieCache.loadEntry` 的 `token` 直接返回（**0 请求**），token 为空（cookie-only 会话）也算命中。
- 未命中：清缓存 → 共享 CAS 登录（step 1-2）→ 原 step 3-5 token 探测（搬到 `finishElectricityLogin(location3:)`，:324）→ 成功后 `CASCookieCache.save(cookies:token:...)`。
- `ElectricityAPI.clearCachedToken(username:)`（:46）已被 life-fix 的 `ElectricityViewModel` 在 401/403 时调用；`ElectricityAPI(sessionConfiguration:)` 便于测试。
- 既有业务解析 / fetch 方法（`fetchBuildingList` / `fetchFloorList` / `fetchRoomList` / `fetchElectricityAccount`）未改，仅通过 `private var session { loginClient.session }` 复用登录的 session。

### 1.5 测试隔离

`CASCookieCache` 是进程级 UserDefaults；`CASLoginFlowTests` 增加 `init()` 只清 `cas-test-user` 的 4 个 academic namespace（不干扰其它 suite 的其它学号）。新增 `AuthCoreSessionCacheTests`（9 条）自带 `AuthCoreURLProtocol` mock，全部不访问学校服务器。

## 2. 验证

### 构建（xcodebuild，独立 derivedData /tmp/dd-auth-core）

```sh
xcodebuild build -project shishanyouni.xcodeproj -scheme shishanyouni \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/dd-auth-core CODE_SIGNING_ALLOWED=NO
# → ** BUILD SUCCEEDED **

xcodebuild build-for-testing -project shishanyouni.xcodeproj -scheme shishanyouni \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/dd-auth-core CODE_SIGNING_ALLOWED=NO
# → ** TEST BUILD SUCCEEDED **
```

（期间被其它模块的临时半成品挡过 3 次：`ImageCropperView.swift` 的 `+` 残留、`ChooseCourseModel.swift` 写盘截断、`LifeElectricityBGTaskTests.swift` 的 Task 类型推断；已分别告知 owner，修好后最终 build 通过。）

### 单测（自建独立模拟器 `auth-core-test`，iPhone 17 / iOS 27.0，未用共享 booted 模拟器）

```sh
xcodebuild test-without-building -project shishanyouni.xcodeproj -scheme shishanyouni \
  -destination 'platform=iOS Simulator,id=<auth-core-test UDID>' \
  -derivedDataPath /tmp/dd-auth-core CODE_SIGNING_ALLOWED=NO \
  -only-testing:shishanyouniTests/AuthCoreSessionCacheTests \
  -only-testing:shishanyouniTests/CASLoginFlowTests
# → Test run with 16 tests in 2 suites passed; ** TEST EXECUTE SUCCEEDED **
```

新增 `shishanyouniTests/AuthCoreSessionCacheTests.swift`（9 条，`@Suite(.serialized)`，URLProtocol mock）：

1. 教务登录成功写入 30 分钟缓存，TTL 内再次登录零请求复用（新实例也命中；forceRefresh 清缓存重登）
2. 缓存过期后被清除，下一次登录重新走 CAS 并重新写缓存
3. 手动失效与登录失败都会清掉旧缓存，不再返回已失效 Cookie
4. 体测 / 环湖跑登录缓存：TTL 内复用 PHPSESSID + userKey，零请求
5. 电费登录缓存：TTL 内复用 token，过期后重新 CAS 登录
6. 同一账号并发登录只发起一次 CAS 登录（single-flight，4 请求而非 8）
7. 体测登录也走共享 MFA：需要短信时 detect → init → send → valid → 提交 → 换票
8. `CASCookieCache` 默认 TTL 为 30 分钟，过期读取即删除
9. 共享登录解析：execution 与 Cookie 快照解析保持既有格式

既有 `CASLoginFlowTests` 7 条（身份认证免短信 / 教务免短信 / 短信 MFA / 缺 state / 200 登录页错误 / 教务导入等）在加缓存后全部仍通过（16 tests / 2 suites passed）。

### 代码点（可复核）

- `grep -rn 'func performMFAIfNeeded' shishanyouni` → 仅 `CASLoginClient.swift:320`。
- `grep -rn 'CASCookieCache' shishanyouni --include='*.swift'` → SchoolAcademicAPI（:46/51/67/92/104/140）、GymCloudAPI（:28/33/38/94/118/153）、ElectricityAPI（:48/53/58/241/270/314）。
- `loginAndGetCookie(` 调用点 9 处，均未改仍编译通过。

## 3. 取舍 / 风险 / 遗留

1. **View 层 MFA sheet 胶水未去重（CQ-6 的 View 部分）**：9 个 View 里 `requestMFACode` / `resolveMFACode` 的 continuation 胶水约 200 行不在本 ownership，本轮未动（任务范围即 4 个 API 的登录/MFA 分享）。如需继续收敛，可另开 `@Observable MFACodePresenter` + modifier 的独立任务。
2. **缓存命中不做网络验证（0 请求）**：若学校端会话寿命短于 30 分钟 TTL，会拿到已失效 Cookie。兜底是业务层识别 401 / 登录页后 `SchoolAcademicAPI.clearCachedCookie(...)` → 重新 `loginAndGetCookie`（或 `forceRefresh: true`）。edu-other-fix 的 `CourseCASQuery` 已按此接好（`sessionExpired` → clear → forceRefresh 重试）；`TeachingEvaluationView` 也已在 `sessionUnavailable` 时 clear；life-fix 的 `ElectricityViewModel` 已接 `ElectricityAPI.clearCachedToken`。**health-fix 的 Gym 侧与 choose-course 未接 401/失效清缓存**（如有需要可后续补 `clearCachedRunCookie` / `clearCachedCookie` 调用）。
3. **缓存介质**：沿用既有 `CASCookieCache` 的 UserDefaults JSON 存储（未加密，键含学号）；值只在 30 分钟 TTL 内有效。若后续要上 Keychain 可单独调整 `CASCookieCache` 的存储实现（不影响调用方）。
4. **退出登录 / 改密码不自动清缓存**（Account 不在 ownership）：`CASCookieCache.clearAll()` 已提供，建议由 app-account-fix 在退出登录处调用；且 cache key 含 username，切账号不会串用。
5. **single-flight 语义**：等待方共用首个调用方的 `mfaCodeProvider`（同一账号同一服务）；调用方 Task 取消不会取消已启动的共享登录任务（登录成功后写缓存，后续调用直接命中）。这是为消除「并发两次登录弹两次 MFA」的有意取舍。
6. **ITC 登录**：`ITCAPI.swift` 不在 ownership，由 edu-other-fix 自己迁到 `SchoolAcademicAPI(serviceURL: SchoolDirectAPI.casITCLoginURL)`（带 MFA + `academic.itc` 缓存）。我未改 ITC 文件。
7. **超时**：共享 `CASLoginClient` 的 `URLSession` 设了 `timeoutIntervalForRequest = 30`（CQ-3 Follow-up A 的一部分）。原 `SchoolAcademicAPI` 日志里会打印 HTML 前 200 字（可能含 execution），共享实现已删除该片段打印。
8. **`forceRefresh` 是新增的尾部默认参数**；`loginAndGetCookie` / `loginAndGetRunCookie` / `loginAndGetToken` 原调用形式保持不变。

## 4. 改动文件清单（auth-core）

- 新增 `shishanyouni/User/Account/SchoolDirect/Service/CASLoginClient.swift`
- 新增 `shishanyouni/User/Account/SchoolDirect/Service/CASLoginFlight.swift`
- 改 `shishanyouni/User/Account/SchoolDirect/Service/CASCookieCache.swift`
- 改 `shishanyouni/User/Account/SchoolDirect/API/SchoolAcademicAPI.swift`
- 改 `shishanyouni/User/Account/SchoolDirect/API/SchoolIdentityAPI.swift`
- 改 `shishanyouni/Health/API/GymCloudAPI.swift`（仅登录 / MFA / Cookie 缓存段）
- 改 `shishanyouni/Life/Electricity/API/ElectricityAPI.swift`（仅登录 / MFA / Cookie 缓存段）
- 改 `shishanyouniTests/CASLoginFlowTests.swift`（加 suite init 清缓存隔离）
- 新增 `shishanyouniTests/AuthCoreSessionCacheTests.swift`
- 新增 `docs/acceptance/auth-core.md`（本文件）
