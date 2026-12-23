# app-account 验收记录（task-12）

> 后续产品决定（2026-12-23）：智学助手入口按产品要求再次隐藏（HomeView allFeatures 注释 + AllFunctionView 分类移除）；此前「恢复入口」改为「保持隐藏」，授权 scope / 使用声明 / AI 侧修复保留。

- 负责人：app-account-fix
- 基线：`00f70b7`（共享工作区，多队友并行修改；本记录只覆盖本 ownership 的改动）
- 范围：`docs/audit/app-account.md` 的 AC-1..AC-13（AC-14 归 auth-core）、CQ-2；并按 lead 要求承担 health AC-4 的首页「智学助手」入口恢复、LF-2 的 `Account.clear()` 电费 key、CQ-9 的 Account 侧适配、CS-4 的回前台重排调用。
- 构建命令：`xcodebuild build -project shishanyouni.xcodeproj -scheme shishanyouni -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/dd-app-account-fix CODE_SIGNING_ALLOWED=NO`
  - 结果：**BUILD SUCCEEDED**（2026-12-23，见文末「构建与测试」）。
- 新增/修改的单元测试：`shishanyouniTests/AppAccountIAPEntitlementTests.swift`、`AppAccountWhatsNewTests.swift`、`AppAccountCredentialHealthTests.swift`、`AppAccountCropGeometryTests.swift`。

## 验收总表

| ID | 状态 | 改动文件 | 验证方式 |
|---|---|---|---|
| AC-1 (P0) | 已修 | `User/Account/Service/TestAccount.swift`（删除）、`User/Account/Views/LoginView.swift` | 代码点：删除 TestAccount 文件与 LoginView 的 CAS 快捷分支 / `completeTestAccountBinding()`；全仓 grep `TestAccount` 为 0；CAS 绑定只能走 `casBinder.bind` 网络流程。**运维待办：该学号/密码已进入 git 历史，需轮换**。构建通过。 |
| AC-2 | 已修 | `User/IAP/Service/IAPStore.swift`、`User/IAP/Views/SubscriptionView.swift` | 代码点：`productSection` 顶部常驻 `statusBanner`（绑 `store.statusMessage` + `statusTone` info/success/error），并在 `onChange` 发 UIAccessibility announcement；购买中按钮内 `ProgressView`、`isPurchasing` 禁用；恢复购买 `isRestoring` spinner + 禁用；「重新加载」加载中禁用；失败后按钮自动恢复可重试。 |
| AC-3 | 已修 | `User/IAP/Service/IAPStore.swift`、`User/IAP/Views/SubscriptionView.swift` | 代码点：新增 `copy(for: Product)` / `offerSummary` / `periodText` / `billingPeriodText` / `eligibleTrialPeriodText`；`isEligibleForIntroOffer` 取 `Product.SubscriptionInfo.isEligibleForIntroOffer`，且仅当 introductoryOffer.paymentMode == .freeTrial 才展示「免费试用 N 天」，无资格显示「立即订阅」；续费价一律 `product.displayPrice`；新增「管理订阅」入口（`AppStore.showManageSubscriptions(in:)`）；删除全部写死「7 天 / ¥6 / ¥30」。**待 StoreKit sandbox 确认真实商品配置**。 |
| AC-4 | 已修 | `App/HomeView/Views/HomeView.swift`、`HomeStackContainer.swift`、`HomeStackController.swift`、`AllFunctionView.swift` | 代码点：常用功能标题右侧新增可点「全部功能」按钮（accessibilityIdentifier `homeAllFunctionsButton`）；空态文字改为 Button；叠层 ScrollView 加 accessibilityAction「展开全部功能 / 收起全部功能」；目录页新增「收起」按钮；`HomeStackContainer` 以 `@Binding isCatalogOpen` 程序化驱动 `HomeStackController.setCatalogOpen(_:)`，仍由 `updateAccessibility()` 同步 `accessibilityElementsHidden` 并回写绑定。 |
| AC-5 | 已修 | `User/Account/Service/Account.swift`、`User/Account/Views/LoginView.swift` | 代码点：新增 `Account.setRemembersPassword(_:) -> Bool`：写 `remember_account_password`，关闭时立即 `KeychainHelper.delete(for:)`，开启且内存有密码时立即写回；LoginView Toggle 改绑 `rememberPasswordBinding`，`.onAppear` 回读；新增说明文案「关闭后会立即删除已保存的密码，重启后需要重新输入」。 |
| AC-6 | 已修（账户侧 + 4 处 owner 适配均已落地） | `User/Account/Service/Account.swift`、`Views/AccountView.swift`、`Components/AccountCard.swift`、`Components/AccountBindingStatusCards.swift` | 代码点：Account 新增 `hasSchoolPassword` / `hasV3Credential` / `requiresPasswordReentry` / `credentialHealth`（.unbound/.ready/.passwordReentryRequired）/ `passwordReentryGuidance`；AccountView 不再单一按 `isCASBound` 显示「已绑定」，改为「已绑定 / 需重新输入密码 / 未绑定」并给出重新输入引导；AccountCard、AccountBindingStatusCards 同样显示「已绑定 · 需重新输入密码」；`load()` 用 `KeychainHelper.read` 区分 notFound 与读取失败（`credentialLoadError` 在卡片显示）。单测 `AppAccountCredentialHealthTests`。**owner 已适配落地（未直接改别人文件，由各 owner 改）**：health-fix 在 `Health/Views/NanhuRunView.swift`、`PhysicalTestView.swift` 改为 `if user.account.requiresPasswordReentry → Account.passwordReentryGuidance`；life-fix 在 `Life/Electricity/Service/ElectricityViewModel.swift` + `ElectricityView.swift` 接入 `requiresPasswordReentry` 与 guidance；edu-other-fix 给 `AcademicLogin.login` 加 `requiresPasswordReentry` 参数（`OneTimeImport.swift` 调用点已传入），并同步 ITC / TeachingEvaluation / Course 等入口。全包 build 已通过。 |
| AC-7 | 已修 | `User/Account/Service/Account.swift`、`ProfileAvatarStore.swift`、`Views/LoginView.swift` | 代码点：`Account.clear()` 调 `clearProfileAvatar()`（`avatarImage = nil` + 删除 `profile-avatar.jpg`）；登录成功且旧学号非空、切换学号时 `clearProfileAvatar()`；新增 `ProfileAvatarStore.delete()`。首次绑定（游客→账号）不清游客头像。 |
| AC-8 | 已修 | `App/HomeView/Views/HomeView.swift` | 代码点：删除 `@State currentTime` / `Timer.publish` / 每秒 new 的 `timeString` DateFormatter；新增 private `HomeClockCard`，用 `TimelineView(.periodic(from: .now, by: 1))` 只刷新子视图，`static let timeFormatter` 只创建一次；HomeView body 不再每秒重算，`updateUIViewController` 也就不会每秒重设 rootView。 |
| AC-9 | 已修 | `App/HomeView/Views/HomeView.swift`、`Components/HomeComponents.swift`、`HomeFeatureGridView.swift`、`Views/AllFunctionView.swift`、`Setting/Views/WidgetSettingView.swift` | 代码点：首页/目录标题与正文改语义字体（.title2/.title3/.title/.subheadline/.caption）；`@ScaledMetric` 用于卡片 minHeight（72）、`MenuGridItem` 文字 minHeight（34）、`DaysRing` 环径（48）、入学卡宽（88）；去掉文字固定 `frame(height:)` 改 `minHeight` + `minimumScaleFactor` + `fixedSize`；无障碍字号下网格改 2 列、单元格按字号加高（`HomeFeatureGridView.height(for:dynamicTypeSize:)`，`updateUIView` 字号变化重建 compositional layout）；`DaysRing` 增加「入学第 N 天」accessibilityLabel；`WidgetSettingView` 两处固定字号改语义字体。 |
| AC-10 | 已修 | `User/IAP/Service/IAPStore.swift`、`User/IAP/Views/SubscriptionView.swift` | 代码点：新增 `filterActiveEntitlements`（只认 productIDs 白名单 + `expirationDate > now`）与 `isEntitlementActive`；`hasActiveSubscription` 读 `activeExpirationDate > Date()`，`isPurchased` 也要求有效；`refreshEntitlements` 只取过滤后权益（取到期最晚一条为 current），`purchasedProductIDs = Set(active)`；`scheduleExpirationRefresh(after:)` 在到期时刻 `Task.sleep` 后自动 `refreshEntitlements()`（前台到期即失效），scenePhase active 仍会刷新；订阅页显示「有效期至 …」。单测 `AppAccountIAPEntitlementTests`。 |
| AC-11 | 已修 | `App/shishanyouniApp.swift`、`App/MainTabView.swift`、`User/IAP/Service/IAPStore.swift` | 代码点：App 改 `IAPStore(autoload: false)`；`bootstrap()` 延后到 `MainTabView.onAppear`（只有 accepted disclaimer 后才构建 MainTabView）；`bootstrap()` 加 `didBootstrap` 幂等，`updatesTask` 移到 bootstrap 首次创建；删掉 `IAPStore.shared` 唯一调用，MainTabView 用 environmentObject；声明前 `hasActiveSubscription` 为初始 false；SubscriptionView 的 `.task` 仍可调用幂等 bootstrap。 |
| AC-12 | 已修 | `App/WhatsNewView.swift`、`App/MainTabView.swift`、`User/Account/Views/ProfileView.swift` | 代码点：新增 `WhatsNewRelease` / `WhatsNewItem` / `WhatsNewCatalog` 版本内容表（1.8.1 按 CHANGELOG 1.8.1 重写 + 保留 1.8）；`showWhatsNewIfNeeded` 只用 `AppVersion.version` 精确匹配 `release.id`，无该版内容返回 nil 不弹（不再用含 build 的 `AppVersion.updateID`）；旧存储值 `1.8-1` 不会命中 → 升级弹一次 1.8.1；`ProfileView` 的「查看新功能」用 `releaseForDisplay(version:)` 回退 latest；sheet 改 `sheet(item:)`，弹出时即记录 version。单测 `AppAccountWhatsNewTests`。 |
| AC-13 | 已修 | `Setting/Service/BackgroundImageStore.swift`、`App/HomeView/Views/HomeView.swift`、`User/Account/Views/ProfileView.swift` | 代码点：新增 `loadImageAsync(named:maxPixelSize:)`（`Task.detached` + ImageIO `CGImageSourceCreateThumbnailAtIndex` 下采样 + `NSCache`，key=filename+像素上限）与 `screenPixelSize`；HomeView / ProfileView 的 onAppear 与 onChange 改异步加载；`homeBackgroundEnabled` / `profileBackgroundEnabled == false` 时直接置 nil 不读文件；新增开关 onChange、onDisappear 取消 Task；`saveImage` / `removeImage` 清缓存。 |
| CQ-2 | 已修 | `Core/UIComponents/ImageCropperView.swift` | 代码点：新增 internal `ImageCropGeometry`（`cropRect(for:)` 按 `min(可用宽, 可用高×比例)` 居中，`edgeMargin=20`；含 fillScale/minScale/maxOffset/clampedOffset/resistedOffset/cropRectInImagePixels）；GeometryReader 用 cropRect；`.onChange(of: geo.size)` 同步 `screenSize` 并重新夹紧 scale/offset；裁图用 `cropRectInImagePixels` 换算像素矩形。单测 `AppAccountCropGeometryTests`（iPhone 竖屏 353×764.8、iPad 竖屏 532.6×1154 不越界、横屏仍居中、minScale 覆盖、offset 夹紧、像素矩形）。 |
| health AC-4 智学助手入口 | 已修（入口/授权/告知） | `App/HomeView/Views/HomeView.swift`、`User/Authorization/Models/AuthorizationModels.swift`、`App/HomeView/Components/HomeComponents.swift`、`Views/AllFunctionView.swift`、`App/AppUsageDisclaimer.swift` | 代码点：恢复 `allFeatures` 中 `.aiAssistant` 项（走 `openFeature(.aiAssistant)` → 授权）；`FeatureAuthorizationScope` 增 `.aiAssistant`（displayName「智学助手」/systemImage `sparkles`/tint `.purple`/sourceDescription 说明成绩课表发送 DeepSeek、不发学号，4 处 switch 全补）；`HomeFeatureDestination.authorizationScope` 返回 `.aiAssistant`；全部功能「学习教务」分类加入该入口；`AppUsageDisclaimer.text` 增加「使用智学助手时，会把相关成绩、课表内容发送给 DeepSeek；不会发送学号」，`revision` 1→2（已同意用户会重新确认一次，属隐私告知所需的产品取舍）。AI 侧首次发送前同意 sheet 由 health-fix 负责（不改 AI 目录）。 |
| LF-2（app 侧） | 已修 | `User/Account/Service/Account.swift` | 代码点：`Account.clear()` 的 remove 列表加入 `PreferenceKey.electricityRoomID`、`PreferenceKey.electricityRoomName`，并在 key 循环后调用 `ElectricityRoomBindingStore.clearAll()`（life-fix 新增的按学号 scoped 绑定清理）；退出登录清掉所有学号 scoped 绑定 + 旧全局 key，换号隔离已达成。 |
| CQ-9（app 侧） | 已修 | `User/Account/Service/Account.swift`、`Views/LoginView.swift` | 代码点：`load()` 用 `try KeychainHelper.shared.read(for:)`，`KeychainError.notFound` 正常走「需重新输入密码」，其它错误记 `credentialLoadError` 并在账号卡片可见；写密码改 `try KeychainHelper.shared.savePassword(_:for:)`，失败 `credentialSaveError` 并返回 false；LoginView 绑定成功但保存失败时弹「绑定成功，但密码未保存」；切换记住密码写失败也 alert。KeychainHelper 本体由 core-quality-fix 完成。 |
| CS-4（协调） | 已修 | `App/shishanyouniApp.swift` | 代码点：`scenePhase == .active` 分支新增 `user.curriculum.refreshCurrentTimetableDependents()`，回前台补排上课提醒（方法由 lead 的 Curriculum 改动提供）。 |

## 构建与测试

```
xcodebuild build -project shishanyouni.xcodeproj -scheme shishanyouni \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/dd-app-account-fix CODE_SIGNING_ALLOWED=NO
```

- 结果：**BUILD SUCCEEDED**；`xcodebuild build-for-testing` **TEST BUILD SUCCEEDED**（同一 derivedData `/tmp/dd-app-account-fix`，最终一次在 2026-12-23 20:04 前后）。
- 单测已在独立 simulator（iPhone 17e, iOS 27.0, UDID B714744C-…）用 `xcodebuild test-without-building -only-testing:…AppAccount*`（同一 derivedData）运行：**20 tests in 4 suites passed, TEST EXECUTE SUCCEEDED**；未使用 lead 的共享 booted 模拟器（未运行全量 suite）。
  - `AppAccountIAPEntitlementTests`：到期边界、白名单过滤、取最晚到期、永久权益、标题无写死价格（6）。
  - `AppAccountWhatsNewTests`：1.8.1 独立文案、无版本不弹、旧 updateID 不命中、latest 回退（4）。
  - `AppAccountCredentialHealthTests`：需重新输入密码 / 可用 / 未绑定 / 引导文案（4）。
  - `AppAccountCropGeometryTests`：iPad/横屏裁剪框、minScale、clamp、像素矩形（6）。
- 回归：在新建的 iOS 26.5 simulator（iPhone 17 Pro，app-account-verify-26）上跑既有渲染类套件 `LiquidGlassHierarchyTests`、`ActionButtonLayoutTests`、`HomeStackGesturePriorityTests` → **24 tests in 3 suites passed, TEST EXECUTE SUCCEEDED**。过程中在 iOS 27.0 的 clone 上这几套 `ImageRenderer` 套件统一 crash（SIGABRT / SwiftUI AttributeGraph precondition），换 iOS 26.5 后完整通过 → 属模拟器环境问题、非改动回归；非渲染套件 `HomeFeatureOrderTests` / `HomeStackGeometryTests` / `FeatureAuthorizationStoreTests` 在 27.0 上也通过。
- 未运行（按 lead 安排）：共享 booted 模拟器上的全量 xcodebuild test / StoreKit sandbox / 真机 VoiceOver / Instruments；这些项目仅做了代码点与纯函数单测验证。

## 产品取舍与风险

1. **智学助手入口**：按 lead 指令恢复（不是删除死代码）；同时补齐 `FeatureAuthorizationScope.aiAssistant` 与使用声明中 DeepSeek 数据告知；`AppUsageDisclaimer.revision` 从 1 升到 2，已同意用户下次启动会重新看到使用声明（为新增的数据告知所需）。AI 侧首次发送前同意 sheet 由 health-fix 负责。
2. **AC-3 试用资格**：未拿到 StoreKit sandbox 返回前，`introOfferEligibility` 默认按「无资格」处理（绝不误显「免费试用」）；若 App Store Connect 商品确无免费试用/用户不满足资格，页面显示「立即订阅」与 `displayPrice`。真实商品配置需在 sandbox 确认。
3. **AC-6 跨模块**：账户层与账号页/卡片已完成；4 个调用点由 health-fix / life-fix / edu-other-fix 适配落地（另有 ITC / TeachingEvaluation / Course 等入口顺手接入，见总表）。`isCASBound` 仍作为「曾绑定」的持久化记录，但 UI 改读 `credentialHealth`，不再直接以它决定「已绑定」。
4. **AC-7 头像**：采用「退出/换号时删除单文件」方案（未做按学号分文件迁移）；首次游客→账号绑定保留游客头像。
5. **AC-12**：`AppVersion.updateID`（Core，非本 ownership）保留但不再被使用；WhatsNew 版本改为 `AppVersion.version` 精确匹配，历史值 `1.8-1` 不命中 → 1.8.1 会正常弹一次新内容；后续补丁版若没有对应内容则不再弹。
6. **AC-9**：以语义字体 + ScaledMetric + 无障碍字号两列/加高为主；未做全 App 设置页字体排查（Setting 多数页面本来已用语义字体，固定字号的 Widget 预览与课表比例预览保留原样，属刻意缩放预览）。未有截图/Dynamic Type 实机回归。
7. **AC-8/13**：时钟与背景加载的代码路径优化已做；帧率/耗时未用 Instruments 实测。`BackgroundImageStore.loadImage(named:)` 旧同步 API 仍留给其他模块既有调用（非本 ownership/本报告 AC-13 的两个页面）。
8. 共享工作区构建曾因 choose-course 的 `ChooseCourseModel` / `CourseCatalogService` 等并行编辑暂时失败（非本范围文件），最终成功结果见「构建与测试」。