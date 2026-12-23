# academic 验收记录（task-13）

- 负责人：academic-fix
- 基线：`00f70b7`（共享工作区，多队友并行修改；本记录只覆盖 Academic ownership 内的改动）
- 范围：`docs/audit/academic.md` 的 **AC-1..AC-5**（3 P0 + 2 P1，全部）；另按 lead 与 app-account-fix 的 AC-6 清单，适配了 `Education/Academic/Components/AcademicLogin.swift` 的「已绑定但本次启动没有学校密码」提示（属于 app-account AC-6 的外模块适配，不计入本表 5 条）。
- 构建命令：`xcodebuild build -project shishanyouni.xcodeproj -scheme shishanyouni -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/dd-academic-fix CODE_SIGNING_ALLOWED=NO`
  - 结果：**BUILD SUCCEEDED**（2026-12-23 20:00:41，exit 0）。
- 新增测试：`shishanyouniTests/AcademicAuditFixTests.swift`（13 个 `@Test`；覆盖 AC-1..AC-5 与 AC-6 适配）→ **13/13 passed**；既有相关 5 套件 **65/65 passed**。
- 既有测试仅改一处：`AcademicStoreTests.manualPeriodChoices` 的 `Calendar(identifier: .gregorian)` → `Calendar.school`（与 AC-4 新约定一致）。
- 未改 `docs/audit/**` 与 `docs/代码审计报告.md`。未改其它 ownership 文件（`Account.swift` 是 app-account-fix 的改动，只调用其新 API）。

## 验收总表

| ID | 状态 | 改动文件 | 验证方式 |
|---|---|---|---|
| AC-1 (P0) | 已修 | `AcademicScope.swift`（新）、`AcademicView.swift`、`AcademicToolbar.swift`、`GPAnalysisView.swift`、`AcademicExport.swift`、`AcademicExporter.swift`、`GradeResults.swift` | 代码点：`AcademicView` 的 `scopeSections = scope.sections(in:kind:)`（只按 `period` 过滤、不传 `search`）才进 Toolbar；分析页顶部 `Label(scope.caption)` 显示「统计范围：25–26 二 / 全部学期」，并注明搜索只筛列表；长图头部 `exportCaption` + 导出时间；术语「总绩点→平均学分绩点 / 总学分→已计入学分 / 总课程→已计入课程」。测试：`statisticsScopeIgnoresSearch`、`exportViewRendersScopeCaption`。构建通过。 |
| AC-2 (P1) | 已修 | `OneTimeImport.swift`、`OneTimeImportSheet.swift` | 代码点：新增 `@Published unavailable: Set<Item>`；`processedCount = completed + unavailable`；`canResume = componentProgress != nil \|\| (processedCount > 0 && processedCount < total)`；`process` 跳过 `completed` 与 `unavailable`；`prepareForRun()` 在主动重新开始（`!canResume`）时清空 `unavailable`，续查保留；`run` 开头调用、结尾按 `unavailableTitles` 抛错；Sheet 按钮 `canResume` 优先、否则 `hasUnavailable → 「重新检查未开放学期」`，进度改用 `processedCount`，错误区说明未开放项目已跳过。测试：`unavailableSemestersDoNotStallResume`、`resumeSkipsUnavailableItems`（既有 `selectedImports` / `sequentialQueries` / `resumeAfterStop` 原断言不变）。构建通过。 |
| AC-3 (P0) | 已修 | `AcademicStore.swift`、`User.swift`、`AcademicView.swift` | 代码点：`StoreError` 增 `readFailed`/`writeFailed` 独立文案；`loadResult` 带 `migrationFailures`（`migrate` 的 `try?` 改 do/catch 计数）；`recover(username:)` 先备份损坏 raw 数据到 `academic_v1_backup_<学号>_<时间戳>[_n]`，再移除损坏主档案并重放旧版缓存；`User` 增 `@Published academicLoadError / academicLoadWarning`、`retryLoadAcademic()`、`recoverAcademic() -> String`，`updateAcademic` 的 owner 守卫改抛 `readFailed`；`AcademicView` 在 `academicLoadError != nil` 时显示「本地学业数据读取失败」错误态（替换「暂无成绩」空态）+「重试」+「尝试从旧版缓存找回」（确认后备份找回并 alert 结果）。测试：`readFailureDoesNotOverwriteAndRecovers`、`migrationFailuresAreCounted`、`userSurfacesLoadErrorAndRecovers`。构建通过。 |
| AC-4 (P0) | 已修 | `AcademicModel.swift`、`ManualAcademicEntry.swift`、`ManualAcademicForm.swift`、`AcademicPeriod.swift` | 代码点：`Exam.timeFormatter.timeZone = Calendar.school.timeZone`（`calendar = .school`，不再 `.autoupdatingCurrent`）；手动录入同一天/顺序校验 `Calendar.school`；`ManualAcademicForm.save` 用 `Calendar.school` 重拼 end；3 个 DatePicker `.environment(\.timeZone, Calendar.school.timeZone)`；`AcademicPeriod.initialExamStart` 改 `Calendar.school`。测试：`examTimeUsesSchoolCalendar`（绝对时刻 1781481600 = 2026-06-15 08:00 +08，`timeFormatter.timeZone.identifier == Asia/Shanghai`，且 ≠ 洛杉矶同时钟）、`manualExamUsesSchoolCalendar`、`initialExamStartUsesSchoolCalendar`；既有 `manualPeriodChoices` 改 `Calendar.school`。构建通过。 |
| AC-5 (P1) | 已修 | `GradeCalculations.swift`、`GradeComponents.swift`、`GradeResults.swift`、`GPAnalysisView.swift`、`AcademicExport.swift`、`AcademicToolbar.swift` | 代码点：`GradeStatistics` 增 `hasGPA = totalCredits > 0`、`gpaText`（无学分 → 「—」）、`includedCourseText(total:)`（「N / M 门」）、`gpaEmptyTitle`（未勾选 → 「尚未勾选计入 GPA 的课程」；已勾选但学分为 0 → 专用文案）；`GPARing.gpa` 改 Optional，nil 显示「—」；`GradeSummaryCard` 在 `gpaEmptyTitle != nil` 时显示空态（不出现 0.00），正常时 `已计入课程 N / 共 M 门`、`已计入学分`，并注明「仅统计已勾选的校内课程」；`GradeResults`/`AcademicToolbar` 传 `totalCourseCount`；`GPAnalysisView` 用 `gpaText`/`includedCourseText`。测试：`gpaEmptyStateTexts`、`allUncheckedLeavesNoIncludedGrades`。构建通过。 |

## 逐条说明（根因 → 改法 → 取舍）

### AC-1（P0）搜索词/学期筛选静默收窄 GPA 分析与长图范围

- **根因**：`AcademicView.body` 把 `sections(search: keyword)`（搜索过滤后的）同时传给列表 `results` 与 `AcademicToolbar`；Toolbar 再从同一份 `sections` 派生分析和下载范围，分析页只有一句「仅统计当前范围内勾选的校内课程」，页面标题叫「总绩点」。
- **改法（解耦 + 显著标范围，两个都做）**：
  1. 新增 `Models/AcademicScope.swift`：`period` → `title`（「25–26 二」/「全部学期」）、`caption`（「统计范围：…」）、`sections(in:kind:)`（只按学期过滤，**不应用搜索词**）。
  2. `AcademicView`：`sections` 仍用于列表展示；Toolbar 改用 `scopeSections`。列表搜索只收窄屏幕列表，不再进入分析/长图。
  3. `GPAnalysisView`：顶部显式 `Label(scope.caption)`，并写明「仅统计当前范围内已勾选的校内课程；列表搜索词不影响统计范围。」；「总绩点→平均学分绩点」「总学分→已计入学分」「总课程→已计入课程（N / 共 M 门）」。
  4. `AcademicExportView`：头部 `统计范围：<范围> · 仅含已勾选校内课程 · 手动成绩不计入 GPA` + `导出于 …`；考试长图显示 `范围：<范围>`。
  5. `GradeResults`：「总成绩」在只有单个学期范围时带上该学期名（`总成绩 · 25–26 二`）。
- **产品取舍**：审计给了两条路（搜索也参与统计但标范围 / 搜索不参与统计）。本次按「展示筛选与统计范围解耦」落地：**搜索只筛列表，统计与长图只跟学期筛选**，并在分析页/长图头部把范围写明。若产品其实希望「搜索子集也能算 GPA」，需另行确认后在分析页/长图同时展示搜索词。
- **复验步骤**：成绩页搜「高等数学」→ 点「分析」→ 顶部统计范围是当前学期（或全部学期），已计入课程数与未搜索时一致；导出成绩长图顶部有「统计范围：…」；选「25–26 二」后再分析，顶部显示「统计范围：25–26 二」。

### AC-2（P1）「未开放」学期让 canResume 恒真、继续导入原地打转

- **根因**：`process` 捕获「学期…未开放」只 append 到局部 `unavailable` 后 `continue`，没有记入任何已处理集合；`completed.count < total` 恒成立 → `canResume` 恒真 → Sheet 按钮保持「继续导入剩余项目」，点击重跑同一批未开放项。
- **改法**：
  1. `OneTimeImport.unavailable: Set<Item>`（`@Published`）；catch 未开放文案时 `self.unavailable.insert(item)`。`completed` 仍只记「导入成功」，语义不混。
  2. `processedCount = completed.count + unavailable.count`；`canResume = componentProgress != nil || (processedCount > 0 && processedCount < total)`（未开放项计入已处理，不再让 canResume 恒真）。
  3. `process` 的循环条件跳过 `completed` 与 `unavailable`；续查不会重新请求未开放项。
  4. `prepareForRun()`：`if !canResume { unavailable.removeAll() }`；`run` 在 `process` 之前调用它（在清 `componentProgress` 之前）。效果：硬错误后的续查保留「未开放」跳过结果；一轮结束后的主动重新开始 / 「重新检查未开放学期」会把它们重新尝试（学期后续开放可导入）。
  5. `run` 结尾改用 `unavailableTitles` 抛未开放错误（覆盖续查路径保留的 unavailable）。
  6. `OneTimeImportSheet`：按钮 `canResume` → 「继续导入剩余项目」；否则 `hasUnavailable` → 「重新检查未开放学期」；进度 `done = importer.processedCount`；错误区加说明「未开放项目已跳过，不再算作剩余项目；学期开放后可点下方按钮重新检查。」
- **复验步骤**：选 1 个未开放学期 + 1 个已开始学期，一键导入 → 结束时已完成项保留、未开放项提示；底部按钮不是「继续导入剩余项目」，而是「重新检查未开放学期」；直接再点会重新检查未开放学期（不会无限重试成死循环）。
- **未做**：审计中的 AC-6（P2，用 `localizedDescription` 子串识别「未开放」）不在 P0/P1 范围，未改。

### AC-3（P0）学业档案解码失败被静默当成空档案

- **根因**：`User.loadAcademic` catch 只 `academicOwner = nil; academic = Academic()`，没有错误状态；`AcademicView` 只会落到「暂无成绩」空态；`AcademicStore.migrate` 的 `try?` 把失败条数吞掉。
- **改法**：
  1. `AcademicStore.StoreError` 新增 `.readFailed`（「本地学业数据读取失败，原有记录已保留。」）与 `.writeFailed`（「本地学业数据保存失败，原有记录未变。」）；`load` 解码失败/非 Data → `readFailed`；`save` 的 encode/回读失败 → `writeFailed`。
  2. `AcademicStore.LoadResult { academic, migrationFailures }` + `loadResult(username:)`；`migrate` 的 `try?` 改 `do/catch` 并计数。新增 `recover(username:)`：把损坏的 raw 数据备份到 `academic_v1_backup_<username>_<stamp>[_n]`，移除 `academic_v1_<username>`，再 `loadResult` 重放旧版缓存（旧键仍保留）。
  3. `User`：`@Published private(set) var academicLoadError: String?` / `academicLoadWarning: String?`；`loadAcademic` 成功清错、失败设置 `academicLoadError = error.localizedDescription`（并 `academic = Academic()`、`academicOwner = nil`，不写回）；新增 `retryLoadAcademic()` 与 `recoverAcademic() -> String`（返回可展示的找回结果）；`updateAcademic` 在 load 失败时改抛 `readFailed`（不再是笼统的 unavailable）；迁移失败数 > 0 时设置 warning。
  4. `AcademicView`：`results` 最前面判 `user.academicLoadError != nil` → `academicLoadFailure`（`ContentUnavailableView`：「本地学业数据读取失败」+「原有的学业记录仍保存在本机，没有被覆盖。请先重试；如果仍然失败，可以尝试从旧版缓存找回。」+「重试」/「尝试从旧版缓存找回」按钮）。找回前 `confirmationDialog` 说明会先备份损坏数据、无旧缓存时会重置；结束后 `alert` 显示 `recoverAcademic()` 的文案。页顶还会显示迁移失败 warning（如有）。
- **复验步骤**：向 `academic_v1_<学号>` 写 `Data("invalid".utf8)` 后进入学业页 → 显示「本地学业数据读取失败」错误态（不是「暂无成绩」）；「重试」仍失败且原 raw 数据未被覆盖；「尝试从旧版缓存找回」确认后先备份再重放旧缓存；如果无旧缓存，提示已重置并需重新导入。
- **取舍**：不自动删除/自动修复损坏数据；找回需用户确认，而且一定先备份。没有旧版缓存时只能重置为空档案并提示重新从学校导入。

### AC-4（P0）考试时间设备时区 vs Calendar.school

- **根因**：`Exam.timeFormatter.timeZone = .autoupdatingCurrent`；手动录入同一天校验/重拼 end 用 `Calendar.current`；`initialExamStart` 用无时区 gregorian 日历。
- **改法**：`Exam.timeFormatter` 改 `calendar = Calendar.school`、`timeZone = Calendar.school.timeZone`（同时把 `timeFormatter` 从 private 提为 internal 供测试断言时区）；`ManualAcademicEntry.saveManualEntry` 的 `isDate(inSameDayAs:)`/`compare` 改 `Calendar.school`；`ManualAcademicForm.save` 的 end 构造改 `Calendar.school`，3 个 DatePicker 统一 `.environment(\.timeZone, Calendar.school.timeZone)`（按学校时区显示/编辑）；`AcademicPeriod.initialExamStart` 改 `Calendar.school`。
- **验证**：`examTimeUsesSchoolCalendar` 断言 `2026-06-15(08:00-10:00)` → `startTime == Date(timeIntervalSince1970: 1_781_481_600)`（= 上海 08:00）、`endTime == 上海 10:00`，`Exam.timeFormatter.timeZone == Asia/Shanghai`，且与洛杉矶同时钟解释的绝对时刻不同；`manualExamUsesSchoolCalendar` 用「上海同一天但在洛杉矶跨天」的 07:00–23:30 能保存并 round-trip，而上海跨天（23:00–次日 01:00）会被拒；`initialExamStartUsesSchoolCalendar` 断言默认 09:00 上海。
- **风险**：已存手动考试的 `kssj` 字符串不带时区，本次修复会改变跨时区设备上旧手动记录的绝对时刻，发版说明应提醒跨时区用户重看自己的手动考试；系统日历里的 EKEvent 是绝对时刻换算，按学校时区解析后写入（在本机日历显示可能仍是设备时区，但对应的是学校那场考试的真实时刻）。

### AC-5（P1）全部取消 GPA 勾选后仍显示 GPA 0.00

- **根因**：`GradeResults` 只要范围内有校内成绩就渲染 `GradeSummaryCard(includedGrades: grades.filter(\.countsTowardGPA))`；全取消（或学分合计 0）时 `GradeStatistics.gpa` 由 `credits > 0 ? … : 0` 得 0，`GPARing` 直接显示 0.00，指标是「记录课程 0 门 / 总学分 0.0」。
- **改法**：
  1. `GradeStatistics` 增展示 helper：`hasGPA`（`totalCredits > 0`）、`gpaText`（无学分 → 「—」）、`includedCourseText(total:)`（「N / M 门」）、`gpaEmptyTitle`（`courseCount == 0` → 「尚未勾选计入 GPA 的课程」；有课但学分为 0 → 「已计入课程的学分为 0，无法计算 GPA」）。
  2. `GPARing.gpa` 改 `Double?`，nil 显示「—」；`GradeSummaryCard` 在 `gpaEmptyTitle != nil` 时走空态（GPARing 显示「—」+ 标题 + 指引，不出现 0.00），正常时显示 `已计入课程 N / 共 M 门`、`已计入学分`（不再叫「记录课程 / 总学分」），并加脚注「仅统计已勾选的校内课程；未勾选课程不计入平均分、学分和 GPA。」
  3. `GradeResults` 传 `totalCourseCount: grades.count`；`AcademicToolbar` 给 `GPAnalysisView` 和 `exportAcademicImage` 都传 `sections.flatMap(\.courseGrades).count`；`AcademicExportView` 在范围内有校内课程但全部未勾选时也显示空态汇总卡（不再显示 0.00）；`GPAnalysisView` 用 `gpaText` / `includedCourseText`。
- **验证**：`gpaEmptyStateTexts`（空、有勾选、学分为 0 三类文案）；`allUncheckedLeavesNoIncludedGrades`（走真实 `setGradeIncludedInGPA(false)` 后统计为空态）。

### 附加：app-account AC-6 的 Academic 调用点适配（非本报告 AC 条目）

- `AcademicLogin.login(_:username:password:requiresPasswordReentry:)` 增加可选参数；空密码时：`requiresPasswordReentry == true` → `Account.passwordReentryGuidance`（「本次启动没有可用的学校密码。请前往「我的 → 账号设置 → 绑定与管理账号」重新输入密码后再试。」），否则保留原「请先绑定统一身份认证账号。」。
- `OneTimeImport.session(for:)` 传 `user.account.requiresPasswordReentry`。未直接改 `Account.swift`（app-account-fix ownership）。
- 测试：`AcademicAuditFixTests.passwordReentryGuidance`。app-account-fix 的验收表把 AcademicLogin 列为「待 owner 适配」，现已完成。

## 新增 / 修改单测

新文件：`shishanyouniTests/AcademicAuditFixTests.swift`（13 条）：
- AC-1：`statisticsScopeIgnoresSearch`、`exportViewRendersScopeCaption`
- AC-2：`unavailableSemestersDoNotStallResume`、`resumeSkipsUnavailableItems`
- AC-3：`readFailureDoesNotOverwriteAndRecovers`、`migrationFailuresAreCounted`、`userSurfacesLoadErrorAndRecovers`
- AC-4：`examTimeUsesSchoolCalendar`、`manualExamUsesSchoolCalendar`、`initialExamStartUsesSchoolCalendar`
- AC-5：`gpaEmptyStateTexts`、`allUncheckedLeavesNoIncludedGrades`
- AC-6 适配：`passwordReentryGuidance`

相关既有测试（本次回归）：`AcademicStoreTests`（含 `selectedImports`、`sequentialQueries`、`resumeAfterStop`、`manualEntryRoundTrip`、`manualEntryValidation`、`examTimes`、`examOrder`、`manualPeriodChoices`）、`GradeCalculationsTests`、`AcademicPreviewTests`、`AcademicTermTests`、`SharedRulesTests`。

## 构建与测试结果

### 构建

```
xcodebuild build -project shishanyouni.xcodeproj -scheme shishanyouni \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/dd-academic-fix CODE_SIGNING_ALLOWED=NO
```

- 结果：**BUILD SUCCEEDED**（2026-12-23 20:00:41，exit 0）。

### 新增回归测试（独立模拟器，未用共享 booted iPhone 17 Pro）

```
xcodebuild test -project shishanyouni.xcodeproj -scheme shishanyouni \
  -destination 'platform=iOS Simulator,id=FE5F2309-DEB8-431F-9E33-AB16E8416F20' \
  -derivedDataPath /tmp/dd-academic-fix \
  -only-testing:shishanyouniTests/AcademicAuditFixTests CODE_SIGNING_ALLOWED=NO
```

- 结果：**TEST EXECUTE SUCCEEDED**；`Test run with 13 tests in 1 suite passed after 0.224 seconds.`（2026-12-23 20:17:15，exit 0）。
- 13 条逐条通过：AC-1 ×2、AC-2 ×2、AC-3 ×3、AC-4 ×3、AC-5 ×2、AC-6 适配 ×1（名称见上）。

### 既有相关套件回归

```
xcodebuild test-without-building -project shishanyouni.xcodeproj -scheme shishanyouni \
  -destination 'platform=iOS Simulator,id=FE5F2309-DEB8-431F-9E33-AB16E8416F20' \
  -derivedDataPath /tmp/dd-academic-fix \
  -only-testing:shishanyouniTests/AcademicStoreTests \
  -only-testing:shishanyouniTests/GradeCalculationsTests \
  -only-testing:shishanyouniTests/AcademicPreviewTests \
  -only-testing:shishanyouniTests/AcademicTermTests \
  -only-testing:shishanyouniTests/SharedRulesTests CODE_SIGNING_ALLOWED=NO
```

- 结果：**TEST EXECUTE SUCCEEDED**；`Test run with 65 tests in 5 suites passed after 0.766 seconds.`（2026-12-23 20:17:29，exit 0）。
  - `AcademicStoreTests` / `GradeCalculationsTests` / `AcademicPreviewTests` / `AcademicTermTests` / `SharedRulesTests` 全部 passed。
- 说明：测试使用新建的独立模拟器 `academic-fix-verify`（FE5F2309-…，iPhone 17 Pro / iOS 26.5），未在共享 booted 的 iPhone 17 Pro 上运行 `xcodebuild test`。共享工作区的其余模块测试构建曾被他人的中间态阻断，待其修复后本次测试构建成功。

## 风险点 / 待确认

- **AC-1 产品口径**：已选择「搜索只筛列表，不参与统计」；若产品要求搜索子集可统计，需重新确认并在分析/长图同时展示搜索词。
- **AC-4 跨时区的手动旧记录**：手动 `kssj` 不带时区，修复后跨时区设备上旧记录的绝对时刻会被重新解释，建议发版说明提示复查。
- **AC-3 找回的边界**：`recover` 只重放旧版 `exam_cache_*` / `grade_cache_*`；若没有旧缓存则重置为空档案（原始损坏数据已备份在 `academic_v1_backup_*`）；旧版缓存本身损坏时也会计数并只恢复能成功应用的部分。
- **AC-2**：`unavailable` 是内存态（随 `OneTimeImportSheet` 生命周期/`reset()` 清空）；「重新检查未开放学期」会重新尝试本轮未开放项，不是后台自动重试。识别「未开放」仍是文案子串（AC-6 P2，未在 P0/P1 范围）。
- 未改 P2：AC-6..AC-15（除 AC-6 适配的 app-account 条目外）不在本次任务范围。
- 行号基于修复后的工作区（基线 00f70b7 的审计行号只作定位参考）。共享工作区并行改动较多；构建期间曾几次被其他模块的中间态编译错误挡住（ImageCropperView 多余 `+`、ChooseCourse、Life LeaveFormModel），需以最终集成构建为准。
