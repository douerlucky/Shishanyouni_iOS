# life 验收记录（task-16）

- 负责人：life-fix
- 基线：`00f70b7`（共享工作区，多队友并行修改；本记录只覆盖本 ownership 的改动）
- 范围：`docs/audit/life.md` 的 LF-1..LF-15（5 P0 + 10 P1）+ `docs/audit/core-quality.md` 的 CQ-1（电费后台刷新）与 CQ-7（空教室 4 个图标按钮无障碍 / NextButton）。
- 构建：`xcodebuild build -project shishanyouni.xcodeproj -scheme shishanyouni -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/dd-life-fix CODE_SIGNING_ALLOWED=NO`
  - 结果：**BUILD SUCCEEDED**（2026-12-23 20:02，clean build；日志 `/tmp/life-fix-build.log`）。
- 测试编译：`xcodebuild build-for-testing ... -derivedDataPath /tmp/dd-life-fix CODE_SIGNING_ALLOWED=NO` → **TEST BUILD SUCCEEDED**（见文末「构建与测试」）。
- 新增单元测试（7 个文件，共 43 个 `@Test`）：`LifeLibrarySeatStatsTests.swift`、`LifeClassroomSearchTests.swift`、`LifeLibraryCatalogSearchTests.swift`、`LifeClubRetryTests.swift`、`LifeElectricityViewModelTests.swift`、`LifeElectricityBGTaskTests.swift`、`LifeLeaveDateRangeTests.swift`。
- 未在共享 booted 模拟器上跑 `xcodebuild test`（按 lead 要求由 lead 统一跑）；我另建的独占模拟器上的测试尝试也未跑出结果（load 过高卡在 package resolve，见文末）；真机/模拟器交互项在「风险与待验收」列出。

## 验收总表

| ID | 状态 | 改动文件 | 验证方式 |
|---|---|---|---|
| LF-1 (P0) | 已修 | `Life/Library/API/LibraryAPI.swift`、`Life/Library/Views/LibraryOverviewView.swift`、`shishanyouniTests/LifeLibrarySeatStatsTests.swift` | 解析改为按 `.imgdiv` 块配对「数字 `<p>` 在前、标签 `<p>` 在后」，三项任一缺失/非数字抛 `LibrarySeatStatsError.invalidPage`（不再 `?? 0`）；错误页有「重新加载」+ `.refreshable`。`LifeLibrarySeatStatsTests` 5 项（1206/56/1 真实页面节选 fixture、CSS 数字不被误读、缺失标签抛错、旧标签在前结构抛错、合法 0）。 |
| LF-2 (P0) | 已修 | `Life/Electricity/Service/ElectricityRoomBindingStore.swift`（新增）、`Life/Electricity/Service/ElectricityViewModel.swift`（新增）、`Life/Electricity/Views/ElectricityView.swift`、`Life/Electricity/Service/ElectricityBGTaskManager.swift` | 绑定改按学号 scoped：`hzau_room_id.<学号>` / `hzau_room_name.<学号>`，旧全局 key 首次读取时迁移并删除；`ElectricityViewModel.activate` + `.task(id: 账号|加密密码|requiresPasswordReentry)` 在账号变化时清空 records/绑定并重读。app-account-fix 已在 `Account.clear()` 调 `ElectricityRoomBindingStore.clearAll()`。`LifeElectricityViewModelTests.bindingIsScopedByAccount`、`legacyBindingMigratesToCurrentAccountOnly`。 |
| LF-3 (P1) | 已修 | `Life/Club/Views/AllClub.swift`、`Life/Guide/Views/AllStrategy.swift`、`Life/Library/CatalogSearch/Views/LibraryCatalogSearchView.swift` | 删除三页内部的 `NavigationView` / `NavigationStack` 及 `.navigationViewStyle(.stack)`，保留 `.navigationTitle`，由首页 `NavigationStack` 统一 push。构建通过；返回按钮 / 滑动返回需模拟器验收（见风险）。 |
| LF-4 (P1) | 已修 | `Life/Electricity/Views/ElectricityView.swift`、`Life/Electricity/Service/ElectricityViewModel.swift` | `ElectricityAlert` 携带对应请求的 `retry` 闭包：loadBuildings → 重载楼栋，loadFloors → 重载楼层+房间，loadRooms → 只重载房间，余额查询 → 再查余额；绑定错误改用 sheet 内 `bindingAlert` 弹（不再被 sheet 盖住），`retry == nil` 的 alert 不显示「重试」。`LifeElectricityViewModelTests.bindingFailureRetriesSameBindingStep`、`refreshFailureCanRetry`。 |
| LF-5 (P1) | 已修 | `Life/Electricity/Service/ElectricityViewModel.swift`、`Life/Electricity/Views/ElectricityView.swift`、`Life/Electricity/Components/ElectricityBindingButton.swift` | `confirmBinding` 先按当前 `rooms` 校验 `selectedRoomId` 再写绑定并立刻 `records = []`；返回后 `records = list.filter { $0.roomId == roomID }`；`records` 为空（非 loading）显示「暂未查到该房间电费」+「重试」；`savedRoomName` 在内容区、按钮下方和空态都展示，并作为低余额通知 roomName 兜底。`rebindClearsOldRecordsAndFiltersMismatch`、`emptyRecordsStayEmptyWithoutError`。 |
| LF-6 (P1) | 已修 | `Life/Leave/Models/LeaveFormModel.swift`（新增）、`Life/Leave/Views/LeaveView.swift`、`Life/Leave/Models/LeaveModels.swift` | 两个 `DatePicker` 用 `in:`（开始 `bounds.startRange`，结束 `endRange(forStart:)`，结束下界跟随开始）；`apply(schema)` 把越界旧值夹回；`startDate` 推后到结束之后时结束时间自动顺延；非法区间不再算负数天数（显示「结束时间需晚于开始时间。」/天数「—」）；提交前按类型→日期→地点→详细地址→事由逐项给具体错误，日期非法时禁用提交。`LifeLeaveDateRangeTests` 6 项。 |
| LF-7 (P0) | 已修 | `Life/Classroom/Service/ClassroomViewModel.swift`（新增）、`Life/Classroom/Components/ClassroomQueryBar.swift`、`Life/Classroom/Views/ClassroomView.swift`、`shishanyouniTests/LifeClassroomSearchTests.swift` | 查询移入 `@MainActor ClassroomViewModel`：每次 `search()` +generation、cancel 旧 `Task`、先 `rooms = []`；返回后校验 generation + 当前 `query.dateString/siteName`；失败不保留旧数据并给带 retry 的 alert；`isLoading` 只在当前 generation 复位。`LifeClassroomSearchTests` 5 项（旧日期后到、旧请求不提前结束 loading、失败清旧数据+重试、空结果无重试、参数变化丢弃）。 |
| LF-8 (P0) | 已修 | `Life/Electricity/Service/ElectricityViewModel.swift`、`Life/Electricity/Views/ElectricityView.swift`、`Life/Electricity/API/ElectricityAPIContract.swift`（新增）、`shishanyouniTests/LifeElectricityViewModelTests.swift` | 楼栋/楼层选择统一走 `selectBuilding`/`selectFloor`（Picker 用自定义 Binding，不再 `.onChange` + 显式双发）；绑定请求有 `bindingGeneration` + cancel，返回前校验 generation 与 building/floor；`selectFloor` 只发一次房间请求。`rapidBuildingSwitchDropsStaleFloors`、`floorSwitchLoadsOnceAndIgnoresStaleRooms`。 |
| LF-9 (P0) | 已修 | `Life/Library/CatalogSearch/Service/LibraryCatalogSearchModel.swift`（新增）、`Life/Library/CatalogSearch/Views/LibraryCatalogSearchView.swift`、`shishanyouniTests/LifeLibraryCatalogSearchTests.swift` | 搜索/翻页移入 `@MainActor LibraryCatalogSearchModel`：`searchGeneration`，新搜索 cancel 旧 search + 旧 nextPage、清 `isLoadingNextPage`；await 后要求 generation 一致才写 `bookList/currentPage/totalCount/hasSearched`；翻页 await 后同样校验 generation；旧响应不再覆盖 / 追加。`LifeLibraryCatalogSearchTests` 6 项。 |
| LF-10 (P1) | 已修 | `Life/Club/Service/AllClubViewModel.swift`、`Life/Club/Service/ClubDetailViewModel.swift`、`shishanyouniTests/LifeClubRetryTests.swift` | 两个 `fetch` 开头清 `errorMessage`、置 `isLoading = true`（`defer` 复位）；重试成功后回到列表/详情分支。fetch 闭包可注入。`LifeClubRetryTests` 3 项（失败→重试成功、详情同理、重试中 loading）。 |
| LF-11 (P1) | 已修 | `Life/Library/Components/LibraryAdaptiveWeb.swift` | 照 `CampusWebView` 加 `Coordinator.loadedURL` guard（URL 未变不重载）；`WKNavigationDelegate` 补 `didFail` / `didFailProvisionalNavigation`，失败时加载带「重新加载」链接的错误页（忽略 NSURLErrorCancelled）。构建通过；真机重算/断网场景见风险。 |
| LF-12 (P1) | 已修 | `Life/Electricity/Service/ElectricityBGTaskManager.swift`、`Life/Electricity/Views/ElectricityView.swift`、`shishanyouniTests/LifeElectricityBGTaskTests.swift` | 新 `ElectricityLowBalancePolicy`：状态按学号 key（`electricity_low_balance_state.<学号>`）存 `lastNotifiedAt + roomId + balance`；同房间 24h 冷却；余额 ≥ 20 重置（回充后再降会再提醒）；roomId 不同 / 账号不同不沿用旧状态；阈值/冷却为常量；电费页加「低余额提醒需要开启通知权限并记住密码，后台约每 2 小时检查一次」。`LifeElectricityBGTaskTests` 3 项策略测试。 |
| LF-13 (P1) | 已修 | `Life/Electricity/Service/ElectricityBGTaskManager.swift`、`shishanyouniTests/LifeElectricityBGTaskTests.swift` | 新 `ElectricityBGTaskRun`（NSLock 保护 single-completion）：`expirationHandler` → `expire()` 取消在飞 Task、`setTaskCompleted(success:false)` 一次、`scheduleNext` 一次；正常完成/错误路径 `finish(success:)` 仅一次，error → `success:false`；过期后 attach 的任务立即取消。`LifeElectricityBGTaskTests` 4 项 run 测试（expire 取消+单次、finish 单次、失败 false、expire 后 attach 立刻取消）。 |
| LF-14 (P1) | 已修（适度抽取） | `Life/Electricity/Service/ElectricityViewModel.swift`、`Life/Electricity/API/ElectricityAPIContract.swift`、`Life/Electricity/Views/ElectricityView.swift`、`Life/Leave/Models/LeaveFormModel.swift`、`Life/Leave/Views/LeaveView.swift` | 电费：原 571 行 View 的 @State（20+）与业务函数全部收进 `@MainActor ElectricityViewModel`（注入 `ElectricityAPIProtocol`），View 只剩渲染 + sheet/alert 接线；合并了 `updateFloors/fetchFloors`、`updateRooms/fetchRooms` 两组重复函数为单一路径（generation 状态机）。请假：7 个表单 @State + 日期规则抽为 `LeaveFormModel` / `LeaveDateBounds`。测试见 LF-4/5/8/15 与 LF-6。 |
| LF-15 (P1) | 已修（协作） | `Life/Electricity/Service/ElectricityViewModel.swift`、`Life/Electricity/API/ElectricityAPIContract.swift`；共享 CAS 会话由 auth-core 的 `Life/Electricity/API/ElectricityAPI.swift` + `CASCookieCache` 提供 | 修掉 view 层 `loginTask` 的 `@MainActor` 重入窗口：`tokenTask` 在 `await` 前写入（同 view model 内 single-flight）；`tokenGeneration` 防止换号/401 后旧登录回写；401/403 → `ElectricityAPI.clearCachedToken(username:)` 并清 token；同一 view model 内 token 复用（不再重复登录）。`LifeElectricityViewModelTests.tokenRequestIsSingleFlightAndReused`、`unauthorizedClearsToken`。跨 view 的 CAS 会话缓存 / MFA 去重在 auth-core 的 `ElectricityAPI`（`CASCookieCache` + single-flight）；`loginAndGetToken` 新增 `forceRefresh: Bool = false` 已适配。 |
| CQ-1 (P1) | 已修 | `Life/Electricity/Service/ElectricityBGTaskManager.swift`（+ core-quality-fix 的 `Core/Storage/KeychainHelper.swift`） | 读密码改用 `try KeychainHelper.shared.read(for:)` 并区分 `KeychainError`：`.notFound`（没记住密码）→ 静默 skip、`success:true` 并记日志；`.interactionNotAllowed`（锁屏读不到）→ 不再当成功，`success:false`；其他错误 → `success:false`。Keychain 可访问级别由 core-quality-fix 改为 `afterFirstUnlockThisDeviceOnly`（`savePassword` 默认 + 读取成功时旧 item 升级）。`expirationHandler` 同 LF-13。 |
| CQ-7 (P1) | 已修 | `Core/UIComponents/Button.swift`、`Life/Classroom/Components/ClassroomQueryBar.swift` | `NextButton` 新增 `label: String? = nil` 参数（传入即 `.accessibilityLabel(label)`；`SearchButton` 改为内部传 `accessibilityTitle`）；空教室 4 个按钮分别「上一周 / 前一天 / 后一天 / 下一周」，并把尺寸从 26pt 改为 **44pt**（命中区从 26×26 到 44×44）；因 4 个按钮变宽，把 DatePicker 挪到第二行（教学楼选择 + 日期 + 搜索），总宽 4×44+70+间距=262 < 333（iPhone 393 宽可用），并补 `.accessibilityLabel("选择查询日期")`。 |

## 逐条说明（关键实现点）

### LF-1 · 图书馆实时座位统计解析
- 2026-12-23 实测页面为：每个 `.imgdiv` 内先 `<p>1206</p>`，后 `<p>当前可用</p>`（旧算法从标签往后找 `>` 数字，读到 `#1278d5` / `margin-left: 20px`）。新 `LibraryAPI.parseStats(from:)`：先用正则找 `<div class="…imgdiv…">` 块，再在块内提取 `<p>` 文本序列，对每个标签向前找最近的纯数字 `<p>`；三项必须都能解析，否则 `throw LibrarySeatStatsError.invalidPage`。
- fixture 取自 2026-12-23 `https://libseat.hzau.edu.cn/self`（登录页）座位统计块原文节选（1206 / 56 / 1），保留 CSS 数字与公告数字；旧算法在这份 fixture 上会得到错误数字，测试断言不会。
- `LibraryOverviewView`：失败时 `stats = nil` + `loadError` 文案 + 「重新加载」按钮，并加 `.refreshable`（顺手修 LF-16 的「下拉刷新」文案无手势）；`loadID` 防止并发 `loadStats` 旧结果回写。

### LF-2 · 账号隔离
- `ElectricityRoomBindingStore`：scoped key 用 `PreferenceKey.electricityRoomID + "." + 账号`；只有 `savedUsername == 账号` 时才把旧全局 key 迁移到该账号并删除旧 key；`clear(for:)` / `clearAll()` 可用。
- `ElectricityViewModel.activate(account:password:requiresPasswordReentry:)` 在账号/密码变化时：cancel 全部 Task、清 records/alert/binding、清 token、重读 scoped 绑定；`.task(id: "学号|加密密码|requiresPasswordReentry")` 驱动。
- `Account.clear()` 末尾已（app-account-fix）调用 `ElectricityRoomBindingStore.clearAll()`，退出登录也清 scoped 绑定；BG 任务同样用 `ElectricityRoomBindingStore.binding(for: savedUsername)` 而非旧全局 key。

### LF-3 · 嵌套导航
- 三个页面去掉内层容器后，`.navigationTitle` / `.toolbar(.hidden, for: .tabBar)` 仍保留在各自外层；`LibraryCatalogSearchView` 的 `#Preview` 加了 `NavigationStack` 包裹。
- 说明：没有新增 UI 测试（UI 测试 target 非本 ownership，且本机没有跑模拟器）；push → 返回、滑动返回手势、双导航栏是否消失需 lead 在模拟器验收。

### LF-4 / LF-5 · 电费错误恢复与展示
- 错误统一为 `ElectricityAlert { title, message, retry: (() -> Void)? }`；`ElectricityAlertView.make(_:)` 在 `retry == nil` 时只给「好」按钮（LF-4 的 `errorRetryAction == nil` 语义）。
- 绑定流程的 alert 在绑定 sheet 内展示（`bindingAlert`），不会被 sheet 盖住；错误后 `isBindingLoading` 归 false。
- 换绑时清空旧余额并 `refresh`；`loadRecords` 返回后按 `roomId == 请求 roomId` 过滤（防止错房间数据）；空结果不报错 && 显示空态 + 重试；`savedRoomName` 展示在余额卡上方、绑定按钮下方、空态里；低余额通知的 roomName 兜底用 `savedRoomName`。
- 附带（P2）：`roomTypeName` 为 nil 时不再硬填「本科生」；`lastReading` 为 nil 时显示「—」而不是 0.00。

### LF-6 · 请假日期约束
- `LeaveDateBounds`：`startRange`、`endRange(forStart:)` 均保证 lower ≤ upper（`min(max(start, minimum), maximum)...maximum`），`clamped(start:end:)` 把越界值夹回；`validationMessage` 文案：开始早于最早时间 / 结束时间需晚于开始时间 / 结束晚于最晚时间。
- `LeaveFormModel.startDate.didSet`：开始推到结束之后 → 结束自动顺延 1h（不超最大日期）；`apply(schema)` 在表单加载后同步 bounds 并夹回旧值；`daysText` 在日期非法时返回「—」。
- `LeaveView` 提交按钮在 `form.dateValidationMessage != nil` 时禁用；`prepareSubmission` 先 `form.validationMessage(schema:)` 给出具体字段文案，再走 `LeaveAPI.submissionFields` 兜底。
- 附带（LF-31）：`LeaveDateFormat` 的 DateFormatter 改 static 缓存（新增 `shortString` 供错误文案使用）。

### LF-7 · 空教室日期竞态
- `ClassroomViewModel.search()`：`searchGeneration += 1` → cancel 旧 Task → `isLoading=true`、`alert=nil`、`rooms=[]` → Task 内 await；返回后 `isCurrent(generation,date,siteName)` 才写 `rooms`；`defer` 也只在 generation 相同时 `isLoading=false`。
- `ClassroomQueryBar` 只调 `viewModel.shiftDate` / `search()`；`ClassroomView` 在 `.onChange(of: viewModel.query.selectedDate)` 与 `.onAppear` 触发 `search()`；sheet dismiss 里 saveLocation + search；「搜索」按钮走同一条路径。
- 空结果 alert `retry: nil`（不再给无效的「重试」）；网络失败 alert 带 retry。旧实现里空结果 alert 只设文案没设 `showAlert`（LF-17），现在 `alert` 状态直接弹。

### LF-8 · 电费绑定竞态
- 绑定状态全部在 `ElectricityViewModel`：`bindingGeneration`、`bindingTask`、`isBuildingLoading` 等；`loadBuildings` 成功 → `loadFloorsAndRooms` → `loadRoomsForSelectedFloor` 同 generation 串行；`selectBuilding` / `selectFloor` 分别 bump generation 并 cancel 上一个 Task，每次只在 `isCurrentBinding(generation)` 且 `selectedBuildingId/selectedFloorId` 一致时写状态。
- Picker 用 `Binding(get:set:)` 分别在 set 调 `selectBuilding` / `selectFloor` / `selectRoom`：删除 `.onChange` 与显式再调 `updateRooms` 的重复，换楼层只有一次 room 请求（测试断言 roomRequests 数 == 3：首屏 1 次 + 两次切层各 1 次）。
- `confirmBinding` 用当前 `rooms` 按 `selectedRoomId` 取 label，避免用旧列表的 label。

### LF-9 · 馆藏检索竞态
- `LibraryCatalogSearchModel`：字段与旧 View 一一对应；`search()` 同步 bump generation（无 await 窗口）、cancel 旧的 `searchTask`/`nextPageTask`、`isLoadingNextPage=false`；`performSearch`/`performLoadNextPage` 的 `defer` 只有 generation 相同才复位 loading；空页逻辑保留「`totalCount = bookList.count` 停止继续加载」。
- View 只绑定 model：`.searchable(text: $model.keyword)`、`$model.searchType`、`.onSubmit { model.search() }`、翻页底哨 `model.loadNextPage()`；已移除内层 `NavigationStack`（LF-3）。

### LF-10 · 社团重试
- `AllClubViewModel.fetchClubs` / `ClubDetailViewModel.fetch` 开头 `errorMessage = nil; isLoading = true; defer { isLoading = false }`；成功分支在 error 清空后不会再被 `else if let err` 抢先。
- 两个 ViewModel 的 fetch 改可注入闭包（默认仍 `ClubAPI.fetchClubs` / `fetchDetail`），用来写确定性「失败→重试成功」测试。

### LF-11 · 图书馆座位 WebView
- `Coordinator.loadedURL`：`updateUIView` 只有 URL 变化才 load（与 `CampusWebView` 一致）；`didFail` / `didFailProvisionalNavigation` 兜底加载错误 HTML（带 `<a href="原URL">重新加载</a>`），忽略 `NSURLErrorCancelled`。
- 没有改 `LibraryFlowView`（不需要）：guard 后 `EnvironmentObject user` 变化不再重载页面。

### LF-12 · 低余额通知
- `ElectricityLowBalancePolicy`：`threshold = 20`、`cooldown = 24*3600`；状态 JSON 存 `electricity_low_balance_state.<学号>`（`lastNotifiedAt/roomId/balance`）。`shouldNotify`：balance ≥ threshold → 清状态并 false；否则没状态 → true；roomId 变 → true；距上次 ≥ 24h → true（同房间 24h 内不再提醒）。`markNotified` 只在通知成功 add 之后调用。
- 旧全局 `electricity_low_balance_notified` Double key 不再使用（不迁移：旧值语义与新版不兼容；旧 key 残留无影响）。
- 页面提示「低余额提醒需要开启通知权限并记住密码，后台约每 2 小时检查一次。」（放在电费内容区底部）。

### LF-13 / CQ-1 · 后台任务过期与锁屏 Keychain
- `ElectricityBGTaskRun`（internal，可在测试直接用）：`complete: (Bool)->Void` + `scheduleNext: ()->Void`；`finish(success:)` 与 `expire()` 都由 NSLock 保护的 `claim()` 保证只成功一次；`expire()` 会 `workTask?.cancel()`；`attach` 若已结束会立即 cancel。
- `handleRefresh`：`task.expirationHandler = { run.expire() }`；`work` Task 结束时 `run.finish(success: success)`（catch 路径 success=false）；过期与正常完成任一先到，另一路 no-op。
- 读 Keychain：`try KeychainHelper.shared.read(for: username)`；`.notFound` → 记「未保存学校密码（记住密码未开启）」并 `finish(success: true)`（无工作可做，不是错误）；`.interactionNotAllowed` → 记「设备锁定，暂时读不到学校密码」并 `finish(success: false)`；其他 → 记日志 + `success:false`。
- 无账号 / 未绑定房间 → `finish(success:true)`（没有可做的工作）。
- Keychain 可访问级别 / `KeychainError` / `read(for:)` 由 core-quality-fix 的 `Core/Storage/KeychainHelper.swift` 提供（本任务不改该文件）：新保存默认 `afterFirstUnlockThisDeviceOnly`，读取成功时把旧 `whenUnlocked` item 升级。

### LF-14 · 重构
- `ElectricityViewModel`（~480 行）+ `ElectricityAPIContract.swift`（`ElectricityAPIProtocol`：login/fetchBuilding/fetchFloor/fetchRoom/fetchElectricityAccount，`ElectricityAPI` 通过 extension 满足）；`ElectricityView` 从 571 行降到 ~380 行，状态变量只剩 `@StateObject viewModel` 与 `showPicker`（binding sheet 里）；MFA sheet 状态也移到 view model（`showMFASheet/mfaMaskedPhone/mfaCode/mfaSendCodeAction` + continuation）。
- `LeaveFormModel` + `LeaveDateBounds` 抽出后，`LeaveView` 表单的 7 个 @State 与日期规则移出 View（`@StateObject form`）；加载/提交状态机（requestID/isCurrent 保护）仍原样保留在 View，未强行重写（避免破坏已有提交安全逻辑）。
- `ElectricityBindingModel` 没有单独拆类：绑定选择逻辑在 `ElectricityViewModel` 内为独立一节（`selectBuilding/selectFloor/selectRoom/confirmBinding`），由同一组 fake API 测试覆盖；如验收要求单列小类可后续再拆。

### LF-15 · 登录复用
- View 层：`requestToken()` 的 `tokenTask` 在 await 前赋值（@MainActor 隔离 → 不存在旧 `await MainActor.run { loginTask = task }` 的重入窗口）；同 view model 并发查询合并为一次 `loginAndGetToken`；`tokenGeneration` 防换号/401 后旧登录回写；401/403 调 `ElectricityAPI.clearCachedToken(username:)` 并清本地 token；后续刷新复用 token。
- API 层：auth-core 已在 `ElectricityAPI` 接入 `CASCookieCache`（namespace electricity，按 username 30 分钟 TTL）+ `CASLoginFlight` single-flight + `forceRefresh` 参数，并统一 CAS/MFA（CQ-5/CQ-6/AC-14）。本任务未改 `ElectricityAPI.swift` 前 505 行；只按新签名适配（协议方法带 `forceRefresh: Bool`，view 调用传 `false`）。
- 请假仍用 `SchoolAcademicAPI.loginAndGetCookie`（auth-core 的缓存覆盖），`LeaveView` 自己的 `requestID/isCurrent` 防并发仍保留。

### CQ-7 · NextButton 与空教室无障碍
- `Button.swift`：`NextButton` 增加 `label: String? = nil`（传入时 `.accessibilityLabel(label)`；`SearchButton` 改为 `NextButton(..., label: accessibilityTitle, ...)` 去掉外层重复）。**取舍**：因另外 11 个调用点跨多个 owner，`label` 做成可选（默认 nil）不破坏它们；本任务范围内 4 个空教室按钮已全部传文案。后续可把其余调用点的外层 `.accessibilityLabel` 统一迁到 `label:`。
- 空教室 4 个按钮：`size: 44`（原 26，命中区 44×44）、label 分别「上一周」「前一天」「后一天」「下一周」；`DatePicker` 从第一行移到第二行（教学楼 + 日期 + 搜索），加 `accessibilityLabel("选择查询日期")`；第一行 4×44+70+间距=262pt，适配 iPhone 393 宽（原 333 可用内容宽）。

## 顺手修的 P2（不作为验收条目）

- LF-16：`LibraryOverviewView` 加 `.refreshable { await loadStats() }`（原来文案写「下拉刷新」却没有手势）。
- LF-17：空教室空结果 alert 真正弹出（旧代码只设 title/message 没设 showAlert）；`retry == nil` 时不再显示「重试」。
- LF-21：电费 `roomTypeName` nil 不再硬填「本科生」；`lastReading` nil 显示「—」而不是 0.00 度。
- LF-31：`LeaveDateFormat` formatter static 缓存（新增 `shortString`）。
- LF-25 部分：`LibraryAdaptiveWeb` 的 didFail 错误页 + 重新加载链接（LF-11 的一部分）。

## 协调项（ownership 之外，未直接改）

- `Life/Electricity/API/ElectricityAPI.swift`：auth-core 改（CAS 缓存 + MFA 去重 + `clearCachedToken` + `forceRefresh` 默认参数）。我未改，仅按新签名适配协议。
- `User/Account/Service/Account.swift`：app-account-fix 改（AC-6 的 `requiresPasswordReentry/passwordReentryGuidance`；`clear()` 调 `ElectricityRoomBindingStore.clearAll()`）。
- `Core/Storage/KeychainHelper.swift`：core-quality-fix 改（`read(for:)` 抛 `KeychainError`、`savePassword` afterFirstUnlock 默认、旧 item 升级）。
- `Core/UIComponents/Button.swift`：按 lead 授权为 CQ-7 可改。
- 未改：`docs/audit/**`、`docs/代码审计报告.md`、`shishanyouni.xcodeproj`（文件系统同步组，新增文件无需改工程）、第三方依赖。

## 风险与待验收（需模拟器 / 真机）

1. **LF-3 导航**：删嵌套容器后 push/pop 动画、返回按钮、滑动返回手势要在模拟器点一次 `AllClub` / `AllStrategy` / `图书馆馆藏检索` 验证。
2. **CQ-7 布局 / VoiceOver**：空教室底部栏 4×44 按钮 + 日期第二行在 iPhone 393 / SE 375 宽是否挤压、文字截断；VoiceOver 朗读是否为「上一周…」而不是 SF Symbol 名。
3. **LF-11 WebView**：只有 `loadedURL` guard 与错误页的代码路径验证；`updateUIView` 重算频率、断网错误页在真机看。
4. **LF-12 / LF-13 / CQ-1 后台**：BGAppRefreshTask 的过期回调、锁屏可读 Keychain、24h 冷却 / 回充重置只有可单测的纯逻辑与状态机被测试覆盖；实际调度频率需真机/控制台验证。
5. **LF-1 HTML**：fixture 是 2026-12-23 登录页抓取；学校改版时解析会抛错（有重试），不会静默显示错误数字。登录后 HTML 是否与登录页同构待真机确认。
6. **LF-5 roomId 过滤**：若服务端返回的 `record.roomId` 与请求 roomId 形态不一致（理论上应一致），会把记录过滤为空 → 显示空态；需真机确认一条真实响应。
7. **LF-15**：跨 view 的 CAS 缓存/TTL 属 auth-core；本任务只验证 view 层单飞与 token 复用（fake 单测）。MFA 弹窗流程通过代码路径保留（`requestMFACode`/`resolveMFACode`），未用真账号走 MFA。
8. **LF-2**：同一账号退出再登录仍能看到自己的 scoped 绑定（按学号设计）；换账号不可见。退出登录清 scoped 依赖 `Account.clear()` 的 `clearAll()`（已接入）。
9. **LF-14**：`ElectricityViewModel` 约 480 行（原 View 571 行），仍是一块较大的状态机；`LeaveView` 只抽了 `LeaveFormModel`（加载/提交状态机未动）。属于「适度抽取」。

## 构建与测试

- `xcodebuild build -project shishanyouni.xcodeproj -scheme shishanyouni -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/dd-life-fix CODE_SIGNING_ALLOWED=NO` → **BUILD SUCCEEDED**（2026-12-23 20:02，clean build）。注：此前一次增量 build 的 linker 失败（`IAPWidgetShared.saveStatus` undefined）是 `IAPWidgetShared.saveStatus` 新增 default 参数后 `IAPWidgetSync.o` 未重编的增量残留，清 derivedData 后通过，与本任务改动无关。
- `xcodebuild build-for-testing ... -derivedDataPath /tmp/dd-life-fix CODE_SIGNING_ALLOWED=NO` → **TEST BUILD SUCCEEDED**。
- 新增单测 7 个文件 / 43 个 `@Test`：
  - `LifeLibrarySeatStatsTests`（5）：1206/56/1 fixture 解析、CSS 数字、缺标签抛错、旧顺序抛错、合法 0。
  - `LifeClassroomSearchTests`（5）：旧日期后到、旧请求不提前结束 loading、失败清旧数据 + retry、空结果无 retry、参数变化丢弃。
  - `LifeLibraryCatalogSearchTests`（6）：新搜索胜出、旧搜索后到忽略、旧翻页不追加、翻页追加 + 空页停止、旧翻页失败不污染、空关键词。
  - `LifeClubRetryTests`（3）：AllClub 失败→成功、详情失败→成功、loading。
  - `LifeElectricityViewModelTests`（11）：楼栋切换竞态、楼层切换只发一次 + 旧响应丢弃、绑定失败重试绑定、余额失败重试、换绑清旧余额 + roomId 过滤、空结果无错、学号隔离、旧 key 迁移、AC-6 文案、token single-flight、401 重登。
  - `LifeElectricityBGTaskTests`（7）：24h 冷却、回充重置、换房间/账号隔离、expire 只完成一次 + cancel、finish 单次、错误 success=false、expire 后 attach 立即取消。
  - `LifeLeaveDateRangeTests`（6）：具体日期错误文案、范围可用、schema 夹取、开始推后结束顺延、字段逐项校验、draft 取整。

- **测试执行尝试**：在新建的独占模拟器 `life-fix-verify`（iPhone 17 / iOS 26.5，未用共享 booted 的 iPhone 17 Pro）上跑过 `xcodebuild test-without-building ... -only-testing:shishanyouniTests/Life*`；当时全机 load average 700–960（多位队友同时 build/test），xcodebuild 卡在 `Resolve Package Graph` 5 分钟以上无进展，已终止并删除该模拟器，**未得到执行结果**。按 lead 要求由 lead 最后统一跑；以上 43 个 `@Test` 已通过 `build-for-testing` 编译。