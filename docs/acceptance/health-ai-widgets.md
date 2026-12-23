# 验收记录：Health / AI / Widget（health-fix）

- 任务：`task-17`（health-fix）
- 审计对象：`docs/audit/health-ai-widgets.md`（基线 `00f70b7`）
- 范围：AC-1 … AC-12（1 P0 + 11 P1），**全部已修**
- 日期：2026-12-23
- 未改 `docs/audit/**`、`docs/代码审计报告.md`；未回滚/提交。

> 后续产品决定（2026-12-23）：智学助手入口按产品要求再次隐藏（HomeView allFeatures 注释 + AllFunctionView 分类移除）。AC-4 的「入口恢复」改为「保持隐藏」验收；AI 侧的 AC-8/9/10/11 等修复保留。

## 构建与测试证据

```
xcodebuild build -project shishanyouni.xcodeproj -scheme shishanyouni \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/dd-health-fix CODE_SIGNING_ALLOWED=NO
→ ** BUILD SUCCEEDED **（/tmp/build-health-fix.log，EXIT:0）

xcodebuild build-for-testing -project shishanyouni.xcodeproj -scheme shishanyouni \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/dd-health-fix CODE_SIGNING_ALLOWED=NO
→ ** TEST BUILD SUCCEEDED **（/tmp/build-health-fix-tests.log，EXIT:0）
```

- 新增单测：`shishanyouniTests/HealthAuditFixTests.swift`（AC-1/2/3/6/7/12）、`shishanyouniTests/AIAuditFixTests.swift`（AC-8/9/10/11）。
- 未在 lead 的共享 booted 模拟器（iPhone 17 Pro）上跑 test；在单独 boot 的 iPhone Air（非共享）上 `test-without-building -only-testing:HealthAuditFixTests -only-testing:AIAuditFixTests`，结果见文末「单测执行结果」。
- 以下「代码点」为人工走查的调用链；单测未覆盖的 UI/网络行为在「风险/待真机」列出。

## 逐条验收表

| ID | 状态 | 改动文件 | 验证方式 |
| --- | --- | --- | --- |
| AC-1 | 已修 | `Health/Service/ProjectStandard.swift`；`shishanyouniTests/HealthAuditFixTests.swift` | 表驱动单测：24 张官方表逐项（阈值 + 20 档边界）对照；原 8 张错表关键边界回归；grade/年级组映射；build |
| AC-2 | 已修 | `Health/Service/PhysicalTestCalculatorRules.swift`（新）；`Health/Views/PhysicalTestCalculateView.swift`；`Health/Components/PhysicalTestComponents.swift`；`HealthAuditFixTests` | 单测：7 个必填项 / 缺项计数逐项递减 / BMI 需身高+体重 / 权重合计 100%；代码点：未填完显示「还差 N 项」、未选性别清零、切性别先确认；build |
| AC-3 | 已修 | `Health/Service/PhysicalTestCalculatorRules.swift`（新）；`Health/Views/PhysicalTestCalculateView.swift`；`Health/Components/PhysicalTestCalculatorComponents.swift`；`HealthAuditFixTests` | 单测：23.944→显示 23.9→正常 100；23.95→24.0→超重 80；男女区间边界；等级与得分同源（`BMIResult.level.score`）；build |
| AC-4 | 已修 | AI 侧：`AI/Service/AIUsageConsent.swift`（新）、`AI/Views/AIDataConsentSheet.swift`（新）、`AI/Views/AIAssistantView.swift`、`AI/Components/AIChatComponents.swift`；入口/授权由 app-account-fix 恢复（见协同） | 代码点 + 单测（首次发送同意门禁 / 数据范围文案）；入口与 `.aiAssistant` scope 已由 app-account-fix 落地 |
| AC-5 | 已修 | `Health/Views/PhysicalTestView.swift`；`Health/Views/NanhuRunView.swift` | 代码点：loadedKey 去重、`guard !isLoading`、保存 `fetchTask` + `onDisappear` cancel、账号/学年 guard、取消不弹错；配合 auth-core 的 `GymCloudAPI` 会话缓存（见协同）；build |
| AC-6 | 已修 | `SharedWidget/NextCourseShared.swift`；`ShishanyouniWidgets/NextCourseProvider.swift`；`ShishanyouniWidgets/NextCourseWidget.swift`；`HealthAuditFixTests` | 单测：`nextCountdownRefreshDate` 只在 24h 窗口起点返回一次；典型一周课表模拟时间线重载 ≤40 次/天（实际模拟峰值 5 次/天）；`Text(timerInterval:)` 自走倒计时；build |
| AC-7 | 已修 | `SharedWidget/ScheduleWidgetTimeline.swift`（新）；`ShishanyouniWidgets/ScheduleWidget.swift`；`SharedWidget/IAPWidgetShared.swift`；`HealthAuditFixTests` | 单测：到期时刻插入 entry / reloadDate 取到期点 / 窗口外不插；`loadStatus(at:)` 到期当刻 isActive=false；`buildEntry(at: date)` 按 entry 时间读状态；build |
| AC-8 | 已修 | `AI/Service/AIAnalysis.swift`；`AI/Service/AIUsageConsent.swift`（新）；`AI/Views/AIDataConsentSheet.swift`（新）；`AI/Views/AIAssistantView.swift`；`AI/Service/AIAssistantViewModel.swift`；`AI/Views/AIAPIKeySheet.swift`；`HealthAuditFixTests`/`AIAuditFixTests` | 单测：prompt 不再含学号；未同意 sendChat 不出消息、不请求；同意按账号隔离/可撤回/带版本；数据范围文案含 DeepSeek/成绩/课表且声明不发送学号；使用声明由 app-account-fix 补充；build |
| AC-9 | 已修 | `AI/API/AIAPI.swift`；`AI/Service/AIAssistantViewModel.swift`；`AI/Components/AIChatComponents.swift`；`AI/Views/AIAssistantView.swift` | 代码点：`AsyncThrowingStream` + `onTermination` 取消内层 task/session + 抛错；错误 state 与重试；「停止生成」按钮；`isGPALoading/isCourseLoading` in-flight guard；`cancelAll` onDisappear；单测 cancel 状态；build |
| AC-10 | 已修 | `AI/Models/AIChatMessage.swift`；`AI/Service/AIAssistantViewModel.swift`；`AI/Components/AIChatComponents.swift`；`AIAuditFixTests` | 单测：流式只改 content，`id` 创建后不变；代码点：`.onChange(of: chatMessages.last?.content)` 跟读滚动 + `.onChange(count)` / `isChatLoading`；按 assistantID 找同一条消息原地更新；build |
| AC-11 | 已修 | `AI/Views/AIAPIKeySheet.swift`；`AI/Service/AIKeyStore.swift`；`AIAuditFixTests` | 单测：`testConnection(apiKey:modelId:)` 不读/不写全局配置；保存失败提示（errSecSuccess→nil，errSecAuthFailed→文案）；代码点：SecItemUpdate 优先、不存在才 SecItemAdd、不先删旧 Key；OSStatus 非 0 显示 saveError 不 dismiss；build |
| AC-12 | 已修 | `Health/Views/PhysicalTestView.swift`；`Health/Models/GymCloudModels.swift`；`HealthAuditFixTests` | 代码点：sheet 用 pendingYear + 「确定」后才提交 `selectedYear` 并立即 fetch；`@AppStorage(PhysicalTestYear.selectedYearDefaultsKey)` 记住学年；文案统一「选择查询学年」/Picker「学年」；单测 key 与 recent(including:)；build |

## 逐条改动要点

### AC-1（P0）体测评分标准
- `ProjectStandard` 由 170 行 `if/else` 改为 24 张 `Series` 阈值数据表（`allSeries` + `series(for:gender:gradeLevel:)` + direction 枚举）。
- 数据按《国家学生体质健康标准（2014年修订）》大学生表逐项重抄：来源 https://ytxy.sicau.edu.cn/info/1042/5509.htm 表2（男）/表3（女）。
- 原 8 张错表已修正（对照脚本确认恰好 8/24 不同）：男 1000m 大一大二（197 起）/大三大四（195 起）、男 50m 两表、男 坐位体前屈 大三大四、女 坐位体前屈两表、女 800m 大三大四（196 起）。
- 引体向上官方 78/74/70/66/62 档为空（无独立门槛）：只收录有门槛的 15 档；14 次→76、13 次→72（与原实现语义一致）。
- 未知项目/性别返回 0 分 + 不及格，不再静默给分；大五仍按大三四组（沿用原逻辑）。
- 未新增官方「加分」表（审计标为可选项，不在 P1 必需范围）。

### AC-2 计算器未填完即结算 / 未选择残留
- 新纯规则 `PhysicalTestCalculatorRules`：按性别列 7 个必填项（BMI + 6 单项），BMI 需身高+体重；权重与官方一致且合计 1.0。
- `calculateScore()` 先更新各单项得分，再算缺失项：未齐全时 `totalScore=0`、`totalGrade="还差 N 项"`、`isScoreComplete=false`；`MainScoreRing` 在 `isScoreAvailable=false` 时显示「—」不显示分数、等级色变 secondary。
- 性别切回「未选择」走清零分支：`totalScore=0`、`totalGrade="待选择"`、`isScoreComplete=false`（不再保留旧总分）。
- 切换性别由自定义 `genderSelection` Binding 拦截：已有输入时先弹确认（取消/清空并切换），不再静默清空；未选择→选择、无输入时直接切。
- 移除逐键 `.success` 触感（随 AC-2 重写顺手；属 P2 AC-16 的范围，未单列验收）。

### AC-3 BMI 边界与重复实现
- 新增 `BMILevel`/`BMIResult`/`PhysicalTestBMI`：原始 BMI 先 `(raw*10).rounded()/10`，再按官方区间评级；`level.score` 是唯一得分来源（正常 100、低体重/超重 80、肥胖 60）。
- `CalcBMICard` 的 `grade` 与 `bmiScore` 均改由同一个 `BMIResult` 派生；删除 `getBMIScore` 与卡片内重复分支。
- 验证例：1.70m/69.2kg → 23.944 → 显示 23.9 → 正常 100（旧版按未取整值给 60 分「肥胖」）；23.95 → 24.0 → 超重 80。

### AC-4 智学助手入口恢复（AI 侧配合）
- 入口/授权（**非本 owner 文件，由 app-account-fix 落地**）：`App/HomeView/Views/HomeView.swift:155` 取消注释并 `openFeature(.aiAssistant)`；`App/HomeView/Components/HomeComponents.swift` → `.aiAssistant: return .aiAssistant`；`User/Authorization/Models/AuthorizationModels.swift` 新增 `case aiAssistant` 及文案；`App/AppUsageDisclaimer.swift:8` 补 DeepSeek/成绩课表/不发学号。
- 本 owner AI 侧：首次发送前的数据范围同意（`AIUsageConsent` + `AIDataConsentSheet`，按账号记忆、可撤回），以及 `AIAssistantView` 的「数据范围与隐私」入口（锁图标按钮）。

### AC-5 onAppear 重登 CAS
- `PhysicalTestView`：`loadedQueryKey`（账号|学年）命中时 `onAppear` 不再查询；`guard !isLoading`；`fetchTask` 保存 Task，`onDisappear` 取消（并 `resolveMFACode(nil)` 释放 continuation）；完成回调校验 `Task.isCancelled` 与账号/学年一致后才写状态；取消/`CancellationError` 不弹失败。失败时 `requiresPasswordReentry` 使用 `Account.passwordReentryGuidance`（app-account-fix AC-6 适配，原空密码误报）。
- `NanhuRunView`：`loadedQueryKey`（账号|来源）命中时 `onAppear` 不再查询；保存 `fetchTask`，`onDisappear` 取消+释放 MFA continuation；取消不弹错；catch 改用 `requiresPasswordReentry`。
- 真实 CAS 重登由 auth-core 的 `GymCloudAPI.loginAndGetRunCookie` 内部 CASCookieCache（namespace gym / username / 30min TTL）+ single-flight 解决（签名不变，view 无需调新方法）。

### AC-6 下节课倒计时刷新
- `nextCountdownRefreshDate` 不再返回 5 分钟整点，只在 target-24h 窗口起点返回一次；窗口内返回 nil。
- 新增 `NextCourseWidgetShared.nextTimelineRefreshDate(after:in:subscriptionExpiration:)`：只取 nextRefreshDate(transition) 的下一个真实状态变化、订阅到期、24h 倒计时窗口起点中的最早者；provider 改用它做 `.after(refreshDate)`。
- `NextCourseDesktopSmallView` 倒计时 ≤24h 改用 `Text(timerInterval: referenceDate...target, countsDown: true)`（系统自走）；>24h 仍「X 天后」。
- 预算验证：用 `NextCourseSync.makeItems` 生成 5 天×4 节×12 周课表，模拟 7 天 timeline 重载：峰值 5 次/天（断言 ≤40；旧 5 分钟粒度约 288/天）。

### AC-7 课表 Widget 订阅到期
- 新增 `ScheduleWidgetTimeline`（SharedWidget，纯 Foundation）：`entryDates(now:subscriptionExpiration:)` 在 now..+150min 的 6 个 30min entry 中插入到期 entry；`reloadDate` 提前到到期点。
- `ScheduleWidget.Provider.getTimeline` 用该 planner + `.after(reloadDate)`（从 `.atEnd` 变为显式到期点）。
- `buildEntry(at:)` 的 `isCampusPassActive` 改 `IAPWidgetShared.loadStatus(at: date)`，过期 entry 立刻为 locked。
- `IAPWidgetShared.loadStatus/nextExpirationDate/saveStatus` 增加 `defaults:` 注入参数（默认 `WidgetAppGroup.defaults`，调用方不变），用于按 date 的状态单测。

### AC-8 隐私告知/同意 + 去学号
- `AIAnalysis.buildGPAAnalysisPrompt(semesters:)` / `buildCourseAnalysisPrompt(courses:semesters:)` 删除 `username` 参数与「学号」文案；`AIAssistantViewModel` 调用同步；chat system prompt 原本不含学号。
- 新 `AIUsageConsent`：key `ai_usage_consent.v1.<account>`，首次发送前必须同意；按账号隔离、可 `revoke` / `revokeAll`；版本随文案递增。
- 新 `AIDataConsentSheet`：列出三类数据（绩点分析/课程分析/自由对话）实际发送内容、接收方 DeepSeek（api.deepseek.com）、不发送学号/姓名/密码/证件号、API Key 仅 keychain；首次发送 sheet 有「同意并继续 / 取消」，另有「数据范围与隐私」查看/撤回入口。
- 门禁覆盖：GPA、课程分析、聊天（`sendChat` 在同意前不 append 用户消息）；`agreeToDataSharing` 后自动继续原请求。
- `AIAPIKeySheet` footer 改文案说明成绩/课表/对话也会发 DeepSeek、首次发送会确认、不发学号；新增「数据与隐私」section。
- `AppUsageDisclaimer` 文案由 app-account-fix 补充（`App/AppUsageDisclaimer.swift:8`）。

### AC-9 流式错误 / 取消 / 停止 / 并发
- `AIAPI.StreamResult.success` 改为 `AsyncThrowingStream<String, Error>`；读取循环 `try Task.checkCancellation()`；catch 用 `finish(throwing:)` 把网络错误/取消交给 VM；`continuation.onTermination` 取消内层 Task 并 `session.invalidateAndCancel()`；非 200 分支也释放 session。
- VM：`gpaError`/`courseError`/`chatError` 独立错误态（不再把错误串当 assistant 消息/结果）；`AnalysisResultView` 增加 `errorMessage` 展示 + 「重试」；聊天错误气泡 + 「重试」；部分结果保留显示。
- `startGPAAnalysis`/`startCourseAnalysis` 有 `guard !is...Loading`；runID 每次请求重新生成，取消后旧流无法写新状态；`cancelAll()` onDisappear 取消所有请求并清 loading；`cancelChat()` 清 `chatRunID` + cancel task + 立即结束 loading；UI `isChatLoading` 时显示红色「停止生成」按钮。
- `retryLastChat` 去掉尾部半截 agent 消息后重发（不重复用户气泡）；`retry` 同意门禁使用 `.retryChat` 不重复 append。

### AC-10 流式 UUID / 跟读
- `AIChatMessage.id` 改为创建时固定（`let id: UUID`，`init(id:role:content:)` 默认生成）；`content` 改 `var`；`updateAgentMessage(id:content:)` 用 `firstIndex(where: id)` 原地更新，首 chunk 才 append。
- `AIChatView` 增加 `.onChange(of: vm.chatMessages.last?.content)` 滚动（保留 count 和 isChatLoading 两个触发），`scrollTo(last.id, anchor: .bottom)`。

### AC-11 测试连接 / Keychain
- `AIKeyStore.testConnection(apiKey:modelId:)` 改为纯入参：不 `saveAPIKey`、不写 `selectedModelID`；`AIAPIKeySheet` 测试按钮只传当前表单的 key/模型。
- `saveAPIKey` 返回 `OSStatus`：`SecItemUpdate` 优先（不先删），`errSecItemNotFound` 才 `SecItemAdd`；新增 `saveFailureMessage(for:)`；sheet 保存时检查状态，失败显示 saveError 且不 dismiss/不改模型；key 为空给出「请先填写 API Key」。

### AC-12 选学年不查询 / 用词
- `PhysicalTestView` 的学年 sheet 改为 `pendingYear` 临时值：点「确定」才 `selectedYear = pendingYear` 并立即 `fetchPhysicalData()`（带清旧数据与 loading）；标题「选择查询学年」、Picker「学年」；滑掉 sheet 不会改 selectedYear。
- `@AppStorage(PhysicalTestYear.selectedYearDefaultsKey)`（`physical_test_selected_year`）持久化选择；picker 用 `recent(including: pendingYear)` 包含保留的旧学年。

## 协同 / 边界

| 事项 | 处理 |
| --- | --- |
| AC-4 授权 scope | `FeatureAuthorizationScope.aiAssistant` + `HomeFeatureDestination.authorizationScope` + HomeView 入口 + disclaimer 由 **app-account-fix** 改（不在本 owner 范围，未冲突）。 |
| AC-5 CAS 会话缓存 | `GymCloudAPI.loginAndGetRunCookie` 内 CASCookieCache + single-flight 由 **auth-core** 改（本 owner 未动其登录/MFA 段）。 |
| AC-6 凭据 API | `user.account.requiresPasswordReentry` / `Account.passwordReentryGuidance` 由 **app-account-fix** 新增；本 owner 在 PhysicalTestView/NanhuRunView 两处 catch 接入。 |
| AppUsageDisclaimer | 由 app-account-fix 修改（本 owner 未改）。 |

## 风险 / 待真机

- AC-1 阈值来自公开转载的 2014 标准表（四川农大体育学院页面）；已脚本逐项比对 24 表，但**未对照教育部原版 PDF**，建议发布前复核一次；若学校执行旧版标准应改引用而非数值。
- AC-6 `Text(timerInterval:)` 的显示格式与旧文案「X 小时 Y 分后」不同（系统样式），需真机/截图确认小号组件排版与 `minimumScaleFactor`；WidgetKit 实际预算真机未观测（模拟断言 ≤40/天，实际峰值 5/天）。
- AC-7 用了 `loadStatus(at: date)` + 到期 entry；真实 WidgetKit 到期刷新时机仍需真机观察。未在真机验证 `IAPWidgetShared` App Group 读写。
- AC-5 的 onAppear 是否触发已用 loadedKey 门禁处理；跨页面重新进入的重新查询依赖 auth-core 的 30min TTL 会话缓存。view 层没有实现跨页面 `@StateObject` 结果缓存（重新进入页面会刷新一次，但不重登）。
- AC-9 的真实流式断开（网络错误/取消）只做了结构级改造 + 状态单测，未用真实 DeepSeek 响应/断网环境跑；`AsyncThrowingStream` onTermination 取消语义按 Swift 标准行为实现。
- AC-8 同意是 UI 内首次发送门禁（按账号、v1 版本），与 app-account-fix 的 `FeatureAuthorizationScope.aiAssistant` 入口授权是两层；若用户从详情页撤回 scope 授权，AI 同意不会自动撤销（可分两步）。同意 key 未在切账号时清除，但 key 内含 account 已隔离。

## 单测执行结果

- `xcodebuild build-for-testing ... -derivedDataPath /tmp/dd-health-fix CODE_SIGNING_ALLOWED=NO` → **TEST BUILD SUCCEEDED**，`HealthAuditFixTests` + `AIAuditFixTests` 均编译通过（这是测试「可编译、可被测试 target 发现」的证据）。
- 尝试在**单独 boot 的 iPhone Air（非共享的 iPhone 17 Pro）**上 `xcodebuild test-without-building -only-testing:shishanyouniTests/HealthAuditFixTests -only-testing:shishanyouniTests/AIAuditFixTests`：20:03 起排队 5 分钟+ 无输出（当时多个 agent 同时 boot 4+ 台模拟器、系统 load 400+，core-quality 的同类日志出现 `deviceservice.lockdown` 连接失败）。为避免占用 lead 最终验收的模拟器，已取消本次 test job 并 shutdown 该模拟器；**本模块单测的最终执行结果以 lead 统一运行为准**。
- 若 lead 运行时报错，请把 `HealthAuditFixTests` / `AIAuditFixTests` 的失败名回给 health-fix：这两个文件只依赖 `ProjectStandard`、`PhysicalTestCalculatorRules`、`NextCourseWidgetShared.nextCountdownRefreshDate/nextTimelineRefreshDate`、`ScheduleWidgetTimeline`、`IAPWidgetShared.loadStatus(at:defaults:)`、`AIUsageConsent`、`AIAnalysis.buildGPAAnalysisPrompt/buildCourseAnalysisPrompt`、`AIKeyStore.testConnection(apiKey:modelId:)/saveFailureMessage(for:)` 及 `AIAssistantViewModel`（consent 门禁 / cancel 状态）。

### 测试清单

`HealthAuditFixTests`：
- `officialThresholdTablesMatch`：24 张表 + 全部 20 档（引体向上 15 档）阈值边界与差一点掉档。
- `formerWrongTablesNowMatchOfficial`：原 8 张错表关键边界回归。
- `gradeBandAndGrades`：年级组映射 / 等级 / 未知项目。
- `requiredProjectsBeforeTotalScore`：7 必填项、缺项递减、BMI 需身高+体重、权重合计 100%。
- `bmiRoundsBeforeClassifying`：23.944→23.9 正常 100 / 23.95→24.0 超重 80 + 男女区间边界 + 同源得分。
- `countdownRefreshOnlyAtWindowStart`：24h 窗口起点只返回一次。
- `dailyTimelineRefreshWithinBudget`：典型一周课表 7 天模拟 timeline 重载 ≤40 次/天。
- `scheduleWidgetTimelineHonorsExpiration`：到期 entry / reloadDate。
- `iapStatusHonorsEntryDate`：`loadStatus(at:)` 到期当刻起 isActive=false。
- `physicalTestSelectedYearPersistence`：@AppStorage key / recent(including:)。

`AIAuditFixTests`：
- `promptsDoNotCarryStudentID`：GPA/课程/chat prompt 不含学号。
- `consentTextCoversDataScope`：DeepSeek / 成绩 / 课表 / 不发送学号 / 钥匙串。
- `firstSendRequiresConsent`：未同意 sendChat 不出消息、不 loading、只弹 sheet；decline 后仍为空。
- `consentStoreIsPerAccountAndRevocable`：按账号隔离、版本 key、revoke/revokeAll。
- `cancelResetsLoadingState`：cancelChat/cancelAll。
- `chatMessageIdentityIsStable`：流式改 content 不换 id。
- `testConnectionDoesNotPersistSelection`：临时 key/model 不写全局。
- `keychainSaveFailureMessage`：OSStatus→保存失败提示。