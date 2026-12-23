# 学业（Education/Academic）代码审计报告

- 审计人：academic-audit（共享任务 task-5）
- 审计日期：2026-12-23
- 仓库：`/Users/lancang/Developer/Shishanyouni_iOS`
- 产出说明：本报告为只读审计的产物；除本文件外未改动任何代码、测试或配置。与本次审计无关的本地签名/bundle id 未提交改动未纳入结论。

## 1. 范围、方法、未覆盖

**全量通读**（`shishanyouni/Education/Academic/**`，29 个文件 / 4,302 行）：

| 目录 | 文件数 | 行数 | 内容 |
| --- | ---: | ---: | --- |
| `Models/` | 4 | 709 | `AcademicModel`、`AcademicPeriod`、`AcademicSection`、`ManualAcademicEntry` |
| `Service/` | 4 | 635 | `AcademicStore`、`AcademicMerge`、`OneTimeImport`、`AcademicExporter` |
| `Views/` | 1 | 255 | `AcademicView` |
| `Components/` | 8 | 846 | 导入面板/结果、导入范围选择、手动表单、登录、导出长图、工具栏、分组、卡片 |
| `Exam/` | 3 | 465 | 考试 API/模型/卡片与倒计时 |
| `Grade/` | 9 | 1392 | 成绩 API/模型、成绩组成、统计、GPA 分析、结果卡片 |
| **合计** | **29** | **4,302** | |

**交叉阅读**（约 +1,300 行）：`shishanyouni/User/User.swift`（学业读写入口）、`User/Account/Models/StudyPeriod.swift`、`Core/Constants/SchoolCalendar.swift`、`AI/Service/AIAnalysis.swift` 的学业交叉段、`User/Authorization/AuthorizationSheet.swift`、`App/shishanyouniApp.swift`（环境注入）、`shishanyouniTests/AcademicStoreTests.swift`（1,023 行，重点 400–1023）、`AcademicTermTests`、`GradeCalculationsTests`、`AcademicPreviewTests`、`GradeTranscriptAPITests`；`docs/code-organization.md` 学业段、`docs/狮山有你数据结构重构.md` 第 4 节、`CHANGELOG.md` 1.8 条目。

**方法**：逐文件通读 → 沿「导入 → 合并 → 持久化 → 页面/筛选 → 统计 → 导出」主链路做状态推演 → 用现有测试核对预期 → 对可疑点做跨文件 grep 并用源码上下文确认。所有引用都实际读过上下文，非 grep 猜测。

**未覆盖 / 限制**：
- 未在 Xcode/模拟器编译或执行测试；结论来自静态阅读（约 10 条与现有测试断言直接对照，已在文中写明）。
- 未用真实学校账号与线上响应验证（例如「未开放」文案、`kssj` 的其它格式、成绩字段脏数据）；相关判断标注为待确认。
- 未做 VoiceOver / 超大动态字体的真机观察，无障碍结论来自源码；未测量长图实际内存与帧耗时。
- 仅审 `Education/Academic`；Home/Widget/AI/IAP 只读交叉引用点，未深审其内部。

## 2. Top findings 总表（按影响排序）

| ID | 严重度 | 类别 | 标题 | 证据 | 一句话建议 |
| --- | --- | --- | --- | --- | --- |
| AC-1 | P0 | A / 正确性 | 搜索词与学期筛选会静默收窄 GPA 分析/长图范围，页面却写着「总绩点」且不标范围 | `AcademicView.swift:24,70-73`；`AcademicToolbar.swift:22-32`；`GPAnalysisView.swift:52`；`AcademicExport.swift:9-14` | 把「展示筛选」与「统计范围」解耦，或在分析页/长图显著标出当前范围 |
| AC-2 | P1 | A / 流程 | 「未开放」学期不计入 completed → `canResume` 恒真 →「继续导入剩余项目」反复重试同一批未开放项 | `OneTimeImport.swift:33,135-137,155-160`；`OneTimeImportSheet.swift:45-49` | 把未开放项记为已处理/跳过并从 canResume 中排除 |
| AC-3 | P0 | B / 数据可靠性 | 学业档案解码失败被静默当成空档案：页面显示「暂无成绩」，没有错误出口，直到下一次写入才报错 | `User.swift:60-70`；`AcademicStore.swift:33-38`；`AcademicView.swift:153-155` | 把读取失败上报到 UI，给出重试/找回旧缓存入口，不要把失败态伪装成空态 |
| AC-4 | P0 | A / 正确性 | 考试时间按设备时区解析/保存（`.autoupdatingCurrent`、`Calendar.current`），与全项目的 `Calendar.school` 上海时区约定不一致 | `AcademicModel.swift:279-285`；`ManualAcademicEntry.swift:60-63`；`ManualAcademicForm.swift:105-110`；`SchoolCalendar.swift:6-11` | 考试日期解析与手动录入统一用 `Calendar.school`（Asia/Shanghai），系统日历写入时再按需换算 |
| AC-5 | P1 | A / 反馈 | 全部取消 GPA 勾选（或学分合计为 0）时，总成绩卡仍显示 GPA `0.00`、总学分 `0.0` | `GradeResults.swift:29-33`；`GradeComponents.swift:118-135`；`GradeCalculations.swift:42-44` | 无可计入课程时显示「未计入任何课程」空态而不是 0.00 |
| AC-6 | P2 | B / 维护 | 「学期未开放」靠 `error.localizedDescription` 同时包含「学期」「未开放」两个子串来识别并吞掉 | `OneTimeImport.swift:155-160` | 用类型化错误/错误码判断，不要解析文案 |
| AC-7 | P2 | A / 表单 | 没填分数时「考试满分」仍可填、「置顶成绩」仅在填分后才禁用；保存时只得到笼统的「请填写考试名称和所需信息。」 | `ManualAcademicForm.swift:69-86`；`ManualAcademicEntry.swift:73-88`；`AcademicStore.swift:17` | 无分数时禁用满分；为「只填了满分」「置顶无成绩」给专门提示 |
| AC-8 | P2 | B / 一致性 | `ImageRenderer` 导出的长图没有注入 `colorStyle`/`colorScheme`，使用默认主题而非用户当前主题 | `AcademicExporter.swift:12`；`ExamComponents.swift:176-188,217-258`；`shishanyouniApp.swift:99` | `ImageRenderer(content: view.environment(\.colorStyle, ...))`，并显式决定导出用浅色还是跟随系统 |
| AC-9 | P2 | B / 性能 | 长图在 `@MainActor` 上同步渲染且无进度；`scale = min(3, 16000/height)` 在极大列表下会低到看不清 | `AcademicExporter.swift:5-18`；`AcademicToolbar.swift:55-69` | 导出时显示进度/占位，限制或拆分超大范围，避免 scale<1 的不可读长图 |
| AC-10 | P2 | A / 无障碍 | 圆环/指标/组成条大量固定字号；`GPARing`、`GradeCard` 动画未尊重「减弱动态效果」 | `GradeComponents.swift:21,24-31,64-66,92,98-104`；`GradeDetailComponents.swift:65-98`；`GPAnalysisView.swift:73-112` | 用语义字号/`@ScaledMetric`，动画前读 `accessibilityReduceMotion` |
| AC-11 | P2 | C / 死代码 | `GradeTranscriptAPI`（133 行）及单测存在，但生产代码零引用，没有入口 | `GradeTranscriptAPI.swift:5-104`；全仓 grep 仅测试引用；`GradeTranscriptAPITests.swift` | 要么在工具栏接入「官方成绩单 PDF」，要么标注为未启用并移出主 target |
| AC-12 | P2 | C / 系统性 | 通行证 + `showCampusPassFeatures` 的门控在 6 个 View 各写一遍，条件和文案不完全一致 | `AcademicView.swift:7,78-84,216-220,250`；`AcademicToolbar.swift:18,57`；`GradeResults.swift:7,38,76-90`；`ManualAcademicForm.swift:17,102`；`OneTimeImportSheet.swift:8,26-27,227`；`GPAnalysisView.swift:10,16` | 抽一个 `AcademicAccess` 值/修饰器统一判定，避免漏门控或改规则时漂移 |
| AC-13 | P2 | A / 流程 | 付墙返回后不续做原操作：点「下载」→订阅页→买完返回，还要再点一次下载；「手动添加」同理 | `AcademicToolbar.swift:55-58`；`AcademicView.swift:248-253`；`GPAnalysisView.swift:16-18` | 记录待执行动作，订阅成功后自动继续或给一次确认 |
| AC-14 | P2 | A / 可发现性 | 「从学校导入」和空态按钮总是从「全部学期」开始，无视当前已选的学期筛选（手动添加却会沿用所选学期） | `AcademicView.swift:77,237-246,248-253`；`OneTimeImportSheet.swift:14` | `OneTimeImportSheet` 接收 `initialRange`，按当前 `period` 预选 |
| AC-15 | P2 | B / 扩展性 | 每次置顶/GPA 勾选都全量 JSON 编码 + UserDefaults 写入 + 回读校验（主线程） | `AcademicStore.swift:47-54`；`User.swift:73-82,97-100` | 先用 Instruments 量；可改为文件存储、去掉回读校验、或短 debounce 合并写 |

**一句话总体判断**：数据和合并层是项目里做得最扎实的部分（1,023 行单测覆盖了去重、改期、双来源、迁移等）；问题主要集中在**「展示筛选」和「统计范围」被混成一个 `sections` 参数**、**错误/失败态被文案或空态掩盖**，以及**时区/无障碍/门控这些横切约定没有落到 Academic**。

## 3. 详细发现（按类别）

### A. 用户操作使用逻辑

#### AC-1 · P0 · 搜索/学期筛选会收窄统计范围，但「总绩点」不标范围
- **现状**：`AcademicView` 在 `body` 里用 `sections(for: page, year: period?.year, term: period?.term, search: keyword)` 生成 `sections`（`AcademicView.swift:24`），直接传给 `AcademicToolbar`（`:70-73`）；Toolbar 从同一份被搜索词过滤后的 `sections` 派生 `selected`（`AcademicToolbar.swift:22`），进入 `GPAnalysisView`（`:26`）与长图（`:32`）。分析页只有一句「仅统计当前范围内勾选的校内课程。」（`GPAnalysisView.swift:52`），不显示学期也不显示搜索词；长图标题只有「成绩单 / 考试安排」。
- **为什么是问题**：用户搜索「高等数学」后点「分析」，看到的「总绩点」其实只算这一门；或先选了「25–26 二」再分析，得到的是单学期 GPA 却仍叫「总绩点」、没有任何范围提示。导出的长图同理。数字本身对，但用户很容易把它当成全部成绩的 GPA（口径不透明）。
- **建议**：把「展示筛选（搜索/折叠）」与「统计范围（学期）」拆成两个明确的值；若产品希望搜索也参与统计，就在分析页顶部与长图头部显式显示 `范围：25–26 二 · 搜索“高数”`；否则 `AcademicToolbar` 只接收按 `period` 过滤、未按 `search` 过滤的 `sections`。
- **影响面 / 迁移成本**：只改 `AcademicView` / `AcademicToolbar` 的传参和 1 个头部组件，约 30–60 行；`GPAnalysisView`/导出组件不用动。是产品口径确认后即可改的小改。
- **置信度**：高（代码链路确认）。是否「搜索子集可以统计」是产品意图，待确认：搜索一门课后点分析，看总绩点是否从全体变为单科即可复现。

#### AC-2 · P1 · 「未开放」学期让 `canResume` 永真，继续导入原地打转
- **现状**：`process` 捕获到「学期…未开放」的文案错误时只把标题加到 `unavailable` 然后 `continue`，**没有** `completed.insert(item)`（`OneTimeImport.swift:155-160`）；所以 `completed.count < total` 保持成立。`canResume` 因此为真（`:33`），底部按钮变成「继续导入剩余项目」（`OneTimeImportSheet.swift:45-49`）；`run` 在末尾再把 `unopened` 变成错误抛出（`:135-137`）。
- **为什么是问题**：这是最常见的一条正常路径——学期尚未开放（例如 8 月 15 日前的第一学期）。本轮明明已经把能导入的都导完并显示了「未开放」提示，用户仍看到「继续导入剩余项目」；点下去会重跑同一批未开放学期，再次得到同一个错误，反复循环。现有测试 `selectedImports` 也断言了 `completed.count == 3 && total == 4`（`AcademicStoreTests.swift:407-424`），等于把现状固化了。
- **建议**：区分「失败可重试」与「未开放跳过」：把未开放项放进 `skipped`/`unavailable` 集合（计入已处理），`canResume` 不再把它当剩余，只在面板中列出「未开放：25–26 一·考试」；或者 `run` 结束时把未开放项写进 `completed` 并在结果页显示。若允许稍后重试，按钮文案应改为「重新检查未开放学期」，不要叫「剩余项目」。
- **影响面 / 迁移成本**：`OneTimeImport` 内新增一个 `unavailable` 集合 + `canResume` 条件；同时要改 `selectedImports` 断言，并补一条 `run` 级测试。约 20–40 行。
- **置信度**：高。复现：选一个含未开放学期的范围点一键导入，结束后点底部按钮即重复同一错误。

#### AC-5 · P1 · 全部取消勾选时总成绩卡显示 GPA 0.00
- **现状**：`GradeResults` 只要当前范围有校内成绩就渲染 `GradeSummaryCard(includedGrades: grades.filter(\.countsTowardGPA))`（`GradeResults.swift:29-33`）；当全部未勾选（`includedInGPA == false`）或学分合计为 0 时，`GradeStatistics` 得 `gpa = credits > 0 ? ... : 0`（`GradeCalculations.swift:42-44`），`GPARing` 直接显示 `0.00`（`GradeComponents.swift:118-135`），指标显示「记录课程 0 门 / 总学分 0.0」。
- **为什么是问题**：0.00 看起来像「真实绩点是 0」，而实际是「没有计入任何课程」。用户全取消勾选往往只是在核对统计口径，或误触了单选；这个画面会让人以为成绩出问题了。
- **建议**：`courseCount == 0` 时 `GPARing` 改显示「—」并用文案「尚未勾选计入 GPA 的课程」；有勾选时把「记录课程」改为「已计入 N / 共 M 门」，明确「总学分」只算已勾选课程。
- **影响面 / 迁移成本**：`GradeSummaryCard` 内加一个 `includedGrades.isEmpty` 分支即可，约 10–20 行，无数据变更。
- **置信度**：高。复现：成绩页把全部校内课程勾选取消，顶部总分卡显示 0.00。

#### AC-7 · P2 · 手动表单在「没分数」时仍允许填满分 / 置顶，错误提示对不上
- **现状**：表单在 `hasScore == false` 时只禁用置顶（`ManualAcademicForm.swift:79-81`），「考试满分」输入框仍可编辑（`:74-78`）；`canSave` 只看名字和是否有分数（`:35-37`）。保存时 `ManualAcademicEntry.saveManualEntry` 落入 `else if !entry.hasExam || fullScore != nil || entry.isPinned { throw invalidEntry }`（`ManualAcademicEntry.swift:86-88`），而 `invalidEntry` 的文案是「请填写考试名称和所需信息。」（`AcademicStore.swift:17`）。
- **为什么是问题**：用户只是想给四级填个满分、填了 710 没填分，点保存得到的却是「请填写考试名称和所需信息」——名字明明填了。用户无法从文案判断到底要改哪一项，也不知道只填满分是无效的。
- **建议**：`hasScore == false` 时禁用「考试满分」，并让 `StoreError` 区分「只填了满分但没分数」「无成绩不能置顶」两种错误，直接给对应文案；同时 `onChange` 里清空旧的 `errorMessage`，成功修改后不要留着上一次的报错。
- **影响面 / 迁移成本**：`ManualAcademicForm` 禁用条件 + `StoreError` 增加 error case（不影响持久化格式），约 20 行；需补一条验证测试。
- **置信度**：高。复现：手动添加成绩 → 只填「考试满分」不填分数 → 保存。

#### AC-10 · P2 · 固定字号与「减弱动态效果」缺失（无障碍）
- **现状**：`GPARing` 用 `.font(.system(size: 23/17/12))` 与固定 `frame`（`GradeComponents.swift:24-31`、`GradeComponents.swift:64-66`）；`GradeComponentRow` 用 13/12/15/17 固定字号加固定宽度 72/40/60（`GradeDetailComponents.swift:65-98`）；`GPAnalysisView` 的指标也是 36/28 等固定字号（`GPAnalysisView.swift:73-112`）。`GPARing` 的 `.animation(.easeOut...)`（`GradeComponents.swift:21`）与 `GradeCard` 的 `.animation(... value: included)`（`:92`）不检查 `accessibilityReduceMotion`（同类里 `SemesterCardStyle` 已正确读取，`AcademicSections.swift:90-97`）。
- **为什么是问题**：开大号动态字体后，这些固定字号的圆环数字、成绩组成行仍不放大，且固定宽度会更早截断；开「减弱动态效果」的用户仍会看到圆环/勾选动画。页面其它部分（`GradeSummaryCard` 已按 `typeSize.isAccessibilitySize` 切换布局）做了适配，这几处是遗漏。
- **建议**：把固定字号换成 `@ScaledMetric(relativeTo:)` 或语义字号 `.font(.system(.body, design: .rounded))` 并允许换行；动画前读 `@Environment(\.accessibilityReduceMotion)`；`GPARing` 补 `.accessibilityLabel("平均学分绩点 \(...)")` 与 `.accessibilityElement(children: .combine)`。
- **影响面 / 迁移成本**：4–6 个组件的小改，约 40–80 行，无逻辑风险；建议配一张最大动态字体的截图回归。
- **置信度**：中高（代码层面确定；具体截断程度未在真机验证）。

#### AC-13 · P2 · 付费墙返回后不续做原操作
- **现状**：`AcademicToolbar.download` 先判断 `iapStore.hasActiveSubscription`，不满足就 `showSubscription = true; return`（`AcademicToolbar.swift:55-58`）；`AcademicView.openManual` 同样（`AcademicView.swift:248-253`）；`GPAnalysisView` 自己再按 `hasActiveSubscription` 决定渲染分析还是 `SubscriptionView()`（`GPAnalysisView.swift:16-18`）。订阅页没有 `dismiss` 逻辑（`SubscriptionView.swift` 无 dismiss 调用）。
- **为什么是问题**：用户点「下载成绩」→ 被带到订阅页 → 买完 → 回到原页后什么都不会发生，必须再点一次「下载」；从 `+` 手动添加同理。操作上下文丢失，而且「我刚才为什么被带到这」的解释也只在订阅页里。
- **建议**：在触发门口记一个 `pendingAction`（例如 `.download(sections)`/`.manualAdd`），订阅成功后自动继续或弹一次「已开通，继续下载？」确认；至少返回时自动弹出原操作对应的按钮状态提示。
- **影响面 / 迁移成本**：`AcademicView` 内加一个 `@State pendingAction`，配合 `onChange(of: iapStore.hasActiveSubscription)` 执行；约 20–40 行。涉及 `IAPStore` 状态变化时机，建议真机走一遍 sandbox 购买。
- **置信度**：中（代码链路确定；是否订阅页内有别的自动返回未逐一确认）。

#### AC-14 · P2 · 「从学校导入」无视当前学期筛选
- **现状**：`AcademicView` 的 `+` 菜单「从学校导入」只是 `showImport = true`（`:77`），空态按钮也是（`:243`）；`OneTimeImportSheet` 的 `range` 恒为 `AcademicImportRange()`（`OneTimeImportSheet.swift:14`，即全部学期）。相对地，`openManual` 会用 `record?.period ?? period ?? periods.first`（`AcademicView.swift:248-253`），手动添加会沿用当前选中的学期。
- **为什么是问题**：用户先筛到某个空学期，点「暂无考试安排 → 从学校导入」，导入面板却默认「全部学期」，把学制内所有已开始学期都查一遍；想只补这个学期还得手动进「高级选项 → 滚轮」再选一次。同一个入口里手动与导入的行为不一致。
- **建议**：`OneTimeImportSheet` 增加 `initialRange: AcademicImportRange` 参数，`AcademicView` 用 `period` 构造（单选学期）；空态和 `+` 菜单统一调用。可保留「全部学期」选项让用户改。
- **影响面 / 迁移成本**：约 10–20 行，无数据影响；现有 `AcademicImportPicker` 已支持该 range。
- **置信度**：高。

### B. 性能与可靠性

#### AC-3 · P0 · 档案读取失败静默变空档案，无错误出口
- **现状**：`User.loadAcademic` 的 `catch` 只做了 `academicOwner = nil; academic = Academic()`，注释并说明「不展示上一个用户的记录」（`User.swift:60-70`）。`AcademicStore.load` 遇到已存对象不是 `Data` 或 JSON 解码失败时抛 `.unavailable`（`AcademicStore.swift:33-38`）。`AcademicView` 没有读取错误状态，只能落到 `sections.isEmpty` 的空态（`AcademicView.swift:153-155`）；下一次写操作（`updateAcademic`，`User.swift:73-82`）才把「无法读写本地学业数据，原有记录已保留。」抛给用户。
- **为什么是问题**：用户的学业档案若因磁盘/升级/坏数据解不出来，打开页面只会看到「暂无考试安排 / 暂无成绩」，看起来像数据没了；没有重试、没有错误文字、也没有进入旧缓存或导出的入口。下一次任何置顶/勾选会莫名报错。而原有数据其实还在 `UserDefaults` 里（`load` 没有写回空档案），只是用户完全不知道。
- **建议**：`User` 增加 `academicLoadError: String?` 并在 `AcademicView` 顶部/空态展示「本地学业数据读取失败」+ 重试/保留原数据说明；写失败和读失败区分文案；同时把 `AcademicStore.migrate` 里的 `try?`（`:88-96,122-124`）失败统计出来。重试可从重新 `loadAcademic` 开始。
- **影响面 / 迁移成本**：`User` 增一个 `@Published` 状态、`AcademicView` 增错误态 UI，约 30–60 行；不改存储格式。可先写一条测试向 `academic_v1_<学号>` 写非法 Data 验证。
- **置信度**：高（代码链路确定）。复现：向 `academic_v1_<学号>` 写 `Data("invalid".utf8)` 后重开（测试 `migrateLegacy` 已用此方式断言 `load` throws），再查看学业页。

#### AC-4 · P0 · 考试时间解析/保存用设备时区，破坏 `Calendar.school` 约定
- **现状**：`Exam.timeFormatter.timeZone = .autoupdatingCurrent`（`AcademicModel.swift:282`），`dateFormat = "yyyy-MM-dd HH:mm"`；`startTime`/`endTime` 由此解析（`:257-277`），倒计时、排序、加入日历都消费它。手动录入的「同一天」校验用 `Calendar.current`（`ManualAcademicEntry.swift:60-63`），`ManualAcademicForm.save` 重拼结束日期也用 `Calendar.current`（`ManualAcademicForm.swift:105-110`）。而项目其余部分明文约定学校时区：`Calendar.school` 固定 Asia/Shanghai（`SchoolCalendar.swift:6-11`，`code-organization.md` 也把 `Calendar.school` 列为统一规则）。
- **为什么是问题**：教务返回的 `kssj` 是学校当地时间（无时区）。设备在非东八区（留学/旅行/时区改错）时，`"09:00"` 会被解释成设备本地 09:00，绝对时刻偏移；倒计时、按时间排序、加入系统日历的时间都可能差几小时。用户切换设备时区后，同一条已存考试的时间含义也会跟着变。
- **建议**：`Exam` 的日期解析固定用 `Calendar.school`（Asia/Shanghai）；手动录入的 `DatePicker` 以学校时区解释用户输入（可保留设备当前日期做默认），校验同一天也用 `Calendar.school`。`EKEvent` 的 `startDate/endDate` 是绝对时刻，按学校时区解析后再写即可正确显示。
- **影响面 / 迁移成本**：`Exam.timeFormatter.timeZone` 一行 + 手动表单解析路径 2 处；已存手动 `kssj` 字符串本身不带时区，本次改动会改变其解释，需要在发版说明里提示跨时区用户重看；并补一条把 `TimeZone` 设成非东八区的单测。
- **置信度**：高（时区不一致代码事实明确）；「实际用户里有多少跨时区设备」未验证。

#### AC-6 · P2 · 用错误文案子串判定「学期未开放」
- **现状**：`OneTimeImport.process` 的 catch 用 `let message = error.localizedDescription` 后 `guard message.contains("学期"), message.contains("未开放") else { throw error }`（`OneTimeImport.swift:155-160`），满足就当作「未开放」继续下一项。
- **为什么是问题**：这条规则依赖服务端中文文案。后端改一个字（「未开启」「尚未开放」）、或换成本地化/英文提示，「未开放」就会变成硬失败，整轮导入停在第一个未开始学期；反过来，任何同时含「学期」「未开放」的其它错误（例如「该学期选课未开放」）会被静默吞掉，只在最后以「未开放」的合成错误出现。
- **建议**：让 `ShishanyouniV3Error`/直连错误带结构化 `code` 或专门 `case semesterUnavailable`（若后端没给 code，由 `ExamAPI/GradeAPI` 层统一翻译成类型化错误）；`process` 用 `catch let e as AcademicQueryError where e == .semesterUnavailable` 判断，不再看文案。
- **影响面 / 迁移成本**：需要改错误定义及 2 个 API 的上抛路径，约 40–80 行；保留「文案 → 类型」的转换点并补测试。
- **置信度**：高（代码事实）；线上「未开放」的确切文案无法从静态代码确认。

#### AC-8 · P2 · 导出长图不吃 `colorStyle`（和色彩模式）
- **现状**：`exportAcademicImage` 直接 `ImageRenderer(content: AcademicExportView(kind: kind, sections: sections))`（`AcademicExporter.swift:12`），没有注入任何 environment；而 App 在根节点统一注入 `.environment(\.colorStyle, colorStyle)`（`shishanyouniApp.swift:99`）。`ExamMetadata` 与 `ExamTimeAndPlace` 的蓝色/橙色/红色/绿色来自 `@Environment(\.colorStyle)`（`ExamComponents.swift:176-188,217-258`），默认值是 `ColorStyle.default`（`ColorStyle.swift:29-32`）。
- **为什么是问题**：用户自选了主题配色后，屏幕上的考试卡是主题色，导出的长图仍是默认蓝；深色模式下 `ImageRenderer` 默认浅色路径也会让「导出图」与屏幕上看到的不一致。用户会以为导出坏了。
- **建议**：在 `exportAcademicImage` 里显式传入 `colorStyle`（调用方 `AcademicToolbar` 已能读 environment），并明确决定导出使用浅色（更适打印/分享）还是跟随当前 `colorScheme`；如果决定固定浅色，就一直用固定浅色，不要让主题色再取默认。
- **影响面 / 迁移成本**：`exportAcademicImage` 增 1–2 个参数，约 10–20 行；需在自定义主题 + 深色模式下各截一张图对比。
- **置信度**：中（`ImageRenderer` 不继承调用方环境是 SwiftUI 的已知行为；**待确认**：请在自定义主题下导出实际长图确认取色）。

#### AC-9 · P2 · 长图导出在主线程、无进度、极端高度失真
- **现状**：`exportAcademicImage` 标了 `@MainActor`（`AcademicExporter.swift:5`），`ImageRenderer` 渲染、`render { height = size.height }` 二次布局、`uiImage` 全在主线程（`:12-18`）；`AcademicToolbar.download` 只置 `isExporting = true` 禁用自身按钮，没有进度 UI（`AcademicToolbar.swift:55-69`），`Task` 也不能在离开页面时取消。`renderer.scale = min(3, 16_000 / height)`（`AcademicExporter.swift:17`）：高度超过 16,000pt 时 scale 会降到 1 以下。
- **为什么是问题**：5 年成绩 + 每门成绩组成的长图可能很大，主线程整张渲染会出现可感知卡顿/瞬间黑屏；用户只看到按钮变灰，不知道是否在生成。极端多学期时 scale<1 得到 100 多像素宽的长图文字不可读，还没有任何提示。
- **建议**：给 `isExporting` 增加 `ProgressView` 式提示；`Task` 在 view 消失时取消；对 `sections` 设上限或按学期拆图；scale 低于 1 时至少放大 `scale` 下界或提示「范围过大，请缩小到一两个学期」。是否可把 `ImageRenderer` 放到后台 task 需要实测（它要求 MainActor，可先做进度与上限）。
- **影响面 / 迁移成本**：UI + 参数校验小改，20–40 行；真正的后台渲染重构成本高，建议先做提示与上限。
- **置信度**：中高（主线程与公式确定；实际耗时未量）。

#### AC-15 · P2 · 每次轻操作全量 JSON 编码 + UserDefaults 写 + 回读校验
- **现状**：`setPinned` / `setGradeIncludedInGPA` / 删除等最终都走 `User.updateAcademic`：`var next = academic; update(&next); try academicStore.save(next, username:)`（`User.swift:73-82`）；`save` 每次 `JSONEncoder().encode(academic)` → `defaults.set(data)` → 立刻 `defaults.data(forKey:) == data` 再取回比较（`AcademicStore.swift:47-54`）。
- **为什么是问题**：学业档案是「一个学号一个 `UserDefaults` JSON 大 blob」。成绩组成（`components`）会让它很快到几百 KB；每次点一下 GPA 勾选或置顶都要主线程编码 + 同步回读。当前数据量下可能看不出，但这是每次用户交互都会走的路径，也是未来加字段/加学期的扩展瓶颈（`UserDefaults` 也不是适合存几百 KB 文档的介质）。
- **建议**：先量（Instruments / 加一次 log 记录 encode 耗时与字节数）再决定；可行方向：换成 Application Support 下的 JSON 文件并异步写、把回读校验去掉或改为 DEBUG 断言、把多次轻量修改 debounce 合并。若暂不改，至少记录档案体积以便预警。
- **影响面 / 迁移成本**：改存储后端需要迁移旧 `academic_v1_<学号>` 与回滚策略，成本较高；去掉回读或加日志是 15 分钟的小改。
- **置信度**：中高（机制确定；实际耗时与体积未量测）。

### C. 可读性、可维护性与测试

#### AC-11 · P2 · `GradeTranscriptAPI` 已实现但从未接入（133 行 + 100 行单测）
- **现状**：`GradeTranscriptAPI` 提供了成绩单资格检查 → 生成 → 下载 PDF 的完整流程（`GradeTranscriptAPI.swift:20-52`），并有 URL 白名单校验（`:55-68`）与 `GradeTranscriptAPITests.swift`；但全仓 `grep` 只有其自身、`SchoolDirectAPI` 常量、单测引用，**没有任何 View/Service 调用它**。
- **为什么是问题**：这是 133 行 + 100 行测试的「半成品」：要么是忘了接的现成功能（见 D-1），要么是死代码，会让读代码的人误以为「官方成绩单」已经可用。
- **建议**：接入为学业工具栏/成绩导出菜单里的「官方成绩单 PDF」；若短期不上，在文件头标注状态并确认是否保留在编译 target。
- **影响面 / 迁移成本**：接入需要登录态的教务 cookie（`AcademicLogin` 可复用）与保存/分享 UI，约 100 行；放弃则删文件与测试。
- **置信度**：高（全仓引用已核）。

#### AC-12 · P2 · 通行证/功能开关门控散落在 6 个 View，规则有重复有偏差
- **现状**：同一组「`showCampusPassFeatures` && `iapStore.hasActiveSubscription`」的判定出现在：`AcademicView.swift:7,78-84,216-220,250`、`AcademicToolbar.swift:18,57`、`GradeResults.swift:7,38,76-90`（还另传 `locked` 给 context preview）、`ManualAcademicForm.swift:17,102`、`OneTimeImportSheet.swift:8,26-27,227`、`GPAnalysisView.swift:10,16`。`GradeResults` 用 `enabled` 决定预览是否显示组成，`GPAnalysisView` 自己做整页拦截，`AcademicToolbar` 只做按钮可见性——同一规则在不同视图里用了不同写法。
- **为什么是问题**：改规则（比如手动添加要不要通行证、体验期怎么算）要改 6 处，且容易漏；现在的形式已经出现「`AcademicToolbar` 只判断 `showCampusPassFeatures`，是否订阅要等点击后才判断，所以无通行证者还能看到并点进『分析』」这类不一致。
- **建议**：抽成一个小 `AcademicAccess` 结构/环境值（`canUsePassFeatures`、`canUseGradeComposition` 等）或统一的 view modifier；`AcademicToolbar` 也用 `hasPass` 控制是否显示锁/是否导航到订阅页。
- **影响面 / 迁移成本**：纯重构，约 80–120 行改动，容易回退；需要把现有各处行为列一张表逐一对照。
- **置信度**：高（引用已逐一确认）。

#### 测试与可维护性观察（非独立 finding）
- **做得好的地方**：`AcademicStoreTests.swift` 1,023 行、约 50 个 `@Test`，覆盖了两个来源合并、改期/考场变化、教学班歧义回退、迁移、置顶/GPA 勾选跨重导保留、手动录入校验、搜索、导出范围等核心状态机；`GradeCalculationsTests`、`AcademicTermTests`、`AcademicPreviewTests`、`GradeTranscriptAPITests` 也在。合并规则（`AcademicMerge.swift:7-170`）、`changes(since:)` 的变更去重、`AcademicStore.migrate` 的顺序重放都写得克制且注释清楚。
- **缺口**：没有针对 `OneTimeImport.run` 级别（非 `process`）的「未开放 → canResume」测试，没有时区测试（`Exam.parse` 在固定 UTC/非 UTC 下的行为），没有 `GPAnalysisView` 在搜索/单学期过滤下的快照测试，也没有 UI 层的无障碍/动态字体测试。建议为 AC-1、AC-2、AC-4 各补一条回归测试。
- **重复与复杂度**：`GPAnalysisView.swift` 291 行里 4 个分析卡片的 padding/背景/圆角写法重复 4 次（`:108-113,177-182,219-225,273-278`），可抽一个 `analysisCard()` modifier；`gpaColor`/`summaryGpaColor`/`gradeDetailColor` 三套阈值各自硬编码（`GradeCalculations.swift:82-97`、`GradeDetailComponents.swift:178-189`），例如同一 3.7 在单科是蓝色、汇总却变绿色——如果这是刻意的「汇总更严」请注释说明，否则应统一。

### D. 可新增的功能 / UX 增强（贴合现有数据）

| ID | 建议 | 现有数据/基础 | 成本 | 价值 |
| --- | --- | --- | --- | --- |
| D-1 | 接入「教务官方成绩单 PDF」：工具栏/成绩导出菜单新增入口，复用 `GradeTranscriptAPI.fetchPDF` 与现有 `AcademicLogin` 直连会话，存文件/ShareLink 分享 | `GradeTranscriptAPI.swift:20-68` 已完整实现，仅缺入口；`AcademicLogin` 可复用来拿 cookie | 低-中（约 100 行 + 权限/回调） | 高：很多学校场景需要官方成绩单 PDF，现成代码躺在那 |
| D-2 | 「目标绩点 / 毕业学分进度」小工具：输入目标 GPA 或目标总学分，用 `GradeStatistics` 已算好的 `totalCredits`、`gpa`、`xf` 推「还需多少学分」「剩余课程需平均多少分」 | `GradeStatistics`（`GradeCalculations.swift:10-46`）、`xf`、`kcxzmc`、`StudyPeriod` 都在 | 中 | 高：学生最高频的「我还能不能到 3.5」问题 |
| D-3 | 按课程性质（必修/选修/通识）筛选 + 分类统计 | `Grade.kcxzmc` 已解析（`AcademicModel.swift:306`）但 UI 从未使用（只有 AI prompt 取用） | 低（筛选 chip + 分组求和） | 中：看「专业课 GPA」「必修学分」不用切到别的 App |
| D-4 | 「本次成绩变化」留痕：导入后用 `changes(since:)` 的 diff 生成一条本地变更记录（哪门课 82→88），并在首页/通知提示 | `Academic.changes(since:)`（`AcademicMerge.swift:150-170`）已经是现成的 diff；只需存上一次快照的摘要 | 中 | 中：出分季很实用，且和现有导入闭环 |
| D-5 | 一键「全部考试加入系统日历」+ 长图用 `ShareLink` 分享（而不是只存相册） | `ExamCard.addExamToCalendar`（`ExamComponents.swift:96-148`）可抽取复用；`exportAcademicImage` 已有 `uiImage` | 低 | 中：省去一场一场点，分享也更顺 |
| D-6 | 成绩组成长图/导出：把 `detailComponents` 的环形与分项写进导出图，供家长/奖学金材料 | `GradeDetailComponents` 的 `GradeCompositionRing` 已有 | 中 | 中低：依赖组成是否已导入 |

**1–2 个优先建议**：D-1（现成代码、直接兑现价值）+ D-2（学生强需求、复用现有 `GradeStatistics`）。

## 4. 系统性问题（跨 finding 的根因）

1. **「展示筛选」和「统计范围」共用同一个 `sections` 值**：`AcademicView` 把 `search` 过滤后的 `sections` 同时喂给列表、统计、分析、导出（`AcademicView.swift:24,70-73`）。这是 AC-1 的根因；建议把「用户看到的列表过滤」和「统计范围（学期）」建模成两个显式值，而不是靠传参约定。
2. **失败态被「空态/文案」替代**：读失败 → 空档案（AC-3）；「未开放」→ 文案子串（AC-6）；迁移 → `try?` 静默（`AcademicStore.swift:88-96,122-124`）。结果是用户与开发者都难区分「真的没有数据」和「读取/解析失败」。建议统一一个可观测的 `AcademicError` 通道。
3. **时区约定在 Academic 内破功**：项目声明 `Calendar.school`（Asia/Shanghai）为准（`SchoolCalendar.swift:6-11`），但学业里用的是 `.autoupdatingCurrent` / `Calendar.current`（AC-4）。建议设 lint/测试守卫，或在 `Exam`/手动表单层集中用 `Calendar.school`。
4. **通行证/功能开关门控分散在 6 个 View**（AC-12），且「点击后拦截」（`AcademicToolbar`）与「整页拦截」（`GPAnalysisView`）混用，导致 AC-13 的体验断点。
5. **持久化是单 blob + 主线程全量写**（AC-15），读取失败没有接口暴露（AC-3）；`academic_v1_<学号>` 没有版本号/迁移钩子，将来模型必改（`AcademicRecord` 新增必填字段就会 decode 失败）时会直接落入 AC-3 的空档案路径。建议至少加 schema 版本字段与 decode 失败的备份策略。

## 5. 项目做得好的地方（应保留）

- **合并/去重规则**（`AcademicMerge.swift` 全篇）：先按教学班、无冲突课程号回退；场次按类型+时间；改期只在唯一同类型场次时归并；考场变化清座位；后续出现第二教学班时回退不确定关联。逻辑复杂但注释把取舍说清楚了，并有约 50 个单测作护栏；`changes(since:)` 只展示真的新增/更新，考虑到了 90 与 90.0 等价。
- **查询时间**按「学年×学期×类型×来源」四维独立记录，空结果也算成功，失败/取消不推进（`AcademicQuery` / `markQuery`），「最近导入」用最大值并明确说明其局限。
- **迁移**（`AcademicStore.migrate`）只读旧键、按时间从早到晚重放、只迁移能确认学期的行、保留旧键备份，且测试覆盖了学校码 `3/12`、全年/全部拆行、损坏数据。
- **细节与安全**：context preview 不依赖 EnvironmentObject、不联网（`GradeResults.swift:76-94`）；只申请 `.addOnly` 相册权限（`AcademicExporter.swift:9-10`）；`GradeTranscriptAPI` 对 PDF URL 做了 host/path 白名单（`:55-68`）；导出像素有上限，防止 OOM（`:17`）；`GradeCard` 的勾选按钮 44pt、有 VoiceOver 标签；`GradeSummaryCard` 对 accessibility 字号会切换单列。
- **可读性**：文件职责与 `docs/code-organization.md` 基本对得上，命名一致（Direct / Shishanyouni 前缀，`AcademicMerge` 的私有小函数清晰），全 Academic 未见 `print`/`TODO`/`try!`；中文错误文案整体友好。

## 6. 快速小优化清单（低成本，可顺手做）

| # | 位置 | 改法 | 收益 |
| --- | --- | --- | --- |
| 1 | `GPAnalysisView.swift:52` | 顶部加一行 scope 徽标（学期 / 搜索词），和 AC-1 一起做 | 消除「总绩点」误读 |
| 2 | `GradeResults.swift:33` + `GradeComponents.swift:130` | “记录课程”改「已计入 X / 共 Y 门」；无勾选时显示空态（AC-5） | 统计口径一眼可见 |
| 3 | `AcademicView.swift:243` | 空态「从学校导入」预填当前学期（AC-14） | 少点 3 次 |
| 4 | `AcademicView.swift:166-189` | 考试页顶部加一句「长按卡片可置顶、编辑或删除」；成绩页提示补充「长按也可置顶/编辑」 | 长按入口可发现 |
| 5 | `AcademicView.swift:37-41` | 「最近导入」补上来源（`AcademicQuery.source`）与相对时间，如「最近导入 · 狮山有你 · 2 小时前」 | 现在不知道是哪个源最近成功 |
| 6 | `ManualAcademicForm.swift:87` | `onChange(of: draft)` 时清 `errorMessage`，避免改完还显示旧错 | 表单反馈一致 |
| 7 | `GPAnalysisView.swift:76,89,102` | 把「总绩点」改「平均学分绩点」；「总课程」改「已计入课程」 | 术语准确 |
| 8 | `AcademicExportView.swift:13` | 长图标题下加一行「统计口径：仅含已勾选校内课程；手动成绩不计入 GPA · 导出时间」 | 长图可自证范围 |
| 9 | `GradeComponents.swift:24-31` | `GPARing` 补 `.accessibilityLabel` 并 `@ScaledMetric`；动画前读 `accessibilityReduceMotion` | 无障碍 |
| 10 | `AcademicImportPicker.swift:79` | `presentationDetents([.height(370), .large])`，避免大字号被截断 | 动态字体容错 |

## 7. 未覆盖与待确认清单

- **未编译/未跑测试**：本报告纯静态阅读；AC-1、AC-2、AC-4 的复现可先写一条 Xcode 测试/手动步骤确认，再动手修。
- **待确认（产品意图）**：AC-1 搜索是否应该进入统计范围；AC-8 长图是否刻意固定浅色/默认主题；AC-10 的视觉截断程度；AC-4 是否真的存在跨时区用户（可在 `Calendar.school` 与 `.autoupdatingCurrent` 间加一条时区单测判断）。
- **未实测**：`ImageRenderer` 在真实 5 年成绩 + 组成下的耗时/内存；真实学校 `kssj` 格式变体；`「未开放」` 线上实际文案；学校接口 `xh_id` 缺失时用学号回退是否够（`GradeAPI.swift:85`）。
- **审计边界外**：Home 近期考试（`NextEventView` 使用 `visibleAcademic.exams`）、AI 学业数据读取、Widget 与本报告只在交叉点读过；如它们对 `Exam.startTime`/时区、`GradeStatistics` 有依赖，AC-4/AC-5 的修复需同步验证。
