# 审计：App 壳层 + 账号 + 设置

范围：`shishanyouni/App/**`（26 文件，3,855 行；其中 `App/Widgets/` 4 文件 425 行只略读，Widget 由其他队友覆盖）、`shishanyouni/User/**`（44 文件，5,101 行）、`shishanyouni/Setting/**`（10 文件，1,832 行），共 80 文件 / 10,788 行。基线 `00f70b7`（工作区含未提交的本地签名/bundle id 改动，按要求未看、未改、未报告）。

方法：先读 `docs/code-organization.md`、`docs/ios-v3-integration.md`、`CHANGELOG.md` 建立基线；通读 App 入口、MainTab、HomeView/HomeStack、WhatsNew、Account/Login/授权/V3/CAS、IAP、Setting 的主要文件及上下文，并用全仓 grep 核对 `hasActiveSubscription`、`showCampusPassFeatures`、`rememberPassword`、`encryptedPasswordSchool` 等调用点；逐条回读证据行。未构建、未运行、未做真机/VoiceOver/Instruments/StoreKit sandbox/真实 CAS/V3 联调；StoreKit 商品的实际试用配置与门店价、学校 CAS 的返回行为未验证，文中标为「待确认」。未覆盖：`ShishanyouniWidgets/**`、`SharedWidget/**`（队友负责）、Core 与各业务模块（只做交叉引用阅读）、资源及本地化。

> 路径约定：Top findings 表与 P2 表为紧凑而省略仓库前缀 `shishanyouni/`（如 `User/…` = `shishanyouni/User/…`）；详细正文均为相对仓库根的完整路径。`SharedWidget/…` 等其它目录照原样。

## Top findings（P0 / P1）

| ID | 级别 | 类别 | 标题 | 证据（file:line） | 一句话建议 |
|---|---|---|---|---|---|
| AC-1 | P0 | 安全 | 硬编码测试学号密码、Release 生效，绕过 CAS 直接「绑定成功」 | `User/Account/Service/TestAccount.swift:12-31`；`User/Account/Views/LoginView.swift:151-159,402-413` | 删掉或 `#if DEBUG` 隔离并轮换该凭据，正式绑定必须走 CAS。 |
| AC-2 | P1 | 可靠性/UX | 购买、恢复、失败的 `statusMessage` 从未展示，用户无反馈 | `User/IAP/Service/IAPStore.swift:34,132-171`；`User/IAP/Views/SubscriptionView.swift:350-360` | 在订阅页显示 `statusMessage`，购买失败提示可重试。 |
| AC-3 | P1 | 合规/UX | 「免费试用 7 天」「续费价 ¥6/¥30」写死，不看 StoreKit 资格与门店价 | `User/IAP/Views/SubscriptionView.swift:41,338-344,479-489`；`User/IAP/Service/IAPStore.swift:216-239` | 用 `Product.displayPrice` / `introductoryOffer` 的资格生成文案；无资格不要叫「开始免费试用」。 |
| AC-4 | P1 | 无障碍/可发现性 | 「全部功能」只能靠上拉手势到达，VoiceOver 无入口；空常用态无按钮 | `App/HomeView/Components/HomeStackController.swift:85-113,302-306`；`App/HomeView/Views/HomeStackContainer.swift:64,96-98`；`App/HomeView/Views/HomeView.swift:517-524` | 加一个可点的「全部功能」按钮/工具栏入口 + accessibilityAction，空态做成按钮。 |
| AC-5 | P1 | UX/状态一致性 | 「记住密码」开关只在再次「绑定」成功时生效，当前登录态切换无效 | `User/Account/Views/LoginView.swift:11,123,236,322-331`；`User/Account/Service/Account.swift:129-145` | Toggle 直接写 `remember_account_password` 并按需删 Keychain，或明确提示生效时机。 |
| AC-6 | P1 | UX/正确性 | 关闭记住密码后重启：仍显示「已绑定」但密码为空，直连功能报误导性错误 | `User/Account/Service/Account.swift:115-125`；`User/Account/Views/AccountView.swift:67`；`Health/Views/NanhuRunView.swift:180`；`Health/Views/PhysicalTestView.swift:377`；`Life/Electricity/Views/ElectricityView.swift:483`；`Education/Academic/Components/AcademicLogin.swift:16-18` | 区分「有凭据」与「有密码」，密码缺失时统一引导重新输入密码，别显示「已绑定」。 |
| AC-7 | P1 | 隐私/一致性 | 头像全局单文件，退出/切换账号后沿用上一个账号的头像 | `User/Account/Service/ProfileAvatarStore.swift:6-12`；`User/Account/Service/Account.swift:64,161-167`；`User/Account/Views/LoginView.swift:211` | 退出/切换时清 `avatarImage` 并删文件，或按学号分文件存储。 |
| AC-8 | P1 | 性能 | 首页时钟每秒 `new DateFormatter` 并驱动整页 body / UIKit rootView 重算 | `App/HomeView/Views/HomeView.swift:41-42,55-60,450-453,423-555`；`App/HomeView/Views/HomeStackContainer.swift:30-43` | 时钟拆成子 View + `TimelineView`；formatter 静态化；不要让每秒 state 变化驱动整页。 |
| AC-9 | P1 | 无障碍 | 首页/设置大量固定 `.system(size:)` + 固定高度，Dynamic Type 放大即裁字 | `App/HomeView/Components/HomeComponents.swift:121-127`；`App/HomeView/Views/HomeView.swift:438-448,500-515`；`App/HomeView/Components/HomeFeatureGridView.swift:32-34` | 语义字体 + `@ScaledMetric`/自适应高度。 |
| AC-10 | P1 | 正确性 | 权益到期只在回前台时刷新，`activeExpirationDate` 未参与判断；前台过期仍放行 | `User/IAP/Service/IAPStore.swift:174-209`；`App/MainTabView.swift:98-105` | `hasActiveSubscription` 判断 `activeExpirationDate > now`，到期定时刷新并过滤 productID。 |
| AC-11 | P1 | 隐私/合规 | 用户同意使用声明前已初始化 `IAPStore.shared` 并发 StoreKit 请求 | `App/shishanyouniApp.swift:16,74-94`；`User/IAP/Service/IAPStore.swift:44-54,61-66`；`App/AppUsageDisclaimer.swift:11-12` | 声明通过后再 `bootstrap()`：`IAPStore(autoload: false)`，在 MainTabView.onAppear 启动。 |
| AC-12 | P1 | 维护/UX | 新功能页内容写死 1.8，`updateID` 含 build → 1.8.1 会重弹 1.8 的说明 | `App/MainTabView.swift:146-158`；`App/WhatsNewView.swift:27-83`；`Core/Configuration/AppVersion.swift:8-14` | 用按版本维护的内容表，与 CHANGELOG 同步；无该版内容不弹。 |
| AC-13 | P1 | 性能 | 首页/我的 onAppear 在主线程同步 `Data(contentsOf:)` + `UIImage(data:)` 解码整屏背景图 | `App/HomeView/Views/HomeView.swift:321-329,175-178`；`User/Account/Views/ProfileView.swift:302-315`；`Setting/Service/BackgroundImageStore.swift:21-40` | 下沉到后台 + 下采样缓存；`isEnabled == false` 时根本不加载。 |
| AC-14 | P1 | 可维护性 | CAS 登录 + 短信 MFA 流程在 `SchoolIdentityAPI` 与 `SchoolAcademicAPI` 逐行重复（约 250 行） | `User/Account/SchoolDirect/API/SchoolIdentityAPI.swift:51-177,180-283`；`User/Account/SchoolDirect/API/SchoolAcademicAPI.swift:179-318,322-426` | 抽一个共用 CASLoginClient（execution 解析、表单、MFA），两处只保留 service URL / cookie 策略差异。 |

## 详细发现（P0 / P1）

### AC-1 硬编码测试账号可绕过 CAS 绑定（P0，安全）
- **现状**：`TestAccount` 写死了学号 `<学号已脱敏>` 与明文密码；`LoginView` 选「学校统一身份认证」时只要命中就跳过网络，`TestAccount.apply` 直接把 `isCASBound` 置 true（`shishanyouni/User/Account/Service/TestAccount.swift:12-31`、`shishanyouni/User/Account/Views/LoginView.swift:151-159,402-413`）。文件与调用点都没有 `#if DEBUG`。
- **为什么是问题**：任何拿到安装包或仓库的人都能用这组凭据「绑定成功」，伪造学校直连授权状态；真实学号 + 明文密码进入源码与二进制属于凭据泄漏。绑定后直连请求还带着占位串 `TEST_ACCOUNT_SCHOOL_PASSWORD` 发出去（`shishanyouni/User/Account/Service/TestAccount.swift:25`），必然失败，造成「已绑定但所有直连功能不可用」的假象。
- **建议**：删除 `TestAccount` 和这个分支；若必须保留 demo，整文件与调用点包 `#if DEBUG`，只使用假学号/假密码；同时按已泄漏处理该密码并轮换。
- **影响面/成本**：1 个登录分支，改动 <20 行；回归正常 CAS 绑定即可。**置信度**：高。

### AC-2 购买/恢复结果全被吞掉（P1，可靠性 / UX）
- **现状**：`IAPStore` 在 `loadProducts` / `purchase` / `restorePurchases` 里维护 `statusMessage`（`shishanyouni/User/IAP/Service/IAPStore.swift:34,132-171`），但全仓 grep `statusMessage` 只在 `IAPStore.swift` 内出现，`SubscriptionView` 没有读它。`.pending` / `.userCancelled` / `failedVerification` / AppStore.sync 失败、「没有可同步的权益」都只写这个没人看的属性。
- **为什么是问题**：付费流程失败后页面毫无变化，用户不知道是取消、待确认还是失败，可能反复点击；购买中也没有 spinner（只有按钮 `.disabled(isPurchasing)`），恢复购买也没有 loading（`shishanyouni/User/IAP/Views/SubscriptionView.swift:350-360,137-151`）。
- **建议**：在 `productSection` 顶部常驻结果区/`alert` 绑 `statusMessage`，`isPurchasing`/恢复中加 `ProgressView` 并禁用按钮；失败保留「重试」。
- **影响面/成本**：只动 IAP 两个文件，小。**置信度**：高。

### AC-3 试用与续费文案硬编码，可能未反映 StoreKit 资格/门店价（P1，合规 / UX）
- **现状**：`SubscriptionView` 无条件展示「免费试用 7 天」「开始免费试用」（`:41,338-344,351`），续费价由 `renewalPriceText` 写死为 `¥6/月`、`¥30/6个月`（`:479-489`）；`IAPStore.copy` 的 subtitle 同样写死（`shishanyouni/User/IAP/Service/IAPStore.swift:216-239`）。同一页面的现价却来自 `product.displayPrice`（`:329`）。
- **为什么是问题**：StoreKit 的 introductory offer 是**按用户资格**的，已用过试用/不满足活动的人仍会看到「开始免费试用」；门店价与 `displayPrice` 不一致时页面自相矛盾（价格调整、非 CHN 店尤其明显），也是自动续期订阅审核最常被问的点。实际商品配置未验证，故写「可能」。
- **建议**：从 `Product.displayPrice`、`product.subscription?.introductoryOffer`、`Product.SubscriptionInfo.isEligibleForIntroOffer` 生成试用与续费说明；无资格时显示「立即订阅」。同时补「管理订阅」入口。
- **影响面/成本**：中等（要处理 async 资格查询与缓存），高收益。**置信度**：中高（代码事实高；真实商品配置待确认）。

### AC-4 「全部功能」只能靠上拉手势打开，VoiceOver 不可达（P1，无障碍 / 可发现性）
- **现状**：首页分两层，第二层「全部功能」只能由 `HomeStackController` 的自定义 `UIPanGestureRecognizer` 在首页滚到底后再次上拉触发（`shishanyouni/App/HomeView/Components/HomeStackController.swift:85-113,167-180`）；初始 `catalog.view.accessibilityElementsHidden = true`（`:48`），只有手势结束后 `updateAccessibility()` 才切换（`:302-306`），没有任何 accessibilityAction。提示是 `allowsHitTesting(false)` 的 Image（`shishanyouni/App/HomeView/Views/HomeStackContainer.swift:64,96-98,101-111`），常用功能为空时也只有一行 Text「从全部功能添加常用入口」（`shishanyouni/App/HomeView/Views/HomeView.swift:517-524`）。
- **为什么是问题**：VoiceOver 用户没有任何可触发的手势或按钮，永远进不了包含 ~18 个功能的全量目录；普通用户把常用功能清空后也没有可点的「去添加」，只能猜。
- **建议**：在导航栏/「常用功能」标题右侧提供可点的「全部功能」或「功能管理」按钮（可兼作编辑入口）；给叠层加 `accessibilityAction`（展开/收起）；空态改成 Button；同步维护 `accessibilityElementsHidden`。
- **影响面/成本**：`HomeView` + `HomeStackContainer` 少量 UI，低成本高收益。**置信度**：高。

### AC-5 「记住密码」开关在当前登录态下改了不生效（P1，UX / 状态一致性）
- **现状**：`rememberPassword` 是 `LoginView` 的 `@State`（`shishanyouni/User/Account/Views/LoginView.swift:11,123`），`.onAppear` 从 `account.remembersPassword` 读回（`:322-331`）；只有「绑定」成功时才 `account.save(rememberPassword:)` 写入（`:236,407`）。`Account.remembersPassword` 只有 getter（`shishanyouni/User/Account/Service/Account.swift:56-59`），没有 setter。
- **为什么是问题**：已登录用户把开关关掉后，Keychain 里的密码仍在；下次进入登录页 `onAppear` 又把开关重置成旧值。用户以为「不记住密码」已经生效，实际没有（安全承诺落空）。
- **建议**：把开关直接绑到 `remember_account_password`（`@AppStorage` 或 `Account.setRemembersPassword`），开启时把内存里的密码写回 Keychain，关闭时 `KeychainHelper.delete`；或移除登录页的开关，只在账号设置里保留；若保留，文案说明「仅再次绑定时生效」。
- **影响面/成本**：Account + LoginView 小改。**置信度**：高。

### AC-6 关闭记住密码后重启：显示「已绑定」但密码为空，报错误导（P1，UX / 正确性）
- **现状**：`Account.load()` 仅在 Keychain 取到密码时才恢复 `plainPassword` 并重算两个加密密码（`shishanyouni/User/Account/Service/Account.swift:115-125`）。`rememberPassword=false` 时重启后 `school_id` 仍有、`isCASBound` 从 UserDefaults 读到仍为 true（`:124`），`AccountView` 显示「已绑定」（`shishanyouni/User/Account/Views/AccountView.swift:67`）；但直连功能拿到的 `encryptedPasswordSchool` 是空串（如 `shishanyouni/Health/Views/NanhuRunView.swift:147-159`），失败分支还用 `school_id.isEmpty && plainPassword.isEmpty` 判断（`:180`，`shishanyouni/Health/Views/PhysicalTestView.swift:377`、`shishanyouni/Life/Electricity/Views/ElectricityView.swift:483`）→ 永远进不了「请先登录」，只弹原始错误。`AcademicLogin` 的空密码文案是「请先绑定统一身份认证账号」（`shishanyouni/Education/Academic/Components/AcademicLogin.swift:16-18`），与已绑定状态矛盾。V3 的 `loginRequired` 还写着「已保存的账号密码会保留」（`shishanyouni/User/Account/ShishanyouniBackend/Models/ShishanyouniV3Models.swift:85`）。
- **为什么是问题**：关闭「记住密码」的用户重启后被 UI 告知仍已绑定，但几乎全部学校直连功能都会失败且说不出原因；用户可能反复重试。这是「记住密码」语义、绑定状态与登录提示三处不一致。
- **建议**：在 `Account` 上暴露统一的凭据健康判断（`hasSchoolPassword` / `hasV3Credential` / `requiresPasswordReentry`），所有入口共用；密码为空时直接引导去账号页「重新输入密码登录」并解释「关闭记住密码后重启需重新输入」；`isCASBound` 不要只依赖持久化布尔。
- **影响面/成本**：Account 读取逻辑 + 若干调用点，中等；建议先把 `hasSchoolPassword` 做出来，再逐个替换 `school_id.isEmpty && plainPassword.isEmpty`。**置信度**：高。

### AC-7 头像跨账号复用，退出登录不清理（P1，隐私 / 一致性）
- **现状**：`ProfileAvatarStore` 固定写到 `profile-avatar.jpg` 一个文件（`shishanyouni/User/Account/Service/ProfileAvatarStore.swift:6-12`）；`Account.load()` 每次都读它（`shishanyouni/User/Account/Service/Account.swift:64`）；`Account.clear()` 清了学号、昵称、密码、绑定状态，但没动 `avatarImage` 也没删文件（`:161-167`）；账号切换时 `LoginView` 也只清昵称（`shishanyouni/User/Account/Views/LoginView.swift:211`）。
- **为什么是问题**：退出登录/换号后「我的」和账号页仍显示上一位用户的头像，看起来像没退干净，也是隐私泄漏（头像只存本机，comment 也说明不共享）。
- **建议**：`Account.clear()` 与切换账号成功时把 `avatarImage = nil` 并删除文件（或按学号分文件名）；若产品上确实希望头像属于设备，也要在账号页写清。
- **影响面/成本**：小改。**置信度**：高。

### AC-8 首页时钟：每秒新建 DateFormatter，并驱动整页重算（P1，性能）
- **现状**：`HomeView` 用 `Timer.publish(every: 1, on: .main, in: .common).autoconnect()` 每秒写 `currentTime`（`shishanyouni/App/HomeView/Views/HomeView.swift:41-42,450-453`）；`timeString` 每次求值都 `let formatter = DateFormatter()`（`:55-60`）；`currentTime` 是 `HomeView` 的 `@State`，于是整页 body（含 `allFeatures`、`featuredFeatures` 的字典/数组构造）每秒重算，`HomeStackContainer.updateUIViewController` 还会重新赋值两个 `rootView`（`shishanyouni/App/HomeView/Views/HomeStackContainer.swift:30-43`）。`timer` 还是 View 的属性，每次重建都生成新 publisher。
- **为什么是问题**：只为秒针，却让 560 行首页 + 两个 UIKit hosting 页面每秒重渲染一次；每秒一个 DateFormatter；在滚动/编辑态会浪费 CPU、耗电，低端机容易掉帧。
- **建议**：把时钟拆成独立子 View（只有它订阅时间），用 `TimelineView(.periodic(from: .now, by: 1))`；用 `Date.FormatStyle` 或 `static let` formatter；不必每秒就降到 1 分钟；`HomeStackContainer` 的 `rootView` 只在内容变化时重赋（或加 Equatable 判断）。
- **影响面/成本**：仅首页文件，中等。**置信度**：高（代码事实），帧率影响需 Instruments 验证。

### AC-9 首页固定字号 + 固定高度，Dynamic Type 基本无效（P1，无障碍）
- **现状**：`MenuGridItem` 用 `.font(.system(size: 14))`、固定 `.frame(height: 34)`、`lineLimit(2)`（`shishanyouni/App/HomeView/Components/HomeComponents.swift:121-127`）；时钟/标题/分区标题也都是固定 12/22/24pt（`shishanyouni/App/HomeView/Views/HomeView.swift:438-448,500-515`）；网格行高写死 `itemHeight = 126`、行距 16（`shishanyouni/App/HomeView/Components/HomeFeatureGridView.swift:32-34,44-49`）。设置页同样大量固定字号。
- **为什么是问题**：系统辅助功能把文字调大后，首页标题、功能名不会变大；`lineLimit(2)+height 34` 还会裁字（例如「ITC作业平台
(beta)」）。对低视力用户不可用。
- **建议**：用语义字体（`.headline` 等）或 `@ScaledMetric`；去掉文字固定 height，网格高度用估计/自适应布局（`UICollectionViewCompositionalLayout` 支持 estimated）；至少加 `minimumScaleFactor` 并对 Dynamic Type 大字号做两列布局。
- **影响面/成本**：视觉回归面较大（首页为主），需截图对比。**置信度**：高（静态代码事实）。

### AC-10 权益到期不失效：`activeExpirationDate` 只写不读，前台跨过期仍放行（P1，正确性）
- **现状**：`refreshEntitlements()` 从 `Transaction.currentEntitlements` 收集所有未过期的 verified transaction（**未按 productID 过滤**），存 `activeProductID` / `activeExpirationDate`（`shishanyouni/User/IAP/Service/IAPStore.swift:174-204`）；但 `hasActiveSubscription` 只看 `activeProductID != nil`（`:206-209`），`activeExpirationDate` 全仓只写不读。刷新时机只有 bootstrap、`MainTabView` 的 scenePhase active（`App/MainTabView.swift:98-105`）、购买/恢复后；没有到期定时器。
- **为什么是问题**：用户在 App 前台跨过到期时刻后，付费权益仍解锁，Widget 侧状态也要等下次前台才更新；此外任何已验证、未过期的 entitlement（含未来可能新增的其它商品）都会被当作「通行证」，`purchasedProductIDs` 也只写不读。
- **建议**：`hasActiveSubscription` 同时判 `activeExpirationDate.map { $0 > Date() } ?? ...`；在 active 时按 `activeExpirationDate` 安排一次刷新（`Task.sleep`）；`currentEntitlements` 过滤到 `productIDs`（若 3 个月兑换码是另一 product 就显式加入白名单）；可顺手把到期日显示给用户。
- **影响面/成本**：IAP 小改 + 单测；高价值。**置信度**：高。

### AC-11 同意使用声明之前就初始化 IAPStore 并发 StoreKit 请求（P1，隐私 / 合规）
- **现状**：`@main` App 里 `@StateObject private var iapStore = IAPStore.shared`（`shishanyouni/App/shishanyouniApp.swift:16`）；`IAPStore.init` 立即 `observeTransactionUpdates()` + `Task { await bootstrap() }`（`shishanyouni/User/IAP/Service/IAPStore.swift:44-54`），`bootstrap` 会 `Storefront.current`、`Product.products(for:)`、`Transaction.currentEntitlements`（`:61-127`）。而 `shishanyouni/App/AppUsageDisclaimer.swift:11-12` 明确写着「未同意声明时不创建主界面，避免在选择之前启动各页面的数据查询」。
- **为什么是问题**：用户还没点「同意」就已经访问 App Store、读本机购买记录；若用户点「不同意」，这些请求也已发生。与项目自己声明的「同意后才有数据访问」基线矛盾，也容易被隐私审查质疑。
- **建议**：改成 `@StateObject private var iapStore = IAPStore(autoload: false)`，在通过声明后的 `MainTabView.onAppear` 调 `bootstrap()`（或延迟到首次需要时）；`IAPStore.shared` 的自动 bootstrap 只保留给 preview/测试。
- **影响面/成本**：小；注意 `ColorStyle` 在声明前读取 `iapStore.hasActiveSubscription` 的地方要接受初始 false。**置信度**：高。

### AC-12 新功能（WhatsNew）内容停在 1.8，1.8.1 还会重弹 1.8 的说明（P1，维护 / UX）
- **现状**：`MainTabView.showWhatsNewIfNeeded()` 以 `lastShownWhatsNewVersion != AppVersion.updateID` 判定（`shishanyouni/App/MainTabView.swift:146-158`），`updateID = "\(version)-\(build)"`（`Core/Configuration/AppVersion.swift:8-14`）。当前 `MARKETING_VERSION` 已是 1.8.1、build 仍为 1，升级后必然再弹；而 `WhatsNewView` 全是 1.8 的「全新『学业』上线，课表支持多学期」（`App/WhatsNewView.swift:27-83`），没有任何 1.8.1 修复内容。Profile 的「查看新功能」也总是打开这份旧文案（`User/Account/Views/ProfileView.swift:154-188`）。
- **为什么是问题**：每次补丁版都向用户宣布「全新学业上线」，与 `CHANGELOG.md` 的 1.8.1 修复不符；新功能文案与 CHANGELOG 需要人工双写，注定漂移。
- **建议**：用按版本维护的数据表/JSON 渲染 WhatsNew（与 CHANGELOG 同步）；无该版本内容时只在功能版本弹；`updateID` 用 major.minor 或显式维护「最新功能版本」。
- **影响面/成本**：中；`AppVersion` 语义改动要回看 `lastShownWhatsNewVersion` 旧值兼容。**置信度**：高。

### AC-13 背景图在 onAppear 主线程同步读取+解码（P1，性能）
- **现状**：`HomeView.onAppear` → `loadHomeBackgroundImage()`（`shishanyouni/App/HomeView/Views/HomeView.swift:321-329,175-178`），`ProfileView.onAppear` 同样（`User/Account/Views/ProfileView.swift:302-315`）；`BackgroundImageStore.loadImage` 在调用线程直接 `Data(contentsOf:)` + `UIImage(data:)`（`Setting/Service/BackgroundImageStore.swift:21-40`），每次切回 Tab 都重读、无缓存；即使 `homeBackgroundEnabled/profileBackgroundEnabled == false` 也照读。
- **为什么是问题**：主线程磁盘 I/O + 整屏大图解码会在每次切页产生卡顿与内存峰值，而 `App` 的 `refreshImagePaletteIfNeeded` 已经示范了 `Task.detached` + 取消检查（`App/shishanyouniApp.swift:133-138`），页面加载却没有。
- **建议**：后台加载后回主线程赋值；按 filename 缓存 `UIImage`；用 ImageIO 下采样到屏幕尺寸；`isEnabled == false` 时不加载；换图时清缓存。
- **影响面/成本**：Home + Profile + BackgroundStore，中等。**置信度**：高（代码事实）。

### AC-14 CAS 登录 / 短信 MFA 两套实现逐行重复（P1，可维护性）
- **现状**：`SchoolIdentityAPI.performMFAIfNeeded/bind`（`shishanyouni/User/Account/SchoolDirect/API/SchoolIdentityAPI.swift:51-177,180-283`）与 `SchoolAcademicAPI.performMFAIfNeeded/loginAndGetCookie`（`shishanyouni/User/Account/SchoolDirect/API/SchoolAcademicAPI.swift:179-318,322-426`）各有一份 MFA detect/init/sendCode/verify、execution 正则解析、登录表单字段（`execution`、`mfaState`、`fpVisitorId`、`_eventId`…）、`200=看错误文案 / 302=成功` 判断。
- **为什么是问题**：两份已有小差异（cookie 过滤方式、UA），学校一改登录字段或 MFA 流程必须改两处，漏一处就会出现「账号页能绑、某个直连页不能登」的典型问题；~250 行重复也抬高了阅读成本。
- **建议**：抽 `CASLoginClient`（execution 解析、表单拼装、MFA 三接口、CAS 错误解析），两处只传 service URL 与 cookie 策略；`CASLoginFailure` 是否仍有调用方待确认（`CASLoginFailure.message` 只被 SchoolAcademicAPI 使用）。
- **影响面/成本**：中（登录链路，需 CAS 离线测试配合）。**置信度**：高。

## P2 清单（优化 / 打磨）

| ID | 类别 | 标题 | 证据（file:line） | 建议 |
|---|---|---|---|---|
| AC-15 | 设置一致性 | 背景不透明度滑块改了不同步 Widget（App Group 里的值停在选图时） | `Setting/Views/BackgroundSettingView.swift:133,194-208`；`App/Widgets/Service/CurriculumWidgetSync.swift:53-59`；`SharedWidget/CurriculumSharedWidget.swift:123-135` | 对 `backgroundImageOpacity` 加 `.onChange`（去抖）调用 `saveBackgroundMetadata` 并 reload。 |
| AC-16 | 可靠性/UX | 选图失败静默；背景保存失败只 `print`；「清除背景图片」无确认且顺带重置图片主题 | `Setting/Views/BackgroundSettingView.swift:47-61,194-223` | 用 `try?` 的地方改 `do/catch` + Alert；清除前二次确认；提示会同时清除图片配色。 |
| AC-17 | 状态一致性 | 旧版显示模式迁移与预设定义不一致；隐藏日程 Tab 会永久改写 `defaultTab` | `App/MainTabView.swift:130-144,160-173`；`Setting/Views/AppModeSettingView.swift:118-141`；`Setting/Models/AppDisplayMode.swift:29` | 迁移与选预设共用同一 `applyDisplayMode()`；预设导致的 `defaultTab` 改动不要持久化（或保存并恢复原值）。 |
| AC-18 | 正确性/UX | 入学天数：9 月 1 日前新生显示负数；圆环按 `/365` 第二年就永远满；用 `Calendar.current` | `User/Account/Service/Account.swift:89-98`；`App/HomeView/Components/HomeComponents.swift:155-163`；`App/HomeView/Views/HomeView.swift:459-466` | 用 `Calendar.school`；`max(0, days)`；进度按 `studyDuration`；给圆环加 accessibilityLabel「入学第 N 天」。 |
| AC-19 | 可维护性 | 死代码/未接线：`CASCookieCache` 无调用方、`FunMessage`、`HomeLayer.move`、GIS/AI 路由无入口、`purchasedProductIDs` 只写 | `User/Account/SchoolDirect/Service/CASCookieCache.swift:1-59`；`App/HomeView/Service/FunMessage.swift:10-61`；`App/HomeView/Components/HomeLayer.swift:170-181`；`App/HomeView/Views/HomeView.swift:25,29,294,298,409,417`；`User/IAP/Service/IAPStore.swift:27,197` | 删除或在 UI 接通；`HomeFeatureKey`（含 aiAssistant/debug）与 allFeatures 已不一致。 |
| AC-20 | 可靠性/卫生 | `URLSession` 永不 `invalidateAndCancel`，delegate 强引用形成泄漏；生产包仍有大量 `print` | `User/Account/SchoolDirect/API/SchoolIdentityAPI.swift:18-25,42,185-276`；`shishanyouni/User/Account/SchoolDirect/API/SchoolAcademicAPI.swift:26-32,61,111-160,224-232,328-372`；`User/IAP/Service/IAPStore.swift:88,106,125`；`User/Account/Service/RSAEncryption.swift:63,74` | 每次登录结束 `invalidateAndCancel()`；日志改 `os.Logger` + `#if DEBUG`；`shishanyouni/User/Account/SchoolDirect/API/SchoolAcademicAPI.swift:356` 还会打印 HTML 前 200 字，可能含 execution/token。 |
| AC-21 | 合规/文案 | 登录页没有隐私政策链接；「绑定账号即接受我们的校园服务」句子不完整，未说明密码存 Keychain | `User/Account/Views/LoginView.swift:55-57,123`；`Setting/Views/AboutUs.swift:77-89`；`Core/Configuration/ExternalURLs.swift:7-12` | 补句 + 链接隐私政策；说明 RSA 加密与「记住密码」的保存位置；全 App 统一隐私入口。 |
| AC-22 | 订阅 UX | 已订阅一档时另一档仍显示「开始免费试用」并可点；缺「管理订阅」入口；恢复购买无 loading；对比表 ✓/✗ 无 accessibilityLabel | `User/IAP/Views/SubscriptionView.swift:302-360,137-151,417-424`；`User/IAP/Service/IAPStore.swift:211-214` | 两档都标「当前方案」或「切换方案」；加 `AppStore.showManageSubscriptions` 链接；恢复中禁用；补中文 a11y 标签。 |
| AC-23 | 可发现性 | 退出登录只在 账号设置 → 绑定与管理账号 底部；游客首页无「登录」按钮 | `User/Account/Views/AccountView.swift:61-70`；`User/Account/Views/LoginView.swift:267-295`；`App/HomeView/Views/HomeView.swift:471-491` | 账号设置页直接放「退出登录」；游客提示加「登录/绑定账号」CTA。 |
| AC-24 | 测试缺口 | `IAPStore` 整个无测试（全仓 tests 无引用）；Account 状态机 / 记住密码 / 显示模式迁移也无测试 | `shishanyouniTests/`（grep 无 `IAPStore`）；`User/IAP/Service/IAPStore.swift:174-214` | 先给纯函数补测：权益筛选/到期、`hasActiveSubscription`、`copy`；再测 remember/迁移辅助函数。 |
| AC-25 | 可靠性 | Keychain 保存失败被 `_ =` 吞掉；失败后用户以为已记住密码 | `User/Account/Service/Account.swift:136-143`；`Core/Storage/KeychainHelper.swift:18-35` | 检查 Bool 返回值，失败提示；`load` 取不到密码时给出可见状态。 |
| AC-26 | 文案/边界 | 游客 AccountCard 显示「年级未识别」；昵称无长度上限；长昵称可能撑坏「我的」问候 | `User/Account/Components/AccountCard.swift:21-25`；`User/Account/Views/AccountView.swift:95-105`；`User/Account/Views/ProfileView.swift:48-52` | 无学号时不显示年级；昵称限制 20 字左右并在输入时计数。 |
| AC-27 | 正确性 | 「明天/后天」用 `Date()+86400` + `Calendar.current`，跨时区/夏令时可能错一天；`isLoading` 同步置 true/false 无意义 | `App/HomeView/Components/NextEventView.swift:27-35`；`App/HomeView/Service/NextEventViewModel.swift:14-21` | 用 `calendar.date(byAdding:.day)` 或 `isDate(_:inSameDayAs:)`；时间统一 `Calendar.school`；删 `isLoading`。 |

## 系统性问题

1. **绑定状态不是「可用的凭据」**。`isCASBound` / `isShishanyouniBound` 是持久化到 UserDefaults 的布尔快照（`User/Account/Service/Account.swift:46-47,124-125,201-205`），只在绑定/退出时改；密码是否还在 Keychain、V3 凭据是否失效、CAS 会话是否过期都不会回写。于是「已绑定」「记住密码」与真实可用性在 AC-5/AC-6 两条路径上脱节。建议引入 `CredentialHealth`（学校密码、V3 凭据、上次成功时间、是否需重新输入）作为单一状态源，UI 只读它。
2. **时间/日历来源不统一**。`Core` 约定 `Calendar.school`（上海时区，周一开始），但 `Account.daysSinceEnrollment`（`shishanyouni/User/Account/Service/Account.swift:96-97`）、`ProfileView.greeting`（`shishanyouni/User/Account/Views/ProfileView.swift:34`）、`NextEventViewModel`（`:14`）、`NextEventView`（`:28-35`）、`PersonalScheduleWidgetSync.sync`（`:25`）仍用 `Calendar.current` 或 `+86400`。对海外时区用户、跨月/跨年边界会产生错一天、日期错位；建议全 App 的学校日期统一 `.school`，只有「本地显示」才用 `.current`。
3. **首页入口清单要改 5 处才能加一个功能**：`HomeFeatureKey`（`shishanyouni/App/HomeView/Components/HomeLayer.swift:12-36`）、`HomeView.allFeatures`（`:78-173`）、`HomeFeatureDestination`+`authorizationScope`（`shishanyouni/App/HomeView/Components/HomeComponents.swift:10-52`）、`HomeView.navigate`（`:275-301`）、`navigationDestination` 与状态（`:9-34,381-418`）、再加 `AllFunctionView.categoryDefinitions`（`:21-26`）。目前已经出现漂移：`HomeFeatureKey.aiAssistant/debug` 没有 allFeatures 项（`:162-170` 被注释），`HomeFeatureDestination.gis` 无任何来源；新增入口忘了分类会掉进「其他」。建议收敛为一份数据化 `HomeFeature` 表（key/title/icon/scope/destination/category），由枚举遍历生成 view。
4. **付费门禁条件散落在 40+ 处**：`showCampusPassFeatures` 与 `iapStore.hasActiveSubscription` 两个条件在 `HomeView`、`Academic`、`Curriculum`、`ProfileView`、`Setting` 各自拼（如 `shishanyouni/User/Account/Views/ProfileView.swift:75` 是 `!hidesCampusPassContent && showCampusPassCard`，`shishanyouni/App/HomeView/Views/HomeView.swift:209` 只看 `scope.requiresCampusPass` 与 `iapStore.hasActiveSubscription`）。条件组合一多，很容易出现「关了通行证功能，某个入口还在」「订阅了但按钮还锁」的不一致。建议抽 `isCampusPassAvailable` 环境值/helper，并在 `FeatureAuthorizationScope` 或 feature 表里声明是否付费。
5. **说明文案与实现双写**：`WhatsNewView`（1.8）与 `CHANGELOG.md`（1.8.1）不同步；订阅页的试用/价格是常量；`AppUsageDisclaimer.revision` 靠手动改字符串（`shishanyouni/App/AppUsageDisclaimer.swift:6`）。这些都属于「改了功能忘记改文案」的高发区，建议用数据文件 + 版本键驱动，并在 PR 模板里检查。
6. **重复的 CAS 登录/MFA 实现**（AC-14）与 **异步资源不清理**（AC-20 的 URLSession、AC-11 的早启动）属于同一类：账号子系统缺少一个统一的生命周期负责者。

## D. 可新增的功能 / UX 增强（贴合现有数据，小而可行）

1. **「下一个安排」可点、可去重**：`NextEventView` 目前只是一张只读卡片（`App/HomeView/Components/NextEventView.swift:114-189`），数据里已经有 type 和 id（`shishanyouni/App/HomeView/Models/NextEventModels.swift:12-54`）。点课程 → 课表/当天；点考试 → 学业的该场考试；点校历/日程 → 对应页；并给顶部加「查看全部」。成本低、对首页信息架构价值大。
2. **「全部功能」加搜索 + 最近使用**：现在只有分类网格（`shishanyouni/App/HomeView/Views/AllFunctionView.swift:21-49`）；可在 `HomeLayer` 里按使用次数/最近时间排序（`HomeLayer` 已存 key 顺序），加一个搜索框，也可以给常用功能排序提供「按最近使用」按钮。与 AC-4 的入口按钮一起做。
3. **「凭据健康」小卡片**：账号页/隐私与授权页展示「学校密码：可用/需重新输入」「V3 凭据：有效/已失效」以及上次成功时间；配一个「重新输入密码」按钮。`AccountBindingStatusCards`（`User/Account/Components/AccountBindingStatusCards.swift:12-13`）已有两行卡片，直接扩成带说明和 action 的版本即可。
4. **订阅到期日与试用资格提示**：`IAPStore.activeExpirationDate` 已经取到但未展示（`shishanyouni/User/IAP/Service/IAPStore.swift:29,196`）。在订阅页/「我的」的通行证卡片显示「有效期至 YYYY-MM-DD」、自动续费/取消方式，并补「管理订阅」。对粘性/透明度都有帮助。
5. **入学天数 → 学制进度**：`DaysRing` 现在只是 `days/365` 的圆环（`shishanyouni/App/HomeView/Components/HomeComponents.swift:155-163`），可改为「第 N 天 / 共 duration 年」进度，点开去学制设置/校历（已有 `studyDuration` 与 `StudyPeriod`），让首页的「入学天数」真正有用。
6. **游客首页登录 CTA / 登录后回跳**：游客态首页只有一段说明（`shishanyouni/App/HomeView/Views/HomeView.swift:471-491`），可在末尾加「登录/绑定校园账号」按钮，成功回来时保留原入口位置；配合 AC-23。 

## 做得好的地方

- 架构基线与文档扎实：`docs/code-organization.md` 明确了 App/User/Setting 的边界、`PreferenceKey` 集中管理、`StudyPeriod` 作为课表/学业/Widget 共用学期规则、`Calendar.school` 约定。
- 账号侧有不少对的细节：V3 会话的按账号单飞续期、短信冷却（`shishanyouni/User/Account/ShishanyouniBackend/Service/ShishanyouniV3Session.swift:118-136`）、`code=22/23` 分流、`signOut` 先本地失效并返回 Task 不阻塞（`:138-152`）；`ShishanyouniV3API` 明确 POST 不重试（`:1-6,89-91`）；`CASLoginFailure` 只取显式错误并过滤敏感串（`shishanyouni/User/Account/SchoolDirect/Service/CASLoginFailure.swift:53-58`）；Keychain 用 `WhenUnlockedThisDeviceOnly`。
- 隐私/授权按「功能 × 账号」记录（`shishanyouni/User/Authorization/Service/AuthorizationStore.swift:7-53`）、授权 Sheet 有来源说明与 AppUsageDisclaimer 复用，付费墙先于授权 Sheet 的顺序也有注释保证（`shishanyouni/App/HomeView/Components/HomeComponents.swift:34-52`）。
- 首页配置 `HomeLayer` 拆得干净且有 `HomeFeatureOrderTests` 等单测覆盖；`HomeStackGeometry` 几何独立可测；`BackgroundImageStore` 是唯一存储入口，背景配色提取放后台；`IAPStore`/`SubscriptionView` 已经用 `Product.displayPrice` 显示现价、StoreKit 2 `currentEntitlements` 判权益、购买完成 finish 事务。

## 快速小优化（5–10 条）

1. `SubscriptionView` 对比表的 ✓/✗ Image 加 `.accessibilityLabel("可用"/"不可用")`（`:417-424`）。
2. 游客态 `AccountCard` 无学号时隐藏「年级未识别」（`shishanyouni/User/Account/Components/AccountCard.swift:21-25`）。
3. 删掉 release 里的 `print` 并统一 `os.Logger`；`shishanyouni/User/Account/SchoolDirect/API/SchoolAcademicAPI.swift:356` 不要把 HTML 片段打进日志。
4. 删除 `shishanyouni/User/Account/SchoolDirect/Service/CASCookieCache.swift`、`shishanyouni/App/HomeView/Service/FunMessage.swift`、`HomeLayer.move` 与未接线的 GIS/AI 路由（见 AC-19）。
5. `NextEventView` 的「明天/后天」改 `Calendar.school.date(byAdding:.day)`，去掉 `Date()+86400`。
6. `NextEventViewModel.isLoading` 同步 true/false 无意义，删除（`shishanyouni/App/HomeView/Service/NextEventViewModel.swift:18-21`）。
7. `SubscriptionView` 恢复购买/购买中禁用按钮并显示 `ProgressView`，防止连点。
8. `Account.save` 处理 Keychain 保存失败并提示（`shishanyouni/User/Account/Service/Account.swift:136-143`）。
9. 「清除背景图片」前 pop 一个确认 Alert，并说明会同时重置图片配色（`shishanyouni/Setting/Views/BackgroundSettingView.swift:210-223`）。
10. `DaysRing` 与「下一个安排」卡片补 accessibilityLabel（如「入学第 N 天」「下一条：考试 高数 明天 09:00」）。

## 未能覆盖 / 待确认

- 没跑构建与模拟器/真机：Dynamic Type 裁字、首页 1s 时钟的实际帧率、背景图加载的实际耗时需 Instruments 或真机确认（文中标了置信度）。
- 没连 StoreKit sandbox：两个商品是否真的都有「7 天免费试用」、`displayPrice` 与硬编码 `¥6/¥30` 是否一致、是否有 3 个月兑换码商品（`ShareRewardRedeemView` 提到但 `IAPStore.productIDs` 不含）、试用资格判定规则——均待确认。若是订阅组内多档，另需确认「已订月卡时 6 个月档可买」是否是预期。
- 没连真实 CAS/V3：`bind` 以 302 判成功、学校表单字段（execution/mfaState/fpVisitorId）是否仍有效、`ShishanyouniV3Session` 的 30 秒复用条件在真实服务端的表现；`SchoolAcademicAPI` 的 cookie 过滤与 CAS cookie domain 的配合仅从代码推断。
- `ShishanyouniWidgets/**`、`SharedWidget/**` 由队友覆盖，我只为核对 App 侧写入一致性读了 `CurriculumSharedWidget.backgroundMetadata`；`App/Widgets` 4 个 sync 服务仅略读。
- `Core/**` 与各业务模块只做了交叉引用阅读（`PreferenceKey`、`PreferenceDefaults`、`KeychainHelper`、`ExternalURLs`、`PageBackgroundView`、`ImageCropperView` 等），未系统审计。
- App/Widgets 中 `PersonalScheduleWidgetSync.sync` 用 `Calendar.current`（`:25`）与全 App `Calendar.school` 不一致，这是队友范围（仅顺带记录，未展开）。

（报告结束）