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
