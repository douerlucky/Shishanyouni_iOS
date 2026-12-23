# P0/P1 修复专项验收清单

共 87 条（P0 11，P1 76）。验收结果：**85 条 ✅ 已验收，2 条 ⚠️ 部分（CQ-6、CQ-8，见 docs/acceptance/验收报告.md）**。

- 每条证据/改动/验证方式见对应的 `docs/acceptance/<area>.md`：app-account.md、academic.md、choose-course.md、education-other.md、life.md、health-ai-widgets.md、auth-core.md、core-quality.md、curriculum-schedule.md。
- 验收方法：`xcodebuild build`（generic simulator）+ 全量 `xcodebuild test -only-testing:shishanyouniTests`（401 tests / 58 suites）+ 逐条代码点复核。

| 报告 | ID | 级别 | 摘要 | 状态 |
|---|---|---|---|---|
| academic | AC-1 | P0 | 搜索词与学期筛选会静默收窄 GPA 分析/长图范围，页面却写着「总绩点」且不标范围 | ✅ 已验收 |
| academic | AC-2 | P1 | 「未开放」学期不计入 completed → canResume 恒真 →「继续导入剩余项目」反复重试同一批未开放项 | ✅ 已验收 |
| academic | AC-3 | P0 | 学业档案解码失败被静默当成空档案：页面显示「暂无成绩」，没有错误出口，直到下一次写入才报错 | ✅ 已验收 |
| academic | AC-4 | P0 | 考试时间按设备时区解析/保存（.autoupdatingCurrent、Calendar.current），与全项目的 Calendar.school 上海时区约定不一致 | ✅ 已验收 |
| academic | AC-5 | P1 | 全部取消 GPA 勾选（或学分合计为 0）时，总成绩卡仍显示 GPA 0.00、总学分 0.0 | ✅ 已验收 |
| app-account | AC-1 | P0 | 硬编码测试学号密码、Release 生效，绕过 CAS 直接「绑定成功」 | ✅ 已验收 |
| app-account | AC-2 | P1 | 购买、恢复、失败的 statusMessage 从未展示，用户无反馈 | ✅ 已验收 |
| app-account | AC-3 | P1 | 「免费试用 7 天」「续费价 ¥6/¥30」写死，不看 StoreKit 资格与门店价 | ✅ 已验收 |
| app-account | AC-4 | P1 | 「全部功能」只能靠上拉手势到达，VoiceOver 无入口；空常用态无按钮 | ✅ 已验收 |
| app-account | AC-5 | P1 | 「记住密码」开关只在再次「绑定」成功时生效，当前登录态切换无效 | ✅ 已验收 |
| app-account | AC-6 | P1 | 关闭记住密码后重启：仍显示「已绑定」但密码为空，直连功能报误导性错误 | ✅ 已验收 |
| app-account | AC-7 | P1 | 头像全局单文件，退出/切换账号后沿用上一个账号的头像 | ✅ 已验收 |
| app-account | AC-8 | P1 | 首页时钟每秒 new DateFormatter 并驱动整页 body / UIKit rootView 重算 | ✅ 已验收 |
| app-account | AC-9 | P1 | 首页/设置大量固定 .system(size:) + 固定高度，Dynamic Type 放大即裁字 | ✅ 已验收 |
| app-account | AC-10 | P1 | 权益到期只在回前台时刷新，activeExpirationDate 未参与判断；前台过期仍放行 | ✅ 已验收 |
| app-account | AC-11 | P1 | 用户同意使用声明前已初始化 IAPStore.shared 并发 StoreKit 请求 | ✅ 已验收 |
| app-account | AC-12 | P1 | 新功能页内容写死 1.8，updateID 含 build → 1.8.1 会重弹 1.8 的说明 | ✅ 已验收 |
| app-account | AC-13 | P1 | 首页/我的 onAppear 在主线程同步 Data(contentsOf:) + UIImage(data:) 解码整屏背景图 | ✅ 已验收 |
| app-account | AC-14 | P1 | CAS 登录 + 短信 MFA 流程在 SchoolIdentityAPI 与 SchoolAcademicAPI 逐行重复（约 250 行） | ✅ 已验收 |
| choose-course | AC-1 | P1 | 读教学班期间目录被重载后 isPreparingSelection 永不复位，页面永久卡在「正在读取教学班…」 | ✅ 已验收 |
| choose-course | AC-2 | P1 | 两个登录流程并发时 mfaContinuation 被覆盖，第一个登录永不返回、loading 不消失 | ✅ 已验收 |
| choose-course | AC-3 | P1 | 「倒计时」不随时间变化（静态 syts/syxs 优先于日期），截止时间还按设备时区解析 | ✅ 已验收 |
| choose-course | AC-4 | P1 | 一次选/退课成功就把整个目录清空回第 1 页：滚动位置、展开态、已翻页全丢 | ✅ 已验收 |
| choose-course | AC-5 | P1 | 同一门课已选 A 班后，B 班仍显示可点的「选课」，点击必然被「一门课程最多可选1个志愿！」拒绝 | ✅ 已验收 |
| choose-course | AC-6 | P1 | unknown（服务端已受理但核验失败）后不再回查，界面停在旧状态，只弹「请手动刷新确认」 | ✅ 已验收 |
| choose-course | AC-7 | P1 | 「已选科目」的刷新/重试/从概览返回都重新做完整 CAS 登录；打开时还有按钮 + .task 双触发 | ✅ 已验收 |
| choose-course | AC-8 | P1 | 每次触底加载 10 门课都重新拉 Index + Display 页面壳：3 个请求/页，其中 2 个与翻页无关 | ✅ 已验收 |
| choose-course | AC-9 | P1 | 已选页在 isMutatingCourse 期间仍可刷新；与退选成功后的刷新竞态，可能把已退课程写回列表 | ✅ 已验收 |
| choose-course | AC-10 | P1 | ChooseCourseView.swift 1,375 行 / 38 个 @State / 36 个私有方法：状态机与网络编排全在一个 View | ✅ 已验收 |
| choose-course | AC-11 | P1 | 7,301 行只有 3 个端点契约测试；结果分类、退选规则解析、文本/时间解析全无测试 | ✅ 已验收 |
| core-quality | CQ-1 | P1 | 电费后台刷新：锁屏读不到 Keychain 被当成功跳过；expirationHandler 不结束任务 | ✅ 已验收 |
| core-quality | CQ-2 | P1 | 背景裁剪用固定 9:19.5 由宽度推高度：iPad 上裁剪框超出屏幕；旋转后 screenSize 不更新 | ✅ 已验收 |
| core-quality | CQ-3 | P1 | 重试预算最长 127 秒且无重试反馈；29 个 API 文件里 9 个绕开 NetworkService（8 个连 timeout 都没设） | ✅ 已验收 |
| core-quality | CQ-4 | P1 | NetworkService 对任意 HTTP method 默认重试；写请求幂等保护依赖每个 endpoint 手工 retries: 0 | ✅ 已验收 |
| core-quality | CQ-5 | P1 | 每次学校直连查询都从零 CAS 登录（cookieJar.removeAll()）；已有 30 分钟 TTL 的 CASCookieCache 全程无人调用 | ✅ 已验收 |
| core-quality | CQ-6 | P1 | 学校 MFA 登录流程 717 行重复：4 份 performMFAIfNeeded（125–140 行）+ 9 个 View 的 MFA 弹窗胶水 | ⚠️ 部分 — API 层已合并；View 层 MFA 弹窗胶水未拆（见验收报告）；其余验收证据见 auth-core.md |
| core-quality | CQ-7 | P1 | 空教室页 4 个 26pt 图标按钮无 accessibilityLabel、点击区仅 26×26；NextButton 没有 label 参数 | ✅ 已验收 |
| core-quality | CQ-8 | P1 | 巨型 View：ChooseCourseView 单类型 1,372 行；21 个 View 类型 >300 行；状态/请求/弹窗/登录全在 View | ⚠️ 部分 — ChooseCourseView 1375→249 行并抽出 ChooseCourseModel；其余巨型 View 未拆（见验收报告） |
| core-quality | CQ-9 | P1 | KeychainHelper.save 先删后加非原子，add 失败就丢旧密码；Account 调用处 _ = 吞返回值；get 无法区分「没有」和「读失败」 | ✅ 已验收 |
| core-quality | CQ-10 | P1 | 仓库没有任何 PrivacyInfo.xcprivacy，但全 App 有 201 处 UserDefaults/@AppStorage 读取 | ✅ 已验收 |
| core-quality | CQ-11 | P1 | 211 个 @Test 集中于 Academic/Curriculum；Health API、Electricity、ITC、Library、Club、IAP、AI 无测试；UI 7 个用例里 3 个是模板；测试 target 18.5 > App 17.0 | ✅ 已验收 |
| curriculum-schedule | CS-1 | P1 | 课表导出相册：不管成功失败都弹「保存成功」 | ✅ 已验收 |
| curriculum-schedule | CS-2 | P1 | 学期统计：slotHeatmap 等派生数据在 body 内被反复重算（约 O(98²×n)） | ✅ 已验收 |
| curriculum-schedule | CS-3 | P1 | 重复日程展开逐日循环，且每个实例都读 UserDefaults + 新建 DateFormatter；月历对 31 天每天重复展开 | ✅ 已验收 |
| curriculum-schedule | CS-4 | P1 | 上课提醒为所有剩余周次各建一条通知，未考虑 iOS 64 条 pending 上限；前台恢复也不滚动补排 | ✅ 已验收 |
| curriculum-schedule | CS-5 | P1 | 课表长按「删除」只删当前周的一次出现，无确认、无说明、无撤销 | ✅ 已验收 |
| curriculum-schedule | CS-6 | P1 | 校历默认数据是写死估测：秋季固定 9/1、无开学日期时回退 2026-03-02、农历表只到 2028；用 Calendar.current | ✅ 已验收 |
| education-other | AC-1 | P0 | 「添加到课表」永远写入当前学期，与正在查询的学期无关 | ✅ 已验收 |
| education-other | AC-2 | P1 | 课表写入失败仍提示「已添加」并震动成功 | ✅ 已验收 |
| education-other | AC-3 | P1 | 课程搜索失败被吞，界面显示成「未找到相关课程」 | ✅ 已验收 |
| education-other | AC-4 | P1 | 课程详情加载失败显示「无班级详情」，无重试入口 | ✅ 已验收 |
| education-other | AC-5 | P1 | 直连课程查询用 urlQueryAllowed 拼表单，含 +/& 的关键词被破坏 | ✅ 已验收 |
| education-other | AC-6 | P1 | ITC 自建 CAS 登录完全绕过 MFA 检测 | ✅ 已验收 |
| education-other | AC-7 | P1 | ITC 会话失效的 200 登录页被解析成「暂无作业」/空白详情 | ✅ 已验收 |
| education-other | AC-8 | P1 | 作业详情页的刷新按钮被 questionList != nil 守卫短路，永远不刷新 | ✅ 已验收 |
| education-other | AC-9 | P1 | 进作业列表后对所有作业无上限并发拉详情，失败全静默 | ✅ 已验收 |
| education-other | AC-10 | P1 | 切课请求 try? 吞错，失败时可能把上一门课的作业当成本课 | ✅ 已验收 |
| education-other | AC-11 | P1 | 直连课程每次搜索、每次进详情都完整重登 CAS，可能重复触发 MFA | ✅ 已验收 |
| education-other | AC-12 | P1 | 刷新时整页被 ProgressView 替换，失败后旧列表丢失 | ✅ 已验收 |
| education-other | AC-13 | P1 | ITC 不随账号切换重置：旧账号课程列表 + 全局 cookieJar；评教已有守卫 | ✅ 已验收 |
| health-ai-widgets | AC-1 | P0 | 体测评分标准 8/24 张表与所引官方 2014 表不一致 | ✅ 已验收 |
| health-ai-widgets | AC-2 | P1 | 体测计算器未填完就给「不及格」；切回「未选择」后保留旧总分 | ✅ 已验收 |
| health-ai-widgets | AC-3 | P1 | BMI 未按显示精度取整即比较，23.9–24.0 边界落入「肥胖/60 分」；BMI 逻辑重复两份 | ✅ 已验收 |
| health-ai-widgets | AC-4 | P1 | 智学助手入口被注释，当前不可达，1.3k 行 AI 代码成死功能 | ✅ 已验收（按产品要求入口保持隐藏；AI 侧修复已做） |
| health-ai-widgets | AC-5 | P1 | 体测/环湖跑每次 onAppear 都完整重新登录 CAS（可能再弹 MFA），返回计算器即重来 | ✅ 已验收 |
| health-ai-widgets | AC-6 | P1 | 下节课倒计时从 24 小时前起每 5 分钟刷新一次 timeline（≈288 次/天），超 WidgetKit 预算 | ✅ 已验收 |
| health-ai-widgets | AC-7 | P1 | 课表 Widget 未安排订阅到期刷新，过期后仍展示课表最多 2.5 小时 | ✅ 已验收 |
| health-ai-widgets | AC-8 | P1 | 学号+全部成绩+课表发送给第三方 DeepSeek，没有明确告知/同意；学号非必需 | ✅ 已验收 |
| health-ai-widgets | AC-9 | P1 | AI 流式错误被吞、取消无效、无停止按钮（cancelChat 未接线） | ✅ 已验收 |
| health-ai-widgets | AC-10 | P1 | 流式回答每个 chunk 都重建 UUID，且只监听消息条数变化，界面不跟读 | ✅ 已验收 |
| health-ai-widgets | AC-11 | P1 | 「测试连接」先覆盖已保存 Key/模型，取消不回滚；Keychain 保存失败静默（先删后加） | ✅ 已验收 |
| health-ai-widgets | AC-12 | P1 | 体测选择学年后不查询，页面仍显示旧学年数据；选择器却叫「切换查询学期」 | ✅ 已验收 |
| life | LF-1 | P0 | 图书馆实时座位统计解析错位，页面显示错误数字 | ✅ 已验收 |
| life | LF-2 | P0 | 退出登录 / 换账号后电费房间绑定仍在 | ✅ 已验收 |
| life | LF-3 | P1 | 3 个 Life 页面自带导航容器，嵌套在首页 NavigationStack 内 | ✅ 已验收 |
| life | LF-4 | P1 | 电费所有错误的重试都调用 fetchElectricity | ✅ 已验收 |
| life | LF-5 | P1 | 电费换绑后旧数据残留、空结果无空态、已绑房间名不显示 | ✅ 已验收 |
| life | LF-6 | P1 | 请假日期上下限只解析不约束，违规要到提交才报 | ✅ 已验收 |
| life | LF-7 | P0 | 空教室日期切换无取消 / 序号，旧响应覆盖新日期 | ✅ 已验收 |
| life | LF-8 | P0 | 电费楼栋 / 楼层选择竞态 + 换楼层双发请求 | ✅ 已验收 |
| life | LF-9 | P0 | 馆藏检索搜索 / 翻页竞态相互污染 | ✅ 已验收 |
| life | LF-10 | P1 | 社团重试成功后仍停在错误页 | ✅ 已验收 |
| life | LF-11 | P1 | 图书馆座位 WebView 每次 updateUIView 都重载 | ✅ 已验收 |
| life | LF-12 | P1 | 低余额通知按「上次余额」去重：会刷屏也会漏报 | ✅ 已验收 |
| life | LF-13 | P1 | 后台刷新过期只 print，不取消请求、不交还任务 | ✅ 已验收 |
| life | LF-14 | P1 | 500 行级 View 状态机 + 重复的绑定函数 | ✅ 已验收 |
| life | LF-15 | P1 | 电费 / 请假各自重登学校 CAS；ElectricityAPI 重复一套 CAS + MFA | ✅ 已验收 |