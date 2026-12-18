# 代码目录与职责

## 总体规则

[App](../shishanyouni/App/) 负责应用入口和跨功能页面。查考试和成绩看 [Education/Academic](../shishanyouni/Education/Academic/)，改个人课表看 [Curriculum](../shishanyouni/Curriculum/)，改日程与校历看 [Schedule](../shishanyouni/Schedule/)。固定地址、公钥与通用工具在 [Core](../shishanyouni/Core/)。

```text
shishanyouni/
├── App/                         应用入口、主 Tab、使用声明和版本介绍
│   ├── HomeView/                首页、全部功能和最近事项
│   ├── Widgets/                 主 App 向小组件同步数据
│   └── Debug/                   调试页面
├── User/                        用户
│   ├── Account/                 个人资料、账号认证和验证码弹窗
│   ├── Authorization/           功能授权
│   └── IAP/                     校园通行证与 StoreKit 配置
├── Education/                   学习教务
│   ├── Academic/                学业
│   │   ├── Models/              学期定义和查询缓存格式
│   │   ├── Service/             学业查询缓存工具
│   │   ├── Exam/                考试安排
│   │   └── Grade/               成绩、组成、分析与导出
│   ├── TeachingEvaluation/      教学评价
│   ├── Course/                  全校课程查询
│   ├── ChooseCourse/            选课与退课
│   └── ITC/                     教学作业
├── Health/                      运动健康
│   ├── API/                     健康云请求和响应解析
│   ├── Models/                  环湖跑、体测成绩和计算器模型
│   ├── Service/                 体测项目评分标准
│   ├── Components/              运动健康页面组件
│   └── Views/                   环湖跑、体测和体测计算器
├── Life/                        校园生活
│   ├── Library/                 图书馆座位，CatalogSearch/ 负责馆藏检索
│   ├── Classroom/               空教室查询与关注
│   ├── Leave/                   请假
│   ├── Electricity/             宿舍电费
│   ├── Bus/                     校车
│   ├── VehicleReserve/          入校车辆预约
│   ├── CampusMap/               校园地图
│   ├── WheresElectronic/        充电桩在哪儿
│   ├── Club/                    社团
│   ├── Guide/                   校园攻略
│   └── Components/              校园生活共用网页容器
├── Schedule/                    日程与校历
│   ├── Personal/                个人日程、待办和备忘
│   ├── SchoolCalendar/          学校校历
│   └── Shared/                  日程入口、共用月历、月份切换和滑动手势
├── Curriculum/                  个人课表
│   ├── CurriculumView/          课表页面
│   ├── CurriculumSetting/       课表设置
│   ├── importCurriculum/        课表导入
│   ├── Models/                  课程与接口模型
│   └── Service/                 存储、周次解析和课程提醒
├── Setting/                     偏好与外观设置
├── AI/                          智学助手
├── Core/                        跨业务通用能力
│   ├── Configuration/           固定地址、RSA 公钥、服务名称和偏好键名
│   ├── Networking/              URLSession 传输、超时与重试
│   ├── Storage/                 系统钥匙串读写
│   └── UIComponents/            全局按钮、选择器、卡片和主题样式
├── Assets.xcassets/             图片、图标和颜色
└── ThirdPartyNotices/           第三方许可与署名
```

独立的小组件 target 位于仓库根目录的 `ShishanyouniWidgets/`，跨 target 共享类型在 `SharedWidget/`。

功能目录按实际需要增加子目录，不创建空的模板文件，也不要求一个类型对应一个文件。
多个相关的小组件可以放在同一个明确命名的组件文件中。页面较多时放入 `Views`；只有一个简单页面的功能可以保留在功能根目录。

## 功能内部如何放文件

| 目录 | 放什么 | 不放什么 |
| --- | --- | --- |
| `Views` | 页面布局、界面状态、用户操作与页面协调 | 直接构造 HTTP 请求、服务器字段解析 |
| `API` | 组装请求头、表单和动态参数，发送请求，解码响应并处理接口错误 | 固定 URL、公钥、页面布局和持久化偏好设置 |
| `Service` | 业务规则、导入转换、统计、存储、导出、ViewModel | 可复用卡片和按钮的布局 |
| `Models` | 本功能业务结构、接口 DTO、枚举和页面状态数据 | 网络请求、存储执行逻辑 |
| `Components` | 仅本功能使用的卡片、行、查询栏、输入组件 | 全应用共用的基础按钮 |

不为了分层增加空壳 Service：简单页面可以调用本功能 API；存在转换、组合或持久化规则时，再由 Service 协调。
同一 App target 内直接引用 Swift 类型，不按目录增加模块 `import`。

界面优先使用系统已有的 `Button`、`Picker`、`Toggle`、`DisclosureGroup`、`Form`、`Sheet` 和工具栏。
共用组件只封装重复规格，不重写系统已有的按压动画、选择菜单、弹窗遮罩或控件状态机。
课表网格、日历事件标记、图表等业务内容仍可自定义，不能为了“原生化”删掉所需信息。

选课模块的 `CourseCatalogService`、`CourseMutationService` 和 `CourseSelectionPageService` 负责目录组合、写入前核验与结果确认；`CourseSelectionAPI` 选择配置中的地址并定义请求方法和重试规则，`CourseSelectionHTTP` 负责传输。选课、退课和志愿同步一律不自动重发。

## 固定配置与业务 API

固定值在 [Core/Configuration](../shishanyouni/Core/Configuration/) 按用途维护。修改接口地址时先看这里。

| 文件 | 职责 |
| --- | --- |
| [SchoolDirectAPI.swift](../shishanyouni/Core/Configuration/SchoolDirectAPI.swift) | 学校直连地址、CAS 登录入口、校内网页和体测标准链接 `physicalTestStandard` |
| [ShishanyouniAPI.swift](../shishanyouni/Core/Configuration/ShishanyouniAPI.swift) | 狮山有你后端域名、V3 接口和公开接口的固定地址 |
| [ExternalURLs.swift](../shishanyouni/Core/Configuration/ExternalURLs.swift) | 外部服务、官网、协议和第三方 App 跳转地址 |
| [PublicKeys.swift](../shishanyouni/Core/Configuration/PublicKeys.swift) | 学校和狮山有你各自的 RSA 公钥。加密逻辑留在账号模块 |
| [SchoolServiceName.swift](../shishanyouni/Core/Configuration/SchoolServiceName.swift) | 统一管理数据源选项、授权说明和错误提示使用的服务显示名，例如“健康云”。名称可以独立于接口参数和存储标识调整 |
| [PreferenceKey.swift](../shishanyouni/Core/Configuration/PreferenceKey.swift) | 集中定义偏好键名。例如设置页和日程页通过 `@AppStorage(PreferenceKey.showPersonalSchedule)` 读写同一个开关，实际值保存在 UserDefaults 中 |

以 [考试查询](../shishanyouni/Education/Academic/Exam/API/ExamAPI.swift) 为例，两个数据源的固定地址分别是 `SchoolDirectAPI.examURL` 和 `ShishanyouniAPI.examURL`。后端请求向会话传入 `.exam`，由 `ShishanyouniV3API` 选取地址并校验允许的字段。学年、学期、请求体和两种响应的解码由考试模块负责。后端认证、续期和通用响应处理由账号模块复用。服务器动态返回的验证地址、会话和用户输入不写入配置。

[NetworkService](../shishanyouni/Core/Networking/NetworkService.swift) 处理通用传输、超时和重试。[KeychainHelper](../shishanyouni/Core/Storage/KeychainHelper.swift) 封装钥匙串读写。验证码弹窗归 `User/Account/Components`。跨功能基础控件和主题归 `Core/UIComponents`。

[学业模型](../shishanyouni/Education/Academic/Models/)定义学期和考试、成绩的缓存格式，[学业服务](../shishanyouni/Education/Academic/Service/)保留查询缓存工具。导入课表时只复用学期推算规则。考试、成绩和课表各自维护数据，查询考试或成绩无需先导入课表。

## 账号与设置

- `User/Account/Service/UserInfo.swift` 是现有账号状态与本地凭据的共用入口；保留 `userInfo` 类型、UserDefaults 键和 Keychain 账户名。
- 学校直连与狮山有你后端的认证请求、响应模型和会话辅助代码分别放在对应子目录，不互相代替登录。
- 设置页面、偏好设置和背景图片管理属于 `Setting`。课程、成绩、日程等业务数据的唯一存储入口仍由对应功能的 Service 维护，不复制第二套缓存。
- 新增凭据继续使用 Keychain；不把真实账号、Cookie、Token 或密码写进测试、文档和日志。

## 课表导入

`Curriculum/importCurriculum/API` 只维护请求；`Service` 负责把响应转换为本地课程、匹配考核方式。

- `AcademicCurriculumAPI` + `AcademicCurriculumImporter`：学校直连，不访问狮山有你服务器。
- `ShishanyouniCurriculumAPI` + `ShishanyouniCurriculumImporter`：狮山有你后端导入。
- App 使用 `1` 表示上学期，`2` 表示下学期。`0` 仅表示查询范围。狮山有你请求直接使用 `1/2`，学校直连在组包时调用 `SchoolDirectAPI.academicTermCode(from:)` 转成 `3/12`。从学校响应或旧缓存读取学期时，`localTerm(from:)` 可识别两套编码。选课系统下发的轮次参数仍按原值提交。
- 新导入的课表沿用现有 `Course.term` 字符串格式，例如 `2025-2`。生成课程 ID 时保持旧算法，避免已有课程提醒失去关联。课程替换规则和默认开学日期保持不变。

后端个人业务已接入 V3：成绩、考试、课表和环湖跑共用门户凭据及按需续期；公开查询仍使用原路径。
课表 V3 的 `others` 转成没有固定节次的“其他课程”；两种来源仅共享纯文本周次解析，不共享登录或网络请求。
协议边界、凭据生命周期和离线验证方式见 [ios-v3-integration.md](ios-v3-integration.md)。

## 全局按钮

`Core/UIComponents/Button.swift` 维护跨功能的主要操作：

- `AcceptButton`、`CancelButton`：默认占满父容器宽度，使用系统 `.large` 控件规格。
- `SearchButton`：始终只显示圆形搜索图标，标题仅用于 VoiceOver；与数据源、学期选择器共用 42pt 高度。
- `NextButton`：明确使用系统 `.buttonBorderShape(.circle)`，加减、翻页和周数栏收起按钮复用；不能用默认胶囊冒充圆形。
- 横排按钮各自填满分配到的空间，不改为上下两行。
- 共用样式通过 `Button(configuration)` 原样转发到 Apple 的 `.glass` / `.glassProminent`，不再组合 `.plain`、自画底板或 `.glass(.identity)`。
- 玻璃背景、点击范围和按压动画都由官方按钮样式负责；没有自定义 Button padding、玻璃描边或按压手势。
- 固定图标和 42pt 查询控件的 label 可伸缩，外层确定尺寸；`.buttonSizing(.flexible)` 让系统按钮使用提供的宽度，圆形控件使用 `.mini` 避免默认大号内容间距。
- 原生按钮不应用 App 的组件不透明度，也不叠加底色；按钮玻璃浓度完全交给系统。组件滑块仍调卡片和底栏背景，不影响文字/图标。
- 保留系统蓝与全局玻璃开关；关闭玻璃或旧系统时使用官方 `.bordered` / `.borderedProminent`，仍由系统绘制按钮。
- 系统工具栏、菜单项、Alert、列表导航行采用其原生样式，不额外套玻璃按钮。
- 原生玻璃按钮同样建立材质边界，避免 label 内的普通装饰再次绘制玻璃；关闭开关时不新增边界。

不要在业务页面重复拼接同一种确认、取消或搜索按钮的底色、圆角和固定宽度。
数据源使用系统 Menu + Picker，并明确 `.menuStyle(.button)`，直接给 Menu 应用官方 `.glass` / `.bordered` 样式，不经过 `Button(configuration)` 的 PrimitiveButtonStyle 转发封装；触发文字保持单行并自动缩小。日程和校历共用 [Schedule/Shared](../shishanyouni/Schedule/Shared/) 中的月份导航控件和滑动手势。
数据源触发器使用深色的常规玻璃染色，与外层浅色底栏区分；成绩、考试底栏默认是 Capsule，空教室多行底栏显式保留圆角矩形。
首页两套入口共用 `MenuGridItem`，结构为上方 60×60 图标 Button、下方独立 Text，玻璃不包住标题。
首页入口保留同色染色，玻璃底的 tint 使用图标色的 18% alpha；图标使用原色，两者浓淡分开。
常用功能与全部功能共用 `HomeFeatureGridView`，使用系统 `UICollectionView` 拖放代理及三列组合布局；全部功能保留分类，在分类内排序。
两套顺序由 `HomeLayer` 分开持久化；拖放期间不因时钟刷新而替换集合视图的数据。`scripts/test-home-order-offline.sh` 可在不启动模拟器的情况下验证排序存储，但不替代真机触摸测试。
长按图标直接进入真实编辑态并显示圆形加减号；拖放期间只刷新编辑标记，不重载或替换排序中的数组。

## Liquid Glass 与系统设置

原生 Liquid Glass 自动适配系统外观和辅助功能偏好，不需要把系统滑杆值复制到 App 设置中。
代码中的 `.regular` / `.clear` 是材质变体，不是系统用户偏好的枚举值。
材质本身的透明效果跟随系统 Liquid Glass 和辅助功能设置。App 的组件不透明度是卡片和底栏的独立背景合成参数，不替代系统材质设置；原生按钮明确不受此滑块影响。
App 保留玻璃开关；卡片/底栏使用 `.glassEffect(.regular)`，不开启时使用普通颜色回退；按钮直接使用官方按钮样式，不再拼装玻璃背景。
`AppearanceOpacity.swift` 分别提供 `appTextOpacity()` 和 `componentBackgroundOpacity()`：前者只用于文字或 Label 的 title；后者只用于背景层。文字、图标、底板和背景图片不能再通过整张卡片的 `.opacity` 混在一起调节。
文字沿用旧 key `scheduleContentOpacity`；组件使用新 key `componentOpacity`，默认 100%，避免把旧版普通背景的 35% 错当作玻璃初始透明度。图片仍使用自己的设置。系统工具栏和 Sheet 保持原生，不额外包一层背景。
设置页说明：“单独的液态玻璃不透明度调节，请前往系统设置中的 Liquid Glass 调整。”转场自身的淡入淡出仍然保留。
依据：[Apple 的 Liquid Glass 适配说明](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)、[WWDC26 系统设置自动适配说明](https://developer.apple.com/videos/play/wwdc2026/102/)。

## 资源、旧稿与验证

- `Info.plist`、entitlements、Assets、资源文件及独立 Widget target 保持原位置；不把源文件整理混同为资源迁移。
- 旧 `Backup` 中仍在使用的教学平台认证实现已迁至 `User/Account/SchoolDirect/API/SchoolAcademicAPI.swift`。
- 真正的历史稿保留在仓库根目录 `Archive/LegacyCode`，不参与 App 编译；不是另一套正式实现。
- 新增 Swift 文件不要与同一 target 的其他文件重名，避免本地化字符串生成产物冲突。
- 工程使用文件系统同步分组，功能目录内新增的 Swift 文件会自动纳入 App target。
- 修改后至少检查格式并构建主 App；涉及模型、账号或公共组件时，同时构建对应测试包。测试包编译成功不代表测试已经执行。
