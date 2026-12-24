# IC Sakura · iccp 库存工作台（开发分支）
保留 iccp 原有公开免费行情、授权代理数据源、关注清单、雷达、品牌页等功能。新增独立库存工作台：/watch（跳转到 /ic-workspace/index.html），管理员：/ic-workspace/index.html?view=admin。使用既有 Fastify + PostgreSQL，不另建数据库服务，也不把私有数据混入公开热搜或搜索埋点。

## 数据流程
* 安装 extension/icsakura（Chrome/Edge 开发者模式，加载解压目录），一键进入工作台或 IC 交易网官方精确查询页面；不请求网页访问权限、不读取 Cookie、表单、浏览历史、第三方账号及后台库存。
* 用户在 IC 官网自行注册、登录及查看其免费账号有权访问的内容；IC Sakura 使用独立账号（不能填写 IC 交易网密码）。不假冒第三方官方登录，也不接入未经授权的 API 或自动采集。
* 用户上传自己有权处理的 XLS、XLSX 或 CSV；浏览器本地解析，映射型号、品牌、自有库存量、月搜索量和参考价，预览后确认上传结构化数据。空行情保持空值，录入历史非第三方实时行情。每批上限 10,000 行，重复料号显式拒绝，当前记录更新并保留快照。
* 默认私有；用户在工作台看到完整共享说明并主动开启授权后，运营管理员才能查看用户名及库存分析，不展示未授权用户的明细；同一服务端即时执行撤回。支持删除料号、导出 CSV、注销帐号及级联删除。
* 本站现有公开行情来源继续通过 /part/:mpn 提供，与用户录入的月搜索量及参考价分开。

## 数据库和安全
002_workspace.sql 是增量迁移，只创建 workspace_* 表，不修改现有行情数据。独立 session 表、scrypt 盐化密码哈希、HttpOnly/SameSite=Strict Cookie（HTTPS Secure）、CSRF、Origin、应用限流，参数化 SQL，批量导入事务，角色授权和查阅审计。管理员只允许服务器 CLI 创建，不在公开注册接口提升权限。
Nginx /api/workspace/ 独立 location 禁用代理缓存、禁止陈旧数据回退；Next.js 代理转发 Cookie/Origin/CSRF 并强制 no-store。**现有已部署的 Nginx 配置也必须应用同等规则**，尤其是 TLS 配置及可能存在的 CDN 缓存规则。未经该检查不要开启生产访问。API 前台服务只应由可信反向代理访问。
用户源码库存和价格可能是商业秘密，运营前须完成隐私说明、权限隔离、数据来源许可、保存/备份/删除安排、用户数据请求流程和信息安全审核。日志不写入用户密码和 Cookie。
IC 交易网用户协议第 5.2 条限制未经授权的第三方插件接入及传播（https://member.ic.net.cn/usersite/register/reg_icnetagreement.php ）。本版本不进行自动网页采集、不会绕过会员或访问控制；后续只有取得平台明确许可后才新增相应来源适配器。本站数据上传授权不代替第三方数据来源授权。

## 在测试环境启用
1. 从开发分支创建独立测试环境和 PostgreSQL 数据库，不连接生产库。运行 npm install --no-package-lock。
2. npm -w @iccp/api run test:workspace （本地 PostgreSQL WASM 引擎，不依赖网络数据库）；npm run guard；npm run build。
3. 沿用部署项目的数据库迁移流程：docker compose run --rm api node dist/migrate.js。检查 002_workspace.sql 已应用。
4. 创建独立管理员（密码至少 12 字符，建议密码管理器生成；不复用 IC 网站密码）。先读入临时环境变量，不写进仓库或日志：
   ```bash
   read -rsp '管理员强密码：' WORKSPACE_ADMIN_PASSWORD; echo
   export WORKSPACE_ADMIN_PASSWORD
   WORKSPACE_ADMIN_USERNAME=sakura-admin
   export WORKSPACE_ADMIN_USERNAME
   docker compose run --rm -e WORKSPACE_ADMIN_USERNAME -e WORKSPACE_ADMIN_PASSWORD api node dist/workspace-admin.js
   unset WORKSPACE_ADMIN_PASSWORD
   ```
   同名已有账户不会被提升为管理员；如需管理员密码轮换，应另行实现受控重置。
5. .env 增加 WORKSPACE_ENABLED=true、WORKSPACE_ORIGIN=https://ic.oksakura.com；本地开发改为实际入口，例如 http://localhost:3000。原部署 TLS 配置要合并开发分支的 /api/workspace/ 规则。生产只允许 HTTPS。
6. 使用测试账号检查注册、BOM 导入、跨账号隔离、共享/撤回、管理员查看、删除。确认测试完成后再考虑合并和生产发布。不能直接把开发分支配置覆盖生产 Nginx TLS 证书。
7. 线上发布之前还需管理员 MFA、账户恢复/邮箱或手机验证、审计保留、负载与渗透测试、限流/防滥用及备份恢复检查。本分支未连接生产数据、未自动发布。

## 路由
公开 /api/hot、/api/part/:mpn 等保持不变。私有 /api/workspace/me、inventory、import、history、share、export、delete-part、delete-account；管理员 /api/workspace/admin/summary、inventory、audit。API 只按服务端 session 识别当前用户；客户端不能指定自己的 user_id 来访问他人资料。


## v0.2 插件库存趋势与即时授权同步

本版本以 `extension/icsakura/dashboard.html` 为实际插件工作台，能独立打开（无需站点已部署即可做本地 BOM 分析）。用户主动打开 IC 交易网官方精确搜索；可把自己有权使用的行情文件或值导入插件。默认本地存储最多 5,000 个料号、20,000 条最近观测；分别绘制自有库存、市场库存、月搜索量、参考价趋势，缺失值不当作零，两次以上有值观测才计算变化。所示时间是本地录入时间，并非 IC 交易网的采集时间。插件读取 iccp 自有公开行情时明确区分演示数据、授权来源和 IC 交易网，**不把本站热度指数冒充 IC 月搜索量**。

### 插件同步
- 登录 IC Sakura 自有网站工作台 → 绑定浏览器插件 → 生成 7 天有效的单设备上传令牌。只显示一次，复制到插件。服务器只保存哈希，最多 5 台设备；令牌只能向所属普通用户上传，不能读用户资料或访问管理端；绑定不自动授权运营管理员。可单独撤销设备。
- 插件里保存本地观测、选中待同步料号、勾选上传授权并确认后即时 POST /api/workspace/device/sync。每次仅发送选中料号的待提交字段，不读取 ICNET 网页、Cookie、密码、私有库存、浏览行为或未选中资料。重试保留批次 ID，服务端幂等处理；失败保留本地数据。服务端记录实际接收时间；无值字段不覆盖旧数据。若要清除历史字段，删除该型号后重新录入。
- **Web 分享同意与设备上传是两件事**：旧版 share-v1 的共享用户只能看到原字段；新增市场库存及历史趋势需用户在网站明确保存 share-v2 共享同意。用户撤回后，管理员明细和历史接口都会拒绝访问。网站管理员可以按用户查询最新数据，主动开启 15 秒刷新（只在页面可见时运行）；时间显示最近接收，不保证用户的实物库存刚发生变化。
- 插件的所有 JS/Excel parser 均已打包，权限仅 storage 与自有域名。官方 IC 搜索通过普通链接打开，不声明 IC 交易网网站访问权限。若未来得到明确的来源授权，再实现正式适配器、限额、静态测试样本及自动查询。当前不能无授权实现 ICNET 自动实时采集、第三方账号登录、付费数据替代或自动读取第三方私有库存。

### 验证与部署
新增 003_workspace_devices.sql，先应用迁移再开启工作台。使用现有的 HTTPS 反向代理及 /api/workspace/ 禁止缓存规则；客户端到 API 的 Authorization 头必须正常转发（只用于独立设备上传令牌）。不把令牌加入访问日志或 URL。继续在隔离测试库验证；Node 测试：`node --test tests/plugin-analysis.test.cjs` 和 `npm -w @iccp/api run test:workspace`。后者验证设备令牌只上传、幂等、跨用户隔离、撤销、旧版分享授权隔离、share-v2 历史访问及撤回。实际 Chrome/Edge 安装、真实线上部署和数据源接入尚需单独验证。

## v0.2.1 数据时效修正（上线前必须完成）
004_workspace_freshness.sql 新增四个指标各自的服务端接收时间，并从历史快照中仅回填该字段实际非空的最后一次提交。新插件另外传递已知客户端录入时间，明确标为客户端提供，非仓库盘点时间或 IC 数据统计期；缺失时间显示未记录。旧客户端没有该信息也可继续使用。只更新热度不会刷新自有库存时间；空白/-- 保留旧值，明确 0 更新为零；未在新文件出现的型号保留，不自动删除。网页和插件编辑均仅提交用户重新填写的数值，避免无意刷新旧数据。后台 15 秒刷新是查询数据库，不是实时查询实物库存、第三方网站或付费数据。
在部署前先确认实际 ENABLE_DEPLOY 配置与 VPS checkout。现有 deploy workflow 会推送可变 :latest 镜像，若启用自动部署会操作 /opt/iccp；手动触发并不等同于 staging。不要在未经确认的情况下 merge/dispatch。使用独立数据库、域名、镜像标签及反向代理配置测试 002/003/004 迁移并验证备份恢复、账号隔离、授权撤回；检查实际已安装 Chrome/Edge。
