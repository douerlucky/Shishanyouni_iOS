# 审计：Core + PaletteKit + 测试 / 脚本 / 工程配置（跨领域质量）

**范围（实际读过）**
- `shishanyouni/Core/**`：31 文件、1,944 行，逐文件通读（Networking 2、Storage 1、Configuration 8、Constants 2、Theme 6、UIComponents 8）。
- `Packages/PaletteKit/**`：48 文件、4,689 行；通读 `API/PaletteExtractor`、`Graphic/Async/*`、`PaletteCache`、`Package.swift`、`ExtractionTests`，其余 Graphic/Metal/Animated 只做结构与体量统计。
- `shishanyouniTests/**`：32 文件、6,576 行；`shishanyouniUITests/**`：2 文件、218 行。按 suite/测试名逐条过目，细读 12 个与组件、网络、主题、接口契约相关的文件。
- `scripts/**`：5 个 `.sh` + `extend_subscriptions.py`；实际运行了 5 个离线脚本。
- 工程配置：`shishanyouni.xcodeproj/project.pbxproj`、`shishanyouni/Info.plist`、4 个 entitlements、Widget target 的同步文件成员（exception 列表）、`Package.swift`、`.gitignore`。
- 全局度量扫了 `shishanyouni/**`（316 文件 / 48,462 行）、`ShishanyouniWidgets/**`（6 / 1,553）、`SharedWidget/**`（5 / 737）、`Packages/**`（48 / 4,689）。

**方法**：逐文件 read 关键代码；用 grep / 小型 Python 脚本做全局计数（重复实现、UserDefaults、DateFormatter、Task、print、超长 View、key 重叠）；`xcodebuild -showBuildSettings` 解析 deployment target；实际执行 5 个离线脚本（均通过）。未做完整构建与模拟器测试。

**不算范围 / 已排除**：工作区未提交的签名与 bundle id 改动（两个 entitlements、pbxproj 签名段、`SharedWidget/WidgetAppGroup.swift`、`TODO.md`、`docs/开学日期更新复现.md`、`shishanyouniTests/StartDateUpgradeReproTests.swift`）按原样忽略，未作为问题报告，也没有改动。本轮范围内**未发现 P0**。

**未覆盖 / 限制**
- 没跑 `xcodebuild` 全量构建、211 个单元测试与 UI 测试（依赖模拟器/真机与时间）；只运行了 5 个 `xcrun swiftc` 离线脚本（全部通过）。
- 316 个 App 源文件未逐个通读，页面级业务流由其他同学覆盖；本报告聚焦 Core 契约、测试/工程与跨模块模式。
- 无法核实学校系统是否只支持 HTTP、CAS MFA 是否每次登录都必弹、App Store Connect 是否另有隐私清单申报；相关结论标了「待确认」。
- iPad 裁剪结论来自代码 + 尺寸计算，未在 iPad 模拟器实跑；性能结论来自复杂度分析，未用 Instruments 采样。
- 计数为 grep/wc 近似（含注释/字符串），用于量级参考而非精确覆盖率。

## Top findings

| ID | 级别 | 类别 | 标题 | 证据（file:line） | 一句话建议 |
|---|---|---|---|---|---|
| CQ-1 | P1 | 可靠性/数据 | 电费后台刷新：锁屏读不到 Keychain 被当成功跳过；expirationHandler 不结束任务 | `ElectricityBGTaskManager.swift:43-45,50-61`；`KeychainHelper.swift:30` | 后台可用的口令改 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`；expiration 时取消任务并只完成一次 |
| CQ-2 | P1 | 正确性/可用性 | 背景裁剪用固定 9:19.5 由宽度推高度：iPad 上裁剪框超出屏幕；旋转后 `screenSize` 不更新 | `ImageCropperView.swift:19,60-64,152`；`project.pbxproj:1100` | 裁剪框按 `min(可用宽, 可用高×比例)` 适配，`onChange(of: geo.size)` 同步 |
| CQ-3 | P1 | 可靠性/UX | 重试预算最长 127 秒且无重试反馈；29 个 API 文件里 9 个绕开 NetworkService（8 个连 timeout 都没设） | `NetworkService.swift:10-12,25-36,54-68`；`ExamAPI.swift:30`；`SchoolAcademicAPI.swift:127` | 设总 deadline（如 45s）、断网不重试、UI 显示重试态；把直连 API 都收口到统一传输 |
| CQ-4 | P1 | 可靠性 | `NetworkService` 对任意 HTTP method 默认重试；写请求幂等保护依赖每个 endpoint 手工 `retries: 0` | `NetworkService.swift:42-70`；`CourseSelectionAPI.swift:47-55`；`ShishanyouniV3API.swift:89-91` | 把重试改成显式 `RetryPolicy`，非幂等默认 0，只读接口显式 opt-in |
| CQ-5 | P1 | UX/性能 | 每次学校直连查询都从零 CAS 登录（`cookieJar.removeAll()`）；已有 30 分钟 TTL 的 `CASCookieCache` 全程无人调用 | `SchoolAcademicAPI.swift:322-325`；`CASCookieCache.swift:24-53`；`AllCourseView.swift:27,246` | 建共享会话层 + cookie cache，TTL 内复用，仅会话失效时重登 |
| CQ-6 | P1 | 可维护性 | 学校 MFA 登录流程 717 行重复：4 份 `performMFAIfNeeded`（125–140 行）+ 9 个 View 的 MFA 弹窗胶水 | `GymCloudAPI.swift:74`；`SchoolAcademicAPI.swift:179`；`SchoolIdentityAPI.swift:51`；`ElectricityAPI.swift:208`；`SchoolCalendarView.swift:295` | 抽共享 `CASClient` 与一个可复用的 MFA sheet coordinator，View 只注入一个 provider |
| CQ-7 | P1 | 无障碍 | 空教室页 4 个 26pt 图标按钮无 accessibilityLabel、点击区仅 26×26；`NextButton` 没有 label 参数 | `ClassroomQueryBar.swift:37,42,61,66`；`Button.swift:196-244`；`shishanyouniUITests.swift:98-99` | `NextButton` 增必填 `label`；给这 4 个补 VoiceOver 文案并把命中区撑到 44pt |
| CQ-8 | P1 | 可维护性 | 巨型 View：`ChooseCourseView` 单类型 1,372 行；21 个 View 类型 >300 行；状态/请求/弹窗/登录全在 View | `ChooseCourseView.swift:4-1375`；`CurriculumImportView.swift:23`；`AllCurriculumSetting.swift:12` | 按子页面/Sheet 拆分，把 load/submit 状态机移到可单测的 model/store |
| CQ-9 | P1 | 数据/安全 | `KeychainHelper.save` 先删后加非原子，add 失败就丢旧密码；Account 调用处 `_ =` 吞返回值；`get` 无法区分「没有」和「读失败」 | `KeychainHelper.swift:18-34,38-60`；`Account.swift:138` | 用 `SecItemUpdate`/`SecItemAdd` 原子写并返回错误 enum；调用方处理失败并提示 |
| CQ-10 | P1 | 合规 | 仓库没有任何 `PrivacyInfo.xcprivacy`，但全 App 有 201 处 UserDefaults/@AppStorage 读取 | 无 `*.xcprivacy`；`PreferenceDefaults.swift:12`；`shishanyouniApp.swift:19-21` | 加隐私清单：`NSPrivacyAccessedAPICategoryUserDefaults` + `CA92.1`；在 Xcode Organizer 看 Privacy Report 核对 |
| CQ-11 | P1 | 测试 | 211 个 @Test 集中于 Academic/Curriculum；Health API、Electricity、ITC、Library、Club、IAP、AI 无测试；UI 7 个用例里 3 个是模板；测试 target 18.5 > App 17.0 | `shishanyouniUITests.swift:26,179`；`shishanyouniUITestsLaunchTests.swift:21`；`project.pbxproj:1008,1162,1101` | 给网络/Keychain/后台任务/crop 数学补单元测试；删模板用例；测试 target 对齐 17.0 |
| CQ-12 | P2 | 性能 | 日期格式化与配色解析在渲染热路径上重复创建/重算 | `NextEventView.swift:14-24,177`；`EventPresentation.swift:13-23`；`EventStore.swift:41-43`；`PaletteTheme.swift:13-28`；`CurriculumGridComponents.swift:425` | 日期集中到带固定学校时区的 formatter；`ColorStyle` 初始化时解析一次色板 |
| CQ-13 | P2 | 可维护性 | App 与 Widget 的共享存储 key 手写两份（4 个同值 key）；IAP 状态同时写 standard 与 App Group 两份 | `PreferenceKey.swift:52,54,58,86`；`WidgetAppGroup.swift:30,33,45,48`；`IAPWidgetSync.swift:16-43` | key 单一来源（SharedWidget 定义，PreferenceKey 引用）；IAP 只保留一份权威状态 + 同步投影 |
| CQ-14 | P2 | 无障碍 | Dynamic Type 基本未适配：344 处固定 pt 字号、0 处 `@ScaledMetric`、仅 2 处读 `dynamicTypeSize` | `Selector.swift:43`；`Button.swift:230`；`QueryControlMetrics` `Button.swift:3-6` | 文本改用语义字体或 `@ScaledMetric`，固定 42pt 查询控件在超大字号时允许换行/增高 |
| CQ-15 | P2 | 工程/依赖 | PaletteKit 本地 fork 4.7k 行，App 只从 `PaletteExtractor` 一脉取色；Graphic/Spatial/Swatches/Metal 约 2.6k 行未使用；包内只有 1 个 34 行 XCTest | `ImagePaletteExtractor.swift:1,27`；`Package.swift:13-18`；`ExtractionTests.swift:8-33` | 评估裁剪到取色子集或记录明确的上游同步计划；包内补量化/颜色空间测试 |

---

## 详细发现

### A. 用户操作逻辑 · 可用性 · 无障碍

#### CQ-2 背景裁剪在 iPad / 旋转下越界（P1，正确性 / 可用性）
- 现状：`targetRatio = 9.0 / 19.5`（`ImageCropperView.swift:19`），裁剪框只按宽度算 `cropW = sw - 40; cropH = cropW / targetRatio`（:63-64）；`screenSize` 只在 `.onAppear` 写一次（:152），`cropAndDismiss` 一直用它（:170-176）。
- 为什么是问题：iPad 竖屏 834pt 宽时 `cropW=794 → cropH≈1720 > 1194`，裁剪框比屏幕高；iPad 支持四向旋转（`project.pbxproj:1100`），旋转后 `screenSize` 不更新，裁剪坐标直接错位。iPhone 竖屏（393pt → 765 高）才刚好成立。
- 建议：`cropH = min(cropW / ratio, sh - 40)` 让裁剪框始终落在 `geo.size` 内；用 `.onChange(of: geo.size)`（或 `GeometryReader` 直接算）取代 `onAppear` 缓存；明确 iPad 是否支持此功能（不支持就限制 sheet 尺寸/隐藏入口）。
- 影响面 / 成本：仅 `Core/UIComponents/ImageCropperView.swift` 一个文件，约 20 行；需 iPad 实机确认。
- 置信度：高（几何推导）；实机表现待确认。

#### CQ-5 每次学校直连查询都从零 CAS 登录（P1，UX / 性能）
- 现状：`SchoolAcademicAPI.loginAndGetCookie` 开头就是 `cookieJar.removeAll()`，注释「每次查询都建立新会话」（`SchoolAcademicAPI.swift:322-325`）；`AllCourseView` 每次 `performSearch` 都调用它（`AllCourseView.swift:246`），视图用 `private let scheduleQuery = SchoolAcademicAPI()` 持有（:27）；`SchoolCalendarView.swift:26`、`NanhuRunView.swift:23`、`PhysicalTestView.swift:24`、`ElectricityView.swift:36` 同样。
- 为什么是问题：一次完整 CAS 登录至少 3–5 个 HTTP 往返（GET login page → MFA detect → POST → ticket redirect → 业务页），等于每次搜索/刷新都多付这些时间；若 CAS 要求 MFA，可能每次都要短信验证码。`CASCookieCache`（30 分钟 TTL，`CASCookieCache.swift:24-53`）已经写好却没有任何调用（全仓 `grep CASCookieCache` 只有自身定义与 `PreferenceKey.swift:112` 的注释）。
- 建议：建一个进程级学校会话管理器（按 service + username 缓存 cookie + 过期时间，单飞登录）；`CASCookieCache` 接上并做 401/登录页跳转的失效重登；视图不再自己 new API，改为注入共享 session。
- 影响面 / 成本：涉及 5–6 个 API 类与多个 View，但可先接入 `SchoolAcademicAPI`（成绩/考试/课表/校历/全课程/选课），再推广；风险点是旧 cookie 失效判断，可用「先验证再复用」缓解。
- 置信度：高（调用链与死代码可证）；MFA 重弹频率待真机确认。

#### CQ-7 空教室页 4 个 26pt 图标按钮：无标签、命中区过小（P1，无障碍）
- 现状：`ClassroomQueryBar.swift:37,42,61,66` 四个 `NextButton(systemImage:)` 分别控制 -7 / -1 / +1 / +7 天，都没有 `.accessibilityLabel`，`size: 26`；`NextButton` 的 init 也没有 label 参数（`Button.swift:196-244`），命中区就是 `.frame(width: size, height: size)` 的 26×26。
- 为什么是问题：VoiceOver 只会读 SF Symbol 名（chevron.left.2 等），无法表达「上一周/下一天」；26pt 远低于 HIG 44pt，也与同仓 UI 测试自己断言的 44pt 不一致（`shishanyouniUITests.swift:98-99` 只覆盖了周数控件）。其它 11 个 `NextButton` 调用点都补了 label —— 唯独这个页面漏了。
- 建议：给 `NextButton` 增必填 `accessibilityLabel`（或提供 `label:` init 参数）；`size < 44` 时用 `.contentShape(Rectangle())` + 外层 `frame(minWidth: 44, minHeight: 44)` 撑命中区；给 ClassroomQueryBar 4 个按钮补「上一周/前一天/后一天/下一周」。
- 影响面 / 成本：`Button.swift` + 1 个组件 + 4 处文案，约 20 行。
- 置信度：高（代码事实）。

#### CQ-14 Dynamic Type 覆盖不足（P2，无障碍）
- 现状：全仓 `.font(.system(size: ...))` 344 处，语义字体（`.font(.body)` 等）382 处；`@ScaledMetric` 0 处；`@Environment(\.dynamicTypeSize)` 仅 2 处（`GradeResults.swift:142`、`GradeComponents.swift:114`）。`QuerySelectorLabel` 固定 14pt（`Selector.swift:43`），`NextButton` 固定 14pt（`Button.swift:230`），查询控件固定 42pt（`Button.swift:3-6`）。
- 为什么是问题：在系统「更大字体」下这些文字不放大（或只靠 `minimumScaleFactor` 缩小），密集课表、查询栏、按钮文字难以阅读；又存在固定高度导致放大后裁切的风险。
- 建议：先覆盖主要文本/按钮（`.font(.body)`、`@ScaledMetric`）；查询栏在 accessibility 字号下允许两行或加高；用 UI 测试在 `AX5` 字号下跑一遍关键页面（目前 0 个 Dynamic Type 用例）。
- 影响面 / 成本：改动面广，建议从 `Core/UIComponents` 与 3 个高频页开始；课表网格可保留固定缩放并加「跟随系统字号」开关。
- 置信度：高（度量）；实际观感需模拟器确认。

### B. 性能 · 可靠性

#### CQ-1 电费后台刷新：锁屏读不到密码被当成成功；expirationHandler 不结束任务（P1，可靠性 / 数据）
- 现状：`ElectricityBGTaskManager.handleRefresh` 用 `KeychainHelper.shared.get(for:)` 读密码（`ElectricityBGTaskManager.swift:50`），读不到则 `password = ""` → `guard` 失败走 `scheduleNext(); setTaskCompleted(success: true)`（:52-61）静默成功；而 `KeychainHelper` 的存取级别是 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`（`KeychainHelper.swift:30`），后台（锁屏）基本读不到。
- 另：`task.expirationHandler = { print(...) }`（`ElectricityBGTaskManager.swift:43-45`）不取消在飞的 `Task`、也不调 `setTaskCompleted`，系统到期会强杀 App；如果它和:105 各调一次还会重复完成。
- 建议：后台可用的敏感项改用 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`（或独立一个 background 可读副本）；读失败要区分「未保存」与「锁屏读不到」并记录；保存 in-flight `Task`，expirationHandler 里 `cancel()` + `setTaskCompleted(success: false)`，并保证只完成一次。
- 影响面 / 成本：`ElectricityBGTaskManager.swift` + `KeychainHelper` 约 30 行；需要真机后台验证。
- 置信度：高（可复现的 Keychain 语义）；真实锁屏调度频率待真机确认。

#### CQ-3 网络请求的总耗时预算不可控、没有重试反馈；大量 API 绕开统一传输（P1，可靠性 / UX）
- 现状：`defaultTimeout = 30`，`maxRetries = 3`，`for attempt in 0...retries` + `1/2/4s` 退避（`NetworkService.swift:10-12,54-68`）→ 单次失败最坏约 **4×30 + 7 = 127 秒**。调用方多不传 timeout（`ExamAPI.swift:30`、`GradeAPI.swift:56` 等 23 处调用里，仅 `ShishanyouniV3API.swift:90` 显式传值）；重试期间没有任何 UI 提示，用户只能等转圈。`isRetryable` 还包含 `NSURLErrorNotConnectedToInternet`（:30）→ 明确断网也要 7 秒才报错。
- 另：`grep` 29 个 API 文件中只有 15 个用 `NetworkService.perform`；9 个 API 文件从不调用它（`SchoolAcademicAPI`、`SchoolIdentityAPI`、`ITCAPI`、`LeaveAPI`、`TeachingEvaluationAPI`、`GradeTranscriptAPI`、`AIAPI`、`ClubAPI`、`GuideAPI`），另有 `GymCloudAPI`、`ElectricityAPI` 混用；`data(for:)` 直连 42 处、分布在 9 个文件，其中 8 个完全没有设置 timeout（URLSession 默认 60s），`ClubAPI`/`GuideAPI` 用 `URLSession.shared`（`ClubAPI.swift:9` 等）。
- 建议：引入 `RequestPolicy(timeout:totalDeadline:retries:backoff:)`；断网/取消 fail-fast，退避加 jitter；重试时向 UI 暴露「网络较差，正在第 N 次重试」+ 可取消；把直连 API 迁到统一 transport（含 timeout 与错误映射）。
- 影响面 / 成本：Core 网络 1 文件 + 9 个 API 文件的调用点；迁移成本中等，但能统一错误文案与超时预算。
- 置信度：高（数字由常量推导；调用点已逐一核对）。

#### CQ-4 重试策略不区分幂等，靠每个调用方「记得」传 0（P1，可靠性）
- 现状：`NetworkService.perform` 无论 GET/POST 都按 `retries` 重试、且默认 `maxRetries=3`（`NetworkService.swift:42-70`）。当前写操作安全只因 `CourseSelectionAPI.Endpoint.retryCount` 给 submit/drop/preferenceSync 返回 0（`CourseSelectionAPI.swift:47-55`）、`CourseSelectionHTTP` 的注释约定（`CourseSelectionHTTP.swift:5,68`）与 `ShishanyouniV3API` 一律 `retries: 0`（:89-91）。`CourseSelectionAPIContractTests` 还把这个约定固化为断言。
- 为什么是问题：新增任何写接口（改密码、提交评价、申请、短信、撤销）只要用了默认 `NetworkService.perform`，超时就会重复提交；这些「安全约定」散落在注释和测试里，评审很难每次发现。另一头 V3 又把所有请求（包括只读的考试/成绩/课表）设 0 重试，等于没有重试。
- 建议：`NetworkService` 增加 `RetryPolicy`：非幂等/method 非 GET **默认 0**、只读接口显式 `.standard`；或要求调用方传 `idempotent: Bool` 才允许重试；对 `CourseSelectionHTTP` 的 endpoint 继续保留现有契约测试。
- 影响面 / 成本：小（Core 1 文件 + 调用方传参），收益是系统性防呆。
- 置信度：高（当前写接口都设了 0，是「隐患」不是现有事故）。

#### CQ-12 日期格式化 / 配色解析在渲染热路径上反复创建与重算（P2，性能）
- 现状：`NextEventView.formatEventTime` 每次调用新建 `DateFormatter`（`NextEventView.swift:14-24`），被 `ForEach` 每张卡片调用（:177）；`Event.formattedDate()/formattedTime()` 同样每调一次 new（`EventPresentation.swift:13-23`）；`EventStore.completionKey` 每次 new 一个无 locale 的 formatter（`EventStore.swift:41-43`）。全仓 21 处 `DateFormatter` 构造，时区/locale 写法不一：`Weekday.dateFormatter` 设了 `zh_CN` 却没设 `timeZone`（`Weekday.swift:15-20`，被校历 `SchoolCalendarView.swift:195` 用来显示学校日期），而 `Calendar.school` 明确要求上海时区。
- 配色：`PaletteTheme.colorHex(for:in:)` 每次都 `colors(from:)` 重新 split/校验/分配数组（`PaletteTheme.swift:13-28`）；`ColorStyle.accentColor` 每次 body 都重算（`ColorStyle.swift:13-16`）；课程格取色 `CoursePalette.color(...)`（`CurriculumGridComponents.swift:425`）落在每个 cell 的渲染路径。
- 建议：建 `SchoolDateFormatters`（static，`locale=zh_CN`、`timeZone=Calendar.school.timeZone`），或改用 `Date.FormatStyle`；`ColorStyle` 持有已解析 `[String]`（init 时解析或 `@State` 派生）；`Weekday.dateFormatter` 补学校时区。
- 影响面 / 成本：低风险，逐处替换即可；需确认个人日程应保留设备时区（文档要求），不要把两种时区混用。
- 置信度：中高（性能影响需 Instruments 验证，正确性风险在 `Weekday.dateTitle` 跨时区）。

### C. 可读性 · 可维护性 · 合规

#### CQ-6 MFA / 学校登录流程 717 行重复（P1，可维护性）
- 现状：`performMFAIfNeeded` 在 4 个 API 类各写一份，125–140 行、几乎逐字相同（`GymCloudAPI.swift:74`、`SchoolAcademicAPI.swift:179`、`SchoolIdentityAPI.swift:51`、`ElectricityAPI.swift:208`），仅 Referer 与日志前缀不同；9 个 View 又各有一份 `requestMFACode` / `resolveMFACode` 的 continuation 胶水（`SchoolCalendarView.swift:295`、`NanhuRunView.swift:199`、`PhysicalTestView.swift:408`、`AllCourseView.swift:340`、`CourseDetailView.swift:351`、`TeachingEvaluationView.swift:348`、`ChooseCourseView.swift:1342`、`LoginView.swift:466`、`ElectricityView.swift:553`、`LeaveView.swift:454`）≈ 200 行；加上 5 份 `extractCookies`/`getCookieHeader`（`GymCloudAPI.swift:22,36` 等），总计 **717 行**。
- 为什么是问题：已经出现分叉——`TeachingEvaluationView`/`LeaveView` 的 `requestMFACode` 多带 `request: UUID`，其余没有；修一个 MFA bug 要改 10 处，新页面复制时容易漏。`performMFAIfNeeded` 的日志 `/ Referer` 差异正是靠复制粘贴维持的。
- 建议：抽 `SchoolCASClient`（登录、MFA detect/init/verify、cookie 提取、ticket 兑换）做唯一实现；View 层用 `@Observable MFACoordinator` + 一个 `.mfaCodeSheet(...)` modifier，4 个 API 只需传同一个 `mfaCodeProvider` 闭包。
- 影响面 / 成本：重构面大（10+ 文件、约 700 行），但可按 API 类逐个替换并复用现有 `CASLoginFlowTests`/`V3` 离线测试。
- 置信度：高（逐函数统计）。

#### CQ-8 巨型 View 与状态/请求/UI 混合（P1，可维护性）
- 现状：`ChooseCourseView` 单个 struct 1,372 行（`ChooseCourseView.swift:4-1375`，全文件 1,375 行，含 4 个 `@StateObject` 与 MFA/选课/退课全流程）；其次 `CurriculumImportView` 685、`AllCurriculumSetting` 684、`ElectricityView` 569、`HomeView` 556、`CourseGroupEditorView` 552。统计：**21 个 View 类型 >300 行，44 个 App 文件 >300 行，16 个 >500 行**。
- 为什么是问题：`ChooseCourseView` 一个类型里同时有 `submitSelection`、`submitDrop`、MFA 逻辑、目录查询、多处 `Task {}`（:303,345,857,867,1104）与 30+ state；任何改动都可能牵连；无法对状态机做单测（现有 211 个测试里没有 ChooseCourse 流程测试）。
- 建议：按「目录/已选/结果确认」拆子 View；把 `loadCatalog / submitSelection / submitDrop` 的加载态、错误态、确认态抽出 `@Observable CourseSelectionModel`（既有 `CourseMutationService` 可直接复用）并补状态机单测；`CurriculumImportView`、`ElectricityView` 同理。
- 影响面 / 成本：持续性重构，可先做 `ChooseCourseView`（最大、最复杂），用现有 contract 测试兜底。
- 置信度：高（统计 + 抽查）。

#### CQ-9 KeychainHelper 非原子保存 + 调用方吞结果（P1，数据 / 安全）
- 现状：`save` 先 `delete(for:)` 再 `SecItemAdd`（`KeychainHelper.swift:18-35`），add 失败（如后台被锁、配额）旧密码已删且返回 false；`Account.save` 里 `_ = KeychainHelper.shared.save(...)`（`Account.swift:138`）不看结果；`get` 把任何 `SecItemCopyMatching` 失败都当 nil（:51-57），分不清「没有」和「读失败」；service 字面量 `"com.shishanyouni.userPassword"` 重复 3 次（:28,43,68）。
- 为什么是问题：一次锁屏/后台的写失败就会让用户已保存的密码永久丢失（下次要重新登录）；调用方完全无感知，用户也得不到提示。
- 建议：`SecItemUpdate` 失败再 `SecItemAdd`（或先 add 再 delete 旧值）做原子写；接口返回 `KeychainError`（notFound / interactionNotAllowed / …）；`Account.save` 检查返回值并在失败时提示「密码未保存」；service 常量集中；可考虑后台可读级别。
- 影响面 / 成本：`KeychainHelper` + 3 个调用点，小；要补一个 Keychain 测试（现有测试没有覆盖它）。
- 置信度：高（代码事实）。

#### CQ-10 缺 PrivacyInfo.xcprivacy（P1，合规）
- 现状：`find . -name '*.xcprivacy'` 为 0；没有 `NSPrivacyAccessedAPIType` 声明。全 App（含 Widget）`UserDefaults` / `@AppStorage` 相关行 201 处（`@AppStorage` 77 处），如 `shishanyouniApp.swift:19-21`、`PreferenceDefaults.swift:12`。没有 `import os` / `Logger`（0 处）。
- 为什么是问题：UserDefaults 属于 Apple 的 required-reason API；缺清单可能收到 ITMS-91053 警告/审核沟通，也影响「隐私标签」一致性。仓库没有 CI 能提前发现。
- 建议：加 `shishanyouni/PrivacyInfo.xcprivacy`（`NSPrivacyAccessedAPICategoryUserDefaults` → `CA92.1`；如用文件时间戳/磁盘空间再补对应类别），Widget 如独立读 UserDefaults 也要加；在 Xcode Organizer 的 Privacy Report 里确认。
- 影响面 / 成本：1 个 plist 文件 + 确认；若 App Store Connect 已另有申报，请以实际为准。
- 置信度：中高（缺文件是事实）；是否已触发审核问题**待确认**。

#### CQ-13 共享存储 key / 状态源两份（P2，可维护性）
- 现状：`PreferenceKey` 与 `WidgetAppGroup.Key` 有 4 个同值 key：`saved_courses`（`PreferenceKey.swift:86` ↔ `WidgetAppGroup.swift:30`）、`semesterStartDateTimestamp`（:52 ↔ :33）、`scheduleBackgroundImageFilename`（:54 ↔ :45）、`scheduleBackgroundOpacity`（:58 ↔ :48）。`IAPWidgetSync.saveSubscriptionStatus` 先写 `UserDefaults.standard` 的 3 个 key，再写 `IAPWidgetShared` 到 App Group（`IAPWidgetSync.swift:16-43`）——同一状态两份。
- 为什么是问题：重命名/改类型只改一边就会让 App 与 Widget 读到不同值（注释只能提醒不能保证）；双写可能中途失败导致不一致（本函数无事务，也无读回校验）。
- 建议：把共享 key 定义收敛到 `SharedWidget`（`WidgetAppGroup.Key`），`PreferenceKey` 对应项改成 `= WidgetAppGroup.Key.*`（两 target 都已编译 SharedWidget）；IAP 只保留 App Group 一份权威，standard 旧键只读兼容或在迁移后移除。
- 影响面 / 成本：小（2 个文件），无数据迁移（值不变）。
- 置信度：高（grep 同值匹配已核对）。

#### CQ-15 PaletteKit 本地 fork 的体量与使用面（P2，工程 / 依赖）
- 现状：`Packages/PaletteKit` 48 文件 4,689 行（其中 Graphic 2,171、Swatches 232、Spatial 175、Metal 77），但全 App 只有 `ImagePaletteExtractor.swift:1` `import PaletteKit`，只用到 `PaletteExtractor` / `ExtractionOptions` / `PaletteColor` / `OKLCHConversion` / `RGB`；`PaletteGraphic*`、`AsyncPaletteGraphic*`、`PaletteCache`、`SwatchMap`、`MmcqQuantizer` 在 `shishanyouni` 中 0 引用。包内测试只有 `ExtractionTests.swift:8-33` 一个 XCTest（34 行）。
- 为什么是问题：本地 fork 需要跟随上游升级（README 写死 `ab1d68e...`、2.2.0）；App 不用的 2.6k 行仍参与编译、且 `Package.swift` 的 `swiftLanguageMode(.v6)` 与 App 的 Swift 5 不同，升级时更容易触发兼容冲突；测试只有 1 条（只覆盖 2 色图片的 `.cpu` 量化）。
- 建议：评估裁成只保留 `API/Pipeline/ColorSpace/Loaders/Quantizers/Model` 的精简包（删 Graphic/Async/Spatial/Metal/Swatches），或保留但在 README 写明「仅取色」；给 `ImagePaletteExtractor` 的 16 色填充/对比度/去重逻辑和 PaletteKit 的颜色空间换算补测试。
- 影响面 / 成本：裁剪需要改 `Package.swift` + 删除文件，中；也可先把它列为 P2 技术债。
- 置信度：中高（引用数为 grep 结果）。

#### CQ-11 测试覆盖版图与测试目标配置（P1，测试 / 工程）
- 现状：单元测试 31 个文件、211 个 `@Test`（6 个 `@Suite(.serialized)`），集中在 `AcademicStoreTests`（41）、`CurriculumSemesterTests`（31）、`SharedRulesTests`（16）、`APIModelTests`（15）；UI 测试 7 个方法（`shishanyouniUITests.swift` 6 + Launch 1），其中 `testExample`（:26）、`testLaunchPerformance`（:179）、`testLaunch`（LaunchTests:21）是 Xcode 模板；`testSchoolDataQueryDoesNotShowInlineDisclaimer` 在页面断言前就结束（:120-140，只检查一个旧标识不存在 + 截图）。
- 缺口：Health（GymCloudAPI/体测）、Electricity、ITC、Library、Club/Guide、IAPStore、AI（1,319 行）无直接测试；按「类型名是否出现在测试源码」的粗略统计：Schedule 5.6%、Health 10.3%、Setting 5.3%、AI 5.6%，而 Curriculum 36.7%、User 37.9%。`NetworkServiceTests` 只有 1 个用例（重试分类），没有超时/取消/退避/负值测试；Keychain 0 测试。
- 配置：project 级 `IPHONEOS_DEPLOYMENT_TARGET = 18.5`（`project.pbxproj:1008,1067`），App target 用 `$(RECOMMENDED_IPHONEOS_DEPLOYMENT_TARGET)`（:1101，`showBuildSettings` 解析为 **17.0**），Widget 17.0；test target 跟着 18.5 → 测试只能跑 iOS 18.5+ 模拟器，与 App 最低 17.0 不一致（也解释不了 PaletteKit README 写的「最低 iOS 16」）。
- 建议：补 5 类高价值单测（网络超时/取消/重试、Keychain 失败语义、电费后台 expiration、裁剪几何、WidgetAppGroup key 一致性）；删除模板用例；UI 测试的 `testSchoolDataQuery...` 补真实断言；把 project-level 与 test target 部署目标统一到 17.0（或在 README 明确测试需 18.5）。
- 影响面 / 成本：测试代码改动为主；统一 deployment target 只需改 build settings。
- 置信度：高（计数与配置事实）；「类型名出现」只是粗略上限，不是真实覆盖率。

---

## 系统性问题（跨模块模式）

1. **学校直连登录没有共享会话层。** 4 个 API 类各自实现 125–140 行 MFA、5 份 cookie 提取（`GymCloudAPI.swift:22`、`ITCAPI.swift:32`、`SchoolAcademicAPI.swift:43`、`SchoolIdentityAPI.swift:33`、`ElectricityAPI.swift:28`），9 个 View 各写一遍 MFA 弹窗；且 `loginAndGetCookie` 每次 `cookieJar.removeAll()`。共计 717 行重复 + 每次查询重复登录（CQ-5、CQ-6）。
2. **网络层名义统一、实际分裂。** 23 处 `NetworkService.perform` 分布在 15 个 API 文件；9 个 API 文件（29 个 API 文件中的 1/3）从不调用它，`data(for:)` 直连 42 处、8 个文件无任何 timeout 配置；`ClubAPI`/`GuideAPI` 用 `URLSession.shared`。统一超时/重试/错误映射只覆盖了一部分（CQ-3、CQ-4）。
3. **日期与时区工具散落。** 21 处 `DateFormatter` 构造，locale 有 `zh_CN`/`en_US_POSIX`/未设，timeZone 有 `Calendar.school`/`.current`/`.autoupdatingCurrent`/未设；`Calendar.current` 30 处 vs `Calendar.school` 23 处。`Weekday.dateFormatter` 作为 Core 公共工具反而没设学校时区（CQ-12）。
4. **共享存储键/状态源两份。** 4 个 key 在 `PreferenceKey` 与 `WidgetAppGroup.Key` 手写同值；IAP 状态写 standard + App Group 两份（CQ-13）。额外：`IAPWidgetSync` 里 4 次 `WidgetCenter.reloadTimelines` 无节流。
5. **巨型 View + 状态机没有可测边界。** 21 个 View 类型 >300 行，最大的 1,372 行；`Task { ... }` 44 处 + `Task.detached` 3 处，而结构化 `.task` 只有 18 处；只有 48 处 `Task.isCancelled/CancellationError/.cancel()`，部分页面（如 `ClassroomQueryBar.performSearch` :104-138）连续改日期会产生并发请求，完成顺序无序号保护（`ClassroomView.swift:83` 的 `.task(id:)` 也依赖 id 变化来取消）。
6. **工程保障缺位。** 无 `.github`/CI 配置、无 SwiftLint/SwiftFormat 配置；5 个离线脚本里 3 个没有可执行位（`test-authorization-offline.sh`、`test-home-order-offline.sh`、`test-v3-offline.sh`，均 644）；`test-v3-offline.sh` 手工维护 20+ 个源文件清单；`test-palette-offline.sh` 无 trap 清理 `/tmp` 二进制。`SwiftyRSA_Src`（13 个 Swift 文件 1,783 行）不在任何 target 里，README 仍称其为「RSA 相关源码」，实际 RSA 走 `Security`（`RSAEncryption.swift`）；`Recovered References` 里还挂着 26 条 `SwiftyRSA.xcodeproj` 引用。

## 整体度量（grep / wc）

| 指标 | 数值 | 备注 |
|---|---|---|
| App Swift | 316 文件 / 48,462 行 | 另有 Widget 6 / 1,553、SharedWidget 5 / 737 |
| 测试 | 32 文件 / 6,576 行；UITests 2 / 218；211 个 `@Test` | 单元测试为 Swift Testing；另有 1 个离线 main 文件 |
| 最大文件 / 最大 View 类型 | `ChooseCourseView.swift` 1,375 行 / 1,372 行 | 21 个 View 类型 >300 行，44 文件 >300，16 文件 >500 |
| UserDefaults / @AppStorage | 201 行 / 77 处 | `PreferenceKey` 114 行，全部 key 均被引用 |
| DateFormatter 构造 | 21 处 | 格式 20+ 种；时区/locale 规则不统一 |
| `print(` | 115 处（shishanyouni；3 处为 debugprint），仅 4 处在 `#if DEBUG` 内 → 约 108 处无保护 | `os.Logger` 0 处；已确认未打印密码/token 明文（只打 cookie 名） |
| 并发 | `Task {` 44 + `Task.detached` 3；`.task` 18 | `Task.isCancelled/CancellationError/.cancel()` 合计 48 |
| 字体 | 固定 `.font(.system(size:))` 344；语义字体 382；`@ScaledMetric` 0；`dynamicTypeSize` 2 | Dynamic Type 基本未做 |
| 无障碍 | `accessibilityLabel` 49、hint 4、value 8、`accessibilityAction` 0 | 15 个 `NextButton` 中 4 个无 label（都在 ClassroomQueryBar） |
| 重试/超时 | 默认 30s×4 次 + 7s ≈ 127s；9/29 API 文件不走 NetworkService | 42 处 `.data(for:)` 直连，8 文件无 timeout |
| 重复实现 | MFA 717 行；cookie 提取 5 份；`performMFAIfNeeded` 4 份 | 其中 View 胶水 200 行 |
| 安全 | 0 处 `try!` / 0 处 `as!` / 0 处 `fatalError` | 密码入 Keychain、无明文日志 |
| 工程 | 无 CI / lint 配置；5 个离线脚本 3 个无执行位；tracked `__pycache__/*.pyc`、根目录 1MB `.mp4`、`.ips` | `git ls-files` 含上述 3 个构建/运行产物 |

补充：类型级测试引用占比（`类型名是否出现在测试源码`，粗略上限）——Curriculum 36.7%、User 37.9%、Education 22.3%、Life 20.2%、App 21.1%、Health 10.3%、Schedule 5.6%、Setting 5.3%、AI 5.6%、Core 54.0%。

## 快速小优化清单（成本低、可先做）

1. 给 `scripts/test-authorization-offline.sh`、`test-home-order-offline.sh`、`test-v3-offline.sh` `chmod +x`；加 `scripts/test-all-offline.sh` 一键跑 5 个脚本。`test-palette-offline.sh` 补 `trap` 清理固定 `/tmp` 二进制。
2. 从 git 移除 `scripts/__pycache__/extend_subscriptions.cpython-313.pyc`；`.gitignore` 加 `__pycache__/`、`*.ips`；清理根目录 1MB `c9d7e5de...mp4` 或注明用途。`.gitignore:2` 忽略了已跟踪的 `project.pbxproj`，建议删掉这行以免误导。
3. 108 处无保护的 `print(`：核心路径先换 `os.Logger`（带 `privacy: .public/.private`），或至少包 `#if DEBUG`。
4. `Weekday.dateFormatter.timeZone = Calendar.school.timeZone`（`Weekday.swift:15-20`），修一个时区小坑。
5. 给 `NextButton` 加 `accessibilityLabel` 参数；`ClassroomQueryBar.swift:37,42,61,66` 4 个补文案并把 26pt 点击区用外框 `frame(minWidth: 44, minHeight: 44)` 撑开。
6. `NetworkService.isRetryable` 里去掉 `NSURLErrorNotConnectedToInternet`（或单独 fail-fast）；重试加 0–0.5s jitter。
7. `PaletteTheme.colors(from:)` 的结果在 `ColorStyle` 里只解析一次（存 `[String]`）；`Weekday` 之外 `Event.formattedDate()` 也改静态 formatter。
8. 把 `PreferenceKey` 的 4 个共享 key 改成 `= WidgetAppGroup.Key.*`（`PreferenceKey.swift:52,54,58,86`）。
9. 删掉无 target 归属的 `SwiftyRSA_Src` 与 `Recovered References` 的 26 条悬空引用，或注明「历史参考，未参与编译」；同步 README 的「RSA 相关源码」描述。
10. 加一个小型 `PrivacyInfo.xcprivacy`（UserDefaults `CA92.1`）并核对 Organizer Privacy Report；顺手把测试 target 的 18.5 对齐 App 的 17.0。
11. 给 `BGTaskScheduler.shared.register` 的 Bool 返回值做 `assert`/日志；`scheduleNext()` 目前在成功抓取后才调用（`ElectricityView.swift:464`），失败路径也应重排。

## 其它 P2 / 待确认

- **ATS 例外偏宽（P2，安全，待确认）**：`Info.plist:13-79` 对 7 个域名 `NSExceptionAllowsInsecureHTTPLoads=true` 且 `NSIncludesSubdomains=true`，其中 `byjxyt.hzau.edu.cn`、`jwgl.hzau.edu.cn` 走 http（`SchoolDirectAPI.swift:58,70-71`），CAS ticket/教务 Cookie 会在明文链路上传输。若学校只提供 HTTP 则属已知约束；建议收窄到确切 host、去掉不必要的 `www.moe.gov.cn` 子域例外、在 README 记录风险。
- **IAP / 订阅**：`IAPWidgetSync` 双写（CQ-13）；订阅状态同时写 `UserDefaults.standard` 旧 key 与 App Group。
- **`ClassroomQueryBar.performSearch` 无并发保护**（`ClassroomQueryBar.swift:104-138`）：`.onChange(of: query.selectedDate)`（:100）连续改日期时多个 `Task` 并行，后返回的旧响应可能覆盖新查询；建议加 requestID（`AcademicView` 已有类似 `focusedID` 模式）。
- **`ImageCropperView` 裁切矩形未 clamp 到图片范围**（`ImageCropperView.swift:264-271`）：缩放/边界浮点误差可能使 `cropping(to:)` 出界返回 nil（`cropAndDismiss` 静默 dismiss）；建议 `rect.intersection(imageBounds)` 并校验 `!rect.isEmpty`。
- **`@AppStorage` 每处一个 UserDefaults 观察者**：`appTextOpacity()` 被 73 处调用（`AppearanceOpacity.swift:6`），每处都注册 `@AppStorage`；低端机滚动大列表时可能产生额外 body 重算，建议用单一环境值或 Observable 聚合。待 Instruments 确认。
- **`ImageCropperView` 双指缩放无 VoiceOver 替代**（无 `accessibilityAction`，全仓 0 处）：VoiceOver 用户无法调整裁剪。
- **`testSchoolDataQueryDoesNotShowInlineDisclaimer`**（`shishanyouniUITests.swift:120-140`）基本只做截图与否定断言，不验证结果；`testLaunchPerformance` 忽略度量结果（Xcode 模板）。
- **`README` 与 `PaletteKit` README 的「最低 iOS 16」与当前工程 17.0 不一致**（`Packages/PaletteKit/README.md:6-9`；`xcodebuild -showBuildSettings` 解析 App target 17.0）。
- **`UserDefaults` 分布**：`@AppStorage` 77、`UserDefaults` 125 行；大部分集中，但 `Account` 的 `StorageKey`（`Account.swift:8`）、`HomeLayer.storageKey`、`PaletteTheme.storageKey` 等仍在 `PreferenceKey` 之外（`PreferenceKey` 注释声称「所有用户偏好」）。建议或在文档说明，或收口。

## 值得肯定

- 目录约束真实落地：`SchoolDirectAPI` / `ShishanyouniAPI` / `PreferenceKey` / `SchoolCalendar` / `HTTPForm` 集中且注释充分；代码与 `docs/code-organization.md` 基本一致（Views 直接发请求的例外仅 WebView 等 5 个文件）。
- 测试质量好的部分很扎实：AcademicStore 41 个、CurriculumSemester 31 个；覆盖去重/迁移/学期边界/跨来源；Palette 的 4.5:1 对比度与 OKLab 色差有断言；Liquid Glass 做了像素 alpha 与层级测试；无 `try!`/`as!`/`fatalError`。
- 离线验证思路很实用：5 个 `xcrun swiftc` 脚本无需模拟器即可跑，本轮全部通过（palette 13 套配色、home-order 13、home-stack 22、authorization 4、V3 20 项）。
- 隐私与安全基础不错：密码存 Keychain 而非 UserDefaults；`PublicKeys` 分服务维护；日志未打印密码/token 明文；AI-Chibi、ColorBrewer、PaletteKit 的授权文件都在（`ThirdPartyNotices/`、`PaletteKit-LICENSE.txt`、`PaletteView.swift:207-214`）。
- 已做了部分无障碍考虑：大多数图标按钮有 label（49 处），`SearchButton` 单独传 VoiceOver 标题，`GradeResults` 等用 `dynamicTypeSize`，`accessibilityReduceMotion`/`ReduceTransparency` 有处理。
- 中文文案、无远程后端属产品既设，本报告未作为缺陷。

## D. 可新增的功能 / UX 增强（小而可行）

1. **本地学习数据备份与恢复（导出 JSON）**：把学业 `user.academic`、课表 `CurriculumStore`、个人日程 `EventStore`、校历与主要偏好导出成一个带版本号的 JSON（ShareLink/文件选择导入），导入前预览差异并校验。数据全在本地（`AcademicStore.swift:51`、`CurriculumStore.swift:20`、`EventStore`），换机/重装即丢是当前真实风险；可复用现有 Codable 模型与迁移测试。
2. **「连接与诊断」设置页**：汇总各学校服务的最近成功时间、当前会话是否有效、上次错误（可一键重试/清除会话），并导出脱敏诊断日志；配合 CQ-3/5/6 的会话层，把「为什么突然要重新登录 / 一直转圈」变成用户看得懂的 3 个状态。
3. （可选）**无障碍字号预览**：设置页提供「大字号预览」，提前发现固定 42pt 查询栏/固定字号文本的裁切（配合 CQ-14）。

---

*报告路径：`docs/audit/core-quality.md`。未修改任何源代码、测试、配置或其他人的报告。*
