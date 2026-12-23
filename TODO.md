# TODO

## 教师版功能开发（等教工号）

- [ ] 拿到老师授权的教工号（或让老师复制"教学场地预约"的浏览器地址）
- [ ] 用教工号枚举教师门户服务列表，定位"教学场地预约"的真实系统 URL
- [ ] 确认该系统是独立系统还是办事大厅流程，决定接入方式
- [ ] 确认狮山有你后端 `/bind`、`/timetable` 对教工号的支持及 `type` 取值
- [ ] 实测教务教师课表接口 `/kbcx/jskbcxMobile_cxJsKb.html`（方法 `cxJsKb` 已确认存在）

### 已验证结论（2026-09-18）

**CAS → 门户链路可用**
1. CAS 登录：`https://cas-paas.hzau.edu.cn/cas/login?service=<子系统>`
   - 密码需客户端 RSA 加密（PKCS1），格式 `__RSA__<base64>`，公钥见 `shishanyouni/Account/RSA.swift:57`
   - 成功返回 302，Location 的 `ticket` 是 JWT；payload 里的 `idToken` 是 portal-service 令牌
2. 门户服务列表（按登录身份过滤）：
   - `GET https://portal-service.hzau.edu.cn/v2/service/showAll?keyWord=&type=4&recommend=false&showPublic=false`
   - 请求头：`X-Device-Info: PC`、`X-Terminal-Info: PC`、`X-Id-Token: <idToken>`
   - 学生号返回 38 个服务
3. 学生门户里的场地类系统（已用测试账号登录验证）：
   - 场地预约（团委，学生活动资源预约系统）：`http://211.69.132.92/booking`
     - CAS 入口：`http://211.69.132.92/booking/cas/login`
     - 页面：`/booking/booking/rooms`（33 个场馆）、`/booking/booking/main?roomid=<id>&flag=&day=`（周视图）、`/booking/booking/toBeforeBooking?roomid=&timeid=&day=`（申请表）、`/booking/booking/list`（我的预约）
     - 另有 token 接口 `/booking/api/**`（报"令牌不能为空"，签发方式未知，优先尝试找到）
   - 图书馆信息空间预约：`http://218.199.76.10`（CAS service：`/loginall.aspx?page=center`）
4. 学生门户看不到"教学场地预约"，门户服务按身份过滤，必须用教工号才能确认教师服务列表

### 探测脚本

临时目录（重启可能被清理）：`/var/folders/g7/74kg65c92n1_1dp863djxqpr0000gn/T/opencode/`

- `cas_portal_probe.py`：CAS 登录 → 取 idToken → 拉门户服务列表
- `cas_booking_probe.py`：CAS 登录 → 场地预约系统，验证会话
- `booking_explore.py`：登录后抓取系统页面/JS

脚本从 `DevConfig.json` 读取账号，不含硬编码凭据；使用时注意不要把教工号、密码写进仓库。

### 教师版相关接口线索

- 狮山有你后端：`/bind` 有 `type` 字段但 App 固定传 0（`Account/LoginChecker.swift:94`），教师类型取值待后端确认
- 教务教师课表：`http://byjxyt.hzau.edu.cn/kbcx/jskbcxMobile_cxJsKb.html`（`cxJsKb` 方法已通过假方法名对照验证存在）
- 学生专用接口不能复用：`/score`、`/southlake`、`/exam`、`/rub`、`xsxk/*`
- `UserData.daysSinceEnrollment` 按学号前 4 位算入学年份，教工号会解析错，接教师版时需要分支
