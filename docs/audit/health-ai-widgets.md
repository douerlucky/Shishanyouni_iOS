# 健康 / 智学助手 / 小组件 代码审计（health-ai-widgets）

> 审计范围：`shishanyouni/Health/**`、`shishanyouni/AI/**`、`SharedWidget/**`、`ShishanyouniWidgets/**`、`shishanyouni/App/Widgets/**`。

## 0. 范围、方法与未覆盖

- **范围（全量 36 个 Swift 文件，6,499 行）**：`shishanyouni/Health` 11 文件 2,465 行；`shishanyouni/AI` 10 文件 1,319 行；`SharedWidget` 5 文件 737 行；`ShishanyouniWidgets` 6 文件 1,553 行；`shishanyouni/App/Widgets` 4 文件 425 行。范围内每个 Swift 文件均完整 read 过（含上下文），并另读了调用点：`App/HomeView/Views/HomeView.swift`（AI 入口与 Health 导航）、`App/MainTabView.swift`、`User/Account/Models/StudyPeriod.swift`、`Curriculum/Models/CurriculumClassSchedule.swift`、`App/shishanyouniApp.swift`（前台同步）、`User/Account/ShishanyouniBackend/Service/ShishanyouniV3Session.swift`、`App/AppUsageDisclaimer.swift`、`shishanyouniTests/SharedRulesTests.swift` 等。
- **方法**：逐文件 read + 交叉 grep 调用链/符号使用；对 `ProjectStandard.score` 的 24 张（性别×年级组×项目）阈值表做脚本化对照，基准是《国家学生体质健康标准（2014年修订）》公开评分表（[四川农业大学体育学院转载页](https://ytxy.sicau.edu.cn/info/1042/5509.htm)，并以华中科技大学体育部 PDF 片段交叉核对 1000m 首档）。未编译、未运行 App/Widget。
- **未覆盖**：模拟器/真机运行表现（WidgetKit 实际刷新预算与节流、深色模式、VoiceOver、最大动态字体）；真实学校 HTML 响应与真实 DeepSeek 响应；`onAppear` 在导航返回时的实际触发次数、`PhysicalTestView` 嵌套 `NavigationStack` 的运行时观感；AI 入口被注释是否是有意下线（无 commit 说明）。相关内容在文中标「待确认」。本次未修改任何源码/配置，只写本报告。

## 1. Top findings（P0 / P1）

| ID | Severity | 类别 | 标题 | 证据（file:line） | 一句话建议 |
| --- | --- | --- | --- | --- | --- |
| AC-1 | **P0** | A/B 正确性 | 体测评分标准 8/24 张表与所引官方 2014 表不一致 | `shishanyouni/Health/Service/ProjectStandard.swift:41,55,82,86,119,123,153`；`shishanyouni/Health/Components/PhysicalTestComponents.swift:5` | 按官方表重建阈值数据表并逐行测试（男 1000m 100 分应为 3'17"，代码是 3'27"） |
| AC-2 | P1 | A 状态/正确性 | 体测计算器未填完就给「不及格」；切回「未选择」后保留旧总分 | `shishanyouni/Health/Views/PhysicalTestCalculateView.swift:128,312-357` | 必填项齐全才结算并显示等级；未选性别时清零总分 |
| AC-3 | P1 | A/B 正确性 | BMI 未按显示精度取整即比较，23.9–24.0 边界落入「肥胖/60 分」；BMI 逻辑重复两份 | `shishanyouni/Health/Views/PhysicalTestCalculateView.swift:40-49,330,370-381`；`shishanyouni/Health/Components/PhysicalTestCalculatorComponents.swift:199-256` | 抽一个 BMI 纯函数，先 `rounded(1)` 再评级；score 与 grade 同源 |
| AC-4 | P1 | A/C 可发现性 | 智学助手入口被注释，当前不可达，1.3k 行 AI 代码成死功能 | `shishanyouni/App/HomeView/Views/HomeView.swift:162-164,298,417-418` | 确认是否有意下线：恢复入口（补授权/隐私）或删除/标注 |
| AC-5 | P1 | A/B 性能/流程 | 体测/环湖跑每次 onAppear 都完整重新登录 CAS（可能再弹 MFA），返回计算器即重来 | `shishanyouni/Health/Views/PhysicalTestView.swift:251-254,339-391`；`shishanyouni/Health/Views/NanhuRunView.swift:98-101,124-156`；`shishanyouni/Health/API/GymCloudAPI.swift:201-274` | 缓存本次会话结果/按年按需刷新；加 loading guard 与 Task 取消 |
| AC-6 | P1 | B 性能/可靠性 | 下节课倒计时从 24 小时前起每 5 分钟刷新一次 timeline（≈288 次/天），超 WidgetKit 预算 | `SharedWidget/NextCourseShared.swift:189-202`；`ShishanyouniWidgets/NextCourseProvider.swift:76-90`；`ShishanyouniWidgets/NextCourseWidget.swift:146-162` | 用 `Text(timerInterval:)` 自走倒计时，或把刷新降到 30 分钟粒度 |
| AC-7 | P1 | A/B 一致性 | 课表 Widget 未安排订阅到期刷新，过期后仍展示课表最多 2.5 小时 | `ShishanyouniWidgets/ScheduleWidget.swift:55-67,87`；`SharedWidget/IAPWidgetShared.swift:65-76` | `buildEntry(at:)` 按 date 读状态，并把 `nextExpirationDate` 纳入 timeline policy |
| AC-8 | P1 | A 隐私 | 学号+全部成绩+课表发送给第三方 DeepSeek，没有明确告知/同意；学号非必需 | `shishanyouni/AI/Service/AIAnalysis.swift:45,57,69,77-82,125-129`；`shishanyouni/AI/Views/AIAPIKeySheet.swift:44`；`shishanyouni/App/AppUsageDisclaimer.swift:8` | 首次发送前展示「将上传哪些数据」并确认；去掉学号；补隐私说明 |
| AC-9 | P1 | B 可靠性 | AI 流式错误被吞、取消无效、无停止按钮（`cancelChat` 未接线） | `shishanyouni/AI/API/AIAPI.swift:82-127`；`shishanyouni/AI/Service/AIAssistantViewModel.swift:128-157,172-176`；`shishanyouni/AI/Components/AIChatComponents.swift:192-203` | AsyncStream `onTermination` 取消内层 Task，显式错误态，暴露「停止」，guard 并发 |
| AC-10 | P1 | A/B 流式 UX | 流式回答每个 chunk 都重建 UUID，且只监听消息条数变化，界面不跟读 | `shishanyouni/AI/Models/AIChatMessage.swift:7`；`shishanyouni/AI/Service/AIAssistantViewModel.swift:160-169`；`shishanyouni/AI/Components/AIChatComponents.swift:145-171` | 固定消息 id；按最后一条 content 变化滚动 |
| AC-11 | P1 | A 可靠性 | 「测试连接」先覆盖已保存 Key/模型，取消不回滚；Keychain 保存失败静默（先删后加） | `shishanyouni/AI/Views/AIAPIKeySheet.swift:76-87`；`shishanyouni/AI/Service/AIKeyStore.swift:53-67` | 测试用临时 key，点保存才落盘；用 SecItemUpdate/检查 OSStatus 并提示 |
| AC-12 | P1 | A 一致性 | 体测选择学年后不查询，页面仍显示旧学年数据；选择器却叫「切换查询学期」 | `shishanyouni/Health/Views/PhysicalTestView.swift:255-258,298-317,117,354` | 选择即查询（或 sheet 内放查询按钮）；统一「学年」用词，记住选择 |

## 2. 详细正文（P0 / P1）

### A/B 正确性与用户流程

#### AC-1（P0）体测评分标准 8/24 张表与所引官方 2014 表不一致
- **现状**：`ProjectStandard.score(for:value:gender:gradeLevel:)` 把全部阈值写成一长串 `if/else`（`ProjectStandard.swift:31-158`）。把 24 张「性别×年级组×项目」表逐项对《国家学生体质健康标准（2014年修订）》公开评分表，**8 张存在不一致**：男 1000m 大一大二 100 分给 207 秒（3'27"），官方 197 秒（3'17"），20 档错 19 档（`:82`）；男大三 100 分 210s vs 195s（`:86`）；男 50m 从 85 分档起整体下移（大一 85 给 7.1，官方 7.0，`:41`；大一/大三各 11/20 错）；男大三坐位体前屈前四档 26.1/24.2/22.3/20.3，官方 25.1/23.3/21.5/19.9（`:55`）；女坐位体前屈两组 20/20 档全错（`:119,:123`）；女大三 800m 20/20 错（100 分给 200s，官方 196s，`:153`）。
- **为什么是问题**：这是计算器自称依据的标准（`PhysicalTestCalculateView.swift:92-98` 引 `PhysicalTestComponents.swift:5` 的 2014 修订标题），用户拿它估分，算出的等级/总分与学校实际执行不符，属正确性问题；引用的标准与数值也对不上。
- **建议**：把阈值抽成数据表（项目×性别×组别 → [(分数,阈值)]），按官方表修正这 8 张，再写遍历全部表项的单元测试（对照表驱动数据）；可顺带补官方「加分」表（目前没有）。
- **影响/成本**：只改 `ProjectStandard.swift` + 新增测试，无数据迁移。**置信度：高**（脚本对照公开表；建议再以教育部原表核对一次）。

#### AC-2（P1）计算器未填完就结算，且切回「未选择」后总分残留
- **现状**：`calculateScore()` 直接 `currentTotal` 求和后写 `totalGrade = totalGrade(score: currentTotal)`（`PhysicalTestCalculateView.swift:355-356`）；没填的项按 0 计，BMI 的 15% 也始终加（`:330-331`）。只选性别未输入 → 0 分「不及格」；只填肺活量 100 分 → 总分 15 分「不及格」。
- **状态残留**：性别 `.onChange` 调 `resetAndCalculate()`（`:128`），清空 `details` 后调 `calculateScore()`；但此时 `gender == "未选择"`，`:325` 的 `guard ... else { return }` 先返回，`totalScore/totalGrade` 保留上一次的值，顶部大环还显示旧分数。
- **另有摩擦**：切换性别会静默清空所有已输入成绩（`:312-321`），误触即丢；用户可能只想改性别。
- **建议**：显式建「可结算」状态——按性别列 7 个必填项，全部有值才显示分数与等级，否则显示「还差 N 项」；切回未选择时清零 total；切性别加确认或保留输入。
- **影响/成本**：仅计算器视图逻辑，无迁移。**置信度：高**（纯状态推导）。

#### AC-3（P1）BMI 边界与取整、两套重复实现
- **现状**：`bmiValue` 是未取整的 `Double`（`PhysicalTestCalculateView.swift:40-44`），显示 `String(format: "%.1f", bmiValue)`（`:49`），但评分 `getBMIScore`（`:370-381`）和 `CalcBMICard.grade/bmiScore`（`PhysicalTestCalculatorComponents.swift:199-256`）都用原始值比较。
- **例子**：身高 1.70m、体重 69.2kg → BMI 23.944，屏幕显示「23.9」；它不满足 `17.9...23.9`，也不满足 `24.0...27.9` → `getBMIScore` 返回 60，`grade` 走 `else` 显示「肥胖」（`PhysicalTestCalculatorComponents.swift:211-218`）。反过来 23.95 显示「24.0」，代码却给 60 而非超重 80。
- **为什么**：`getBMIScore` 与 `CalcBMICard.bmiScore` 是两份相同逻辑，`grade` 与 `score` 的分支也不同源，已经出现「同一 BMI 等级 80 分 / 60 分」互相矛盾。
- **建议**：抽一个 `BMIScore` 纯函数：先把 BMI `rounded(1)`，再按官方区间分类（男 17.9–23.9、女 17.2–23.9 正常；24.0–27.9 超重；≥28 肥胖），grade 和 score 由同一枚举派生。
- **影响/成本**：两个视图文件。**置信度：高**。

#### AC-4（P1）智学助手入口被注释，当前不可达
- **现状**：首页功能唯一清单 `allFeatures` 中 AI 入口整段被注释（`HomeView.swift:162-164`）；剩下 `case .aiAssistant: navigateToAIAssistant = true`（`:298`）和 `.navigationDestination`（`:417-418`）。全仓 grep `aiAssistant|AIAssistantView` 没有其它入口，`HomeComponents.swift:31`、`HomeLayer.swift:32` 只剩枚举值。
- **为什么是问题**：`AI/**` 10 个文件 1,319 行、AI Key 配置 sheet、API Key 存储都编进 App 包但用户到不了；如果是误注释，用户完全看不到功能；如果是有意下线，残留代码/枚举会继续被维护，形成死代码。
- **建议**：与产品确认意图。保留：恢复 `HomeFeatureItem` 并补授权/隐私（见 AC-8）；暂停：在 CHANGELOG/README 标注，并删掉或 `#if` 隔离入口/Key 配置 UI。
- **影响/成本**：`HomeView` 一行 + 产品决策。**置信度：高**（无入口）；**意图待确认**。

#### AC-5（P1）体测/环湖跑每次 onAppear 都重新登录 CAS（可能再弹 MFA）
- **现状**：`PhysicalTestView.onAppear { fetchPhysicalData() }`（`PhysicalTestView.swift:251-254`）与 `NanhuRunView.onAppear { fetchData() }`（`NanhuRunView.swift:98-101`）无条件拉取；`fetchPhysicalData` 每次先 `gymQuery.loginAndGetRunCookie(...)`（`:347-353`），环湖跑 CAS 分支同样（`NanhuRunView.swift:148-154`）——`GymCloudAPI.performMFAIfNeeded` 会按检测再次弹短信验证（`GymCloudAPI.swift:74-198`）。
- **触发**：从体测页 `NavigationLink` 进体测计算器（`PhysicalTestView.swift:64`）再返回，父页 `onAppear` 会再次执行 → 完整 GET+POST CAS 登录 → 可能再次 MFA。两页结果都只在 `@State`，离开即丢，重新进来又全量查询。
- **并发/取消**：`PhysicalTestView.fetchPhysicalData` 没有 `guard !isLoading`（`NanhuRunView.swift:126` 有，两个页面已开始分歧）；`Task {}` 未保存、离开不取消。
- **建议**：用 `@StateObject` ViewModel 保存结果与 in-flight Task；按（账号, 学年, 来源）缓存本次会话结果，有缓存则只后台刷新；同刻只允许一个请求；`.onDisappear` 取消。docs 已说「当前环湖跑和体测结果保存在各自页面状态中，本轮不新增历史库」（`docs/狮山有你数据结构重构.md:373`），本建议不要求历史库，只做会话内不重复登录。
- **影响/成本**：两个 View + 轻量 ViewModel；无迁移。**置信度：高**（代码路径）；onAppear 频率**待真机确认**。

#### AC-12（P1）体测选择学年后不查询，页面上新旧学年不一致
- **现状**：学年 sheet 的 Picker 只绑 `$selectedYear`，`AcceptButton("确定")` 只做 `showPicker = false`（`PhysicalTestView.swift:298-317`）；不会调 `fetchPhysicalData`。查询只有底部「同步成绩」按钮（`:235-241`）。确认新学年后，顶部 `score.testYear` 还是旧值（`:117`），底部 SemesterSelector 却已显示新年份，`fetchPhysicalData` 的 `key` 也用新的（`:354`）。
- **其它**：sheet 标题写「切换查询学期」（`:302`）但值是「2025-2026」学年；`PhysicalTestYear.recent()` 未带入上次选择（对比计算器的 `:291`），`selectedYear` 未持久化，重新进入会复位。
- **建议**：`onChange(of: selectedYear)` 自动查询（配 loading/取消），或把查询按钮放进 sheet；统一叫「学年」；`@AppStorage` 或与计算器共用选择。
- **影响/成本**：`PhysicalTestView` 小改。**置信度：高**。

### B 性能与可靠性

#### AC-6（P1）下节课倒计时 5 分钟级刷新，超 WidgetKit 预算
- **现状**：`nextCountdownRefreshDate` 在目标时刻（开课或下课）前 24 小时内返回「下一个 5 分钟整点」（`NextCourseShared.swift:189-202`）；`NextCourseProvider.getTimeline` 把它与 transition 取 `min` 作为 `.after(refreshDate)`（`NextCourseProvider.swift:75-92`）；桌面小号就是用它显示倒计时（`NextCourseWidget.swift:146-162`）。
- **为什么是问题**：开课前 24h 内每 5 分钟请求一次（12 次/小时，约 288 次/天；上课中若距下课 <24h 同样 5 分钟粒度），远超 WidgetKit 通常的 40–70 次/天预算，会被降权/跳过 → 倒计时卡住、状态切换延迟。现有测试只覆盖 `nextCountdownRefreshDate` 的起点（`SharedRulesTests.swift:34`），没有测刷新频率。
- **建议**：倒计时文字改用 `Text(timerInterval:relevantRange:)` / `Text(date, style: .relative)` 系统自刷新；timeline 只在真实状态变化点（开班、下课、跨日）请求，或最多 30–60 分钟粒度；补「每天 reload 次数 ≤ 预算」的测试。
- **影响/成本**：`NextCourseShared` + provider，小改。**置信度：高**（可直接算出）。

#### AC-7（P1）课表 Widget 未按订阅到期刷新，过期后仍展示最多 2.5 小时
- **现状**：`ScheduleWidget.Provider.getTimeline` 生成 now..+150min 的 6 个 30 分钟 entry 并 `.atEnd`（`ScheduleWidget.swift:55-67`）；`buildEntry` 用 `IAPWidgetShared.loadStatus()`（默认 `.now`）把 `isCampusPassActive` 固定写进每个 entry（`:87`），timeline 里没有到期时间。`NextCourseProvider.swift:75-85`、`PersonalScheduleWidget.swift:112-120` 都用了 `nextExpirationDate`，课表 Widget 没用。
- **后果**：订阅在时间线生成后到期，`isCampusPassActive` 仍为 true，课表继续显示最多 2.5h（或直到系统下次刷新），与另外两个 Widget「到期即锁」不一致（`IAPWidgetShared.swift:47-76` 的注释明确希望过期后不显示）。
- **建议**：`buildEntry(at:)` 改用 `loadStatus(at: date)`；`getTimeline` 把 `nextExpirationDate(after: now)` 纳入 policy，或在到期点插入 locked entry。
- **影响/成本**：只改 `ScheduleWidget.Provider`。**置信度：高**。

#### AC-9（P1）AI 流式错误被吞、取消无效、无停止按钮
- **现状**：`AIAPI.sendMessageWithStatus` 用 `AsyncStream` 包一个非结构化 `Task` 读 `bytes.lines`，`catch { continuation.finish() }` 把错误吞掉、正常结束（`AIAPI.swift:82-127`）；调用方 `for await` 无法区分「完成」与「中断」，半截回答会被当完整结果。
- **取消**：VM 存了 `chatTask` 并定义 `cancelChat()`（`AIAssistantViewModel.swift:172-176`），但全仓没有任何调用点；而且 Task 取消不会取消内层 stream 的读取、也不检查 `Task.isCancelled`；即使接线，取消后流仍会继续 `updateLastAgentMessage`，若用户马上发下一条就串消息。聊天 UI 也没有停止按钮（`AIChatComponents.swift:192-203` 只有发送）。
- **并发**：`analyzeGPA`/`analyzeCourses`（`:32-69,73-112`）没有 in-flight guard，快速双击可并发写同一个 `gpaResult`。
- **建议**：给 stream 加 `onTermination`（取消内层 Task / URLSession task），或调用方直接迭代 `URLSession.bytes`；用带 error 的终止事件把失败交给 VM；UI 暴露停止；`guard !isGPALoading`；离开页面取消。
- **影响/成本**：`AIAPI` + ViewModel + 聊天 UI，中等改动。**置信度：高**。

#### AC-11（P1）「测试连接」先覆盖已保存 Key/模型，取消不回滚；Keychain 保存失败静默
- **现状**：`AIAPIKeySheet` 的「测试连接」先 `AIKeyStore.saveAPIKey(key)` + `AIKeyStore.selectedModelID = selectedModelID`（`AIAPIKeySheet.swift:82-83`）再 `testConnection()`；之后点「取消」只 dismiss（`:61-64`）→ 测试失败也覆盖原可用 Key，取消后模型已变。`:69-70` 的保存同样直接写。
- **Keychain 写入**：`AIKeyStore.saveAPIKey` 先 `deleteAPIKey()` 再 `SecItemAdd(query, nil)`（`AIKeyStore.swift:53-67`），完全忽略 `SecItemAdd` 返回的 `OSStatus`。若添加失败（钥匙串锁定等），旧 Key 已删且无提示，界面还 dismiss 成「已保存」。
- **建议**：`testConnection` 接临时 key/model 参数，不写全局；只在点保存时落盘；保存用 `SecItemUpdate`/add 成功再处理旧值；检查 OSStatus 失败提示。
- **影响/成本**：`AIAPIKeySheet` + `AIKeyStore`，小改。**置信度：高**。

### A 隐私 / AI 使用逻辑

#### AC-8（P1）学号+完整成绩+课表发送给 DeepSeek，无明确告知/同意
- **现状**：`buildGPAAnalysisPrompt` 第一行就写「学号 \(username)」并逐门课写名称/性质/学分/成绩（`AIAnalysis.swift:45,52-58`）；`buildCourseAnalysisPrompt` 写当前课表的教师、教室、周次（`:74-83`）与学号（`:69`）；`buildChatSystemPrompt` 写加权绩点与最近 10 门成绩（`:113-130`）。`AIAssistantView` 把 `user.account.school_id` 与真实成绩直接传入（`:37-43`）。
- **为什么是问题**：这些内容 POST 到 `https://api.deepseek.com/chat/completions`（`ExternalURLs.swift:6`）交给第三方。Key 存本地 Keychain 是好的，但使用声明（`AppUsageDisclaimer.swift:8`）与 Key sheet 的 footer（`AIAPIKeySheet.swift:44`）都只说「Key 发送给 DeepSeek」，没有说**成绩/课表/学号也会发送**；AI 也没有功能授权 scope（`HomeComponents.swift:34-50` 无 `.aiAssistant` case）。学号对学业分析并非必要。
- **建议**：首次发送前显示「将要上传的数据」摘要并确认（可关）；文案/隐私政策补充「学号、成绩、课表会发送至 DeepSeek」；prompt 去掉学号；确认后再发，不要点「开始分析」就直发。
- **影响/成本**：`AIAnalysis` prompt + `AIAssistantView` 首次确认 + 文案（复核 disclaimer revision）。**置信度：高**（数据路径明确）。

#### AC-10（P1）流式回答每 chunk 重建 UUID、只监听 count，界面不跟读
- **现状**：`AIChatMessage.id = UUID()`（`AIChatMessage.swift:7`）；`updateLastAgentMessage` 每个 chunk 都 `chatMessages[last] = AIChatMessage(role: "agent", content: buffer)`（`AIAssistantViewModel.swift:160-169`）→ 每帧换 id，`ForEach(vm.chatMessages)`（`AIChatComponents.swift:145-148`）视图身份重建。
- **滚动**：只在 `vm.chatMessages.count` 变化时 `scrollTo`（`AIChatComponents.swift:165-171`）：用户消息 + 第一个 chunk 各触发一次，之后正文增长不滚 → 长回答后半段在视口外；`scrollTo` 用的 id 下一帧已失效。
- **建议**：给消息稳定 id（创建时存 UUID 或 index），只改最后一条 content；滚动监听 `chatMessages.last?.content`（或用 `.defaultScrollAnchor(.bottom)` + onChange），避免每 chunk 重建整行。
- **影响/成本**：模型 + VM + 聊天视图，无迁移。**置信度：高**。

## 3. 系统性问题（跨文件模式）

1. **标准阈值是「代码里的长 if 链」+ 无测试**：`ProjectStandard.swift:31-158` 170 行、每行约 20 个阈值，无法评审也无法回归；AC-1 的 8 张表错误因此长期漏出。建议表驱动 + 表项全遍历测试（这是投入最小、收益最大的一项）。
2. **体测/环湖跑复制了一整套登录+MFA+弹窗+重试状态机**：两页各有 `showMFASheet/mfaContinuation/mfaSendCodeAction/errorRetryAction` 等 10 余个 `@State`（`PhysicalTestView.swift:14-22`、`NanhuRunView.swift:11-20`）和逐字相同的 `requestMFACode/resolveMFACode`（`PhysicalTestView.swift:406-426`、`NanhuRunView.swift:197-217`）。已出现分歧：加载 guard、`onDisappear` 取消只有环湖跑有（`NanhuRunView.swift:112,126`）。建议抽共享的 `GymQueryViewModel` / 通用查询状态机。
3. **`GymCloudAPI` 424 行是一个 God object**：CAS 登录、MFA、两种学校 HTML 抓取、正则解析、错误处理都在一起（`GymCloudAPI.swift:1-424`），11 处 `print` 留在生产代码里（如 `:204,230,279`）。View 直接 `private let gymQuery = GymCloudAPI()`（`PhysicalTestView.swift:24`、`NanhuRunView.swift:23`），解析器全 private、不能注入也无法单测。建议拆 CAS/HTML 解析并接协议 + fixture 测试。
4. **四类 Widget 各自实现 timeline 到期/倒计时/午夜策略，已有三处不一致**：NextCourse 把到期纳入（`NextCourseProvider.swift:75-85`）、但倒计时过密（AC-6）；PersonalSchedule 把到期纳入、但漏午夜（AC-13）；ScheduleWidget 两个都没有（AC-7）。建议抽出纯函数「给定 now/数据 → [entries], refreshDate」并统一预算测试。
5. **同一业务规则多处实现**：BMI 评分两份（AC-3）；`gradeColor` 三处（`PhysicalTestComponents.swift:109,126`、`PhysicalTestCalculatorComponents.swift:181`）；`isActive`/`isActiveOrUpcoming` 在 Sync 与 Shared 各写一遍（`PersonalScheduleWidgetSync.swift:200-204`、`PersonalScheduleSharedWidget.swift:108-125`）。
6. **App Group 快照无版本号，解码失败当空数据**：`CurriculumWidgetShared.loadCourses` 失败返回 `[]`（`CurriculumSharedWidget.swift:41-48`），`load()` 失败 `nil`（`PersonalScheduleSharedWidget.swift:62-69`），Widget 只能显示「暂无课程/暂无安排」；后续改字段容易静默丢数据。建议加 schema 版本或迁移/诊断字段（`WidgetNextCourse` 已用 `decodeIfPresent` 做字段兼容，是正面例子）。

## 4. P2 / 打磨清单（已读上下文，按影响排序）

| ID | 类别 | 问题 | 证据 | 建议 |
| --- | --- | --- | --- | --- |
| AC-13 | A 日期 | 日程 Widget 的「今天/明天」不会在午夜刷新：用 `isDateInToday`（渲染时）而 `entry.date` 没用到；`nextRefreshDate` 只排 start/end/进入 7 天窗口 | `ShishanyouniWidgets/PersonalScheduleWidget.swift:199-213`；`SharedWidget/PersonalScheduleSharedWidget.swift:128-165` | 下一 0 点加入候选，文案一律相对 `entry.date` 比较 |
| AC-14 | A/C 导航 | `PhysicalTestView` 在已有 NavigationStack 里再套一个 NavigationStack（MainTabView→Home 已是栈）；其它 Home destination 没内层栈 | `shishanyouni/Health/Views/PhysicalTestView.swift:49`；`shishanyouni/App/MainTabView.swift:75-77`；`shishanyouni/App/HomeView/Views/HomeView.swift:390-391` | 去内层栈，统一由外层 push 计算器；真机确认双导航栏/返回行为 |
| AC-15 | A/B 状态 | 成绩/学制变化后 AI 的 `gpaResult/courseResult` 不失效，仍显示旧结论 | `shishanyouni/AI/Views/AIAssistantView.swift:37-43`；`shishanyouni/AI/Service/AIAssistantViewModel.swift:24-28` | `refreshData` 清空旧结果并提示「数据已变化，请重新分析」 |
| AC-16 | A 触感 | 计算器每次按键 `calculateScore()` 都会 `.success` 触感（含半截输入、未填完「不及格」） | `shishanyouni/Health/Views/PhysicalTestCalculateView.swift:357`，调用点 `:128,143,152-163,212` | 只在完整结算时轻触；载入默认值时不要震 |
| AC-17 | A 错误态 | 体测错误 alert 关掉后，空态只写「未查询到成绩 / 请切换学年或重新登录」；且 nil 分支先 warning 又无条件 success | `shishanyouni/Health/Views/PhysicalTestView.swift:228-231,368,371-388` | 独立错误态 + 重试按钮；去掉重复触感 |
| AC-18 | B 解析 | 环湖跑/体测 HTML 正则很脆（单引号+大写 hex、`style='background:#bbb;'`），匹配失败静默返回 `[]`/`nil`，UI 显示「暂无数据」 | `shishanyouni/Health/API/GymCloudAPI.swift:316-349,365-413` | 修正则/改 HTML 解析并区分「无记录」与「页面变了」；加 fixture 测试 |
| AC-19 | A 无障碍 | 健康页几乎全是固定 point 字号，不响应 Dynamic Type；同页又混用 `.title2` | `shishanyouni/Health/Views/PhysicalTestCalculateView.swift:72-76,90-99`；`shishanyouni/Health/Components/PhysicalTestComponents.swift:44-47`；`shishanyouni/Health/Views/PhysicalTestView.swift:117-123` | 改 `.body/.headline/.title` 或 `@ScaledMetric`，测最大字号 |
| AC-20 | B 性能 | 日程 Widget 每行每次渲染 new `DateFormatter`；课表 Widget 每次 body `Data(contentsOf:)`+`UIImage(data:)` 解全尺寸背景图（6 entry×多实例） | `ShishanyouniWidgets/PersonalScheduleWidget.swift:209-212`；`ShishanyouniWidgets/ScheduleWidget.swift:289-300,146` | 用 `Date.FormatStyle`；缩略图降采样 + NSCache，移出 body |
| AC-21 | A/C | `ScheduleWidget.getSnapshot` 不区分 `context.isPreview`，组件库可能展示真实课表；另两个 provider 有 preview 分支 | `ShishanyouniWidgets/ScheduleWidget.swift:50-53`；`ShishanyouniWidgets/NextCourseProvider.swift:56-65` | 对齐 preview 占位数据 |
| AC-22 | B 边界 | 「90 天最多 300 条」：课多时（≥24 节/周）90 天 >300 条被截尾，接近末尾时 48h 窗口可能为空 | `shishanyouni/App/Widgets/Service/NextCourseSync.swift:17-18,55-75` | 按窗口/周裁剪或提高上限，保证 90 天覆盖 |
| AC-23 | B 边界 | 校历事件没套 90 天窗口（只过滤 `isActiveOrUpcoming`），会占 `prefix(200)` 名额；个人事件限 90 天 | `shishanyouni/App/Widgets/Service/PersonalScheduleWidgetSync.swift:156-180,45-55,76` | 与个人事件共用同一窗口过滤 |
| AC-24 | B/A | 课表 Widget 用等距 30 分钟 6 个 entry 更新高亮，但高亮边界在 7:30/8:45 等 → 最多晚 30 分钟 | `ShishanyouniWidgets/ScheduleWidget.swift:58-66,84`；`shishanyouni/Curriculum/Models/CurriculumClassSchedule.swift:72-79` | entry 时间取节次边界（含预备铃 7:30）/下课，而非等距 |
| AC-25 | C 死代码 | `parsedBMI`、`gradeColor`（PhysicalTestView）、`ShishanyouniSouthlakeResponse.isSuccess`、`cancelChat` 无调用点 | `shishanyouni/Health/Views/PhysicalTestView.swift:33-45,393-402`；`shishanyouni/Health/Models/GymCloudAPIModels.swift:20-23`；`shishanyouni/AI/Service/AIAssistantViewModel.swift:172-176` | 清理（编译 warning 可提示） |
| AC-26 | A | 环湖跑数据源选择 `@State = .cas` 不记忆，切源不清旧数据、不自动查询 | `shishanyouni/Health/Views/NanhuRunView.swift:8,88-91,166-168` | `@AppStorage`，切源清空并提示/查询 |
| AC-27 | A | 所有 Widget 都没有 `widgetURL`，点按只回 App 首页（grep `widgetURL` 在 `ShishanyouniWidgets/` 无命中） | `ShishanyouniWidgets/NextCourseWidget.swift:13-27` 等 | 加深链：下节课→课表/今天，日程→日程 |
| AC-28 | B | AI 错误串被当 assistant 消息写进 history，下一轮会发回模型；聊天无重试 | `shishanyouni/AI/Service/AIAssistantViewModel.swift:124-125,148-155` | 错误单独 state、不入 history；加重试按钮 |
| AC-29 | B | `AIAPI` 每次请求新建 `.ephemeral` URLSession，未 `invalidateAndCancel()` | `shishanyouni/AI/API/AIAPI.swift:68,164` | 复用 session 或 defer invalidate |
| AC-30 | C 测试 | 标准阈值、HTML 解析、AI 状态、PersonalSchedule/IAP 共享规则无专属测试（仅 `PhysicalTestYear` 三条 + `collectGradeData` 间接一处） | `shishanyouniTests/SharedRulesTests.swift:194-204`；全仓 grep `ProjectStandard` 无测试命中 | 表驱动标准测试、HTML fixture、timeline 预算测试 |
| AC-31 | B 边界 | `MainScoreRing`/`MiniScoreBadge` 的 `trim` 未 clamp；学校总分若 >100（加分）圆环异常 | `shishanyouni/Health/Components/PhysicalTestComponents.swift:33,206` | `min(max(score,0),100)/100` |
| AC-32 | C 隐式 | `getWeight` 未知项目回退 0.10；`ProjectStandard.score` 未知项目 default 得 0 分 → 后续改名/加项静默算错 | `shishanyouni/Health/Views/PhysicalTestCalculateView.swift:360-368`；`shishanyouni/Health/Service/ProjectStandard.swift:89,156` | 穷举或返回 optional 并显式报错 |
| AC-33 | C 文案 | prompt 写「历史成绩（仅列与当前课程相关的参考信息）」但只列学期绩点；GPA prompt 无长度上限（全部学期） | `shishanyouni/AI/Service/AIAnalysis.swift:48-59,92-96` | 改文案；只带最近 N 学期并截断 |

## 5. 快速小优化清单（可直接修，5–10 条）

1. 体测计算器：未填完显示「还差 N 项」，切回未选择清零；切换性别先确认（AC-2）。
2. 移除 `calculateScore()` 里的逐键 `.success` 触感，只在完整结算/保存时触发（AC-16）。
3. `PhysicalTestView.fetchPhysicalData` 加 `guard !isLoading` + 保存 Task、离开取消（AC-5）。
4. AI `refreshData` 时清空 `gpaResult`/`courseResult` 并提示重新分析（AC-15）。
5. 体测 sheet 标题「切换查询学期」→「选择学年」，确认后直接查询（AC-12）。
6. `PersonalScheduleWidget` 的 `DateFormatter` 换 `Date.FormatStyle`；背景图缩略图 + cache（AC-20）。
7. 删除未用 `parsedBMI` / `gradeColor` / `isSuccess` / `cancelChat`（AC-25）；`trim` clamp（AC-31）。
8. AI 失败字符串不要写入 `chatMessages`，改成独立 error view + 重试（AC-28）。
9. 给 Widget 加 `widgetURL` 深链（AC-27）；`ScheduleWidget` 用 `loadStatus(at: date)`（AC-7）。
10. 环湖跑 `querySource` 用 `@AppStorage` 记住上次选择（AC-26）。

## 6. 新功能建议（贴合现有数据，D 维度）

1. **体测「趋势 / 短板」视图**（中）：现有 `PhysicalTestYear.recent()` + 按年抓取能力已经具备（`GymCloudModels.swift:31-41`、`PhysicalTestView.swift:354`），可「一键对比近 4 学年」总分与单项折线/雷达，并基于 `ProjectStandard` 阈值反推「引体向上还差 2 个到 80 分」。注意：按年串行查询需限流/缓存，且涉及健康数据应本地保存。
2. **Widget 深链 + 「下一场考试」小组件**（小）：沿用 `widgetURL` + `onOpenURL`（现在完全没有）让下节课→课表、日程→日程；再用 `user.visibleAcademic.exams` 现有数据做下一场考试倒计时小组件（无需新接口；可参考 NextCourse 的 48h 窗口）。
3. **AI「发送前隐私预览 + 数据范围开关」**（中）：展示本次将发送哪些数据（学号可关、成绩/课表可勾选），并支持「把分析建议存为待办/学习计划」（接现有 `EventStore`）／保存会话；顺带补齐停止、重试、历史会话。
4. **体测计算器「从我的体测成绩带入」/ 保存多套方案对比**（小）：`PhysicalScore.details` 已有单项 result 字符串，可直接预填；但需先修 AC-1 的标准阈值。

## 7. 做得好的地方（简短）

- **SharedWidget 分层干净**：纯 Foundation 的快照模型/选择逻辑与 WidgetKit 展示、App 同步分开（`docs/code-organization.md:71` 也被落实）；`WidgetNextCourse` 对 `teacher`/`priority` 做了 `decodeIfPresent` 旧数据兼容（`NextCourseShared.swift:59-73`），旧 kind 保留（`WidgetAppGroup.swift:74-79`）避免桌面组件失效。
- **下节课规则有测试、边界想得细**：开学前不排课、48h 窗口、相邻课程交接、重叠按 priority、跨年周次都有 `SharedRulesTests`（`:20-84`）；`NextCourseShared` 的 `nextRefreshDate` 覆盖了 current/countdown/进入窗口。
- **IAP 到期语义有两处做对了**：`IAPWidgetShared.loadStatus(at:)` 在读取时也判断过期（`IAPWidgetShared.swift:51-62`），NextCourse/PersonalSchedule timeline 排了 `nextExpirationDate`（AC-7 是课表 Widget 漏了）。
- **AI 的 Key 处理基本安全**：Key 存 Keychain 且 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`（`AIKeyStore.swift:59-66`），全 AI 模块无 `print`；旧厂商 key 不随默认模型回退（`:17-24`）；API 错误状态码/响应体有反馈路径。
- **健康页的提示与合规意识**：两页都有「仅用于参考」+ 官方标准链接（`PhysicalTestCalculateView.swift:90-99`、`PhysicalTestView.swift:142-153`）；`PhysicalTestYear` 由 `StudyPeriod.academicYear` 统一 9 月换年并有测试（`SharedRulesTests.swift:194-204`）；环湖跑对账号切换/取消有 guard（`NanhuRunView.swift:166,178`）；`GymCloudAPI` 手动 cookie jar + 禁用自动 cookie，隔离会话。
- **同步时机集中**：`CurriculumStore.syncSystemState` 统一写 Widget（`CurriculumStore.swift:465-480`），`shishanyouniApp` 在 onAppear 和 scenePhase active 时同步（`shishanyouniApp.swift:78-85,114-121`）；`WidgetAppGroup.Key` 集中管理、注释清楚。

## 8. 待确认（需真机 / 产品确认）

- AC-1 的公开表比对：建议以教育部原表（或学校实际执行版）再核一次；若学校用旧标准，应改页面引用而非数值。
- AC-4 AI 入口被注释：是否已经决定下线？决定后按建议收尾。
- AC-5 / AC-14：`onAppear` 在返回时是否真触发、嵌套 NavigationStack 的实际双栏/返回表现，需模拟器/真机验证。
- AC-8 隐私：使用声明 revision 改版需要产品/法务确认文案；是否已有线下告知需确认。
- AC-18 HTML 解析：学校页面实际大小写/引号/行结构未验证；解析失败时的真实表现需线上样本。
- AC-6 / AC-7：WidgetKit 的实际刷新预算、到期后的系统行为需真机日志确认。
