# iccp · 元器件热搜行情（开源版）

授权代理库存 / 阶梯价 / 工厂交期 + 中国市场报价聚合看板。
**公开行情无账号、无付费、无会员限制**，全部公开型号对所有访客开放。另提供可选的独立库存工作台（详见 [开发与部署说明](WORKSPACE.zh-CN.md)）。

## 特性
- 8 大分类 Tab，热度/库存/价格/涨幅排序，型号搜索
- 卡片：授权库存、有货商家数、最低价与日涨跌幅、批量价、中国市场报价区间、90 天库存走势、双数据时间戳
- 关注清单 / 监控规则 / 询价备忘：全部存浏览器本地，JSON/CSV 导出导入
- 电子雷达：库存骤降 / 价格跳涨 / 交期拉长自动扫描
- 品牌抢料王公开看板、USD/CNY 切换、暗色模式
- Docker Compose 一键部署 + Nginx 微缓存 + 每日备份

## 快速开始（演示模式，无需任何 API Key）
```bash
git clone https://github.com/kemomi/iccp.git && cd iccp
cp .env.example .env        # 建议修改 DB_PASSWORD
docker compose up -d db redis
docker compose build api web
docker compose run --rm api node dist/migrate.js
docker compose run --rm api node dist/seed.js
docker compose run --rm worker node dist/cli.js demo
docker compose up -d
# 打开 http://localhost
```
演示模式（`DATA_MODE=demo`）由程序合成 90 天确定性伪随机数据，页面明确标注「演示数据」，仅用于验证功能。

## 真实采集模式（live）
1. 申请 Nexar（Octopart）API 凭据，填入 `.env` 的 `NEXAR_CLIENT_ID` / `NEXAR_CLIENT_SECRET`
2. 设置 `DATA_MODE=live`，然后 `docker compose up -d`
3. worker 每晚 02:00（默认时区 Asia/Shanghai）自动采集授权代理行情并聚合、扫描雷达；03:50 刷新汇率；每 30 分钟自检当日数据是否缺失

相关参数：
- `PARTS_PER_NIGHT`：每晚采集型号数（默认 600，按厂牌先验权重排序）
- 中国市场报价：默认 CSV 导入（`apps/api/data/cn-quotes.csv`，表头 `mpn,source,seller_count,offer_count,stock_total,price_min_cny,price_max_cny`）
- `LCSC_ENABLED=true`：可选开启立创商城公开接口的礼貌抓取（最小间隔 `LCSC_MIN_INTERVAL_MS`，默认 3000ms，仅抓热度前 300 型号）；不采集任何有条款限制的第三方交易平台数据

## 本地开发（不用 Docker）
需要 Node.js ≥ 20、PostgreSQL、Redis（连接串可用 `DATABASE_URL` / `REDIS_URL` 覆盖，默认 `postgres://iccp:iccp@localhost:5432/iccp`、`redis://localhost:6379`）。
```bash
npm install
npm run migrate && npm run seed && npm run demo
npm run dev:api    # Fastify :3001
npm run dev:web    # Next.js :3000
npm run guard      # 会员/权限残留代码检查
```

## API 一览
| 路由 | 说明 |
|---|---|
| `GET /healthz` | 健康检查与数据模式 |
| `GET /api/meta` | 站点元信息、分类计数、汇率、免责声明 |
| `GET /api/hot?category=&sort=&q=&limit=` | 热搜榜（hot / stock / price / change 排序） |
| `GET /api/part/:mpn` | 型号详情：授权代理报价明细 + 90 天价格/库存历史 |
| `GET /api/brand/:slug` | 厂牌抢料王看板（ti / adi / st / infineon / microchip / nxp / mps） |
| `GET /api/radar` | 异动事件列表 |
| `GET /api/fx` | USD→CNY 汇率 |
| `POST /api/search` | 搜索埋点（关键词 + IP 不可逆哈希前 16 位） |

## 热度口径（公开）
```
hot = 0.40×归一化(90天衰减搜索量)
    + 0.20×归一化(中国市场报价条数)
    + 0.15×归一化(授权代理合计库存)
    + 0.15×归一化(价格波动率)
    + 0.10×厂牌先验权重
```
雷达阈值：授权库存较上一采集日跌 >30%（且原库存 >100）/ 最低授权价日涨 ≥15% / 工厂交期 +4 周。

## 部署与运维
- `docker-compose.yml`：db / redis / api / worker / web / nginx / certbot / backup 八个服务
- HTTPS：先以 HTTP 运行并签发证书，然后 `cp nginx-tls.conf.example nginx.conf`，把 `YOUR_DOMAIN` 全部替换为你的域名，`docker compose restart nginx`
- 备份：每日 `pg_dump` 至 `./backups`，自动清理 14 天前的备份
- CI（`.github/workflows/ci.yml`）：安装依赖 → guard 检查 → 构建 api / web
- CD（`.github/workflows/deploy.yml`）：推送 main 自动构建镜像到 GHCR；设置仓库变量 `ENABLE_DEPLOY=true` 并配置 Secrets `VPS_HOST` / `VPS_USER` / `VPS_SSH_KEY` 后，自动 SSH 部署到 `/opt/iccp`
- `scripts/pre-commit.sh`：阻止 `.env` 与疑似密钥提交（`git init` 后已链接到 `.git/hooks/pre-commit`）

## 项目结构
```
packages/shared      前后端共享类型、分类/排序常量、格式化函数
apps/api             Fastify + PostgreSQL + Redis：采集 / 聚合 / 雷达 / 缓存 / 定时任务
apps/web             Next.js 14 + Tailwind：热搜 / 详情 / 厂牌 / 雷达 / 关注清单 / 数据说明
scripts              guard.sh 会员残留检查、pre-commit.sh 密钥检查
setup.sh             合并后的完整仓库生成脚本
```

## 数据来源与免责
- 授权代理库存 / 阶梯价 / 工厂交期：Nexar（Octopart）GraphQL API
- 中国市场报价：CSV 导入，或用户自行开启的立创商城公开接口
- 汇率：Frankfurter（ECB 数据）
- 搜索热度：本站自有埋点，90 天指数衰减

数据为每日定时采集的公开样本，仅供参考；价格、库存与交期以供应商官方页面为准。

## 隐私
公开行情不设账号。原关注清单、监控规则、询价备忘全部保存在浏览器 localStorage 中，可随时导出备份；搜索埋点仅记录关键词与 IP 的不可逆哈希前 16 位，用于防刷与热度统计。可选库存工作台数据是用户主动提交的私有资料；明确授权并允许撤回后才向管理员共享，详见 [数据说明](WORKSPACE.zh-CN.md)。

## 重新生成本仓库
`setup.sh` 由三个分段生成脚本去重合并而来，并补全了被截断的 README 与缺失的共享包 / API 包配置。在任意空目录执行 `bash setup.sh` 即可重新生成整个项目。

## License
MIT © kemomi
