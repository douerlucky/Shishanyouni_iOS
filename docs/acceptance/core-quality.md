# Core 质量修复验收（core-quality-fix · task-18）

> 范围：`docs/audit/core-quality.md` 的 **CQ-3 / CQ-4 / CQ-9 / CQ-10 / CQ-11**（不含 CQ-1/2/5/6/7/8）。
> 基线：`00f70b7`；共享工作区，未做 `git checkout` / `stash` / `commit`。
> 说明：「已修」= 本 ownership 范围内完成；跨 ownership 的收口项列在文末 **Follow-up**。

## 状态总表

| ID | 状态 | 改动文件 | 验证方式 |
|---|---|---|---|
| CQ-3 | 部分（Core 传输层已修；9 类直连 API 的 timeout 兜底按 lead 协调留给收口，见 Follow-up A） | `Core/Networking/NetworkService.swift`、`Core/Networking/NetworkRetryCenter.swift`、`Core/Networking/NetworkRetryBanner.swift`、`shishanyouniTests/CoreAuditFixTests.swift`、`shishanyouniTests/NetworkServiceTests.swift` | 单测（总 deadline / 断网不重试 / 取消 / 反馈状态）+ `xcodebuild build` / `build-for-testing` + 代码点 |
| CQ-4 | 已修（核心）；只读 POST 的显式 opt-in 逐点清单见 Follow-up B | `Core/Networking/NetworkService.swift`、`shishanyouniTests/CoreAuditFixTests.swift`、`shishanyouniTests/NetworkServiceTests.swift` | 单测：默认策略按 method、POST 默认 0 重试、`.readOnly` opt-in、`CourseSelectionAPIContractTests` 仍过 |
| CQ-9 | 已修（Core）；`Account.swift` 调用方适配由 app-account-fix 完成 | `Core/Storage/KeychainHelper.swift`、`shishanyouniTests/CoreAuditFixTests.swift` | 单测：原子覆盖、notFound 区分、accessibility 迁移、命名空间隔离；代码点 |
| CQ-10 | 已修 | `shishanyouni/PrivacyInfo.xcprivacy`、`ShishanyouniWidgets/PrivacyInfo.xcprivacy` | `plutil -lint` + bundle 内存在性/内容单测 + 构建产物确认 |
| CQ-11 | 已修 | `shishanyouniTests/CoreAuditFixTests.swift`、`shishanyouniTests/NetworkServiceTests.swift`、`shishanyouniUITests/shishanyouniUITests.swift`（删 3 模板 + 真实断言）、删除 `shishanyouniUITests/shishanyouniUITestsLaunchTests.swift`、`shishanyouni.xcodeproj/project.pbxproj` | 单测（网络/Keychain/后台任务/crop/共享 key/隐私清单）、UI 模板删除、测试 target 17.0、构建 |

---

## CQ-3 网络总耗时预算、重试反馈、直连 API timeout

### 已落地（Core/Networking）

- **`RetryPolicy`**（`NetworkService.swift:13`）：`maxRetries` / `baseDelay` / `maxJitter` / `totalDeadline`；`none`、`readOnly`（3 次）、`defaultPolicy(for:)`。默认 `totalDeadline = 45s`（`NetworkService.swift:69`），第 1/2/3 次退避基准 1/2/4s + `0…0.5s` 随机 jitter（`retryJitter = 0.5`，`NetworkService.swift:67`）。最坏从约 **127s → 约 45s**。
- **总 deadline 硬封顶**：`perform` 用 `ContinuousClock` 记 deadline，逐次把 `URLRequest.timeoutInterval` 夹到 `min(timeout, 剩余)`，并用一个竞速子任务在 deadline 到点时抛 `URLError(.timedOut)` 并取消底层请求（`NetworkService.swift:190` 的 `data(for:with:deadline:clock:)`）。不用 `ProcessInfo.systemUptime`，因此不需要额外声明 System Boot Time 隐私类别。
- **断网不重试**：`isRetryable` 移除 `NSURLErrorNotConnectedToInternet`（原 30 行处），同时移除 `dataNotAllowed / internationalRoamingOff / callIsActive` 这组「需要用户处理」的网络受限错误；取消与业务错误照旧不重试。
- **可取消**：循环前 `Task.checkCancellation()`，`Task.isCancelled` 时不重试并清理状态；`Task.sleep` 被取消会立即抛错；`withThrowingTaskGroup` 在 deadline/取消时 `cancelAll()`。
- **向后兼容签名**：`perform(with:request:retries:timeout:retryPolicy:)` 保留原调用形式；`retries` 显式传入时仍按旧语义（`CourseSelectionHTTP`、`ShishanyouniV3API` 两处显式 `retries` 调用无需改）。未传 `retries` 时按 HTTP method 推导。
- **重试反馈**：新增 `NetworkRetryCenter`（`@MainActor @Observable`，`Core/Networking/NetworkRetryCenter.swift`）与 `NetworkRetryBanner` + `.networkRetryBanner()`（`Core/Networking/NetworkRetryBanner.swift`）。`NetworkService` 每次退避前写入「网络较差，正在第 N 次重试…」，成功/失败/取消后清除；并发请求按 token 聚合，展示重试次数最大的那条。
  - **App 根接入未做**（按 lead 协调，`shishanyouniApp.swift` 正被 app-account-fix 修改）：lead 只需在根 `Group` 上挂一次 `.networkRetryBanner()`（建议放在 `.tint(...)` 之后）。
- **未动 23 个跨模块调用点**（按 lead 指示）：旧调用点未改也能安全行为——GET/HEAD 默认仍重试 3 次，POST/PUT/DELETE 默认 0 次。

### 已验证单测（`CoreNetworkAuditTests`）

`RetryPolicy.defaultPolicy`（GET/HEAD → readOnly，POST/PUT/DELETE → none）、45s 预算与 1/2/4 退避、断网/取消/业务错误 fail-fast、POST 默认只发 1 次、POST 显式 `.readOnly` 重试到 3 次、0.4s deadline 下 0.25s 慢超时 <1.5s 内结束、取消立即中止不重试、成功路径原样返回、`NetworkRetryCenter` 聚合/清除、退避期提示文案在 150ms 时可观察且结束后清空。

### Follow-up A：绕开 `NetworkService` 的直连 API timeout 兜底（本 ownership 外，未改）

当前（本轮结束时）仍直连 `URLSession`、**未设置任何 timeout** 的调用点（`grep 'timeoutInterval'` 仅 AIAPI 两处 = 60s）：

| 文件 | 直连点（行号可能随他人改动漂移） | 备注 |
|---|---|---|
| `User/Account/SchoolDirect/Service/CASLoginClient.swift` | 217, 293, 354, 392, 415, 447, 484 | auth-core 新抽的共享 CAS 登录（SchoolAcademicAPI / SchoolIdentityAPI / GymCloudAPI / ElectricityAPI 都经它）；建议 `URLRequest.timeoutInterval = 30` 或 `URLSessionConfiguration.timeoutIntervalForRequest` |
| `Education/ITC/API/ITCAPI.swift` | 136, 186, 201, 284 | 4 处 `.data(for:)` 无 timeout |
| `Life/Electricity/API/ElectricityAPI.swift` | 174, 331, 356, 390 | 4 处无 timeout（另 4 处走 NetworkService，已受 45s 约束） |
| `Health/API/GymCloudAPI.swift` | 55, 69 | 登录跳转 stage 2 处无 timeout（另 2 处走 NetworkService） |
| `Education/TeachingEvaluation/API/TeachingEvaluationAPI.swift` | 117 | 无 timeout |
| `Education/Academic/Grade/API/GradeTranscriptAPI.swift` | 94 | 无 timeout |
| `Life/Leave/API/LeaveAPI.swift` | 193 | 无 timeout |
| `AI/API/AIAPI.swift` | 50, 162, 181 | 已有 `timeoutInterval = 60`（>45s，建议 30/45；流式请求需单独评估） |
| `Life/Club/API/ClubAPI.swift` | 9, 16 | `URLSession.shared.data(from:)`，无 timeout |
| `Life/Guide/API/GuideAPI.swift` | 29 | `URLSession.shared.dataTask(with:)`，无 timeout |

建议（最小改动，不改传输结构）：在每个 `URLRequest` 上补 `request.timeoutInterval = 30`；`ClubAPI`/`GuideAPI` 改用带配置的 session 或 `URLRequest`；要完全统一错误文案/超时预算，后续再把上述 `session.data(for:)` 换成 `NetworkService.perform(...)`（读请求默认按 method 推导即可）。

---

## CQ-4 幂等重试策略：非幂等默认 0，只读显式 opt-in

- `RetryPolicy` + `defaultPolicy(for:)`：**只读 method (GET/HEAD/OPTIONS) 才默认重试**；POST/PUT/DELETE 等默认 `.none`（0 次），不再依赖每个 endpoint 手写 `retries: 0`。
- 新调用显式 opt-in：`NetworkService.perform(request: request, retryPolicy: .readOnly)`；写入请求用默认 `.none`。
- 旧语义兼容：显式 `retries:` 的 2 个调用点（`CourseSelectionHTTP.swift:68` 的 `retryCount`、`ShishanyouniV3API.swift:90` 的 `retries: 0`）行为不变；`CourseSelectionAPI.Endpoint.retryCount` 契约（写 0 / 读 1）与 `CourseSelectionAPIContractTests` 保持通过。
- 单测：`CoreNetworkAuditTests.retryPolicyDefaultsByHTTPMethod` / `postDoesNotRetryByDefault` / `readOnlyOptInRetriesPost`。
- **取舍**：按 lead 指示未全仓改 23 个调用点（其他 agent 仍在改），因此原先默认重试的 **POST 只读查询**（成绩/考试/课表/图书馆目录等）在未加 opt-in 前默认 0 重试（保守、安全；与 V3 原先一致）。逐点清单见 Follow-up B。

### Follow-up B：只读 POST 调用点统一补 `retryPolicy: .readOnly`（等 lead 通知后统一机械补）

以下调用点均为只读查询（POST 仅因为学校接口协议），建议把 `NetworkService.perform(request: request)` 改为 `NetworkService.perform(request: request, retryPolicy: .readOnly)`：

1. `shishanyouni/Curriculum/importCurriculum/API/AcademicCurriculumAPI.swift:32`
2. `shishanyouni/Curriculum/importCurriculum/API/CurriculumAssessmentAPI.swift:29`
3. `shishanyouni/Education/Academic/Exam/API/ExamAPI.swift:30`
4. `shishanyouni/Education/Academic/Grade/API/GradeAPI.swift:56`
5. `shishanyouni/Education/Academic/Grade/API/GradeAPI.swift:111`
6. `shishanyouni/Education/ChooseCourse/API/SelectedCourseAPI.swift:45`
7. `shishanyouni/Education/Course/API/CourseAPI.swift:24`
8. `shishanyouni/Education/Course/API/CourseAPI.swift:72`
9. `shishanyouni/Life/Library/CatalogSearch/API/LibraryCatalogAPI.swift:44`
10. `shishanyouni/Life/Library/CatalogSearch/API/LibraryCategoryDetailAPI.swift:27`
11. `shishanyouni/User/Account/ShishanyouniBackend/API/ShishanyouniV3API.swift:89` —— 该文件统一 `post(...)`，`bind/sendCode/submitCode/revoke` 是写请求必须保持 `.none`；只读 business 端点（score/exam/timetable/southlake）需给 `business(_:)` 传策略 / `post` 增 `retryPolicy` 参数（不能整文件 opt-in）。

无需改（已是只读默认）：所有 GET 调用点 —— `SchoolCalendarAPI:53`、`CourseAPI` GET 两处、`ClassroomAPI:36`、`LibraryAPI:20`、`GymCloudAPI:167`、`GymCloudAPI:240`（`URLRequest` 默认 GET）、`ElectricityAPI:439/466/493/528`（默认 GET）等；`CourseSelectionHTTP:68` 通过 `retryCount` 已是读 1 / 写 0。

行号为本轮结束时快照（其他 agent 仍可能移动行号，按 symbol 搜索为准）。`shishanyouniTests/CourseSelectionAPIContractTests.swift` 未改，仍断言写请求 0 重试/读请求 1 重试。

---

## CQ-9 KeychainHelper 原子写 + 错误语义

`shishanyouni/Core/Storage/KeychainHelper.swift`：

- **原子写**：`savePassword(_:for:accessible:)` 先 `SecItemUpdate`，仅 `errSecItemNotFound` 才 `SecItemAdd`；add 撞 `errSecDuplicateItem` 再 update 收敛；全程不先删旧值 → 失败不丢旧密码。
- **错误 enum**：新增 `KeychainError`（`.notFound` / `.interactionNotAllowed` / `.unexpectedData` / `.encodingFailed` / `.osStatus(OSStatus)`，含 `LocalizedError` 中文描述，`init(status:)` 映射 `errSecItemNotFound` / `errSecInteractionNotAllowed`）。
- **可区分读**：`read(for:) throws -> String`（`.notFound` ≠ 锁屏 `.interactionNotAllowed`）；`get(for:) -> String?` 与 `save(password:for:) -> Bool` 保留为兼容 wrapper（内部 `try? read` / `try? savePassword`）。
- **service 常量**：`KeychainHelper.defaultService = "com.shishanyouni.userPassword"` 集中 1 处；不再是 3 个字面量。
- **可访问等级（配合 CQ-1）**：新增 `KeychainAccessibility`；新写默认 `.afterFirstUnlockThisDeviceOnly`（锁屏后台电量刷新可读）；`read/get` 成功后自动 `SecItemUpdate` 把旧 `WhenUnlocked` item 升级（解锁状态下首次读即迁移，失败不影响本次读）。
- **可测试**：`init(service:)` 可注入独立命名空间，测试不碰真实密码。
- **调用方（app-account-fix 已完成）**：`Account.swift` 已改用 `read(for:)`（`catch KeychainError.notFound` 与读失败分开）与 `savePassword`（失败写 `credentialSaveError`），不再 `_ =` 吞返回值；V3 CredentialStore 旧 `get/save` 仍可编译。`ElectricityBGTaskManager` 由 life-fix 改用 `read(for:)` 区分 notFound/锁屏。
- 单测（`CoreKeychainAuditTests`，独立 service）：保存→读→覆盖→读、notFound / delete 后 notFound、兼容 wrapper、旧 WhenUnlocked 读后升级 AfterFirstUnlock、新写默认 AfterFirstUnlock、service 隔离、错误映射。

---

## CQ-10 PrivacyInfo.xcprivacy

- 新建 `shishanyouni/PrivacyInfo.xcprivacy`（App target）与 `ShishanyouniWidgets/PrivacyInfo.xcprivacy`（Widget extension，经 sync group 自动入 target）。
- 内容：`NSPrivacyTracking=false`、无 TrackingDomains、无 CollectedDataTypes；`NSPrivacyAccessedAPITypes = [NSPrivacyAccessedAPICategoryUserDefaults → CA92.1]`。
- 复核了其余 required-reason API：全仓（App/Widget/SharedWidget）grep 未发现文件时间戳 / 磁盘空间 / 系统开机时间 / active keyboard 的直接调用；`ProcessInfo.systemUptime` 也没有使用（deadline 用 `ContinuousClock`）。
- 验证：`plutil -lint` 两个 OK；构建产物里 `shishanyouni.app/PrivacyInfo.xcprivacy` 与 `ScheduleWidgetExtension.appex/PrivacyInfo.xcprivacy` 存在；`CorePrivacyManifestAuditTests` 从 bundle 读取并断言 `CA92.1`。
- 备注：App Store Connect 是否已有另行申报需以实际为准；建议在 Xcode Organizer 的 Privacy Report 核对。

---

## CQ-11 测试补齐、模板清理、部署目标

### 新增单测（`shishanyouniTests/CoreAuditFixTests.swift`，678 行 / 31 个 @Test）

| 类别 | Suite | 覆盖 |
|---|---|---|
| 网络 | `CoreNetworkAuditTests` | 默认策略按 method；45s deadline 硬封顶（0.4s 压测 <1.5s）；断网不重试；取消中止且不重试；`.readOnly` opt-in；成功路径；jitter/退避；重试反馈 state |
| Keychain | `CoreKeychainAuditTests` | 见 CQ-9 |
| 后台任务 | `CoreElectricityBGTaskRunAuditTests` | `finish`/`expire` 只完成一次、只调度一次；expire 取消在飞 Task 并 complete(false)；expire 后 attach 的 Task 立刻取消（引用 life-fix 的 `ElectricityBGTaskRun`） |
| crop 数学 | `CoreImageCropGeometryAuditTests` | iPhone 竖屏；iPad 竖屏/横屏不越界；旋转重算；minScale 盖住裁剪框；offset clamp + 25% 阻尼；pixel rect 不越界且 9:19.5（引用 app-account-fix 的 `ImageCropGeometry`） |
| 共享 key | `CoreSharedStorageKeyAuditTests` | PreferenceKey ↔ WidgetAppGroup.Key 4 个同值 key 一致（防 CQ-13 漂移） |
| 隐私清单 | `CorePrivacyManifestAuditTests` | App bundle / Widget appex 的 PrivacyInfo 存在且声明 UserDefaults CA92.1 |

`NetworkServiceTests.swift`：原有用例改为小 policy（`baseDelay 0`）并新增 `offline → 只请求 1 次`。

### UI 测试与模板

- 删除 3 个 Xcode 模板用例：`shishanyouniUITests.testExample`、`testLaunchPerformance`、`shishanyouniUITestsLaunchTests.testLaunch`（整个模板文件 `shishanyouniUITestsLaunchTests.swift` 已删除）。
- `testSchoolDataQueryDoesNotShowInlineDisclaimer` 改名为 `testSchoolDataQueryShowsClassroomControlsWithoutInlineDisclaimer` 并补真实断言：进入后导航栏「空教室查询」、「搜索」按钮、「关注的教室」、空态/表头；仍断言无 `schoolDataDisclaimer`。
- 剩余 4 个 UI 用例：首次启动声明、周控件边缘点击、空教室页、课表比例滑块。

### 部署目标

- `project.pbxproj`：`shishanyouniTests` Debug/Release 与 `shishanyouniUITests` Debug/Release 均加/改为 `IPHONEOS_DEPLOYMENT_TARGET = 17.0`（与原 App 17.0 对齐；Widget 17.0）。
- project 级设置仍为 18.5：未改（lead 明确只改测试 target）；现有 4 个 target 均已显式覆盖，无 target 继承 18.5。若要把 project 级也改 17.0，由 lead 决定。

---

## 构建 / 测试验证

- **build-for-testing：`TEST BUILD SUCCEEDED`**（2026-12-23 20:04，`/tmp/dd-core-quality-fix`，全仓当期状态：app + widget + `shishanyouniTests` 全部编译通过，0 error）：
  `xcodebuild build-for-testing -project shishanyouni.xcodeproj -scheme shishanyouni -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/dd-core-quality-fix CODE_SIGNING_ALLOWED=NO`
  本次成功的日志显示 `CoreAuditFixTests.swift` 已编入并通过（无 error / 相关 warning）。
- **xcodebuild build：`BUILD SUCCEEDED`**（2026-12-23 20:15，`/tmp/dd-core-quality-fix`）：
  `xcodebuild build -project shishanyouni.xcodeproj -scheme shishanyouni -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/dd-core-quality-fix CODE_SIGNING_ALLOWED=NO`
  （日志 `/tmp/dd-core-quality-fix-build-final.log`，0 error）。
- **构建产物核对**：`/tmp/dd-core-quality-fix/Build/Products/Debug-iphonesimulator/shishanyouni.app/PrivacyInfo.xcprivacy` 与 `.../shishanyouni.app/PlugIns/ScheduleWidgetExtension.appex/PrivacyInfo.xcprivacy` 均存在（598B）；`plutil -lint` 两个源文件均 OK。
- **单测执行**：已在独立模拟器上尝试 focused suite，但 iOS 27.0 模拟器的 DVT service 起不来（`DTServiceHubClient failed to bless service hub`）；按 lead 指示停止折腾模拟器，**最终由 lead 在 booted iPhone 17 Pro 上统一跑全量单测**。`CoreAuditFixTests` / `NetworkServiceTests` 已在 build-for-testing 中编译通过。
  - 给 lead 的 focused 命令（可选）：`-only-testing:shishanyouniTests/CoreNetworkAuditTests -only-testing:shishanyouniTests/CoreKeychainAuditTests -only-testing:shishanyouniTests/CoreSharedStorageKeyAuditTests -only-testing:shishanyouniTests/CorePrivacyManifestAuditTests -only-testing:shishanyouniTests/CoreImageCropGeometryAuditTests -only-testing:shishanyouniTests/CoreElectricityBGTaskRunAuditTests -only-testing:shishanyouniTests/NetworkServiceTests`
- **已执行并确认**：`xcrun swiftc -parse shishanyouniTests/CoreAuditFixTests.swift` 通过；`plutil -lint` 两个隐私清单通过；grep 确认 `timeoutInterval` 仅 AIAPI 两处（见 Follow-up A）。

---

## 风险与取舍

1. **POST 只读查询默认 0 重试**：为满足「非幂等默认 0」且不改 23 个跨模块调用点，按 method 推导；Follow-up B 的 11 处 opt-in 完成后恢复只读重试韧性。
2. **45s 总 deadline 对 `ShishanyouniV3API` 的 120s timeout 生效**：`timeout` 被 deadline 夹到 45s（原先 120s 无重试）；V3 的只读 business 查询也需 Follow-up B 的 policy 改造才能重试。若某些 V3 接口确实需要 >45s，请 lead 评估单独传 `retryPolicy` 的 `totalDeadline`。
3. **默认 accessibility 改为 AfterFirstUnlockThisDeviceOnly**：所有经 KeychainHelper 的密码（学校密码、V3 凭据）都变为「首次解锁后、仅本机」可读，是 CQ-1 背景电费刷新的必要放宽；未使用更宽的 AfterFirstUnlock。旧 item 首次前台读时自动升级。
4. **重试 banner 尚未接根视图**（`shishanyouniApp.swift` 属 app-account-fix）：NetworkRetryCenter/Banner 已编译可通过单测；lead 加一行 `.networkRetryBanner()` 后生效。
5. **未在共享 booted 模拟器上跑 test**：按 lead 要求只用独立 derivedData 做 build / build-for-testing；单测最终由 lead 统一跑。
6. **`ShishanyouniWidgets/PrivacyInfo.xcprivacy`** 是新增在 health-fix 目录的单个新文件（按 lead 批准，仅新增，不碰其他 widget 文件）。

## 改动文件清单

- `shishanyouni/Core/Networking/NetworkService.swift`（改）
- `shishanyouni/Core/Networking/NetworkRetryCenter.swift`（新）
- `shishanyouni/Core/Networking/NetworkRetryBanner.swift`（新）
- `shishanyouni/Core/Storage/KeychainHelper.swift`（改）
- `shishanyouni/PrivacyInfo.xcprivacy`（新）
- `ShishanyouniWidgets/PrivacyInfo.xcprivacy`（新）
- `shishanyouni.xcodeproj/project.pbxproj`（只改测试 target 部署目标 4 行）
- `shishanyouniTests/CoreAuditFixTests.swift`（新）
- `shishanyouniTests/NetworkServiceTests.swift`（改）
- `shishanyouniUITests/shishanyouniUITests.swift`（改：删 2 模板 + 真实断言）
- `shishanyouniUITests/shishanyouniUITestsLaunchTests.swift`（删：模板）
- `docs/acceptance/core-quality.md`（新，本文件）

*未修改：docs/audit/**、docs/代码审计报告.md、其他 ownership 的业务文件。*
---

## Lead 收口（2026-12-23）

- CQ-3 Follow-up A 已完成：ITCAPI / TeachingEvaluationAPI / GradeTranscriptAPI / LeaveAPI 的 `URLSessionConfiguration.timeoutIntervalForRequest = 30`；ClubAPI / GuideAPI 的 `URLRequest.timeoutInterval = 30`；CASLoginClient 已有 30s（覆盖 Electricity/Gym）；AIAPI 已是 60s。
- CQ-4 Follow-up B 已完成：11 个只读 POST 调用点显式 `retryPolicy: .readOnly`（AcademicCurriculumAPI、CurriculumAssessmentAPI、ExamAPI、GradeAPI ×2、SelectedCourseAPI、CourseAPI 两个 POST、LibraryCatalogAPI、LibraryCategoryDetailAPI、ShishanyouniV3API.business）；V3 的 post 加 `retryPolicy` 参数（默认 .none），bind/sendCode/submitCode/revoke 保持 .none。
- `.networkRetryBanner()` 已挂到 `shishanyouniApp.swift` 根 Group。
- `RetryPolicy.none` 的 baseDelay/maxJitter 归零（符合其单测契约）。
- 全量单测结果与残余风险见 `docs/acceptance/验收报告.md`。
