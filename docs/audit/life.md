# 狮山有你 iOS · 校园生活（Life）模块审计报告

| 项 | 内容 |
|---|---|
| 审计 | life-audit（共享任务 task-8） |
| 日期 | 2026-12-23 |
| 范围 | `shishanyouni/Life/**`，56 个 Swift 文件，6,201 行 |
| 基线 | 工作区当前代码；未提交的签名 / bundle id 改动与本次审计无关，未读、未改 |

> 只读审计 + 只写本报告；未修改任何源代码、测试或配置。

## 1. 范围、方法与限制

### 1.1 读过什么

逐文件用 `read` 通读 `shishanyouni/Life/**` 全部 **56 个 Swift 文件 / 6,201 行**（每条结论都回读了上下文，不是只凭 grep）。

| 子目录 | 文件数 | 行数 | 内容 |
|---|---:|---:|---|
| `Life/Electricity` | 5 | 1,428 | 电费查询、绑定滚轮、低余额后台任务、自建 CAS 登录 |
| `Life/Leave` | 6 | 1,202 | 请假表单、学工 API、我的请假、提交保护 |
| `Life/Library` | 14 | 1,167 | 座位概览、座位 WebView、馆藏检索、图书详情 |
| `Life/Classroom` | 9 | 1,047 | 空教室矩阵、关注教室、位置记忆 |
| `Life/Club` | 8 | 584 | 社团列表、字母索引、社团详情 |
| `Life/Guide` | 9 | 509 | 攻略列表、攻略详情、动态高度 HTML |
| `Life/VehicleReserve` | 1 | 187 | 入校车辆预约（支付宝 / 微信打开方式） |
| `Life/Components` | 1 | 29 | 校园公共网页容器 `CampusWebView` |
| `Life/CampusMap` | 1 | 18 | 校园地图 |
| `Life/Bus` | 1 | 17 | 校车 |
| `Life/WheresElectronic` | 1 | 13 | 充电桩 |
| **合计** | **56** | **6,201** | |

交叉核对（只读，用来说明入口 / 授权 / 生命周期）：
- 文档：`docs/code-organization.md`（全文）、`CHANGELOG.md`、`README.md`
- 入口与导航：`shishanyouni/App/MainTabView.swift:50-90`、`shishanyouni/App/HomeView/Views/HomeView.swift:198-255, 381-418`
- 账号清理：`shishanyouni/User/Account/Service/Account.swift:60-210`
- 网络与配置：`shishanyouni/Core/Networking/NetworkService.swift`、`shishanyouni/Core/Configuration/SchoolDirectAPI.swift:93, 162-166`、`Info.plist` ATS 段（33-37 行）
- 测试：`shishanyouniTests/LeaveTests.swift`、`shishanyouniTests/SharedRulesTests.swift:228-256`、`shishanyouniTests/APIModelTests.swift:173-226`、`shishanyouniTests/APIEndpointTests.swift`、`shishanyouniUITests/shishanyouniUITests.swift:126-133`

**实测（只读，不登录）**
- 2026-12-23 请求 `https://libseat.hzau.edu.cn/self`（302 → `/login?targetUri=%2Fself`，200），把返回 HTML 喂给 `LibraryAPI.parseStats` 的同一算法模拟：得到 1278 / 7539 / 15，而页面标签实际对应 1205 / 57 / 1（详见 LF-1）。
- `https://gis.hzau.edu.cn/index.shtml` 连接失败，`http://gis.hzau.edu.cn/index.shtml` 返回 200（与 `SchoolDirectAPI.campusMapURL` 的 http 现况一致）。

### 1.2 方法

1. 先读 6 个长流程（Classroom / Electricity / Leave / Library / Club / Guide）的页面与 API/Service，再扫 web 容器与短页面。
2. 每条发现都回源文件读上下文，并用 grep 查调用点（死代码、跨模块依赖、账号清理等）。
3. 对疑似 bug 做代码路径推演（触发步骤 → 结果）；可离线验证的（馆藏座位 HTML 解析）实际模拟。
4. 记录置信度；无法离线确认的写「待确认」并给出确认方式。

### 1.3 没覆盖 / 限制

- **未运行 App、未进模拟器/真机、未跑测试、未做 Instruments 采样**；并发类结论来自代码路径推演，触发频率需真机确认。
- **未登录学校账号**：未验证服务端是否按账号校验 `roomId`（LF-2）、电费业务 code 语义、`hasUnclosedLeave` 是否应阻止提交。
- 图书馆 HTML 是 2026-12-23 的一次抓取，学校改版会改变结构；解析错位由当前 HTML 直接复现。
- 未审阅 Life 之外模块（只读交叉调用点），未评估资源文件、本地化、Widget 联动（Life 目前未见 Widget）。
- 未构建验证 Swift 并发告警（项目是否开启严格并发未确认）。

## 2. 总体判断

Life 的分层基本守住了 `docs/code-organization.md` 的约定：Models / API / Service / Views / Components 边界清楚，注释大多解释了「为什么」；Leave 的提交保护、Classroom 的位置记忆、馆藏的可借判断都做得细，并各有单测。

主要风险集中在两类：
1. **异步流程缺少取消 / 请求序号**：空教室日期切换、电费楼栋楼层选择、馆藏检索翻页都在 `Task` 返回后无条件写状态，旧响应可能写到新查询下（LF-7、LF-8、LF-9）。这些逻辑都写在 View 里，没有可单测的 ViewModel 边界。
2. **错误状态机与重试不一致**：社团两个页面重试后 `errorMessage` 不清，永远停在错误页（LF-10）；电费「重试」统一绑到 `fetchElectricity`，绑定流程失败后重试无效（LF-4）；电费换绑后旧数据 / 空结果没有收尾（LF-5）。

另有两个经实测 / 跨模块核对的高优先问题：图书馆实时座位统计解析错位（LF-1，已复现）、退出登录后电费房间绑定残留（LF-2）。**建议优先修 LF-1、LF-2、LF-7、LF-8、LF-9。**

数量：**P0 × 5**（LF-1、2、7、8、9），**P1 × 10**（LF-3–6、10–15），P2 × 19（单列清单 LF-16–34）。

## 3. Top findings 表

| ID | 级别 | 类别 | 标题 | 证据（file:line） | 一句话建议 |
|---|---|---|---|---|---|
| LF-1 | P0 | A 数据正确性 | 图书馆实时座位统计解析错位，页面显示错误数字 | `shishanyouni/Life/Library/API/LibraryAPI.swift:22-41`；`shishanyouni/Life/Library/Views/LibraryOverviewView.swift:78-98` | 按当前 HTML「数字在标签前」的结构重写解析，解析失败抛错并用 fixture 单测锁住 |
| LF-2 | P0 | A 账号隔离 | 退出登录 / 换账号后电费房间绑定仍在 | `shishanyouni/User/Account/Service/Account.swift:148-160`；`shishanyouni/Life/Electricity/Views/ElectricityView.swift:7` | 绑定按学号作用域存储，并在退出登录时清理 |
| LF-3 | P1 | A 导航 | 3 个 Life 页面自带导航容器，嵌套在首页 NavigationStack 内 | `shishanyouni/Life/Club/Views/AllClub.swift:17`；`shishanyouni/Life/Guide/Views/AllStrategy.swift:17`；`shishanyouni/Life/Library/CatalogSearch/Views/LibraryCatalogSearchView.swift:22`；`shishanyouni/App/MainTabView.swift:75-78` | 删掉内层 NavigationView / NavigationStack，由首页栈统一 push |
| LF-4 | P1 | A 错误恢复 | 电费所有错误的重试都调用 `fetchElectricity` | `shishanyouni/Life/Electricity/Views/ElectricityView.swift:472-504`（501） | `showError` 接收对应 retry 闭包；绑定失败就重试绑定 |
| LF-5 | P1 | A 数据展示 | 电费换绑后旧数据残留、空结果无空态、已绑房间名不显示 | `shishanyouni/Life/Electricity/Views/ElectricityView.swift:108-193`（114）、440-449、8 / 445 | 换绑时清空旧记录并校验 roomId，补空态，展示 `savedRoomName` |
| LF-6 | P1 | A 表单 | 请假日期上下限只解析不约束，违规要到提交才报 | `shishanyouni/Life/Leave/Views/LeaveView.swift:192-196`；`shishanyouni/Life/Leave/API/LeaveAPI.swift:285-286` | DatePicker 用 `in:` 约束并做实时校验 |
| LF-7 | P0 | B 并发 | 空教室日期切换无取消 / 序号，旧响应覆盖新日期 | `shishanyouni/Life/Classroom/Components/ClassroomQueryBar.swift:100-137` | `.task(id: dateString)` + 请求序号，返回前校验请求日期 |
| LF-8 | P0 | B 并发 | 电费楼栋 / 楼层选择竞态 + 换楼层双发请求 | `shishanyouni/Life/Electricity/Views/ElectricityView.swift:238-254, 348-438` | 绑定选择抽 ViewModel + generation token，删掉 onChange 与显式调用的重复 |
| LF-9 | P0 | B 并发 | 馆藏检索搜索 / 翻页竞态相互污染 | `shishanyouni/Life/Library/CatalogSearch/Views/LibraryCatalogSearchView.swift:146-229` | 搜索 generation + 取消旧 Task，返回后校验 |
| LF-10 | P1 | B 可靠性 | 社团重试成功后仍停在错误页 | `shishanyouni/Life/Club/Service/AllClubViewModel.swift:14-29`；`shishanyouni/Life/Club/Service/ClubDetailViewModel.swift:12-23` | fetch 开头清 errorMessage、置 isLoading = true |
| LF-11 | P1 | B 可靠性 | 图书馆座位 WebView 每次 updateUIView 都重载 | `shishanyouni/Life/Library/Components/LibraryAdaptiveWeb.swift:41-47` | 像 `shishanyouni/Life/Components/CampusWebView.swift:18-23` 那样加 loadedURL guard |
| LF-12 | P1 | B 可靠性 | 低余额通知按「上次余额」去重：会刷屏也会漏报 | `shishanyouni/Life/Electricity/Service/ElectricityBGTaskManager.swift:79-96` | 存 lastNotifiedAt + roomId，加冷却并支持回充重置 |
| LF-13 | P1 | B 可靠性 | 后台刷新过期只 print，不取消请求、不交还任务 | `shishanyouni/Life/Electricity/Service/ElectricityBGTaskManager.swift:43-45, 64-106` | expirationHandler cancel Task 并 setTaskCompleted(false) |
| LF-14 | P1 | C 可维护性 | 500 行级 View 状态机 + 重复的绑定函数 | `shishanyouni/Life/Electricity/Views/ElectricityView.swift:10-34, 348-438`；`shishanyouni/Life/Leave/Views/LeaveView.swift:6-32` | 抽 ViewModel / Service，合并重复路径 |
| LF-15 | P1 | C 系统 | 电费 / 请假各自重登学校 CAS；ElectricityAPI 重复一套 CAS + MFA | `shishanyouni/Life/Electricity/API/ElectricityAPI.swift:208-505`；`shishanyouni/User/Account/SchoolDirect/API/SchoolAcademicAPI.swift:322`；`shishanyouni/Life/Electricity/Views/ElectricityView.swift:32, 506-550` | 抽共享学校登录会话，single-flight token 缓存 |

---

## 4. 详细发现（按类别）

### A. 用户操作逻辑与数据正确性

#### LF-1 图书馆实时座位统计解析错位（P0，数据正确性）
- **现状**：`LibraryAPI.parseStats`（`shishanyouni/Life/Library/API/LibraryAPI.swift:20-41`）先 `html.range(of: "当前可用")`，再从标签**之后**找 `>` 并取第一段数字（24-34）。2026-12-23 实测页面结构为 `<p>1205</p> … <p>当前可用</p>`（数字在标签前）；按这份 HTML 模拟，同一函数返回 当前可用 = 1278、已使用 = 7539、未签到 = 15（页面显示 1205 / 57 / 1）。结果被 `shishanyouni/Life/Library/Views/LibraryOverviewView.swift:78-98` 当作「实时座位状态」直接展示。
- **为什么是问题**：算法读到的是后面卡片的 CSS 数字（如 `#1278d5`、`margin-left: 20px`），三个数全错；`extractNumber` 找不到标签时还 `return 0`（24），页面无法区分「真的 0」和「解析失败」，`parseStats` 也从不抛错。
- **建议**：按当前 DOM 重写——先定位 `.imgdiv` 块，再解析块内 `<p>` 的数字与「当前可用 / 已使用 / 未签到」标签的成对关系；`parseStats` 改为 `throws`，三项任一缺失或非数字就报错并给重试；把本页 HTML 存成 fixture 补单测。
- **影响面 / 迁移成本**：单文件 + 概览页错误态，低风险；约 1–2 小时。
- **置信度**：高（真实 HTTP 响应 + 同算法复现）。

#### LF-2 退出登录后电费房间绑定残留（P0，账号隔离）
- **现状**：`shishanyouni/Life/Electricity/Views/ElectricityView.swift:7-8` 用 `@AppStorage(PreferenceKey.electricityRoomID / electricityRoomName)` 全局保存 `hzau_room_id` / `hzau_room_name`。`Account.clear()`（`shishanyouni/User/Account/Service/Account.swift:148-160`）清了 `savedUsername`、绑定状态、Token 等，**没有**清这两个 key（grep 全仓只有 105/106 行定义 + ElectricityView 读写 + BGTask 读）。退出后换账号登录，电费页仍按旧 `roomId` 发查询。
- **为什么是问题**：上一账号的楼栋 / 房间信息留在新账号会话里，并用新账号 token 查询该 roomId。若学校电费接口不校验 roomId 归属（**待确认**），新账号会看到上一账号房间的实时余额；即使接口拒绝，也会带着旧绑定状态进入错误循环。
- **建议**：电费绑定按学号作用域存储（`hzau_room_id.<school_id>`）或在 `Account.clear()` 中一并删除；`ElectricityView` 用 `.task(id: user.account.school_id)` 感知账号变化后重置；补「切换账号后绑定为空」的测试。
- **影响面 / 迁移成本**：跨 Account 改动；旧 key 需一次迁移，回归电费绑定 + 后台任务（`ElectricityBGTaskManager` 读同一个 key）。
- **置信度**：高（持久化路径可证）；跨账号数据是否可读取决于服务端，待确认。

#### LF-3 三个页面嵌套导航容器（P1，导航 / 返回）
- **现状**：首页由 `shishanyouni/App/MainTabView.swift:75-78` 的 `NavigationStack` 包裹；`shishanyouni/App/HomeView/Views/HomeView.swift:405-414` 用 `navigationDestination` push `AllStrategy`、`AllClub`、`LibraryCatalogSearchView`。这三个页面内部又各有 `NavigationView`（`shishanyouni/Life/Club/Views/AllClub.swift:17`、`shishanyouni/Life/Guide/Views/AllStrategy.swift:17`）或 `NavigationStack`（`shishanyouni/Life/Library/CatalogSearch/Views/LibraryCatalogSearchView.swift:22`）。
- **为什么是问题**：SwiftUI 不支持嵌套导航容器，内层容器会成为独立导航根——按语义常见表现是返回按钮消失、双导航栏或滑动返回失效（需真机确认）。`AllClub` / `AllStrategy` 还用了已废弃的 `NavigationView` 与 `.navigationViewStyle(.stack)`，与全 App 的 `NavigationStack` 不一致。
- **建议**：删除三个页面内部的容器（只保留 `#Preview` 中的容器），保留 `.navigationTitle`；统一 `NavigationStack`；在 UI 测试里补「从首页进入 → 返回首页」。
- **影响面 / 迁移成本**：3 个文件各删一层包裹，改动小；需模拟器回归 push 动画与返回手势。
- **置信度**：高（结构确定）；具体症状中（需验证）。

#### LF-4 电费错误重试动作错位（P1，错误恢复）
- **现状**：`ElectricityView.showError`（`shishanyouni/Life/Electricity/Views/ElectricityView.swift:472-504`）末尾无条件 `errorRetryAction = { [self] in fetchElectricity() }`（501）；`prepareBinding` / `updateFloors` / `updateRooms` / `fetchFloors` / `fetchRooms` 的 catch 全部走它（344 / 368 / 386 / 410 / 436）。绑定流程里楼栋 / 楼层列表失败时，点「重试」不会重试列表请求，而是拿旧 `savedRoomId`（可能为空）去查电费。
- **为什么是问题**：错误恢复路径坏掉，用户只能关掉弹窗重新点「绑定房间」；`savedRoomId` 为空时还会再报一次错。绑定 sheet 内的错误经父视图 `showAlert` 能不能弹出来也需确认（SwiftUI 常见被 sheet 盖住）。
- **建议**：`showError` 接收 retry 闭包（或每个 catch 自设 `errorRetryAction`）；绑定流程在 sheet 内显示错误 + 重试；`errorRetryAction == nil` 时不显示「重试」按钮。
- **影响面 / 迁移成本**：`ElectricityView` 内约 10 处 catch，改动小；用 mock API 可测「每类失败后重试同一请求」。
- **置信度**：高（代码路径确定）。

#### LF-5 电费换绑后旧数据残留 / 空结果无空态 / 已绑房间名不显示（P1）
- **现状**：`confirmBinding`（`shishanyouni/Life/Electricity/Views/ElectricityView.swift:440-449`）先改 `savedRoomId` 再 `fetchElectricity()`，但不清空 `electricityRecords`；新请求返回前（甚至失败后）旧房间余额仍显示在页面上。`fetchElectricity` 成功但 `records` 为空时，`contentView` 的 `if let record = electricityRecords.first`（114）没有 `else`，内容区完全空白。`savedRoomName` 只在 445 写入、全仓无读取（第 8 行有声明），用户看不到已绑的是哪个房间。
- **为什么是问题**：用户可能把旧房间余额当成新绑定的余额；空结果没有任何解释 / 重试；「重新绑定」之后没有可回看的信息确认绑对没。
- **建议**：`confirmBinding` 时清空 `electricityRecords` 并记下正在查询的 roomId，返回后校验 `record.roomId == savedRoomId`；补空态（「暂未查到该房间电费」+ 重试）；在余额卡 / 绑定按钮上显示 `savedRoomName`，并复用到低余额通知文案。
- **影响面 / 迁移成本**：`ElectricityView` 的 UI 状态；改动小，注意加载期间不要闪空态。
- **置信度**：高。

#### LF-6 请假日期范围只解析不约束（P1，表单）
- **现状**：`LeaveAPI.parseForm` 已解析学校的最小 / 最大日期（`shishanyouni/Life/Leave/API/LeaveAPI.swift:252-268`；`shishanyouni/Life/Leave/Models/LeaveModels.swift:35-36`），`submissionFields` 也在 285-286 行校验。但 `LeaveView` 的两个 `DatePicker`（`shishanyouni/Life/Leave/Views/LeaveView.swift:192-196`）没有用 `in:` 约束，也不校验 end > start；用户能选出超范围时间，界面直接显示 `LeaveDateFormat.days` 算出的负数（196），直到 `prepareSubmission` 才收到笼统的「请核对请假类型、时间、前往地址和事由。」
- **为什么是问题**：长表单填完才被拒，是典型的可预防挫败；错误文案没有指出哪一项错。另：`hasUnclosedLeave == true` 只有提示（159-169），提交按钮仍可点（238），学校是否禁止待确认。
- **建议**：`DatePicker` 用 `in: (schema.minimumDate ?? .distantPast)...(schema.maximumDate ?? .distantFuture)`，结束时间下界设开始时间；非法区间时把「请假天数」换成「结束时间需晚于开始时间」；提交前给出具体字段错误。
- **影响面 / 迁移成本**：仅 LeaveView 展示层，改动小；可扩 `shishanyouniTests/LeaveTests.swift` 的边界测试。
- **置信度**：高。

### B. 性能、可靠性与资源

#### LF-7 空教室日期切换竞态（P0，并发）
- **现状**：`BottomClassroomButtonView` 的 `.onChange(of: query.selectedDate)` 直接调 `performSearch()`（`shishanyouni/Life/Classroom/Components/ClassroomQueryBar.swift:100`）；`performSearch` 每次新建 `Task`（107），不保存句柄也不取消，返回后无条件 `rooms = ...`（112）。连续点日期箭头 / 改 DatePicker 时，先发后到的响应会覆盖新日期的网格；`defer { isLoading = false }`（109）也会被早完成的旧请求提前置 false。失败路径只弹 alert，`rooms` 继续显示上一天数据（`shishanyouni/Life/Classroom/Views/ClassroomView.swift:74-80`）。
- **为什么是问题**：日期栏显示「第 X 周 星期 X」，下方却是另一天的空教室——用户可能据此去错教室；`isLoading` 也不可信。
- **建议**：改成 `.task(id: query.dateString)`，或保存 `Task` 并在新请求前 `cancel()`；用 `requestID` 在写状态前校验 `requestedDate == query.dateString`；切日期先清空 `rooms`；错误时不要保留旧数据冒充结果。可将请求移入 `ClassroomViewModel` 用 fake API 测试。
- **影响面 / 迁移成本**：`ClassroomQueryBar` + `ClassroomView`，约半天；顺手合并 `onAppear` 与 picker dismiss 的重复调用。
- **置信度**：高（路径明确）；需网络时延才乱序，快速切日期可触发。

#### LF-8 电费绑定选择竞态 + 换楼层双发请求（P0，并发）
- **现状**：`selectedBuildingId` 的 `onChange` 调 `updateFloors`（`shishanyouni/Life/Electricity/Views/ElectricityView.swift:238-241`），`selectedFloorId` 的 `onChange` 调 `updateRooms`（250-254）；两者都是未取消的 `Task`，返回后直接写 `floors / rooms / selectedFloorId`（356-365 / 380-384），不校验当前选的是哪个楼栋 / 楼层。快速滚轮时旧响应能盖新列表。另外 `fetchFloors` / `updateFloors` 在设置 `selectedFloorId` 后还显式调 `updateRooms`（364 / 406），而 `onChange` 又会再调一次 → 每次换楼 / 层都发两次房间请求。
- **为什么是问题**：`confirmBinding`（442）从 `rooms` 按 `selectedRoomId` 取 label 写进 `savedRoomId`；一旦 `rooms` 属于旧楼栋 / 楼层，用户就绑定了错误的房间。双请求浪费学校接口，也放大乱序概率。
- **建议**：把绑定选择抽成 `@MainActor ObservableObject`（`ElectricityBindingModel`），楼层 / 房间加载加 generation 或 cancel 旧 Task；写入前校验 `buildingId == selectedBuildingId` 等；去掉 `onChange` 与显式调用的重复，只留一条加载路径。
- **影响面 / 迁移成本**：ElectricityView 绑定段约 150 行；建议和 LF-14 一起做；补 fake API 单测。
- **置信度**：高（结构决定）。

#### LF-9 馆藏检索搜索 / 翻页竞态（P0，并发）
- **现状**：`searchBooks`（`shishanyouni/Life/Library/CatalogSearch/Views/LibraryCatalogSearchView.swift:146-188`）每次 `.onSubmit` 新建 Task，`isLoading` 共享、无请求序号；`loadNextPage`（190-229）读 `activeKeyword / activeSearchType / currentPage`，await 返回后直接 `bookList.append`（220）。新一轮搜索开始后再收到上一轮的第二页 → 混进新列表；连续两次搜索，先发后到的会覆盖 `bookList`；先完成的 `defer { isLoading = false }` 也会提前结束 loading。
- **为什么是问题**：结果与关键词 / 页码对不上，用户可能按错误结果去书架找书；这是被污染的数据而不只是闪烁。
- **建议**：引入 `searchGeneration: Int`（新搜索 `+= 1`），await 后要求 generation 与 activeKeyword 都没变；新搜索 cancel 旧 Task 并清 `isLoadingNextPage`；`loadNextPage` 在 await 前后都检查 generation；`canLoadNextPage` 也绑 generation。
- **影响面 / 迁移成本**：单文件约 200 行，约半天；用带延迟的 fake API 可以稳定复现。
- **置信度**：高。

#### LF-10 社团重试成功后仍停在错误页（P1，可靠性）
- **现状**：`AllClubViewModel.fetchClubs`（`shishanyouni/Life/Club/Service/AllClubViewModel.swift:14-29`）只在 catch 设 `errorMessage`；成功分支不清 `errorMessage`，开头也不把 `isLoading` 置 true（`isLoading` 只在 9 行初始化）。重试按钮（`shishanyouni/Life/Club/Views/AllClub.swift:42`）→ 拉取成功 → `groupedClubs` 有数据，但 `errorMessage` 仍非 nil，`shishanyouni/Life/Club/Views/AllClub.swift:32` 的 error 分支优先 → 永远留在「加载失败」。`ClubDetailViewModel.fetch`（12-23）完全相同。重试期间也没有 loading 反馈。
- **为什么是问题**：用户点重试没有任何变化（其实后台已成功），只能退出重进页面。
- **建议**：两个 fetch 开头 `errorMessage = nil; isLoading = true`（或引入 `isRefreshing` 区分首次加载）；错误分支仅在状态明确为 failed 时展示。
- **影响面 / 迁移成本**：2 个小文件，改动极小；建议加一条「失败 → 重试成功」状态测试。
- **置信度**：高（分支顺序确定）。

#### LF-11 图书馆座位 WebView 每次 updateUIView 都重载（P1，状态丢失）
- **现状**：`LibraryAdaptiveWeb.updateUIView`（`shishanyouni/Life/Library/Components/LibraryAdaptiveWeb.swift:41-47`）每次调用都 `uiView.load(URLRequest(url: url))`，没有 loadedURL guard。`UIViewRepresentable.updateUIView` 在父视图重算时都会执行；`LibraryFlowView` 持有 `@EnvironmentObject var user`（`shishanyouni/Life/Library/Views/LibraryFlowView.swift:6`），`user` 任意 `@Published` 变化或任何视图重算都会重新加载页面，把座位选择、滚动位置、登录后状态重置。
- **为什么是问题**：用户在座位预约页填到一半被重载回首页；同项目 `shishanyouni/Life/Components/CampusWebView.swift:18-23` 已经用 `coordinator.loadedURL != url` guard 避开了这个问题，说明坑已知，只是 `LibraryAdaptiveWeb` 没照做。
- **建议**：照 `CampusWebView` 加 loadedURL guard（或比较 `webView.url`）；顺便在 `WKNavigationDelegate` 补 `didFail` / `didFailProvisionalNavigation` 的错误页 + 重试。
- **影响面 / 迁移成本**：1 个文件，小；需验证首次加载与 URL 变化时仍会 load。
- **置信度**：高（代码路径）；实际重算频率需实测。

#### LF-12 低余额通知按「上次余额」去重：会刷屏也会漏报（P1，可靠性）
- **现状**：`shishanyouni/Life/Electricity/Service/ElectricityBGTaskManager.swift:79-96` 用一个全局 Double key `electricity_low_balance_notified` 存上次通知时的余额，条件为 `balance < 20 && abs(lastNotified - balance) > 0.01`（82），通知后把余额写回（94）。
- **为什么是问题**：(a) 余额 < 20 时只要每次扣费让余额变了几分钱就再次通知，每 2 小时一次会刷屏；(b) 充值回 > 20 后没有重置 lastNotified，再降到同一余额时 `abs == 0` → 不通知；(c) 只有一个 key，不分房间 / 账号，重新绑定后错；(d) 依赖 Keychain 里的密码——「记住密码」没开的用户静默收不到通知，页面也没有说明。
- **建议**：存 `lastNotifiedAt` + roomId + threshold；加 24h 冷却；余额回到阈值以上时重置；key 加账号 / 房间维度；在电费页说明「低电提醒需要通知权限 + 记住密码」并给引导。
- **影响面 / 迁移成本**：1 个 service 文件 + 一行页面提示；需迁移 key。
- **置信度**：高（逻辑可证）；触发依赖实际余额变化。

#### LF-13 后台刷新过期只 print，不取消请求 / 不交还任务（P1，可靠性）
- **现状**：`handleRefresh` 的 `expirationHandler` 只 `print("⏰ [电量] 后台任务超时")`（`shishanyouni/Life/Electricity/Service/ElectricityBGTaskManager.swift:43-45`），不取消 Task；Task 结束后无条件 `scheduleNext(); task.setTaskCompleted(success: true)`（104-105），失败路径也是 `success: true`。
- **为什么是问题**：后台时间用尽后系统要求尽快 `setTaskCompleted`；逾期不交还（或继续跑网络请求）可能被系统终止、降低后续调度机会。错误成功也不利于系统统计。
- **建议**：保存当前 Task 的 handle，`expirationHandler` 里取消它；用 `withTaskCancellationHandler` 让 URLSession 请求响应取消；完成路径（含 catch）确保 setTaskCompleted 只调一次并在过期前调用；error 时 `success: false`。
- **影响面 / 迁移成本**：1 个文件，小；需真机 Background Task 调试验证。
- **置信度**：高（Apple 后台任务要求）；实际调度影响取决于系统。

### C. 可读性与可维护性

#### LF-14 500 行级 View 状态机 + 重复的绑定函数（P1，可维护性）
- **现状**：`ElectricityView` 571 行，`@State` 从 10 到 34 行（20 多个变量）同时覆盖绑定 sheet 选择、buildings / floors / rooms、alert、MFA sheet + continuation、sendCode action、sessionToken、loginTask、errorRetryAction；业务函数 322-550 行直接写在 View 里。`updateFloors` / `fetchFloors`（348-370 / 390-412）与 `updateRooms` / `fetchRooms`（372-388 / 414-438）几乎逐行重复。`LeaveView` 481 行、`@State` 6-32 行同样 20 多项，流程散落 348-475 行。
- **为什么是问题**：LF-4 / LF-8 的竞态和重试错位就源自这里——状态多、无编译期约束、无法单测，改一个分支容易退化另一条。
- **建议**：抽 `ElectricityViewModel` / `ElectricityBindingViewModel`（`@MainActor`，注入 protocol API）与 `LeaveViewModel`；用 enum 统一阶段；合并重复函数；为「选择楼栋 → 楼层 → 房间 → 绑定」补状态机测试。
- **影响面 / 迁移成本**：中等（约 1–2 天）；可分两步：先加 request token 止血，再重构。
- **置信度**：高。

#### LF-15 学校登录重复实现 + 每次进电费页重新 CAS（P1，系统性）
- **现状**：`ElectricityView` 的 `sessionToken` / `loginTask` 都是 `@State`（32-33），view 退出即丢（`HomeView` 用 `navigationDestination` 每次 push 新 view）；`loginToken()`（506-550）没有就现场登录；开了 MFA 的账号每次进电费页都要重新收 / 填短信码。`ElectricityAPI` 内 `performMFAIfNeeded`（208-332）+ `loginAndGetToken`（336-505）是自建的 CAS + MFA 登录（该文件 621 行）；`SchoolAcademicAPI`（428 行，322 起 `loginAndGetCookie`）已有同款，`shishanyouni/Life/Leave/Views/LeaveView.swift:370-375` 也在用。
- **为什么是问题**：重复约 300 行安全敏感逻辑（MFA / Cookie / Token 解析）容易行为漂移；用户每个页面都要重新过一遍学校登录。另外 `loginToken` 在创建 Task 后才 `await MainActor.run { loginTask = task }`（517-530），有主 actor 重入窗口可并发两次登录；`loginAndGetToken` 开头 `cookieJar.removeAll()`（339）会互相清 Cookie。
- **建议**：抽共享 `SchoolCASLoginService`（或复用 `SchoolAcademicAPI` + serviceURL），提供按身份 / service 的会话缓存与 single-flight；`Electricity` 只用会话换 token。把 `loginTask` 赋值放到 `await` 前或用 actor 保序。
- **影响面 / 迁移成本**：中（涉及 Account 登录层）；可先做「同一次进入内 single-flight」与 token 复用。
- **置信度**：高（重复与生命周期代码确定）；MFA 触发频率取决于账号。

---

## 5. 新功能 / UX 增强建议（D）

| 编号 | 建议 | 依据 / 现有数据 | 成本 |
|---|---|---|---|
| D-1 | **请假草稿 + 「复用上次申请」**：把 `LeaveView` 的 type / start / end / destination / address / reason 按账号存本地，进入时提示「继续填写上次草稿」；离开表单不再白填 | `shishanyouni/Life/Leave/Views/LeaveView.swift:15-20` 均为 `@State`（离开即丢）；`LeaveSubmissionStore` 已证明按账号持久化可行（`shishanyouni/Life/Leave/Service/LeaveSubmissionStore.swift:10-27`） | S |
| D-2 | **「我的请假」详情页**：展示请假时间、天数、事由、审批节点 / 时间线；后端取数已有 `LeaveAPI.fetchDetail`（`shishanyouni/Life/Leave/API/LeaveAPI.swift:138-163`）与 `LeaveDetail`（`shishanyouni/Life/Leave/Models/LeaveModels.swift:60-69`），目前是死代码 | `shishanyouni/Life/Leave/Views/LeaveRecordsView.swift:50-72` 目前只显示名称 / 状态 / 时间 | M |
| D-3 | **电费：余额趋势 + 阈值可调 + 小组件**：每次成功查询在 App Group 记一条 (date, balance)，画近 30 天折线 / 日均消耗；低余额阈值从写死的 20 改为设置项；Widget 显示余额 | `shishanyouni/Life/Electricity/Views/ElectricityView.swift:126` 的 balance、`shishanyouni/Life/Electricity/Service/ElectricityBGTaskManager.swift:29, 82` 的阈值 | M |
| D-4 | **空教室：当前空闲筛选 + 回到今天**：在 `slotTitles` 上按当前时间高亮「现在」的节次，提供「只看当前空闲」与「回到今天」；「关注教室」顶部给「今日剩余空闲节次」摘要 | 现有 `slots` 5 段矩阵（`shishanyouni/Life/Classroom/Models/ClassroomModels.swift:12`）与 favorites | S |
| D-5 | **馆藏：检索历史 / 收藏 / 只看在架**：保存最近的搜索词与搜索类型；收藏图书；列表上按 `LibraryBookSite.isAvailable` 提供「只看在架」筛选与「在架提醒」 | `isAvailable` 已存在（`shishanyouni/Life/Library/CatalogSearch/Models/LibraryAPIModels.swift:97-101`）但只用于卡片配色；`LibraryCatalogSearchView` 的 keyword 每次重进都清空（`@State`） | S–M |
| D-6 | **攻略：搜索 + 收藏 + 离线缓存**：列表加 `.searchable`（现无搜索）；收藏攻略；把正文 HTML 按 id 缓存本地 | `shishanyouni/Life/Guide/Views/AllStrategy.swift:65-79` 只有九宫格；`DynamicHTMLView` 的 lastLoadedHTML 已具备不重载基础（`shishanyouni/Life/Guide/Components/DynamicHTMLView.swift:62-65`） | S |
| D-7 | **网页容器工具条**：校车 / 地图 / 充电桩加加载进度、失败重试、「在 Safari 打开」「复制链接」 | `shishanyouni/Life/Components/CampusWebView.swift:11-23` 目前无状态；`LibraryAdaptiveWeb` 有 `allowsBackForwardNavigationGestures` | S |
| D-8 | **社团：按简介搜索 + 联系方式正确复制**：`filtered` 只看 name；详情里「复制群号」按数字过滤会拼串（见 LF-27），改按条复制并给 toast | `shishanyouni/Life/Club/Service/AllClubViewModel.swift:31-39`；`shishanyouni/Life/Club/Views/ClubDetails.swift:94-105` | S |
| D-9 | **请假审批状态变化提醒**：提交进入 `submitted` 后，可本地提醒「去我的请假看看」 | `LeaveSubmissionStore` 已有状态机（`shishanyouni/Life/Leave/Service/LeaveSubmissionStore.swift:3-8`）与 `submitted` 文案（`shishanyouni/Life/Leave/Views/LeaveView.swift:151-156`） | S |

---

## 6. 系统性问题（跨多个页面重复出现）

1. **异步任务没有生命周期**：`ClassroomQueryBar`（100-137）、`ElectricityView`（322-438）、`LibraryCatalogSearchView`（146-229）、`AllStrategy`（86-89）都是「按钮 / onChange → Task → await → 直接写 @State」。没有取消、没有 generation token，旧响应会写新状态（LF-7 / 8 / 9）。建议项目内统一一个 `LoadTask` 模式或 ViewModel 基类。
2. **错误 / 重试状态机各写各的**：`errorMessage != nil` 经常直接当「错误态」分支，但成功分支不清它（LF-10）、retry 闭包固定写成别的请求（LF-4）、重试不置 loading（LF-10）、`isLoading` 被旧请求提前置 false（LF-7）。建议统一 `enum LoadState<Value> { idle, loading, loaded(Value), failed(Error, retry: () -> Void) }`。
3. **学校认证存在多套实现**：`ElectricityAPI` 的 CAS + MFA + Token 探测（208-505）与 `SchoolAcademicAPI`（428 行）重复，且每个页面独立登录（LF-15）。建议共享 `SchoolCASLoginService` + 会话缓存。
4. **网络层不统一**：`ClubAPI`（9-17）、`GuideAPI`（29-49）直接用 `URLSession.shared`，绕过 `NetworkService` 的超时 / 重试，也不校验 HTTP 状态 / 业务 code；`ElectricityAPI` 用 `NetworkService.perform(with: session, ...)`，`LibraryAPI` / `ClassroomAPI` 用 `NetworkService.perform`。建议所有 API 统一走 `NetworkService`。
5. **网页容器三套实现，能力不一致**：`CampusWebView`（有 loadedURL guard，无 delegate）、`LibraryAdaptiveWeb`（无 guard，有 didFinish 注入 CSS）、`DynamicHTMLView`（有 lastLoadedHTML guard，禁缩放）。都没有加载 / 失败 / 重试与导航白名单（LF-11、LF-25）。建议统一 `SchoolWebView` 组件。
6. **账号作用域持久化不一致**：`LeaveSubmissionStore` 按账号隔离（好），但 `electricityRoomID` / `electricityRoomName` 是不清理的全局 key（LF-2），`classroomLocation` / `favoriteClassrooms` 也是全局（敏感度低）。建议约定「个人数据 key 必须带学号或进 clear 清单」。
7. **无障碍仍是「固定字号」体系**：Life 内 50 处 `.font(.system(size:))`（如 `shishanyouni/Life/Classroom/Components/ClassroomComponents.swift:111-131`、`shishanyouni/Life/Guide/Components/GuideCard.swift:38`、`shishanyouni/Life/Club/Components/ClubListComponents.swift:74`），动态字体不生效；`DynamicHTMLView` 禁缩放（`shishanyouni/Life/Guide/Components/DynamicHTMLView.swift:14`）；空教室矩阵的 `ForEach(0..<5)` 只有「上课 / 空闲」文字，VoiceOver 没有教室名 + 节次上下文。

---

## 7. P2 打磨清单（低风险、可排期）

| ID | 问题 | 证据 | 建议 |
|---|---|---|---|
| LF-16 | 座位概览写「加载失败，下拉刷新」，但页面没有 `.refreshable`（只有右上角刷新按钮） | `shishanyouni/Life/Library/Views/LibraryOverviewView.swift:99-104`（全文无 refreshable） | 加 `.refreshable { await loadStats() }` 或改文案 |
| LF-17 | 空教室「没有找到数据」alert 永不显示：只设了 title/message，没设 `showAlert` | `shishanyouni/Life/Classroom/Components/ClassroomQueryBar.swift:115-119`；`shishanyouni/Life/Classroom/Views/ClassroomView.swift:74-80` | `showAlert = true`，或删掉无效 alert 只留 inline 空态；`errorRetryAction == nil` 时隐藏「重试」 |
| LF-18 | 关注教室拉取 `try?` 吞错 → slotsMap 被清空，无提示无重试；`.task(id:)` 用 `favorites.count` 拼 id | `shishanyouni/Life/Classroom/Service/FavoriteClassroomStore.swift:93, 115-120`；`shishanyouni/Life/Classroom/Views/ClassroomView.swift:83` | 保留错误标志 / 重试；用 favorite ids 的稳定 hash 做 id；请求序号 |
| LF-19 | icon 为空时 `AsyncImage(url: URL(string: guide.icon ?? ""))` 的 url 为 nil → phase 永远 .empty → 永远转圈 | `shishanyouni/Life/Guide/Components/GuideCard.swift:13-31`；`shishanyouni/Life/Guide/Views/StrategyDetailView.swift:43-51`；`shishanyouni/Life/Club/Components/ClubListComponents.swift:125`；`shishanyouni/Life/Club/Views/ClubDetails.swift:41` | 先判断 `URL` 非 nil，nil 走占位图 |
| LF-20 | 社团接口返回零社团时 `letters == []`，索引栏 DragGesture 里 `letters[index]` 越界（拖一下就可能崩） | `shishanyouni/Life/Club/Components/ClubListComponents.swift:49-53, 103-104` | 开头 `guard !letters.isEmpty`；补空数据测试 |
| LF-21 | 电费未知值被当 0 / 本科生：`lastReading ?? 0` 显示 0.00 度、`roomTypeName ?? "本科生"` | `shishanyouni/Life/Electricity/Views/ElectricityView.swift:163, 141` | nil 显示「—」或不显示该 badge |
| LF-22 | 楼栋只认 `.object`、楼层/房间只认 `.array`（decoder 明确两种都支持）；另一种形态会静默 `[]` | `shishanyouni/Life/Electricity/API/ElectricityAPI.swift:527-531, 554-558, 581-585`；`shishanyouni/Life/Electricity/Models/ElectricityAPIModels.swift:62-89` | 两种都接；空列表给「暂无数据」提示 |
| LF-23 | Club / Guide 用 `URLSession.shared` 绕过 `NetworkService`，不验 HTTP 状态与业务 code；Guide 无效 URL 直接 return 不回调 → loading 卡死 | `shishanyouni/Life/Club/API/ClubAPI.swift:9-17`；`shishanyouni/Life/Guide/API/GuideAPI.swift:28-49` | 统一 `NetworkService` + 状态码 / code 校验 + failure 回调 |
| LF-24 | 详情页没有继续 `.toolbar(.hidden, for: .tabBar)`，从列表进入详情 tab bar 回来（列表页与图书馆详情页有） | `shishanyouni/Life/Guide/Views/StrategyDetailView.swift:90-93`；`shishanyouni/Life/Club/Views/ClubDetails.swift:136-139` vs `shishanyouni/Life/Guide/Views/AllStrategy.swift:83`、`shishanyouni/Life/Club/Views/AllClub.swift:60`、`shishanyouni/Life/Library/CatalogSearch/Views/LibraryCategoryDetailView.swift:92` | 详情页补隐藏 |
| LF-25 | 网页容器没有加载进度 / 失败页 / 重试；无导航策略（host 白名单 / 外链）；campusMap 为 http（实测 https 连不上） | `shishanyouni/Life/Components/CampusWebView.swift:11-23`；`shishanyouni/Life/Library/Components/LibraryAdaptiveWeb.swift:49-99`；`shishanyouni/Core/Configuration/SchoolDirectAPI.swift:163`；`Info.plist:33-37` | 统一 web 容器：loading / error / retry + `decidePolicyFor` 限定 hzau 域；http 风险至少提示 / 等学校支持 https |
| LF-26 | 无障碍：50 处固定字号、HTML 禁缩放、矩阵 cell 只有「上课 / 空闲」无上下文 | `shishanyouni/Life/Classroom/Components/ClassroomComponents.swift:111-131, 254-270`；`shishanyouni/Life/Guide/Components/DynamicHTMLView.swift:14`；`shishanyouni/Life/Guide/Components/GuideCard.swift:38` | 用 text style / `@ScaledMetric`；HTML 可缩放；给 cell 加 accessibilityLabel（教室名 + 节次） |
| LF-27 | 社团联系方式复制用 `filter(\.isNumber)`，多个号码会粘成一串；无「已复制」反馈 | `shishanyouni/Life/Club/Views/ClubDetails.swift:94-105` | 按条复制原文 / 只取单个号码；加 toast |
| LF-28 | 攻略列表 `.onAppear` 每次重新 fetchGuides 且 `isLoading = true` → 从详情返回时列表被 spinner 替换；失败还覆盖已有列表 | `shishanyouni/Life/Guide/Views/AllStrategy.swift:86-89`；`shishanyouni/Life/Guide/Service/AllStrategyViewModel.swift:11-16` | 首次 / 刷新分离，保留已有数据静默刷新 |
| LF-29 | `LeaveAPI.fetchDetail` 与 `LeaveDetail` 没有任何调用方（死代码） | `shishanyouni/Life/Leave/API/LeaveAPI.swift:138-163`；`shishanyouni/Life/Leave/Models/LeaveModels.swift:60-69` | 删除，或接到 D-2 的详情页（推荐） |
| LF-30 | 层间越界：Classroom 组件直接读 `CurriculumStore.shared`；ElectricityView 直接 `ElectricityBGTaskManager.shared.scheduleNext()` | `shishanyouni/Life/Classroom/Components/ClassroomQueryBar.swift:20-23`；`shishanyouni/Life/Electricity/Views/ElectricityView.swift:464` | 注入 currentWeek / 调度闭包，或回归 coordinator |
| LF-31 | `LeaveDateFormat` 每次调用都 new DateFormatter（body 每次重算也会调 `days`） | `shishanyouni/Life/Leave/Models/LeaveModels.swift:75-96` | 缓存 static formatter（参考 `shishanyouni/Life/Classroom/Models/ClassroomModels.swift:78-84`） |
| LF-32 | 错误文案直出 `error.localizedDescription`（网络错误可能是英文 / 技术话术，没有行动指引） | `shishanyouni/Life/Classroom/Components/ClassroomQueryBar.swift:131`；`shishanyouni/Life/Library/CatalogSearch/Views/LibraryCatalogSearchView.swift:186`；`shishanyouni/Life/Club/Service/ClubDetailViewModel.swift:20`；`shishanyouni/Life/Guide/Service/AllStrategyViewModel.swift:27-31` | 统一映射中文文案 + 可操作建议（重试 / 检查网络 / 去登录） |
| LF-33 | 「存在未完结的请假记录」仅提示，提交按钮不禁用（学校是否允许待确认） | `shishanyouni/Life/Leave/Views/LeaveView.swift:159-169, 238` | 向学校确认；若不允许则禁用并说明 |
| LF-34 | 测试空白：Life 只有 LeaveTests（5 项）、Classroom 位置记忆、解码测试；无 stats parser / Club 重试 / 搜索竞态 / 电费绑定单测；UI 测试只点了空教室入口 | `shishanyouniTests/LeaveTests.swift`；`shishanyouniTests/SharedRulesTests.swift:228-256`；`shishanyouniUITests/shishanyouniUITests.swift:126-133` | 把 LF-1 的 HTML fixture、Club 重试、搜索 generation 做成确定性单测 |

---

## 8. 快速小优化清单（5–10 条，可当天合入）

1. `RoomStatus.id` 现在用 `UUID()`，每次查询全部重建行 identity → 改成 `arrayIndex`（`shishanyouni/Life/Classroom/Models/ClassroomModels.swift:9-13`）。
2. 空教室 alert 只在 `errorRetryAction != nil` 时给「重试」；`showAlert = true` 后成功后清掉旧 closure（`shishanyouni/Life/Classroom/Views/ClassroomView.swift:74-80`）。
3. `LeaveDateFormat` 的 DateFormatter 改 static 缓存（`shishanyouni/Life/Leave/Models/LeaveModels.swift:75-96`）。
4. 「加载失败，下拉刷新」补 `.refreshable` 或改文案（`shishanyouni/Life/Library/Views/LibraryOverviewView.swift:99-104`）。
5. 列表页已藏 tab bar，`StrategyDetailView` / `ClubDetails` 详情页顺手补 `.toolbar(.hidden, for: .tabBar)`（LF-24）。
6. `AsyncImage` 统一先 `if let url`，否则占位图（LF-19）。
7. `IndexSidebar` 开头 `guard !letters.isEmpty`（LF-20）。
8. 在电费余额卡 / 绑定按钮显示 `savedRoomName`（`shishanyouni/Life/Electricity/Views/ElectricityView.swift:8, 445`）。
9. 把低余额阈值 20、2 小时间隔提成常量 / 设置（`shishanyouni/Life/Electricity/Service/ElectricityBGTaskManager.swift:29, 82`）。
10. 给 `ClassroomView` / `ElectricityView` 的 `Task` 存句柄并在切换时 `cancel()`（LF-7 / LF-8 的短期止血）。

---

## 9. 做得好的地方

- **分层与文档一致**：Life 的 Models / API / Service / Components / Views 边界清楚，API 模型注明了「只定义数据格式」；`docs/code-organization.md` 的约定大体落地。
- **Leave 的提交安全**：`LeaveSubmissionStore` 的 `awaitingResult → submitted` 状态机（`shishanyouni/Life/Leave/Service/LeaveSubmissionStore.swift:3-8`）+ `requestID` / 账号 / 密码三重 `isCurrent` 校验（`shishanyouni/Life/Leave/Views/LeaveView.swift:447-451`）+ `requestSent` 后才写 awaitingResult（311-313）——防重复提交、防跨账号串扰。`LeaveAPI.request` 强校验 https host（`shishanyouni/Life/Leave/API/LeaveAPI.swift:172`），还能识别 3xx / 401 / 登录 HTML（200-213）为 `sessionUnavailable`。
- **Classroom 的位置记忆**：`ClassroomQuery.withSavedLocation` 会校验楼栋 / 栋号 / 楼层（`shishanyouni/Life/Classroom/Models/ClassroomModels.swift:26-37, 60-64`），有单测（`shishanyouniTests/SharedRulesTests.swift:228-256`）；日期使用 `Calendar.school` 时区。
- **馆藏细节**：`LibraryBookSite.isAvailable` 处理了「不在架上包含在架」的坑并写注释（`shishanyouni/Life/Library/CatalogSearch/Models/LibraryAPIModels.swift:97-101`）；翻页遇空页停止（`shishanyouni/Life/Library/CatalogSearch/Views/LibraryCatalogSearchView.swift:213-218`）；`LeaveAPI.fetchRecords` 有重复页检测与 100 页上限（`shishanyouni/Life/Leave/API/LeaveAPI.swift:83-112`）。
- **车辆预约的说明**：把第三方要微信 / 支付宝 openId 的限制写清楚，并给「复制链接 → 微信粘贴」的可执行回退（`shishanyouni/Life/VehicleReserve/Views/VehicleReserveSheet.swift:4-8, 44`）。
- **防重载 / 可访问性小细节**：`CampusWebView` 的 loadedURL guard、`DynamicHTMLView` 的 lastLoadedHTML guard；教室占用格同时有「上课 / 空闲」文字（不只靠颜色）；刷新按钮有 `accessibilityLabel`（`shishanyouni/Life/Library/Views/LibraryOverviewView.swift:74`）。
- **超出网页壳的产品用心**：低余额后台提醒、图书馆规则卡、请假天数自动算、空教室关注教室并做 siteName 去重并发展开（`shishanyouni/Life/Classroom/Service/FavoriteClassroomStore.swift:82-101`）。

---

## 10. 待确认（需要真机 / 真实账号 / 服务端确认）

| # | 问题 | 怎么确认 |
|---|---|---|
| 1 | 学校电费 API 是否按登录账号校验 `roomId` 归属（决定 LF-2 是否已可跨账号读） | 账号 A 绑定 → 退出 → 账号 B 登录，看是否显示 A 的房间、是否可查询；抓包对比响应 |
| 2 | 嵌套导航的实际表现（返回按钮 / 双导航栏） | 模拟器 push `AllClub` / `AllStrategy` / `LibraryCatalogSearchView` 并录屏 |
| 3 | 电费 `getBuildList` 的 `data` 是否可能为数组（LF-22） | 用真实账号抓一次响应 |
| 4 | 图书馆 HTML 的解析结果是否随登录态变化（LF-1） | 登录 CAS 后重抓 `/self`，用当前 HTML 作 fixture 断言 |
| 5 | `hasUnclosedLeave == true` 时学校是否禁止再次提交（LF-33） | 测试账号或查看学校表单提示 |
| 6 | 电费 401 之外的业务错误码是否表示会话过期（`showError` 仅 401/403 清 token，`shishanyouni/Life/Electricity/Views/ElectricityView.swift:478-482`） | 抓一次过期 token 的响应 code |
| 7 | 电费 `lastReading` 拿不到时的真实响应形态（LF-21） | 抓一次无读数的记录 |

---

*报告完。复查用 grep：`grep -rn "LF-" docs/audit/life.md`。*
