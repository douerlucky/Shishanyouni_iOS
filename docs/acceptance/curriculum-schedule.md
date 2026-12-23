# Curriculum + Schedule 验收记录（task-19，lead）

- 范围：docs/audit/curriculum-schedule.md 的 CS-1..CS-6 全部 6 条 P1。
- 改动 owner：lead。
- 构建：`xcodebuild build -project shishanyouni.xcodeproj -scheme shishanyouni -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/dd-lead CODE_SIGNING_ALLOWED=NO` → BUILD SUCCEEDED；全量单测见 docs/acceptance/验收报告.md。
- 新增测试：`shishanyouniTests/SchedulePerformanceFixTests.swift`（5 @Test：重复实例快进等价/边界/completionKey/completion 快照）。

| ID | 状态 | 主要改动 | 验证方式 |
|---|---|---|---|
| CS-1 | 已修 | `CurriculumExporter.swift`：`exportCurriculumAsImage` 改为 `async throws`，增加 `CurriculumExportError`；先用 `PHPhotoLibrary.requestAuthorization(for: .addOnly)` 申请权限，`PHPhotoLibrary.shared().performChanges` 写入成功才返回；`CurriculumView.swift`：导出按钮改 async Task + `isExporting` 禁用重入、成功才弹「保存成功」、失败弹「保存失败」+ error.localizedDescription；渲染失败不再静默。 | 构建通过；代码点；与 `AcademicExporter` 相同授权/错误模型。 |
| CS-2 | 已修 | `CurriculumAdvancedStatsView.swift`：新增 `CurriculumStatsSnapshot`（在 View.init 一次算完 overview/weeklyData/subjectDistribution/slotHeatmap + `heatmapByKey`），body 全部走快照与字典查表；去掉 98 个格子重复调用 `slotHeatmap.first`；删除未使用参数存储。 | 构建通过；复杂度从约 O(98²×n) 降到一次计算（代码点）。 |
| CS-3 | 已修 | `EventPresentation.swift`：`instances(in:completions:)` 增加 `firstOccurrence(onOrAfter:)` 快进到首个 ≥ startDate 的出现（按频率/间隔估算后精确校正，count/untilDate 语义不变）；`EventStore.completionKey` 改 static + 无 DateFormatter 年/月/日格式化；`CalendarMonthView.applyingEventCounts` 一次遍历整个网格（含相邻月格）算 personalCount，不再 31 天重复 flatMap；`PersonalScheduleView` 两处传 completion 快照。 | 新增 `SchedulePerformanceFixTests` 全过（对旧逐次循环做等价断言，覆盖 daily/weekly/biweekly/monthly/custom × interval 1/2/3；count/untilDate；completionKey 与旧 DateFormatter 一致）。 |
| CS-4 | 已修 | `CurriculumNotificationManager.swift`：新增 `maxPendingClassNotifications = 56`、`PlannedReminder`、`planReminders`；`rescheduleAllNotifications` 收集后按 notifyDate 排序取前 56 条再 add；同时把旧「逐课程 scheduleReminders」路径合并。`shishanyouniApp.swift` scenePhase active 调 `user.curriculum.refreshCurrentTimetableDependents()`（由 app-account-fix 落地）实现回前台滚动补排。 | 构建通过；代码点（限额/排序/清理旧通知）。 |
| CS-5 | 已修 | `CurriculumView.swift`：新增 `PendingCourseDeletion` + `.confirmationDialog`；长按「删除」改为弹确认，提供「仅删除第 N 周」和「删除整门课程」两个 destructive 动作 + 取消，并显示说明；新增 `deleteWholeCourse(_:)`。`removeCourseOccurrence` 保留原实现。 | 构建通过；代码点。 |
| CS-6 | 已修 | `SchoolCalendarStore.swift`：删除 `buildDefaults`/`lunarHolidayDate` 等硬编码估算，`loadEvents()` 无数据返回 []；`semesterStartDate() -> Date?`（无 timestamp 返回 nil，去写死 2026-03-02）；`SchoolCalendarView` 增加「尚未同步校历，点击同步学校校历」入口，calendar 用 `Calendar.school`；`CalendarCountdownView`/`CountdownItem`/`SchoolCalendarModels` 全部换 `Calendar.school` 并给 DateFormatter 设时区。 | 构建通过；代码点。 |

## 说明 / 取舍
- CS-6 移除了未同步时的估测校历：没同步校历的用户看到空态+同步按钮，不再看到假的 9/1 开学/18 周考试周；`CalendarCountdownView` 在无事件时仅显示学期结束倒计时（有 semesterStartDate 时）。
- CS-4 依赖 app-account-fix 在 `shishanyouniApp.swift` 的 `scenePhase == .active` 中调用 `refreshCurrentTimetableDependents()`（已确认落地）。
- 未做真机/模拟器 UI 手点验证：导出权限弹窗、删除确认 dialog、校历空态；构建与单元测试通过，交互待真机验收。
