# 审计：Curriculum（课表） + Schedule（日程与校历）

范围：`shishanyouni/Curriculum/**`（36 文件，约 7.2k 行）、`shishanyouni/Schedule/**`（22 文件，约 2.9k 行）。基线 `00f70b7`。方法：通读主要 View/Service/Model 与状态流转，交叉核对上一轮修复；对照 1.8/1.7.4 的历史实现。未覆盖：真机交互与 Instruments 性能剖析。

## Top findings

| ID | 级别 | 类别 | 标题 | 证据 |
|---|---|---|---|---|
| CS-1 | P1 | 可靠性/UX | 课表导出相册：不管成功失败都弹「保存成功」 | CurriculumExporter.swift:28-47、CurriculumView.swift:170-178, 205 |
| CS-2 | P1 | 性能 | 学期统计：`slotHeatmap` 等派生数据在 body 内被反复重算（约 O(98²×n)） | CurriculumAdvancedStatsView.swift:95-111, 132-168, 340-345 |
| CS-3 | P1 | 性能 | 重复日程展开逐日循环，且每个实例都读 UserDefaults + 新建 DateFormatter；月历对 31 天每天重复展开 | EventPresentation.swift:33-66, EventStore.swift:40-57, CalendarMonthView.swift:90-105 |
| CS-4 | P1 | 可靠性 | 上课提醒为所有剩余周次各建一条通知，未考虑 iOS 64 条 pending 上限；前台恢复也不滚动补排 | CurriculumNotificationManager.swift:204-274, shishanyouniApp.swift:114-121 |
| CS-5 | P1 | UX | 课表长按「删除」只删当前周的一次出现，无确认、无说明、无撤销 | CurriculumView.swift:271-279, 463-517 |
| CS-6 | P1 | 数据准确性 | 校历默认数据是写死估测：秋季固定 9/1、无开学日期时回退 2026-03-02、农历表只到 2028；用 Calendar.current | SchoolCalendarStore.swift:38-48, 50-67, 69-193 |
| CS-7 | P2 | UX | 系统日历导入一次性，课表改动后只能删日历再重导 | CurriculumToSystemCalendar.swift:139-203, 157-160 |
| CS-8 | P2 | UX | 多学期导入期间不能取消（取消逻辑已写却无按钮），「全部学期」批量覆盖无确认 | CurriculumImportView.swift:241-245, 298, 301, 349-409 |
| CS-9 | P2 | UX | EventEditView 只校验标题，不校验结束时间晚于开始时间；编辑重复日程只能改整个系列 | EventEditView.swift:253-255, 257-295 |
| CS-10 | P2 | UX | 通知权限在 App 启动 onAppear 直接弹系统框，无解释；CurriculumView.onAppear 又请求一次；pendingNotificationCount 用 asyncAfter(0.5) | shishanyouniApp.swift:78-86, CurriculumView.swift:200-204, CurriculumNotificationManager.swift:306-316 |

## 详细发现

### CS-1 课表导出成功提示不可靠（P1，可靠性 / UX）
- `CurriculumExporter.exportCurriculumAsImage` 用 `UIImageWriteToSavedPhotosAlbum(opaqueImage, nil, nil, nil)` 后立刻 `completion()`（CurriculumExporter.swift:44-46）；调用方无条件 `showSaveSuccess = true`（CurriculumView.swift:170-178）。没有 `PHPhotoLibrary.requestAuthorization(for: .addOnly)`，也没有完成回调；用户拒绝相册权限或写入失败时，界面仍弹「保存成功」。`renderer.uiImage == nil` 时直接 `return`，无任何提示（:28-31）。
- 对比同仓库的 AcademicExporter（AcademicExporter.swift:9-21, 24-35）已正确 requestAuthorization + performChanges + 错误提示。
- 建议：复用 AcademicExporter 的授权/错误模型；成功回调里再弹「保存成功」；失败给 Alert（含去设置路径）。
- 置信度：高（代码事实）。

### CS-2 学期统计的派生数据在 body 内反复重算（P1，性能）
- `slotHeatmap` 是 computed property（CurriculumAdvancedStatsView.swift:95-111）：7×14=98 个 slot，每个 slot 又 filter 全部课程。
- 在 `heatmapSection` 中，`ForEach(periods) { ... ForEach(1...7) { day in let slot = slotHeatmap.first { ... } } }`（:330-345）→ 每个格子都重新计算整个 `slotHeatmap` → 98 次重算，约 98×98×n 次过滤。
- 同类：`overview` 在 overviewSection 被取 5 次（:139-142），`weeklyData` 取 2 次（:178/184），`subjectDistribution` 取 3 次（:240, 248, 291-294）；每次 toggle 图表或任何 state 变化都会重来。
- 建议：body 开头一次算好（`let heat = slotHeatmap`）；`slotHeatmap` 改 `[String: Double]` 查表（day+period 为 key）；把聚合抽到可单测的 model；`semesterStartDate` 参数未使用（:13）。
- 影响面：课多（30+）时「学期统计」卡顿。置信度：中高（需 Instruments 验证）。

### CS-3 重复日程展开的复杂度与 I/O（P1，性能）
- `Event.instances(in:)` 从事件原日期一路 nextOccurrence 到区间末（EventPresentation.swift:43-63）。`.never` 重复（每天/每周长期习惯）若始于一年前，每次计算要空转 365 次；每命中一个实例还调用 `EventStore.shared.isCompleted`（:50）→ 每次解一遍 UserDefaults 字典 + 新建 DateFormatter（EventStore.swift:40-44, 54-57）。
- `CalendarMonthView.generateDays()` 对月内每天 `personalEvents.flatMap { $0.instances(in: dayStart...dayEnd) }.count`（CalendarMonthView.swift:90-105）→ 31 天各展开一遍，长期重复事件会让每帧次数上万。
- `PersonalScheduleView` 的 filteredPersonalInstances 与 selectedDatePersonalEvents 又各自展开（:43-67）；分组时每个实例 `formattedDate()` 再建 DateFormatter（EventPresentation.swift:12-17）。
- 建议：instances 先按频率/区间算出「第一个 ≥ startDate 的出现」再循环；一次性传入 completion 字典而不是逐个 isCompleted；月历一次性摊开 day→count；DateFormatter 变 static 或用 Date.FormatStyle。
- 置信度：高（算法事实）。

### CS-4 上课提醒可能超过 64 条 pending 上限（P1，可靠性）
- `rescheduleAllNotifications` 对每门已开提醒的课程调用 `CourseOccurrence.upcoming(for: [course], semesterStart:now:)`（未传 through，CurriculumNotificationManager.swift:243）→ 该课程所有剩余周次各建一条本地通知（:238-274）。20 门课 × 16 周 = 320 条，远超 iOS 的 64 条 pending 上限（系统保留最早触发的 64 条，其余静默丢弃）。
- 前台恢复只在 scenePhase == .active 调 widget sync / studyPeriod refresh（shishanyouniApp.swift:114-121），不会重排提醒；`bootstrap()` 有 didBootstrap 守卫仅一次（CurriculumStore.swift:402-413）。
- 建议：按 notifyDate 排序只排最近 56~60 条；每次 App 激活时重排；或改用少量重复触发器；补一条限额单测。
- 置信度：中高（64 条上限为苹果文档共识；实际丢弃行为建议真机验证）。

### CS-5 课表「删除」的语义与确认（P1，UX）
- 课表顶部 onDeleteCourse → removeCourseOccurrence(course, in: nowDisplayWeek)（CurriculumView.swift:271-279, 463-517）：从 weekList 减去当前周；若还有其他周则保留课程（并把 `weeks` 文本重写为「1,2周」这种朴素格式），只有最后一节才删整门。长按菜单只有一句「删除」，没有确认对话框，也没有 toast。
- 对比：AllCurriculumSetting 删除有 confirmationDialog（:294-308），两处不一致。
- 建议：context menu 拆「仅删除第 N 周」/「删除整门课程」；删除前确认并说明影响哪几周；提供 Undo；保留原始 weeks 文案而不是重建（:519-522）。
- 置信度：高。

### CS-6 校历默认数据是写死的估测，且时区不统一（P1，数据准确性）
- `SchoolCalendarStore.loadEvents()` 无数据/解码失败 → `buildDefaults()`（:25-36）。buildDefaults 里：秋季固定 9月1日 开学（:136）、examStart = fallStart + 18周、寒假 = +19周；春季用 semesterStartDate()；semesterStartDate() 无 timestamp 时回退写死 2026-03-02（:38-48）。HZAU 2026-27 校历为 8/31 报到、9/7 上课 → 默认显示的 9/1「秋季学期开学」与真实不符。
- `lunarHolidayDate` 只有 2025–2028（:52-66），2029 起端午/中秋消失。
- 大量 Calendar.current（SchoolCalendarStore.swift:70, CalendarMonthView.swift:9, SchoolCalendarView.swift:25, CountdownItem.swift:12）与全 App 的 Calendar.school（Asia/Shanghai）不一致。
- 建议：不要用 buildDefaults 假装成校历；用「未同步」空态 + 引导同步；学校日期统一 Calendar.school；估测要标注；农历表/算法补全。
- 置信度：高。

### CS-7 系统日历导入是一次性的（P2，UX）
- importCourses:147-160：savedCalendar 已存在直接抛「已经导入…如需更新先删除旧的」。课表重新导入/改课/改开学日期后，用户必须删掉整个专属日历再导；手动加到该日历里的事件也会没。
- 建议：支持「更新课表日历」（删该 calendar 内 App 创建的事件后重建）；导入结果里提示是否更新；可利用 :235-249 的 note 标题做匹配。

### CS-8 多学期导入：不能取消、批量覆盖无确认（P2，UX）
- interactiveDismissDisabled(isImporting) + 完成按钮 disabled(isImporting)（:241-245, 298）；循环里已写好 Task.checkCancellation()（:351 等），onDisappear 也会 cancel（:301），但界面没有「取消导入」按钮 → 长跑多学期只能等。
- scope = .enrollmentPlan（全部已开放学期）直接开始，无确认文案。建议：导入区加「取消」；全量 scope 给确认并显示将替换 N 个学期。

### CS-9 EventEditView 的校验与重复语义（P2，UX）
- isFormValid 只判断标题非空（:253-255）；endTime < startTime 可保存，列表显示负时长（:187）。
- 编辑重复日程只能改整个系列，不能「仅此次」/「以下全部」；endCondition 保存时一律重置 .never（:258）。
- 建议：校验时间；补「仅此次 / 整个系列」；保留 endCondition。

### CS-10 通知权限与 pending 计数（P2，UX）
- App 根 onAppear 直接 requestNotificationPermission()（shishanyouniApp.swift:78-86），无解释；CurriculumView.onAppear 又 requestPermission()（:200-204）。
- pendingNotificationCount 用 asyncAfter(0.5) 硬等再 getPendingNotificationRequests（:306-316），可能显示旧值。
- 建议：用户主动开提醒时再请求并解释；统一一处请求；计数改 async/await。

## 其他小问题（P2）
- CalendarMonthView.generateDays() 只对本月日期算事件数（:90-105），首尾相邻月格子没有小圆点（:84, 116）。
- PersonalScheduleView 的 completions @State 只写不读（:14, 477）；refreshToggle + .id(refreshToggle) 强制重建所有行；dateRange 每次求值都调 Date()（:29-34）。
- PersonalScheduleView.deleteEvent 无确认且 allowsFullSwipe: true（:378）→ 一滑就删（含整个重复系列），与 AllCurriculumSetting 的确认不一致。
- TimeCurriculumView 每 30 秒 Timer.publish 更新 now（CurriculumGridComponents.swift:542-567）→ 整条时间轴重算；可换 TimelineView / 只在教学时段刷新。
- EventStore.loadEvents() 解码失败直接返回 []（:27-37）→ 下次保存覆盖坏档，无备份/无提示（对比 CurriculumStore 有 storageReadFailed 保护）。
- SchoolCalendarStore.loadEvents() 解码失败也回退 buildDefaults() → 已同步的真实校历被估算值顶掉。
- CurriculumAdvancedStatsView 的 semesterStartDate 参数未使用；CurriculumStatsView.compute 与 AdvancedStats 各有一套科目配色（10 色 vs 15 色）。
- CurriculumView.selectWeek 只对「缺开学日期的 current 学期」同步 widget 周次（:428-434）；浏览周次在切学期时清零。
- AllCurriculumSetting 的提醒开关未开通订阅时直接跳订阅页（:522-526），无解释。
- SchoolCalendarView 没有「上次同步时间」，同步结果只弹 Alert。

## 可改进 / 可新增（针对本区）
1. 课表 ↔ 空教室联动：空白格/长按「查此时段空教室」→ 用当前 week/day/period 带入空教室查询；或空教室页提示与课表冲突的时段。
2. 系统日历「更新课表日历」（CS-7），而不是删了重建。
3. 单课程提醒设置：每门课自定义提前分钟/开关（现在全局 5/10/15）。
4. Live Activity / 灵动岛：下一节课倒计时（NextCourseSync 已有数据）。
5. 重复日程「仅此次 / 整个系列」编辑；单次跳过/改期。
6. 课程备注 / 待办：每门课挂 ITC 作业或自建待办，课表长按预览可见；联动考试。
7. 添加课程时若与已有课程重叠，明确冲突警告（现在只有角标+优先显示）。
8. 校历倒计时常驻首页/校历（CalendarCountdownView.buildCountdownItems 已有，但入口不明显）。
9. 课表/日程/成绩的 iCloud 备份或一键导出导入（目前全在本机 UserDefaults，换机即丢）。
10. 周次浏览：加「今天」定位、单双周筛选/标注。

## 做得好的地方
- CurriculumStore 的存储回读校验、失败回滚、迁移版本键、待确认旧数据机制（:484-725）很扎实；8 月底修复也考虑保留编辑、备份、提醒迁移（:582-625）。
- 课表网格对冲突、跨午休、隐藏时段、字号缩放处理很细（CurriculumGridComponents.swift:278-418）；TeachingWeek/SemesterTimetable/CourseOccurrence 的开学前 0/负周边界清楚。
- ScheduleView 月份手势（UIPanGestureRecognizerRepresentable）先判方向，与 ScrollView 共存处理不错（MonthSwipeGesture.swift:27-66）。
- 校历有「查看校历原始内容」兜底入口（SchoolCalendarView.swift:121-164）。
- 大量 icon 按钮都有 accessibilityLabel（如 CurriculumView.swift:163, 182）。
