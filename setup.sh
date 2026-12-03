#!/usr/bin/env bash
set -euo pipefail
R=iccp
mkdir -p $R && cd $R
mkdir -p .github/workflows scripts docs \
  packages/shared/src \
  apps/api/src/{providers,jobs,data} apps/api/sql \
  apps/web/{app,components,lib} \
  apps/web/app/{hot,radar,watchlist,about} \
  apps/web/app/part/\[mpn\] apps/web/app/brand/\[slug\] \
  apps/web/app/api/\[...path\]

# ============ 根 ============
mkdir -p .github/workflows apps/api apps/api/data apps/api/sql apps/api/src apps/api/src/data apps/api/src/jobs apps/api/src/providers apps/web apps/web/app apps/web/app/about apps/web/app/api/[...path] apps/web/app/brand/[slug] apps/web/app/hot apps/web/app/part/[mpn] apps/web/app/radar apps/web/app/watchlist apps/web/components apps/web/lib packages/shared packages/shared/src scripts
cat > package.json <<'EOF'
{
  "name": "iccp",
  "private": true,
  "version": "1.0.0",
  "license": "MIT",
  "workspaces": ["packages/*", "apps/*"],
  "engines": { "node": ">=20" },
  "scripts": {
    "dev:api": "npm -w @iccp/api run dev",
    "dev:web": "npm -w @iccp/web run dev",
    "build": "npm -w @iccp/api run build && npm -w @iccp/web run build",
    "migrate": "npm -w @iccp/api run migrate",
    "seed": "npm -w @iccp/api run seed",
    "demo": "npm -w @iccp/api run demo",
    "guard": "bash scripts/guard.sh"
  },
  "devDependencies": { "typescript": "^5.6.3" }
}
EOF

cat > tsconfig.base.json <<'EOF'
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "ESNext",
    "moduleResolution": "Bundler",
    "strict": true,
    "esModuleInterop": true,
    "skipLibCheck": true,
    "resolveJsonModule": true,
    "forceConsistentCasingInFileNames": true,
    "noEmit": true
  }
}
EOF

cat > .gitignore <<'EOF'
node_modules/
dist/
.next/
out/
*.tsbuildinfo
.env
.env.local
backups/
uptime/
certbot/
*.log
.DS_Store
EOF

cat > .env.example <<'EOF'
TZ=Asia/Shanghai
SITE_NAME=元器件热搜行情
DB_PASSWORD=change_me_strong_password
# demo=合成演示数据(无需Key) / live=真实采集
DATA_MODE=demo
NEXAR_CLIENT_ID=
NEXAR_CLIENT_SECRET=
PARTS_PER_NIGHT=600
LCSC_ENABLED=false
LCSC_MIN_INTERVAL_MS=3000
CACHE_TTL=300
EOF

cat > docker-compose.yml <<'EOF'
name: iccp

services:
  db:
    image: postgres:16-alpine
    environment:
      POSTGRES_DB: iccp
      POSTGRES_USER: iccp
      POSTGRES_PASSWORD: ${DB_PASSWORD}
      TZ: ${TZ}
    volumes: [pgdata:/var/lib/postgresql/data]
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U iccp -d iccp"]
      interval: 10s
      retries: 10
    restart: unless-stopped

  redis:
    image: redis:7-alpine
    command: redis-server --maxmemory 256mb --maxmemory-policy allkeys-lru --save ""
    restart: unless-stopped

  api:
    build: { context: ., dockerfile: apps/api/Dockerfile }
    image: ghcr.io/kemomi/iccp-api:latest
    environment:
      DATABASE_URL: postgres://iccp:${DB_PASSWORD}@db:5432/iccp
      REDIS_URL: redis://redis:6379
      CACHE_TTL: ${CACHE_TTL}
      DATA_MODE: ${DATA_MODE}
      TZ: ${TZ}
    depends_on:
      db: { condition: service_healthy }
    restart: unless-stopped

  worker:
    image: ghcr.io/kemomi/iccp-api:latest
    build: { context: ., dockerfile: apps/api/Dockerfile }
    command: ["node", "dist/worker.js"]
    environment:
      DATABASE_URL: postgres://iccp:${DB_PASSWORD}@db:5432/iccp
      REDIS_URL: redis://redis:6379
      DATA_MODE: ${DATA_MODE}
      NEXAR_CLIENT_ID: ${NEXAR_CLIENT_ID}
      NEXAR_CLIENT_SECRET: ${NEXAR_CLIENT_SECRET}
      PARTS_PER_NIGHT: ${PARTS_PER_NIGHT}
      LCSC_ENABLED: ${LCSC_ENABLED}
      LCSC_MIN_INTERVAL_MS: ${LCSC_MIN_INTERVAL_MS}
      TZ: ${TZ}
    depends_on:
      db: { condition: service_healthy }
    restart: unless-stopped

  web:
    build: { context: ., dockerfile: apps/web/Dockerfile }
    image: ghcr.io/kemomi/iccp-web:latest
    environment:
      API_INTERNAL: http://api:3001
      NEXT_PUBLIC_SITE_NAME: ${SITE_NAME}
      TZ: ${TZ}
    depends_on: [api]
    restart: unless-stopped

  nginx:
    image: nginx:1.27-alpine
    ports: ["80:80", "443:443"]
    volumes:
      - ./nginx.conf:/etc/nginx/conf.d/default.conf:ro
      - certbot-www:/var/www/certbot
      - certbot-conf:/etc/letsencrypt
    depends_on: [web, api]
    restart: unless-stopped

  certbot:
    image: certbot/certbot
    volumes:
      - certbot-www:/var/www/certbot
      - certbot-conf:/etc/letsencrypt
    entrypoint: sh -c 'trap exit TERM; while :; do certbot renew --webroot -w /var/www/certbot -q; sleep 12h; done'
    restart: unless-stopped

  backup:
    image: postgres:16-alpine
    environment:
      PGPASSWORD: ${DB_PASSWORD}
      TZ: ${TZ}
    volumes: [./backups:/backups]
    entrypoint: >
      sh -c 'while :; do
        pg_dump -h db -U iccp -Fc iccp > /backups/iccp-$$(date +%F).dump;
        find /backups -name "*.dump" -mtime +14 -delete;
        sleep 86400;
      done'
    depends_on:
      db: { condition: service_healthy }
    restart: unless-stopped

volumes:
  pgdata:
  certbot-www:
  certbot-conf:
EOF

cat > nginx.conf <<'EOF'
proxy_cache_path /var/cache/nginx levels=1:2 keys_zone=hot:20m inactive=10m max_size=1g;
limit_req_zone $binary_remote_addr zone=api:10m rate=10r/s;
upstream web_up { server web:3000; }
upstream api_up { server api:3001; }

server {
  listen 80;
  server_name _;
  location /.well-known/acme-challenge/ { root /var/www/certbot; }

  location /api/ {
    limit_req zone=api burst=30 nodelay;
    proxy_pass http://api_up;
    proxy_cache hot;
    proxy_cache_valid 200 60s;
    proxy_cache_use_stale error timeout updating http_500 http_502 http_503;
    add_header X-Cache $upstream_cache_status;
  }
  location / {
    proxy_pass http://web_up;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
  }
}
EOF

cat > nginx-tls.conf.example <<'EOF'
# 签好证书后：cp nginx-tls.conf.example nginx.conf
# 并把 YOUR_DOMAIN 全部替换为你的域名，然后 docker compose restart nginx
proxy_cache_path /var/cache/nginx levels=1:2 keys_zone=hot:20m inactive=10m max_size=1g;
limit_req_zone $binary_remote_addr zone=api:10m rate=10r/s;
upstream web_up { server web:3000; }
upstream api_up { server api:3001; }

server {
  listen 80;
  server_name YOUR_DOMAIN;
  location /.well-known/acme-challenge/ { root /var/www/certbot; }
  location / { return 301 https://$host$request_uri; }
}
server {
  listen 443 ssl;
  http2 on;
  server_name YOUR_DOMAIN;
  ssl_certificate     /etc/letsencrypt/live/YOUR_DOMAIN/fullchain.pem;
  ssl_certificate_key /etc/letsencrypt/live/YOUR_DOMAIN/privkey.pem;
  ssl_protocols TLSv1.2 TLSv1.3;
  add_header Strict-Transport-Security "max-age=31536000" always;
  add_header X-Content-Type-Options nosniff always;
  gzip on;
  gzip_types text/css application/javascript application/json image/svg+xml;

  location /api/ {
    limit_req zone=api burst=30 nodelay;
    proxy_pass http://api_up;
    proxy_cache hot;
    proxy_cache_valid 200 60s;
    proxy_cache_use_stale error timeout updating http_500 http_502 http_503;
    add_header X-Cache $upstream_cache_status;
  }
  location / {
    proxy_pass http://web_up;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-Proto https;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
  }
}
EOF

cat > scripts/guard.sh <<'EOF'
#!/usr/bin/env bash
set -e
PATTERN='vip|paywall|stripe|requireAdmin|tenantId|开通套餐|管理员能加'
if grep -RnEi "$PATTERN" apps/*/src apps/web/app apps/web/components packages/*/src 2>/dev/null; then
  echo "❌ 检测到会员/权限残留代码"; exit 1
fi
echo "✅ 无会员逻辑残留"
EOF

cat > scripts/pre-commit.sh <<'EOF'
#!/usr/bin/env bash
set -e
P='ghp_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{60,}|sk-[A-Za-z0-9]{32,}|AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----'
if git diff --cached --name-only | grep -qx '\.env'; then echo "❌ .env 禁止提交"; exit 1; fi
if git diff --cached -U0 | grep -E '^\+' | grep -Eq "$P"; then echo "❌ 疑似密钥，提交已阻止"; exit 1; fi
echo "✅ 密钥检查通过"
EOF
chmod +x scripts/*.sh

cat > LICENSE <<'EOF'
MIT License

Copyright (c) 2025 kemomi

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
EOF

# ============ README（合并补全：原分段脚本此处被截断） ============
cat > README.md <<'EOF'
# iccp · 元器件热搜行情（开源版）

授权代理库存 / 阶梯价 / 工厂交期 + 中国市场报价聚合看板。
**无账号、无付费、无查询配额**，全部型号与功能对所有访客开放。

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
不设账号、不收集个人信息。关注清单、监控规则、询价备忘全部保存在浏览器 localStorage 中，可随时导出备份；搜索埋点仅记录关键词与 IP 的不可逆哈希前 16 位，用于防刷与热度统计。

## 重新生成本仓库
`setup.sh` 由三个分段生成脚本去重合并而来，并补全了被截断的 README 与缺失的共享包 / API 包配置。在任意空目录执行 `bash setup.sh` 即可重新生成整个项目。

## License
MIT © kemomi
EOF

# ============ 共享包（原分段脚本缺失，按各处引用补全） ============
cat > packages/shared/package.json <<'EOF'
{
  "name": "@iccp/shared",
  "version": "1.0.0",
  "private": true,
  "type": "module",
  "main": "./src/index.ts",
  "types": "./src/index.ts",
  "exports": {
    ".": { "types": "./src/index.ts", "default": "./src/index.ts" }
  }
}
EOF

cat > packages/shared/src/index.ts <<'EOF'
export interface PriceBreak { qty: number; usd: number }

export const CATEGORIES: { key: string; label: string }[] = [
  { key: 'power', label: '电源' },
  { key: 'mcu', label: 'MCU/处理器' },
  { key: 'analog', label: '模拟/运放' },
  { key: 'dataconv', label: '数据转换' },
  { key: 'interface', label: '接口/隔离' },
  { key: 'memory', label: '存储' },
  { key: 'sensor', label: '传感器' },
  { key: 'discrete', label: '分立器件' },
];

export const CATEGORY_LABEL: Record<string, string> =
  Object.fromEntries(CATEGORIES.map((c) => [c.key, c.label]));

export const SORTS: { key: string; label: string }[] = [
  { key: 'hot', label: '按热度' },
  { key: 'stock', label: '按库存' },
  { key: 'price', label: '按最低价' },
  { key: 'change', label: '按日涨幅' },
];

export const DATA_DISCLAIMER =
  '本站数据为每日定时采集的公开样本，仅供参考；价格、库存与交期以供应商官方页面为准。演示模式（DATA_MODE=demo）下数值由程序合成，仅用于验证功能。';

export function mapCategory(name?: string | null): string {
  const s = (name ?? '').toLowerCase();
  if (/power|regulator|dc.?dc|ldo/.test(s)) return 'power';
  if (/microcontroller|mcu|processor|dsp|fpga/.test(s)) return 'mcu';
  if (/adc|dac|converter|data acquisition/.test(s)) return 'dataconv';
  if (/interface|isolat|transceiver|uart|ethernet/.test(s)) return 'interface';
  if (/memory|flash|eeprom|dram|sram/.test(s)) return 'memory';
  if (/sensor/.test(s)) return 'sensor';
  if (/discrete|transistor|mosfet|diode|igbt/.test(s)) return 'discrete';
  return 'analog';
}

export interface PartStat {
  mpn: string; manufacturer: string; category: string; categoryLabel: string;
  leadWeeks: number | null; datasheetUrl: string | null;
  authStock: number; authSellers: number;
  minUsd: number | null; bulkUsd: number | null; topDistributor: string | null;
  priceChangePct: number | null;
  cnOfferCount: number; cnSellerCount: number; cnStock: number;
  cnMinCny: number | null; cnMaxCny: number | null; cnSource: string | null;
  search90d: number; hotScore: number;
  authDate: string | null; cnDate: string | null;
  stock90d: number[];
}

export interface PartDetail extends PartStat {
  offers: { distributor: string; stock: number; leadDays: number | null; breaks: PriceBreak[]; url: string | null }[];
  priceHistory: { d: string; minUsd: number | null; authStock: number }[];
}

export interface RadarItem {
  mpn: string; manufacturer: string; kind: string; detail: string; delta: number; d: string;
}

export interface Meta {
  siteName: string; demo: boolean;
  fx: { usdCny: number; date: string };
  categories: { key: string; label: string; count: number }[];
  total: number; latestDate: string | null; disclaimer: string;
}

export const fmtInt = (n: number) => Math.round(n ?? 0).toLocaleString('en-US');
export const fmtWan = (n: number) => (n >= 10000 ? `${(n / 10000).toFixed(1)} 万` : fmtInt(n));
export function fmtMoney(v: number | null, currency: 'USD' | 'CNY', fx: number): string {
  if (v == null) return '—';
  return currency === 'CNY' ? `¥${(v * fx).toFixed(2)}` : `$${v.toFixed(2)}`;
}
export const fmtPct = (v: number) => `${v > 0 ? '+' : ''}${v.toFixed(1)}%`;
EOF

# ============ API 包配置（原分段脚本缺失，按 Dockerfile/CI 引用补全） ============
cat > apps/api/package.json <<'EOF'
{
  "name": "@iccp/api",
  "version": "1.0.0",
  "private": true,
  "type": "module",
  "scripts": {
    "dev": "tsx watch src/server.ts",
    "build": "tsup",
    "start": "node dist/server.js",
    "migrate": "tsx src/migrate.ts",
    "seed": "tsx src/seed.ts",
    "demo": "tsx src/cli.ts demo",
    "cli": "tsx src/cli.ts",
    "worker": "tsx src/worker.ts"
  },
  "dependencies": {
    "@fastify/cors": "^9.0.1",
    "@fastify/rate-limit": "^9.1.0",
    "@iccp/shared": "*",
    "fastify": "^4.28.1",
    "ioredis": "^5.4.1",
    "node-cron": "^3.0.3",
    "pg": "^8.13.1",
    "undici": "^6.21.0",
    "zod": "^3.23.8"
  },
  "devDependencies": {
    "@types/node": "^22.9.0",
    "@types/node-cron": "^3.0.11",
    "@types/pg": "^8.11.10",
    "tsup": "^8.3.5",
    "tsx": "^4.19.2",
    "typescript": "^5.6.3"
  }
}
EOF

cat > apps/api/tsconfig.json <<'EOF'
{
  "extends": "../../tsconfig.base.json",
  "compilerOptions": {
    "types": ["node"],
    "noEmit": true
  },
  "include": ["src"]
}
EOF

cat > apps/api/tsup.config.ts <<'EOF'
import { defineConfig } from 'tsup';

export default defineConfig({
  entry: ['src/server.ts', 'src/cli.ts', 'src/worker.ts', 'src/migrate.ts', 'src/seed.ts'],
  outDir: 'dist',
  format: ['esm'],
  target: 'node20',
  platform: 'node',
  noExternal: ['@iccp/shared'],
  splitting: false,
  sourcemap: false,
  clean: true,
  shims: true,
});
EOF

# ============ API ============
cat > apps/api/Dockerfile <<'EOF'
FROM node:20-alpine AS build
WORKDIR /repo
COPY package.json tsconfig.base.json ./
COPY packages/shared ./packages/shared
COPY apps/api ./apps/api
RUN npm install --no-package-lock
RUN npm -w @iccp/api run build

FROM node:20-alpine AS runtime
WORKDIR /app
ENV NODE_ENV=production
COPY package.json ./
COPY packages/shared/package.json ./packages/shared/
COPY apps/api/package.json ./apps/api/
RUN npm install --no-package-lock --omit=dev --ignore-scripts
COPY --from=build /repo/apps/api/dist ./dist
COPY apps/api/sql ./sql
COPY apps/api/src/data ./data
EXPOSE 3001
CMD ["node", "dist/server.js"]
EOF

cat > apps/api/sql/001_init.sql <<'EOF'
CREATE TABLE IF NOT EXISTS part (
  id            BIGSERIAL PRIMARY KEY,
  mpn           TEXT UNIQUE NOT NULL,
  manufacturer  TEXT NOT NULL DEFAULT '',
  category      TEXT NOT NULL DEFAULT 'analog',
  specs         JSONB NOT NULL DEFAULT '{}'::jsonb,
  datasheet_url TEXT,
  brand_prior   REAL NOT NULL DEFAULT 0.5,
  enabled       BOOLEAN NOT NULL DEFAULT TRUE,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS part_category_idx ON part(category);

CREATE TABLE IF NOT EXISTS offer_snapshot (
  part_id      BIGINT NOT NULL REFERENCES part(id) ON DELETE CASCADE,
  captured_on  DATE NOT NULL,
  distributor  TEXT NOT NULL,
  stock        INT NOT NULL DEFAULT 0,
  lead_days    INT,
  price_breaks JSONB NOT NULL DEFAULT '[]'::jsonb,
  url          TEXT,
  PRIMARY KEY (part_id, captured_on, distributor)
);

CREATE TABLE IF NOT EXISTS cn_quote (
  part_id       BIGINT NOT NULL REFERENCES part(id) ON DELETE CASCADE,
  captured_on   DATE NOT NULL,
  source        TEXT NOT NULL,
  seller_count  INT NOT NULL DEFAULT 0,
  offer_count   INT NOT NULL DEFAULT 0,
  stock_total   INT NOT NULL DEFAULT 0,
  price_min_cny NUMERIC,
  price_max_cny NUMERIC,
  PRIMARY KEY (part_id, captured_on, source)
);

CREATE TABLE IF NOT EXISTS daily_stat (
  part_id          BIGINT NOT NULL REFERENCES part(id) ON DELETE CASCADE,
  d                DATE NOT NULL,
  lead_weeks       INT,
  auth_stock       INT NOT NULL DEFAULT 0,
  auth_sellers     INT NOT NULL DEFAULT 0,
  min_usd          NUMERIC,
  bulk_usd         NUMERIC,
  top_distributor  TEXT,
  price_change_pct NUMERIC,
  cn_offer_count   INT NOT NULL DEFAULT 0,
  cn_seller_count  INT NOT NULL DEFAULT 0,
  cn_stock         INT NOT NULL DEFAULT 0,
  cn_min_cny       NUMERIC,
  cn_max_cny       NUMERIC,
  cn_source        TEXT,
  search_90d       INT NOT NULL DEFAULT 0,
  hot_score        NUMERIC NOT NULL DEFAULT 0,
  PRIMARY KEY (part_id, d)
);
CREATE INDEX IF NOT EXISTS daily_stat_rank_idx ON daily_stat(d DESC, hot_score DESC);

CREATE TABLE IF NOT EXISTS search_event (
  id      BIGSERIAL PRIMARY KEY,
  ts      TIMESTAMPTZ NOT NULL DEFAULT now(),
  q       TEXT NOT NULL,
  part_id BIGINT REFERENCES part(id) ON DELETE SET NULL,
  ip_hash TEXT
);
CREATE INDEX IF NOT EXISTS search_event_ts_idx ON search_event(ts DESC);

CREATE TABLE IF NOT EXISTS radar_event (
  id      BIGSERIAL PRIMARY KEY,
  part_id BIGINT NOT NULL REFERENCES part(id) ON DELETE CASCADE,
  d       DATE NOT NULL,
  kind    TEXT NOT NULL,
  delta   NUMERIC NOT NULL,
  detail  TEXT NOT NULL,
  UNIQUE (part_id, d, kind)
);

CREATE TABLE IF NOT EXISTS kv (
  k TEXT PRIMARY KEY,
  v JSONB NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
EOF

cat > apps/api/src/env.ts <<'EOF'
import { z } from 'zod';

const Schema = z.object({
  DATABASE_URL: z.string().default('postgres://iccp:iccp@localhost:5432/iccp'),
  REDIS_URL: z.string().default('redis://localhost:6379'),
  PORT: z.coerce.number().default(3001),
  CACHE_TTL: z.coerce.number().default(300),
  DATA_MODE: z.enum(['demo', 'live']).default('demo'),
  NEXAR_CLIENT_ID: z.string().optional(),
  NEXAR_CLIENT_SECRET: z.string().optional(),
  PARTS_PER_NIGHT: z.coerce.number().default(600),
  LCSC_ENABLED: z.string().default('false'),
  LCSC_MIN_INTERVAL_MS: z.coerce.number().default(3000),
  TZ: z.string().default('Asia/Shanghai'),
});

export const env = Schema.parse(process.env);
export const isDemo = () => env.DATA_MODE === 'demo';
export const today = () => new Date().toISOString().slice(0, 10);
EOF

cat > apps/api/src/db.ts <<'EOF'
import pg from 'pg';
import { env } from './env.js';

export const pool = new pg.Pool({
  connectionString: env.DATABASE_URL,
  max: 10,
  idleTimeoutMillis: 30_000,
});
pool.on('error', (e) => console.error('[pg]', e.message));

export async function q<T = any>(sql: string, params: any[] = []): Promise<T[]> {
  const r = await pool.query(sql, params);
  return r.rows as T[];
}
export async function one<T = any>(sql: string, params: any[] = []): Promise<T | null> {
  return (await q<T>(sql, params))[0] ?? null;
}
EOF

cat > apps/api/src/migrate.ts <<'EOF'
import { readFile, readdir } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import path from 'node:path';
import { pool, q } from './db.js';

const dir = [path.resolve('sql'), path.resolve('apps/api/sql')].find(existsSync)!;

async function main() {
  await q(`CREATE TABLE IF NOT EXISTS _migrations(name TEXT PRIMARY KEY, at TIMESTAMPTZ DEFAULT now())`);
  const done = new Set((await q<{ name: string }>('SELECT name FROM _migrations')).map((r) => r.name));
  for (const f of (await readdir(dir)).filter((x) => x.endsWith('.sql')).sort()) {
    if (done.has(f)) { console.log(`= skip ${f}`); continue; }
    await pool.query(await readFile(path.join(dir, f), 'utf8'));
    await q('INSERT INTO _migrations(name) VALUES($1)', [f]);
    console.log(`+ applied ${f}`);
  }
  await pool.end();
  console.log('migrate done');
}
main().catch((e) => { console.error(e); process.exit(1); });
EOF

cat > apps/api/src/data/seed-mpns.json <<'EOF'
[
  {"mpn":"TPS82085SILR","manufacturer":"TI","category":"power","prior":0.95},
  {"mpn":"LMZ10501SILR","manufacturer":"TI","category":"power","prior":0.92},
  {"mpn":"TPS82130SILR","manufacturer":"TI","category":"power","prior":0.90},
  {"mpn":"TPS82140SILR","manufacturer":"TI","category":"power","prior":0.88},
  {"mpn":"TPSM53604RDAR","manufacturer":"TI","category":"power","prior":0.86},
  {"mpn":"TPSM64406RCHR","manufacturer":"TI","category":"power","prior":0.85},
  {"mpn":"TPS54302DDCR","manufacturer":"TI","category":"power","prior":0.84},
  {"mpn":"TPS62840DLCR","manufacturer":"TI","category":"power","prior":0.80},
  {"mpn":"LMR33630ADDAR","manufacturer":"TI","category":"power","prior":0.79},
  {"mpn":"TPS7A2033PDBVR","manufacturer":"TI","category":"power","prior":0.76},
  {"mpn":"LM5164DDAR","manufacturer":"TI","category":"power","prior":0.74},
  {"mpn":"LT8609SEV#TRPBF","manufacturer":"ADI","category":"power","prior":0.78},
  {"mpn":"LTC3639EMSE#PBF","manufacturer":"ADI","category":"power","prior":0.70},
  {"mpn":"ADP7142AUJZ-3.3-R7","manufacturer":"ADI","category":"power","prior":0.68},
  {"mpn":"MP2315GJ-Z","manufacturer":"MPS","category":"power","prior":0.72},
  {"mpn":"STM32F103C8T6","manufacturer":"ST","category":"mcu","prior":0.99},
  {"mpn":"STM32F407VGT6","manufacturer":"ST","category":"mcu","prior":0.90},
  {"mpn":"STM32G030F6P6","manufacturer":"ST","category":"mcu","prior":0.82},
  {"mpn":"STM32H743VIT6","manufacturer":"ST","category":"mcu","prior":0.78},
  {"mpn":"ATMEGA328P-AU","manufacturer":"Microchip","category":"mcu","prior":0.88},
  {"mpn":"ATSAMD21G18A-AU","manufacturer":"Microchip","category":"mcu","prior":0.70},
  {"mpn":"PIC16F877A-I/PT","manufacturer":"Microchip","category":"mcu","prior":0.62},
  {"mpn":"MSP430FR2433IPW16","manufacturer":"TI","category":"mcu","prior":0.66},
  {"mpn":"TM4C123GH6PMI","manufacturer":"TI","category":"mcu","prior":0.64},
  {"mpn":"ESP32-WROOM-32E","manufacturer":"Espressif","category":"mcu","prior":0.94},
  {"mpn":"RP2040","manufacturer":"Raspberry Pi","category":"mcu","prior":0.86},
  {"mpn":"GD32F103C8T6","manufacturer":"GigaDevice","category":"mcu","prior":0.80},
  {"mpn":"OPA2188AIDR","manufacturer":"TI","category":"analog","prior":0.72},
  {"mpn":"OPA333AIDBVR","manufacturer":"TI","category":"analog","prior":0.70},
  {"mpn":"TL072CDR","manufacturer":"TI","category":"analog","prior":0.68},
  {"mpn":"LM358DR","manufacturer":"TI","category":"analog","prior":0.90},
  {"mpn":"AD8605ARTZ-REEL7","manufacturer":"ADI","category":"analog","prior":0.66},
  {"mpn":"ADA4522-2ARZ","manufacturer":"ADI","category":"analog","prior":0.60},
  {"mpn":"ADS1115IDGSR","manufacturer":"TI","category":"dataconv","prior":0.84},
  {"mpn":"ADS1256IDBR","manufacturer":"TI","category":"dataconv","prior":0.70},
  {"mpn":"AD7606BSTZ","manufacturer":"ADI","category":"dataconv","prior":0.80},
  {"mpn":"LTC2400CS8#PBF","manufacturer":"ADI","category":"dataconv","prior":0.58},
  {"mpn":"MCP4725A0T-E/CH","manufacturer":"Microchip","category":"dataconv","prior":0.72},
  {"mpn":"DAC8552IDGKR","manufacturer":"TI","category":"dataconv","prior":0.58},
  {"mpn":"ISO7741DWR","manufacturer":"TI","category":"interface","prior":0.74},
  {"mpn":"ADUM1201ARZ","manufacturer":"ADI","category":"interface","prior":0.78},
  {"mpn":"ADM2587EBRWZ","manufacturer":"ADI","category":"interface","prior":0.66},
  {"mpn":"SN65HVD230DR","manufacturer":"TI","category":"interface","prior":0.80},
  {"mpn":"MAX3485ESA+","manufacturer":"ADI","category":"interface","prior":0.76},
  {"mpn":"CH340G","manufacturer":"WCH","category":"interface","prior":0.92},
  {"mpn":"CP2102-GMR","manufacturer":"Skyworks","category":"interface","prior":0.78},
  {"mpn":"FT232RL-REEL","manufacturer":"FTDI","category":"interface","prior":0.74},
  {"mpn":"W5500","manufacturer":"WIZnet","category":"interface","prior":0.70},
  {"mpn":"W25Q128JVSIQ","manufacturer":"Winbond","category":"memory","prior":0.88},
  {"mpn":"AT24C02C-SSHM-T","manufacturer":"Microchip","category":"memory","prior":0.76},
  {"mpn":"IS42S16400J-7TL","manufacturer":"ISSI","category":"memory","prior":0.56},
  {"mpn":"BME280","manufacturer":"Bosch","category":"sensor","prior":0.86},
  {"mpn":"MPU6050","manufacturer":"TDK","category":"sensor","prior":0.84},
  {"mpn":"SHT30-DIS-B","manufacturer":"Sensirion","category":"sensor","prior":0.70},
  {"mpn":"LSM6DS3TR-C","manufacturer":"ST","category":"sensor","prior":0.66},
  {"mpn":"IRF540NPBF","manufacturer":"Infineon","category":"discrete","prior":0.80},
  {"mpn":"IRLZ44NPBF","manufacturer":"Infineon","category":"discrete","prior":0.76},
  {"mpn":"IPB017N10N5","manufacturer":"Infineon","category":"discrete","prior":0.62},
  {"mpn":"SS34","manufacturer":"Vishay","category":"discrete","prior":0.82}
]
EOF

cat > apps/api/src/seed.ts <<'EOF'
import { readFile } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import path from 'node:path';
import { pool, q } from './db.js';

const file = [path.resolve('data/seed-mpns.json'), path.resolve('apps/api/src/data/seed-mpns.json')].find(existsSync)!;

async function main() {
  const list: { mpn: string; manufacturer: string; category: string; prior: number }[] =
    JSON.parse(await readFile(file, 'utf8'));
  for (const p of list) {
    await q(
      `INSERT INTO part(mpn,manufacturer,category,brand_prior) VALUES($1,$2,$3,$4)
       ON CONFLICT (mpn) DO UPDATE SET manufacturer=EXCLUDED.manufacturer,
         category=EXCLUDED.category, brand_prior=EXCLUDED.brand_prior`,
      [p.mpn, p.manufacturer, p.category, p.prior],
    );
  }
  console.log(`seeded ${list.length} parts`);
  await pool.end();
}
main().catch((e) => { console.error(e); process.exit(1); });
EOF

cat > apps/api/src/providers/http.ts <<'EOF'
import { request } from 'undici';

export const UA = 'ICCP/1.0 (+https://github.com/kemomi/iccp; open-source aggregator)';

export async function httpGet<T = any>(
  url: string,
  opts: { json?: boolean; headers?: Record<string, string>; retries?: number } = {},
): Promise<T> {
  const retries = opts.retries ?? 3;
  for (let i = 0; i < retries; i++) {
    try {
      const res = await request(url, {
        method: 'GET',
        headers: { 'user-agent': UA, 'accept-language': 'zh-CN,zh;q=0.9', ...opts.headers },
        headersTimeout: 10_000,
        bodyTimeout: 15_000,
      });
      if (res.statusCode >= 400) throw new Error(`HTTP ${res.statusCode} ${url}`);
      return (opts.json === false ? await res.body.text() : await res.body.json()) as T;
    } catch (e) {
      if (i === retries - 1) throw e;
      await new Promise((r) => setTimeout(r, 600 * 2 ** i));
    }
  }
  throw new Error('unreachable');
}
export const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
EOF

cat > apps/api/src/providers/nexar.ts <<'EOF'
import { request } from 'undici';
import { env } from '../env.js';
import { mapCategory, type PriceBreak } from '@iccp/shared';

let cached = { token: '', exp: 0 };

async function getToken(): Promise<string> {
  if (cached.token && Date.now() < cached.exp) return cached.token;
  if (!env.NEXAR_CLIENT_ID || !env.NEXAR_CLIENT_SECRET) throw new Error('NEXAR credentials missing');
  const body = new URLSearchParams({
    grant_type: 'client_credentials',
    client_id: env.NEXAR_CLIENT_ID,
    client_secret: env.NEXAR_CLIENT_SECRET,
    scope: 'supply.domain',
  });
  const res: any = await request('https://identity.nexar.com/connect/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: body.toString(),
  }).then((r) => r.body.json());
  cached = { token: res.access_token, exp: Date.now() + (res.expires_in - 60) * 1000 };
  return cached.token;
}

function buildQuery(mpns: string[]) {
  return `{ ${mpns.map((m, i) => `p${i}: supSearchMpn(q: ${JSON.stringify(m)}, limit: 1) {
    results { part {
      mpn manufacturer { name } category { name } bestDatasheet { url }
      sellers { company { name } offers {
        clickUrl inventoryLevel factoryLeadDays
        prices { quantity price convertedPrice convertedCurrency }
      } }
    } } }`).join('\n')} }`;
}

export interface NormalizedPart {
  mpn: string; manufacturer: string; category: string; datasheetUrl: string | null;
  offers: { distributor: string; stock: number; leadDays: number | null; breaks: PriceBreak[]; url: string | null }[];
}

export async function fetchBatch(mpns: string[]): Promise<NormalizedPart[]> {
  const token = await getToken();
  const res: any = await request('https://api.nexar.com/graphql', {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify({ query: buildQuery(mpns) }),
    headersTimeout: 20_000,
    bodyTimeout: 25_000,
  }).then((r) => r.body.json());
  if (res.errors) throw new Error(`nexar: ${JSON.stringify(res.errors).slice(0, 300)}`);

  const out: NormalizedPart[] = [];
  for (const node of Object.values<any>(res.data ?? {})) {
    const part = node?.results?.[0]?.part;
    if (!part) continue;
    out.push({
      mpn: part.mpn,
      manufacturer: part.manufacturer?.name ?? '',
      category: mapCategory(part.category?.name),
      datasheetUrl: part.bestDatasheet?.url ?? null,
      offers: (part.sellers ?? []).flatMap((s: any) =>
        (s.offers ?? []).map((o: any) => ({
          distributor: s.company?.name ?? 'unknown',
          stock: o.inventoryLevel ?? 0,
          leadDays: o.factoryLeadDays ?? null,
          url: o.clickUrl ?? null,
          breaks: (o.prices ?? [])
            .map((p: any) => ({ qty: p.quantity, usd: p.convertedCurrency === 'USD' ? p.convertedPrice : p.price }))
            .filter((p: PriceBreak) => typeof p.usd === 'number')
            .sort((a: PriceBreak, b: PriceBreak) => a.qty - b.qty),
        })),
      ),
    });
  }
  return out;
}

export function chunk<T>(arr: T[], n: number): T[][] {
  const out: T[][] = [];
  for (let i = 0; i < arr.length; i += n) out.push(arr.slice(i, i + n));
  return out;
}
EOF

cat > apps/api/src/providers/fx.ts <<'EOF'
import { httpGet } from './http.js';
import { q } from '../db.js';

export async function refreshFx(): Promise<{ usdCny: number; date: string }> {
  try {
    const r = await httpGet<{ rates: { CNY: number }; date: string }>(
      'https://api.frankfurter.app/latest?from=USD&to=CNY',
    );
    const fx = { usdCny: Number(r.rates.CNY.toFixed(4)), date: r.date };
    await q(`INSERT INTO kv(k,v) VALUES('fx',$1) ON CONFLICT (k) DO UPDATE SET v=EXCLUDED.v, updated_at=now()`,
      [JSON.stringify(fx)]);
    return fx;
  } catch {
    return (await getFx());
  }
}

export async function getFx() {
  const row = await q<{ v: any }>(`SELECT v FROM kv WHERE k='fx'`);
  return row[0]?.v ?? { usdCny: 7.1, date: new Date().toISOString().slice(0, 10) };
}
EOF

cat > apps/api/src/providers/cn.ts <<'EOF'
/**
 * 中国市场：CSV 导入（默认）或 LCSC_ENABLED=true 时的礼貌抓取。
 * 不采集任何有条款限制的第三方交易平台数据。
 */
import { readFile } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import path from 'node:path';
import { env } from '../env.js';
import { q } from '../db.js';
import { httpGet, sleep } from './http.js';

export interface CnRow {
  mpn: string; source: string;
  sellerCount: number; offerCount: number; stockTotal: number;
  minCny: number | null; maxCny: number | null;
}

export async function importCsv(file = 'data/cn-quotes.csv'): Promise<CnRow[]> {
  const p = [path.resolve(file), path.resolve('apps/api', file)].find(existsSync);
  if (!p) return [];
  const [head, ...lines] = (await readFile(p, 'utf8')).trim().split(/\r?\n/);
  const cols = head.split(',').map((s) => s.trim());
  return lines.filter(Boolean).map((l) => {
    const v = l.split(',');
    const g = (k: string) => v[cols.indexOf(k)]?.trim();
    return {
      mpn: g('mpn'), source: g('source') || 'CSV导入',
      sellerCount: Number(g('seller_count') || 0),
      offerCount: Number(g('offer_count') || 0),
      stockTotal: Number(g('stock_total') || 0),
      minCny: g('price_min_cny') ? Number(g('price_min_cny')) : null,
      maxCny: g('price_max_cny') ? Number(g('price_max_cny')) : null,
    };
  });
}

export async function fetchLcsc(mpn: string): Promise<CnRow | null> {
  if (env.LCSC_ENABLED !== 'true') return null;
  try {
    await sleep(env.LCSC_MIN_INTERVAL_MS);
    const r = await httpGet<any>(
      `https://wmsc.lcsc.com/wmsc/product/search?keyword=${encodeURIComponent(mpn)}`,
      { headers: { referer: 'https://www.szlcsc.com/' }, retries: 1 },
    );
    const list = r?.result?.productSearchResultVO?.productDetailList ?? [];
    if (!list.length) return null;
    const prices = list.flatMap((x: any) => (x.productPriceList ?? []).map((p: any) => Number(p.productPrice)))
      .filter((n: number) => Number.isFinite(n) && n > 0);
    return {
      mpn, source: '立创商城', sellerCount: 1, offerCount: list.length,
      stockTotal: list.reduce((s: number, x: any) => s + (x.stockNumber ?? 0), 0),
      minCny: prices.length ? Math.min(...prices) : null,
      maxCny: prices.length ? Math.max(...prices) : null,
    };
  } catch { return null; }
}

export async function saveCn(rows: CnRow[], d: string) {
  for (const r of rows) {
    await q(
      `INSERT INTO cn_quote(part_id,captured_on,source,seller_count,offer_count,stock_total,price_min_cny,price_max_cny)
       SELECT id,$2,$3,$4,$5,$6,$7,$8 FROM part WHERE mpn=$1
       ON CONFLICT (part_id,captured_on,source) DO UPDATE SET
         seller_count=EXCLUDED.seller_count, offer_count=EXCLUDED.offer_count,
         stock_total=EXCLUDED.stock_total, price_min_cny=EXCLUDED.price_min_cny,
         price_max_cny=EXCLUDED.price_max_cny`,
      [r.mpn, d, r.source, r.sellerCount, r.offerCount, r.stockTotal, r.minCny, r.maxCny],
    );
  }
}
EOF

cat > apps/api/src/providers/demo.ts <<'EOF'
/** 合成演示数据（确定性伪随机，90 天序列）。UI 明确标注"演示数据"。 */
import { q } from '../db.js';
import type { CnRow } from './cn.js';

function rng(seed: string) {
  let h = 2166136261;
  for (const c of seed) { h ^= c.charCodeAt(0); h = Math.imul(h, 16777619); }
  return () => {
    h += 0x6d2b79f5; let t = h;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const DISTRIBUTORS = ['Arrow Electronics', 'Digi-Key', 'Mouser', 'TTI', 'Verical', 'Newark', 'Rochester'];

export async function generateDemo(days = 90) {
  const parts = await q<{ id: number; mpn: string; brand_prior: number }>(
    `SELECT id, mpn, brand_prior FROM part WHERE enabled ORDER BY id`,
  );
  const now = Date.now();
  for (const p of parts) {
    const r = rng(p.mpn);
    const basePrice = 0.4 + r() * 6;
    const baseStock = Math.floor(r() * 12000);
    const sellers = 1 + Math.floor(r() * 5);
    const cnSellers = Math.floor(r() * 90);
    const cnOffers = Math.floor(r() * 70);
    const cnStock = Math.floor(r() * 500000);

    for (let k = days - 1; k >= 0; k--) {
      const day = new Date(now - k * 86400000).toISOString().slice(0, 10);
      const drift = 1 + Math.sin((days - k) / 11 + r() * 6) * 0.22;
      const stock = Math.max(0, Math.round(baseStock * drift));
      const price = +(basePrice * (1 + Math.sin((days - k) / 17) * 0.14)).toFixed(2);
      for (let s = 0; s < sellers; s++) {
        const share = s === 0 ? 0.6 : 0.4 / (sellers - 1 || 1);
        await q(
          `INSERT INTO offer_snapshot(part_id,captured_on,distributor,stock,lead_days,price_breaks,url)
           VALUES($1,$2,$3,$4,$5,$6,$7)
           ON CONFLICT (part_id,captured_on,distributor) DO UPDATE
             SET stock=EXCLUDED.stock, lead_days=EXCLUDED.lead_days, price_breaks=EXCLUDED.price_breaks`,
          [p.id, day, DISTRIBUTORS[s % DISTRIBUTORS.length], Math.round(stock * share), 182,
           JSON.stringify([{ qty: 1, usd: price }, { qty: 100, usd: +(price * 0.86).toFixed(2) },
                           { qty: 1000, usd: +(price * 0.74).toFixed(2) }]),
           'https://example.com/demo'],
        );
      }
      const cn: CnRow = {
        mpn: p.mpn, source: '演示数据', sellerCount: cnSellers, offerCount: cnOffers,
        stockTotal: cnStock, minCny: +(price * 6.67 * 1.6).toFixed(2), maxCny: +(price * 6.67 * 12).toFixed(2),
      };
      await q(
        `INSERT INTO cn_quote(part_id,captured_on,source,seller_count,offer_count,stock_total,price_min_cny,price_max_cny)
         VALUES($1,$2,$3,$4,$5,$6,$7,$8)
         ON CONFLICT (part_id,captured_on,source) DO UPDATE SET
           seller_count=EXCLUDED.seller_count, offer_count=EXCLUDED.offer_count,
           stock_total=EXCLUDED.stock_total, price_min_cny=EXCLUDED.price_min_cny, price_max_cny=EXCLUDED.price_max_cny`,
        [p.id, day, cn.source, cn.sellerCount, cn.offerCount, cn.stockTotal, cn.minCny, cn.maxCny],
      );
    }
    const hits = Math.floor(p.brand_prior * 300 * r());
    if (hits > 0) {
      await q(
        `INSERT INTO search_event(ts,q,part_id,ip_hash)
         SELECT now() - (random()*90 || ' days')::interval, $2, $1, 'demo'
         FROM generate_series(1,$3)`,
        [p.id, p.mpn, hits],
      );
    }
  }
  console.log(`demo data: ${parts.length} parts x ${days} days`);
}
EOF

cat > apps/api/src/jobs/collect.ts <<'EOF'
import { env, isDemo, today } from '../env.js';
import { q } from '../db.js';
import { fetchBatch, chunk } from '../providers/nexar.js';
import { importCsv, fetchLcsc, saveCn } from '../providers/cn.js';
import { refreshFx } from '../providers/fx.js';
import { generateDemo } from '../providers/demo.js';
import { sleep } from '../providers/http.js';

export async function collectAuth() {
  const d = today();
  const parts = await q<{ mpn: string }>(
    `SELECT mpn FROM part WHERE enabled ORDER BY brand_prior DESC, id LIMIT $1`, [env.PARTS_PER_NIGHT]);
  let ok = 0, fail = 0;
  for (const group of chunk(parts.map((p) => p.mpn), 20)) {
    try {
      for (const p of await fetchBatch(group)) {
        await q(`UPDATE part SET manufacturer=COALESCE(NULLIF($2,''),manufacturer), category=$3,
                 datasheet_url=COALESCE($4,datasheet_url) WHERE mpn=$1`,
          [p.mpn, p.manufacturer, p.category, p.datasheetUrl]);
        for (const o of p.offers) {
          await q(
            `INSERT INTO offer_snapshot(part_id,captured_on,distributor,stock,lead_days,price_breaks,url)
             SELECT id,$2,$3,$4,$5,$6,$7 FROM part WHERE mpn=$1
             ON CONFLICT (part_id,captured_on,distributor) DO UPDATE SET
               stock=EXCLUDED.stock, lead_days=EXCLUDED.lead_days,
               price_breaks=EXCLUDED.price_breaks, url=EXCLUDED.url`,
            [p.mpn, d, o.distributor, o.stock, o.leadDays, JSON.stringify(o.breaks), o.url]);
        }
        ok++;
      }
    } catch (e) {
      fail += group.length;
      console.error('[collect:auth]', (e as Error).message);
    }
    await sleep(1200);
  }
  console.log(`[collect:auth] ok=${ok} fail=${fail}`);
}

export async function collectCn() {
  const d = today();
  const csv = await importCsv();
  if (csv.length) await saveCn(csv, d);
  if (env.LCSC_ENABLED === 'true') {
    const hot = await q<{ mpn: string }>(
      `SELECT p.mpn FROM part p JOIN daily_stat s ON s.part_id=p.id
       WHERE s.d=(SELECT MAX(d) FROM daily_stat) ORDER BY s.hot_score DESC LIMIT 300`);
    const rows = [];
    for (const p of hot) { const r = await fetchLcsc(p.mpn); if (r) rows.push(r); }
    if (rows.length) await saveCn(rows, d);
    console.log(`[collect:cn] lcsc=${rows.length}`);
  }
  console.log(`[collect:cn] csv=${csv.length}`);
}

export async function runCollect() {
  if (isDemo()) { console.log('[collect] demo mode'); await generateDemo(90); }
  else { await collectAuth(); await collectCn(); }
  await refreshFx();
}
EOF

cat > apps/api/src/jobs/aggregate.ts <<'EOF'
import { q } from '../db.js';
import { today } from '../env.js';

export async function aggregate(d = today()) {
  await q(
    `WITH o AS (
       SELECT part_id, distributor, stock, lead_days, price_breaks
       FROM offer_snapshot WHERE captured_on = $1
     ), u AS (
       SELECT part_id, distributor, stock, lead_days,
         (SELECT (e->>'usd')::numeric FROM jsonb_array_elements(price_breaks) e ORDER BY (e->>'qty')::int ASC LIMIT 1) unit_usd,
         (SELECT (e->>'usd')::numeric FROM jsonb_array_elements(price_breaks) e ORDER BY (e->>'qty')::int DESC LIMIT 1) bulk_usd
       FROM o
     ), agg AS (
       SELECT part_id, SUM(stock) FILTER (WHERE stock>0) auth_stock,
              COUNT(*) FILTER (WHERE stock>0) auth_sellers,
              CEIL(MAX(COALESCE(lead_days,0))/7.0)::int lead_weeks
       FROM u GROUP BY part_id
     ), best AS (
       SELECT DISTINCT ON (part_id) part_id, unit_usd, bulk_usd, distributor
       FROM u WHERE stock>0 AND unit_usd IS NOT NULL ORDER BY part_id, unit_usd ASC
     )
     INSERT INTO daily_stat(part_id,d,lead_weeks,auth_stock,auth_sellers,min_usd,bulk_usd,top_distributor)
     SELECT a.part_id,$1,a.lead_weeks,COALESCE(a.auth_stock,0),COALESCE(a.auth_sellers,0),b.unit_usd,b.bulk_usd,b.distributor
     FROM agg a LEFT JOIN best b USING (part_id)
     ON CONFLICT (part_id,d) DO UPDATE SET
       lead_weeks=EXCLUDED.lead_weeks, auth_stock=EXCLUDED.auth_stock, auth_sellers=EXCLUDED.auth_sellers,
       min_usd=EXCLUDED.min_usd, bulk_usd=EXCLUDED.bulk_usd, top_distributor=EXCLUDED.top_distributor`, [d]);

  await q(
    `WITH c AS (
       SELECT part_id, SUM(offer_count) oc, SUM(seller_count) sc, SUM(stock_total) st,
              MIN(price_min_cny) mn, MAX(price_max_cny) mx,
              (ARRAY_AGG(source ORDER BY offer_count DESC))[1] src
       FROM cn_quote WHERE captured_on=$1 GROUP BY part_id
     )
     UPDATE daily_stat s SET cn_offer_count=c.oc, cn_seller_count=c.sc, cn_stock=c.st,
       cn_min_cny=c.mn, cn_max_cny=c.mx, cn_source=c.src
     FROM c WHERE s.part_id=c.part_id AND s.d=$1`, [d]);

  await q(
    `UPDATE daily_stat t SET price_change_pct = ROUND((t.min_usd-y.min_usd)/NULLIF(y.min_usd,0)*100,1)
     FROM LATERAL (
       SELECT min_usd FROM daily_stat WHERE part_id=t.part_id AND d<t.d AND min_usd IS NOT NULL ORDER BY d DESC LIMIT 1
     ) y WHERE t.d=$1 AND t.min_usd IS NOT NULL`, [d]);

  await q(
    `WITH s AS (
       SELECT part_id, SUM(EXP(-EXTRACT(EPOCH FROM (now()-ts))/86400/30)) w
       FROM search_event WHERE ts > now()-interval '90 days' AND part_id IS NOT NULL GROUP BY part_id
     )
     UPDATE daily_stat d SET search_90d = COALESCE(s.w,0)::int FROM s WHERE s.part_id=d.part_id AND d.d=$1`, [d]);

  await q(
    `WITH base AS (
       SELECT s.*, p.brand_prior, COALESCE(ABS(s.price_change_pct),0) volatility
       FROM daily_stat s JOIN part p ON p.id=s.part_id WHERE s.d=$1
     ), n AS (
       SELECT *,
         COALESCE(search_90d::numeric/NULLIF(MAX(search_90d) OVER (),0),0) ns,
         COALESCE(LN(1+cn_offer_count)/NULLIF(MAX(LN(1+cn_offer_count)) OVER (),0),0) nc,
         COALESCE(LN(1+auth_stock)/NULLIF(MAX(LN(1+auth_stock)) OVER (),0),0) na,
         COALESCE(LEAST(volatility,50)/50.0,0) nv
       FROM base
     )
     UPDATE daily_stat d SET hot_score = ROUND((0.40*n.ns+0.20*n.nc+0.15*n.na+0.15*n.nv+0.10*n.brand_prior)*1000,2)
     FROM n WHERE d.part_id=n.part_id AND d.d=$1`, [d]);

  const r = await q<{ c: string }>(`SELECT COUNT(*)::text c FROM daily_stat WHERE d=$1`, [d]);
  console.log(`[aggregate] ${d} rows=${r[0].c}`);
}
EOF

cat > apps/api/src/jobs/radar.ts <<'EOF'
import { q } from '../db.js';
import { today } from '../env.js';

export async function radar(d = today()) {
  await q(
    `WITH pair AS (
       SELECT t.part_id, t.d, t.auth_stock, y.auth_stock prev_stock
       FROM daily_stat t
       JOIN LATERAL (SELECT auth_stock FROM daily_stat WHERE part_id=t.part_id AND d<t.d ORDER BY d DESC LIMIT 1) y ON TRUE
       WHERE t.d=$1
     )
     INSERT INTO radar_event(part_id,d,kind,delta,detail)
     SELECT part_id,d,'stock_drop',ROUND((auth_stock-prev_stock)::numeric/NULLIF(prev_stock,0)*100,1),
            '授权库存 '||prev_stock||' → '||auth_stock
     FROM pair WHERE prev_stock>100 AND auth_stock<prev_stock*0.7
     ON CONFLICT (part_id,d,kind) DO NOTHING`, [d]);

  await q(
    `INSERT INTO radar_event(part_id,d,kind,delta,detail)
     SELECT part_id,d,'price_jump',price_change_pct,'最低授权价日涨幅 '||price_change_pct||'%'
     FROM daily_stat WHERE d=$1 AND price_change_pct>=15
     ON CONFLICT (part_id,d,kind) DO NOTHING`, [d]);

  await q(
    `INSERT INTO radar_event(part_id,d,kind,delta,detail)
     SELECT t.part_id,t.d,'lead_up',(t.lead_weeks-y.lead_weeks),
            '工厂交期 '||y.lead_weeks||' → '||t.lead_weeks||' 周'
     FROM daily_stat t
     JOIN LATERAL (SELECT lead_weeks FROM daily_stat WHERE part_id=t.part_id AND d<t.d ORDER BY d DESC LIMIT 1) y ON TRUE
     WHERE t.d=$1 AND t.lead_weeks-y.lead_weeks>=4
     ON CONFLICT (part_id,d,kind) DO NOTHING`, [d]);

  console.log('[radar] done');
}
EOF

cat > apps/api/src/repo.ts <<'EOF'
import { q, one } from './db.js';
import { CATEGORY_LABEL, type PartStat, type PartDetail, type RadarItem } from '@iccp/shared';

const SELECT_STAT = `
  p.mpn, p.manufacturer, p.category, p.datasheet_url,
  s.lead_weeks, s.auth_stock, s.auth_sellers, s.min_usd, s.bulk_usd,
  s.top_distributor, s.price_change_pct,
  s.cn_offer_count, s.cn_seller_count, s.cn_stock, s.cn_min_cny, s.cn_max_cny, s.cn_source,
  s.search_90d, s.hot_score, ao.d AS auth_date, co.d AS cn_date,
  COALESCE(sp.series,'{}') AS stock_90d`;

const JOINS = `
  FROM daily_stat s
  JOIN part p ON p.id=s.part_id
  LEFT JOIN LATERAL (SELECT MAX(captured_on) d FROM offer_snapshot WHERE part_id=p.id) ao ON TRUE
  LEFT JOIN LATERAL (SELECT MAX(captured_on) d FROM cn_quote WHERE part_id=p.id) co ON TRUE
  LEFT JOIN LATERAL (
    SELECT ARRAY_AGG(auth_stock ORDER BY d) series
    FROM (SELECT d, auth_stock FROM daily_stat WHERE part_id=p.id ORDER BY d DESC LIMIT 90) t
  ) sp ON TRUE`;

function map(r: any): PartStat {
  return {
    mpn: r.mpn, manufacturer: r.manufacturer, category: r.category,
    categoryLabel: CATEGORY_LABEL[r.category] ?? r.category,
    leadWeeks: r.lead_weeks, datasheetUrl: r.datasheet_url,
    authStock: r.auth_stock ?? 0, authSellers: r.auth_sellers ?? 0,
    minUsd: r.min_usd == null ? null : Number(r.min_usd),
    bulkUsd: r.bulk_usd == null ? null : Number(r.bulk_usd),
    topDistributor: r.top_distributor,
    priceChangePct: r.price_change_pct == null ? null : Number(r.price_change_pct),
    cnOfferCount: r.cn_offer_count ?? 0, cnSellerCount: r.cn_seller_count ?? 0, cnStock: r.cn_stock ?? 0,
    cnMinCny: r.cn_min_cny == null ? null : Number(r.cn_min_cny),
    cnMaxCny: r.cn_max_cny == null ? null : Number(r.cn_max_cny),
    cnSource: r.cn_source, search90d: r.search_90d ?? 0, hotScore: Number(r.hot_score ?? 0),
    authDate: r.auth_date ? String(r.auth_date).slice(0, 10) : null,
    cnDate: r.cn_date ? String(r.cn_date).slice(0, 10) : null,
    stock90d: (r.stock_90d ?? []).map(Number),
  };
}

const ORDER: Record<string, string> = {
  hot: 's.hot_score DESC', stock: 's.auth_stock DESC',
  price: 's.min_usd ASC NULLS LAST', change: 's.price_change_pct DESC NULLS LAST',
};

export async function latestDate(): Promise<string | null> {
  return (await one<{ d: string }>(`SELECT MAX(d)::text d FROM daily_stat`))?.d ?? null;
}

export async function getHot(o: { category?: string; sort?: string; q?: string; limit?: number }) {
  const d = await latestDate();
  if (!d) return [];
  const params: any[] = [d];
  let where = `WHERE s.d=$1`;
  if (o.category && o.category !== 'all') { params.push(o.category); where += ` AND p.category=$${params.length}`; }
  if (o.q) { params.push(`%${o.q}%`); where += ` AND (p.mpn ILIKE $${params.length} OR p.manufacturer ILIKE $${params.length})`; }
  params.push(Math.min(o.limit ?? 60, 200));
  return (await q(`SELECT ${SELECT_STAT} ${JOINS} ${where} ORDER BY ${ORDER[o.sort ?? 'hot'] ?? ORDER.hot} LIMIT $${params.length}`, params)).map(map);
}

export async function getPart(mpn: string): Promise<PartDetail | null> {
  const d = await latestDate();
  if (!d) return null;
  const row = await one(`SELECT ${SELECT_STAT} ${JOINS} WHERE s.d=$1 AND p.mpn ILIKE $2`, [d, mpn]);
  if (!row) return null;
  const offers = await q(
    `SELECT o.distributor,o.stock,o.lead_days,o.price_breaks,o.url FROM offer_snapshot o JOIN part p ON p.id=o.part_id
     WHERE p.mpn ILIKE $1 AND o.captured_on=(SELECT MAX(captured_on) FROM offer_snapshot WHERE part_id=p.id)
     ORDER BY o.stock DESC`, [mpn]);
  const hist = await q(
    `SELECT s.d::text,s.min_usd,s.auth_stock FROM daily_stat s JOIN part p ON p.id=s.part_id
     WHERE p.mpn ILIKE $1 ORDER BY s.d DESC LIMIT 90`, [mpn]);
  return {
    ...map(row),
    offers: offers.map((o) => ({ distributor: o.distributor, stock: o.stock, leadDays: o.lead_days, breaks: o.price_breaks ?? [], url: o.url })),
    priceHistory: hist.reverse().map((h) => ({ d: h.d, minUsd: h.min_usd == null ? null : Number(h.min_usd), authStock: h.auth_stock })),
  };
}

export async function getBrand(slug: string) {
  const alias: Record<string, string> = { ti: 'TI', adi: 'ADI', st: 'ST', infineon: 'Infineon', microchip: 'Microchip', nxp: 'NXP', mps: 'MPS' };
  const name = alias[slug.toLowerCase()] ?? slug;
  const d = await latestDate();
  if (!d) return { name, items: [] as PartStat[] };
  const rows = await q(
    `SELECT ${SELECT_STAT} ${JOINS} WHERE s.d=$1 AND p.manufacturer ILIKE $2 AND s.auth_stock>0
     ORDER BY s.price_change_pct ASC NULLS LAST, s.auth_stock DESC LIMIT 100`, [d, `%${name}%`]);
  return { name, items: rows.map(map) };
}

export async function getRadar(limit = 80): Promise<RadarItem[]> {
  const rows = await q(
    `SELECT p.mpn,p.manufacturer,r.kind,r.detail,r.delta,r.d::text FROM radar_event r JOIN part p ON p.id=r.part_id
     ORDER BY r.d DESC, ABS(r.delta) DESC LIMIT $1`, [limit]);
  return rows.map((r) => ({ ...r, delta: Number(r.delta) })) as RadarItem[];
}

export async function categoryCounts() {
  const d = await latestDate();
  if (!d) return [];
  return q<{ key: string; count: number }>(
    `SELECT p.category key, COUNT(*)::int count FROM daily_stat s JOIN part p ON p.id=s.part_id WHERE s.d=$1 GROUP BY p.category`, [d]);
}

export async function logSearch(text: string, ipHash: string) {
  const p = await one<{ id: number }>(`SELECT id FROM part WHERE mpn ILIKE $1 LIMIT 1`, [text]);
  await q(`INSERT INTO search_event(q,part_id,ip_hash) VALUES($1,$2,$3)`, [text, p?.id ?? null, ipHash]);
}
EOF

cat > apps/api/src/cache.ts <<'EOF'
import Redis from 'ioredis';
import { env } from './env.js';

const redis = new Redis(env.REDIS_URL, { maxRetriesPerRequest: 2 });
redis.on('error', (e) => console.error('[redis]', e.message));
const inflight = new Map<string, Promise<any>>();

export async function swr<T>(key: string, ttl: number, loader: () => Promise<T>): Promise<T> {
  const k = `c:${key}`;
  let snap: { at: number; data: T } | null = null;
  try { const raw = await redis.get(k); if (raw) snap = JSON.parse(raw); } catch {}
  if (snap && Date.now() - snap.at < ttl * 1000) return snap.data;

  if (!inflight.has(key)) {
    const p = (async () => {
      try {
        const data = await loader();
        await redis.set(k, JSON.stringify({ at: Date.now(), data }), 'EX', Math.max(ttl * 12, 3600));
        return data;
      } catch (e) { if (snap) return snap.data; throw e; }
      finally { inflight.delete(key); }
    })();
    inflight.set(key, p);
  }
  if (snap) return snap.data;
  return inflight.get(key)!;
}
EOF

cat > apps/api/src/server.ts <<'EOF'
import Fastify from 'fastify';
import cors from '@fastify/cors';
import rateLimit from '@fastify/rate-limit';
import { createHash } from 'node:crypto';
import { env, isDemo } from './env.js';
import { swr } from './cache.js';
import * as repo from './repo.js';
import { getFx } from './providers/fx.js';
import { CATEGORIES, DATA_DISCLAIMER } from '@iccp/shared';

const app = Fastify({ logger: { level: 'info' }, trustProxy: true });
await app.register(cors, { origin: true });
await app.register(rateLimit, { max: 120, timeWindow: '1 minute' });

app.get('/healthz', async () => ({ ok: true, mode: env.DATA_MODE }));

app.get('/api/meta', async () => swr('meta', 60, async () => {
  const [counts, fx, d] = await Promise.all([repo.categoryCounts(), getFx(), repo.latestDate()]);
  const m = new Map(counts.map((c) => [c.key, c.count]));
  const categories = CATEGORIES.map((c) => ({ key: c.key, label: c.label, count: m.get(c.key) ?? 0 }));
  return {
    siteName: process.env.NEXT_PUBLIC_SITE_NAME ?? '元器件热搜行情',
    demo: isDemo(), fx, categories,
    total: categories.reduce((s, c) => s + c.count, 0),
    latestDate: d, disclaimer: DATA_DISCLAIMER,
  };
}));

app.get('/api/hot', async (req) => {
  const { category = 'all', sort = 'hot', q = '', limit = '60' } = req.query as Record<string, string>;
  return swr(`hot:${category}:${sort}:${q}:${limit}`, env.CACHE_TTL,
    () => repo.getHot({ category, sort, q, limit: Number(limit) }));
});

app.get('/api/part/:mpn', async (req, rep) => {
  const mpn = (req.params as any).mpn as string;
  const data = await swr(`part:${mpn}`, env.CACHE_TTL, () => repo.getPart(mpn));
  if (!data) return rep.code(404).send({ error: 'not found' });
  return data;
});

app.get('/api/brand/:slug', async (req) => {
  const slug = (req.params as any).slug as string;
  return swr(`brand:${slug}`, env.CACHE_TTL, () => repo.getBrand(slug));
});

app.get('/api/radar', async () => swr('radar', 300, () => repo.getRadar(80)));
app.get('/api/fx', async () => getFx());

app.post('/api/search', async (req) => {
  const text = String((req.body as any)?.q ?? '').trim().slice(0, 64);
  if (!text) return { ok: false };
  const ipHash = createHash('sha256').update(String(req.ip)).digest('hex').slice(0, 16);
  await repo.logSearch(text, ipHash);
  return { ok: true };
});

app.listen({ host: '0.0.0.0', port: env.PORT })
  .then(() => console.log(`api on :${env.PORT} mode=${env.DATA_MODE}`));
EOF

cat > apps/api/src/cli.ts <<'EOF'
import { pool } from './db.js';
import { runCollect } from './jobs/collect.js';
import { aggregate } from './jobs/aggregate.js';
import { radar } from './jobs/radar.js';
import { generateDemo } from './providers/demo.js';
import { refreshFx } from './providers/fx.js';

const cmd = process.argv[2] ?? 'collect';

async function main() {
  if (cmd === 'demo') { await generateDemo(90); await refreshFx(); }
  else await runCollect();
  await aggregate();
  await radar();
  await pool.end();
  console.log('cli done:', cmd);
}
main().catch((e) => { console.error(e); process.exit(1); });
EOF

cat > apps/api/src/worker.ts <<'EOF'
import cron from 'node-cron';
import { env } from './env.js';
import { q, pool } from './db.js';
import { runCollect } from './jobs/collect.js';
import { aggregate } from './jobs/aggregate.js';
import { radar } from './jobs/radar.js';
import { refreshFx } from './providers/fx.js';

const once = process.argv.includes('--once');

async function pipeline() {
  const t = Date.now();
  try {
    await runCollect(); await aggregate(); await radar();
    console.log(`[pipeline] ${((Date.now() - t) / 1000).toFixed(1)}s`);
  } catch (e) { console.error('[pipeline] failed', e); }
}

async function boot() {
  const r = await q<{ c: string }>(`SELECT COUNT(*)::text c FROM daily_stat`);
  if (r[0].c === '0') { console.log('[boot] empty db, run once'); await pipeline(); }
  if (once) { await pool.end(); return; }
  cron.schedule('0 2 * * *', pipeline, { timezone: env.TZ });
  cron.schedule('50 3 * * *', () => refreshFx(), { timezone: env.TZ });
  cron.schedule('*/30 * * * *', async () => {
    const x = await q<{ c: string }>(`SELECT COUNT(*)::text c FROM daily_stat WHERE d=CURRENT_DATE`);
    if (x[0].c === '0') console.warn('[health] 今日无数据，请检查采集任务');
  }, { timezone: env.TZ });
  console.log('worker scheduled');
}
boot();
EOF

cat > apps/api/data/cn-quotes.csv <<'EOF'
mpn,source,seller_count,offer_count,stock_total,price_min_cny,price_max_cny
EOF

# ============ web ============
cat > apps/web/package.json <<'EOF'
{
  "name": "@iccp/web",
  "version": "1.0.0",
  "private": true,
  "scripts": {
    "dev": "next dev -p 3000",
    "build": "next build",
    "start": "next start -p 3000"
  },
  "dependencies": {
    "@iccp/shared": "*",
    "clsx": "^2.1.1",
    "lucide-react": "^0.460.0",
    "next": "^14.2.35",
    "react": "18.3.1",
    "react-dom": "18.3.1",
    "swr": "^2.2.5"
  },
  "devDependencies": {
    "@types/node": "^22.9.0",
    "@types/react": "^18.3.12",
    "@types/react-dom": "^18.3.1",
    "autoprefixer": "^10.4.20",
    "postcss": "^8.4.49",
    "tailwindcss": "^3.4.15",
    "typescript": "^5.6.3"
  }
}
EOF

cat > apps/web/tsconfig.json <<'EOF'
{
  "compilerOptions": {
    "target": "ES2022",
    "lib": ["dom", "dom.iterable", "ES2022"],
    "allowJs": true, "skipLibCheck": true, "strict": true, "noEmit": true,
    "esModuleInterop": true, "module": "esnext", "moduleResolution": "bundler",
    "resolveJsonModule": true, "isolatedModules": true, "jsx": "preserve",
    "incremental": true, "plugins": [{ "name": "next" }],
    "paths": { "@/*": ["./*"] }
  },
  "include": ["next-env.d.ts", "**/*.ts", "**/*.tsx", ".next/types/**/*.ts"],
  "exclude": ["node_modules"]
}
EOF

cat > apps/web/next-env.d.ts <<'EOF'
/// <reference types="next" />
/// <reference types="next/image-types/global" />
EOF

cat > apps/web/next.config.mjs <<'EOF'
import path from 'node:path';
import { fileURLToPath } from 'node:url';
const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '../..');
/** @type {import('next').NextConfig} */
export default {
  output: 'standalone',
  transpilePackages: ['@iccp/shared'],
  experimental: { outputFileTracingRoot: root },
  poweredByHeader: false,
  reactStrictMode: true,
};
EOF

cat > apps/web/postcss.config.mjs <<'EOF'
export default { plugins: { tailwindcss: {}, autoprefixer: {} } };
EOF

cat > apps/web/tailwind.config.ts <<'EOF'
import type { Config } from 'tailwindcss';
export default {
  darkMode: 'class',
  content: ['./app/**/*.{ts,tsx}', './components/**/*.{ts,tsx}'],
  theme: {
    extend: {
      colors: { brand: { DEFAULT: '#6d28d9', soft: '#f5f3ff', dark: '#4c1d95' }, ink: '#1f2937' },
      fontFamily: { sans: ['system-ui', '-apple-system', 'Segoe UI', 'PingFang SC', 'Microsoft YaHei', 'sans-serif'] },
    },
  },
  plugins: [],
} satisfies Config;
EOF

cat > apps/web/Dockerfile <<'EOF'
FROM node:20-alpine AS build
WORKDIR /repo
COPY package.json tsconfig.base.json ./
COPY packages/shared ./packages/shared
COPY apps/web ./apps/web
RUN npm install --no-package-lock
ENV NEXT_TELEMETRY_DISABLED=1
RUN npm -w @iccp/web run build

FROM node:20-alpine AS runtime
WORKDIR /app
ENV NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 PORT=3000 HOSTNAME=0.0.0.0
COPY --from=build /repo/apps/web/.next/standalone ./
COPY --from=build /repo/apps/web/.next/static ./apps/web/.next/static
EXPOSE 3000
CMD ["node", "apps/web/server.js"]
EOF

cat > apps/web/app/globals.css <<'EOF'
@tailwind base;
@tailwind components;
@tailwind utilities;

:root { color-scheme: light; }
.dark { color-scheme: dark; }
body { @apply bg-slate-50 text-ink antialiased; }
.dark body { @apply bg-slate-950 text-slate-100; }
.card { @apply rounded-lg border border-slate-200 bg-white p-4 shadow-sm; }
.dark .card { @apply border-slate-800 bg-slate-900; }
.btn { @apply inline-flex items-center gap-1 rounded border px-3 py-1.5 text-xs font-medium transition; }
.btn-primary { @apply border-brand bg-brand text-white hover:bg-brand-dark; }
.btn-ghost { @apply border-slate-300 text-slate-700 hover:bg-slate-100; }
.dark .btn-ghost { @apply border-slate-700 text-slate-300 hover:bg-slate-800; }
.muted { @apply text-slate-500; }
.dark .muted { @apply text-slate-400; }
.tab { @apply rounded border px-3 py-1.5 text-sm transition; }
.tab-on { @apply border-brand bg-brand-soft text-brand-dark font-medium; }
.dark .tab-on { @apply bg-brand-dark/30 text-violet-200 border-violet-500; }
.tab-off { @apply border-slate-200 hover:bg-slate-100; }
.dark .tab-off { @apply border-slate-800 hover:bg-slate-800; }
EOF

cat > apps/web/lib/api.ts <<'EOF'
import type { Meta, PartStat, PartDetail, RadarItem } from '@iccp/shared';

const BASE = typeof window === 'undefined' ? (process.env.API_INTERNAL ?? 'http://localhost:3001') : '';

async function j<T>(path: string, revalidate = 60): Promise<T> {
  const res = await fetch(`${BASE}${path}`, { next: { revalidate } } as RequestInit);
  if (!res.ok) throw new Error(`${path} -> ${res.status}`);
  return res.json();
}

export const getMeta = () => j<Meta>('/api/meta', 60);
export const getHot = (category = 'all', sort = 'hot', q = '', limit = 60) =>
  j<PartStat[]>(`/api/hot?category=${category}&sort=${sort}&q=${encodeURIComponent(q)}&limit=${limit}`, 60);
export const getPart = (mpn: string) => j<PartDetail>(`/api/part/${encodeURIComponent(mpn)}`, 300);
export const getBrand = (slug: string) => j<{ name: string; items: PartStat[] }>(`/api/brand/${slug}`, 300);
export const getRadar = () => j<RadarItem[]>('/api/radar', 300);
export const clientFetcher = (u: string) => fetch(u).then((r) => r.json());
EOF

cat > apps/web/lib/store.ts <<'EOF'
'use client';
export interface WatchItem { mpn: string; manufacturer: string; addedAt: number }
export interface AlertRule { id: string; mpn: string; type: 'price_below' | 'stock_above' | 'lead_below'; value: number; createdAt: number }
export interface Memo { id: string; mpn: string; qty: number; note: string; createdAt: number }

const K = { watch: 'iccp:watch', alert: 'iccp:alerts', memo: 'iccp:memos' };

function read<T>(k: string): T[] {
  if (typeof window === 'undefined') return [];
  try { return JSON.parse(localStorage.getItem(k) ?? '[]'); } catch { return []; }
}
function write<T>(k: string, v: T[]) {
  localStorage.setItem(k, JSON.stringify(v.slice(0, 3000)));
  window.dispatchEvent(new Event('iccp-store'));
}

export const getWatch = () => read<WatchItem>(K.watch);
export const isWatched = (mpn: string) => getWatch().some((w) => w.mpn === mpn);
export function toggleWatch(it: Omit<WatchItem, 'addedAt'>) {
  const cur = getWatch();
  const i = cur.findIndex((w) => w.mpn === it.mpn);
  i >= 0 ? cur.splice(i, 1) : cur.unshift({ ...it, addedAt: Date.now() });
  write(K.watch, cur);
  return i < 0;
}

export const getAlerts = () => read<AlertRule>(K.alert);
export function addAlert(r: Omit<AlertRule, 'id' | 'createdAt'>) {
  const cur = getAlerts();
  cur.unshift({ ...r, id: crypto.randomUUID(), createdAt: Date.now() });
  write(K.alert, cur);
}
export const removeAlert = (id: string) => write(K.alert, getAlerts().filter((a) => a.id !== id));

export const getMemos = () => read<Memo>(K.memo);
export function addMemo(m: Omit<Memo, 'id' | 'createdAt'>) {
  const cur = getMemos();
  cur.unshift({ ...m, id: crypto.randomUUID(), createdAt: Date.now() });
  write(K.memo, cur);
}
export const removeMemo = (id: string) => write(K.memo, getMemos().filter((m) => m.id !== id));

function download(name: string, content: string, type: string) {
  const url = URL.createObjectURL(new Blob([content], { type }));
  const a = Object.assign(document.createElement('a'), { href: url, download: name });
  a.click(); URL.revokeObjectURL(url);
}
export function exportAll() {
  download('iccp-backup.json', JSON.stringify({ exportedAt: new Date().toISOString(), watch: getWatch(), alerts: getAlerts(), memos: getMemos() }, null, 2), 'application/json');
}
export function exportWatchCsv() {
  const rows = [['mpn', 'manufacturer', 'addedAt'], ...getWatch().map((w) => [w.mpn, w.manufacturer, new Date(w.addedAt).toISOString()])];
  download('iccp-watchlist.csv', rows.map((r) => r.join(',')).join('\n'), 'text/csv');
}
export function importAll(file: File) {
  const fr = new FileReader();
  fr.onload = () => {
    try {
      const d = JSON.parse(String(fr.result));
      if (d.watch) write(K.watch, d.watch);
      if (d.alerts) write(K.alert, d.alerts);
      if (d.memos) write(K.memo, d.memos);
      alert('导入完成');
    } catch { alert('文件格式不正确'); }
  };
  fr.readAsText(file);
}
EOF

cat > apps/web/app/api/\[...path\]/route.ts <<'EOF'
import { NextRequest, NextResponse } from 'next/server';
const API = process.env.API_INTERNAL ?? 'http://localhost:3001';

async function proxy(req: NextRequest, params: { path: string[] }) {
  const url = `${API}/api/${params.path.join('/')}${req.nextUrl.search}`;
  const init: RequestInit = {
    method: req.method,
    headers: { 'content-type': 'application/json', 'x-forwarded-for': req.headers.get('x-real-ip') ?? '' },
    cache: 'no-store',
  };
  if (req.method === 'POST') init.body = await req.text();
  const r = await fetch(url, init);
  return new NextResponse(await r.text(), {
    status: r.status,
    headers: { 'content-type': r.headers.get('content-type') ?? 'application/json' },
  });
}
export async function GET(req: NextRequest, { params }: { params: { path: string[] } }) { return proxy(req, params); }
export async function POST(req: NextRequest, { params }: { params: { path: string[] } }) { return proxy(req, params); }
EOF

cat > apps/web/components/Providers.tsx <<'EOF'
'use client';
import { createContext, useContext, useEffect, useState } from 'react';

interface Ctx { currency: 'USD' | 'CNY'; setCurrency: (c: 'USD' | 'CNY') => void; fx: number; dark: boolean; toggleDark: () => void }
const C = createContext<Ctx>({ currency: 'USD', setCurrency: () => {}, fx: 7.1, dark: false, toggleDark: () => {} });
export const useApp = () => useContext(C);

export default function Providers({ fx, children }: { fx: number; children: React.ReactNode }) {
  const [currency, setCurrency] = useState<'USD' | 'CNY'>('USD');
  const [dark, setDark] = useState(false);
  useEffect(() => {
    const c = localStorage.getItem('iccp:currency') as 'USD' | 'CNY' | null;
    if (c) setCurrency(c);
    const d = localStorage.getItem('iccp:dark') === '1';
    setDark(d);
    document.documentElement.classList.toggle('dark', d);
  }, []);
  return (
    <C.Provider value={{
      currency,
      setCurrency: (c) => { setCurrency(c); localStorage.setItem('iccp:currency', c); },
      fx, dark,
      toggleDark: () => {
        const n = !dark; setDark(n);
        localStorage.setItem('iccp:dark', n ? '1' : '0');
        document.documentElement.classList.toggle('dark', n);
      },
    }}>{children}</C.Provider>
  );
}
EOF

cat > apps/web/components/TopNav.tsx <<'EOF'
'use client';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { Moon, Sun } from 'lucide-react';
import clsx from 'clsx';
import { useApp } from './Providers';

const NAV = [
  { href: '/hot', label: '当下热搜' },
  { href: '/watchlist', label: '关注清单' },
  { href: '/radar', label: '电子雷达' },
  { href: '/brand/ti', label: 'TI 抢料王' },
  { href: '/brand/adi', label: 'ADI 抢料王' },
  { href: '/about', label: '数据说明' },
];

export default function TopNav({ fx, fxDate }: { fx: number; fxDate: string }) {
  const path = usePathname();
  const { currency, setCurrency, dark, toggleDark } = useApp();
  return (
    <header className="sticky top-0 z-30 bg-brand-dark text-white">
      <div className="mx-auto flex max-w-7xl flex-wrap items-center gap-3 px-4 py-2 text-xs">
        <span className="font-semibold">授权代理行情</span>
        <select value={currency} onChange={(e) => setCurrency(e.target.value as 'USD' | 'CNY')}
          className="rounded bg-white/10 px-2 py-1 outline-none" aria-label="币种">
          <option value="USD">USD</option><option value="CNY">CNY</option>
        </select>
        <span className="opacity-80">1U = {fx.toFixed(4)}¥ · {fxDate}</span>
        <button onClick={toggleDark} className="ml-auto rounded p-1 hover:bg-white/10" aria-label="切换暗色">
          {dark ? <Sun className="h-4 w-4" /> : <Moon className="h-4 w-4" />}
        </button>
      </div>
      <nav className="mx-auto flex max-w-7xl gap-1 overflow-x-auto px-4 pb-2">
        {NAV.map((n) => (
          <Link key={n.href} href={n.href}
            className={clsx('whitespace-nowrap rounded px-3 py-1.5 text-sm',
              path?.startsWith(n.href) ? 'bg-white/15 font-medium' : 'hover:bg-white/10')}>
            {n.label}
          </Link>
        ))}
      </nav>
    </header>
  );
}
EOF

cat > apps/web/components/Sparkline.tsx <<'EOF'
export default function Sparkline({ data, className = '' }: { data: number[]; className?: string }) {
  if (!data?.length) return <div className={className} />;
  const w = 160, h = 32;
  const max = Math.max(...data, 1), min = Math.min(...data, 0);
  const span = max - min || 1;
  const pts = data.map((v, i) => `${((i / Math.max(data.length - 1, 1)) * w).toFixed(1)},${(h - ((v - min) / span) * (h - 4) - 2).toFixed(1)}`);
  return (
    <svg viewBox={`0 0 ${w} ${h}`} className={className} role="img" aria-label="近90天库存走势">
      <polyline points={pts.join(' ')} fill="none" stroke="currentColor" strokeWidth="1.5" />
    </svg>
  );
}
EOF

cat > apps/web/components/PartCard.tsx <<'EOF'
'use client';
import Link from 'next/link';
import { useEffect, useState } from 'react';
import { Star, Bell } from 'lucide-react';
import clsx from 'clsx';
import { fmtInt, fmtWan, fmtMoney, fmtPct, type PartStat } from '@iccp/shared';
import { useApp } from './Providers';
import Sparkline from './Sparkline';
import { isWatched, toggleWatch, addAlert } from '@/lib/store';

export default function PartCard({ p, rank }: { p: PartStat; rank: number }) {
  const { currency, fx } = useApp();
  const [watched, setWatched] = useState(false);
  useEffect(() => {
    const sync = () => setWatched(isWatched(p.mpn));
    sync();
    window.addEventListener('iccp-store', sync);
    return () => window.removeEventListener('iccp-store', sync);
  }, [p.mpn]);

  const money = (v: number | null) => fmtMoney(v, currency, fx);

  function onAlert() {
    const input = prompt(`为 ${p.mpn} 设置降价监控：低于多少美元时提醒？`, String(p.minUsd ?? 1));
    const v = Number(input);
    if (input && Number.isFinite(v) && v > 0) {
      addAlert({ mpn: p.mpn, type: 'price_below', value: v });
      alert('已保存到本机监控清单（关注清单页查看）');
    }
  }

  return (
    <article className="card flex flex-col">
      <header className="flex items-baseline gap-2">
        <span className="text-xs muted">#{rank}</span>
        <Link href={`/part/${encodeURIComponent(p.mpn)}`} className="font-semibold hover:text-brand hover:underline">{p.mpn}</Link>
        <button className="ml-auto muted hover:text-brand" aria-label="加入关注"
          onClick={() => toggleWatch({ mpn: p.mpn, manufacturer: p.manufacturer })}>
          <Star className={clsx('h-4 w-4', watched && 'fill-amber-400 text-amber-500')} />
        </button>
      </header>
      <p className="mt-1 text-xs muted">
        {p.manufacturer} · {p.categoryLabel}{p.leadWeeks ? ` · Factory Lead Time: ${p.leadWeeks} Weeks` : ''}
      </p>
      <dl className="mt-3 space-y-1.5 text-xs">
        <Row label="授权代理">合计库存 <b>{fmtInt(p.authStock)}</b> · <b>{p.authSellers}</b> 家有货</Row>
        <Row label="授权价">
          最低 <b>{money(p.minUsd)}</b>
          {p.priceChangePct != null && (
            <span className={clsx('ml-1', p.priceChangePct > 0 ? 'text-emerald-600' : 'text-red-500')}>{fmtPct(p.priceChangePct)}</span>
          )}
          {' '}· 批量 {money(p.bulkUsd)}{p.topDistributor ? ` · ${p.topDistributor}` : ''}
        </Row>
        <Row label="中国市场">
          {p.cnOfferCount} 条报价
          {p.cnMinCny != null && ` · ¥${p.cnMinCny}–${p.cnMaxCny}`}
          {p.cnSource && ` · ${p.cnSource} ${p.cnSellerCount} 家`}
          {' '}· 合计 {fmtWan(p.cnStock)} · 本站近 90 天搜索 {fmtWan(p.search90d)} 次
        </Row>
      </dl>
      <div className="mt-3 flex items-center gap-2">
        <Sparkline data={p.stock90d} className="h-8 w-40 text-brand" />
        <span className="text-[11px] muted">近 90 天授权库存</span>
      </div>
      <p className="mt-3 text-[11px] muted">数据时间：授权代理 {p.authDate ?? '—'} · 中国市场 {p.cnDate ?? '—'}</p>
      <div className="mt-3 flex flex-wrap gap-2">
        <Link href={`/part/${encodeURIComponent(p.mpn)}`} className="btn btn-primary">看完整数据</Link>
        <button className="btn btn-ghost" onClick={() => toggleWatch({ mpn: p.mpn, manufacturer: p.manufacturer })}>
          {watched ? '取消关注' : '加入关注'}
        </button>
        <button className="btn btn-ghost" onClick={onAlert}><Bell className="h-3 w-3" />设监控</button>
        <Link href={`/brand/${p.manufacturer.toLowerCase()}`} className="btn btn-ghost">加进 {p.manufacturer} 抢料王</Link>
      </div>
    </article>
  );
}

function Row({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div className="flex gap-2">
      <dt className="w-16 shrink-0 muted">{label}</dt>
      <dd className="flex-1 leading-relaxed">{children}</dd>
    </div>
  );
}
EOF

cat > apps/web/components/HotBoard.tsx <<'EOF'
'use client';
import { useState } from 'react';
import useSWR from 'swr';
import clsx from 'clsx';
import { CATEGORIES, SORTS, type Meta, type PartStat } from '@iccp/shared';
import PartCard from './PartCard';
import { clientFetcher } from '@/lib/api';

export default function HotBoard({ initial, meta }: { initial: PartStat[]; meta: Meta }) {
  const [cat, setCat] = useState('all');
  const [sort, setSort] = useState('hot');
  const [q, setQ] = useState('');
  const [input, setInput] = useState('');

  const key = `/api/hot?category=${cat}&sort=${sort}&q=${encodeURIComponent(q)}&limit=60`;
  const { data = initial, isLoading } = useSWR<PartStat[]>(key, clientFetcher, {
    fallbackData: cat === 'all' && sort === 'hot' && !q ? initial : undefined,
    refreshInterval: 300_000, keepPreviousData: true,
  });

  function submit(e: React.FormEvent) {
    e.preventDefault(); setQ(input);
    if (input.trim()) fetch('/api/search', { method: 'POST', body: JSON.stringify({ q: input.trim() }) });
  }
  const counts = new Map(meta.categories.map((c) => [c.key, c.count]));

  return (
    <>
      {meta.demo && (
        <div className="mb-3 rounded border border-amber-300 bg-amber-50 px-3 py-2 text-xs text-amber-800 dark:bg-amber-900/20 dark:text-amber-200">
          当前为 <b>演示数据</b>（DATA_MODE=demo），数值由程序合成，仅用于验证功能。配置 Nexar Key 并设置 DATA_MODE=live 后即为真实采集数据。
        </div>
      )}
      <div className="rounded border border-violet-200 bg-brand-soft px-3 py-2 text-xs text-brand-dark dark:border-violet-800 dark:bg-violet-950/40 dark:text-violet-200">
        数据为每日定时采集的公开样本，全部型号免费开放、无查询次数限制；价格与库存以供应商页面为准。
      </div>
      <div className="mt-4 flex flex-wrap items-center gap-2">
        <button className={clsx('tab', cat === 'all' ? 'tab-on' : 'tab-off')} onClick={() => setCat('all')}>全部 {meta.total}</button>
        {CATEGORIES.map((c) => (
          <button key={c.key} className={clsx('tab', cat === c.key ? 'tab-on' : 'tab-off')} onClick={() => setCat(c.key)}>
            {c.label} {counts.get(c.key) ?? 0}
          </button>
        ))}
        <div className="ml-auto flex items-center gap-2">
          <form onSubmit={submit}>
            <input value={input} onChange={(e) => setInput(e.target.value)} placeholder="搜索型号 / 厂牌"
              className="rounded border border-slate-300 bg-white px-3 py-1.5 text-sm outline-none focus:border-brand dark:border-slate-700 dark:bg-slate-900" />
          </form>
          <select value={sort} onChange={(e) => setSort(e.target.value)}
            className="rounded border border-slate-300 bg-white px-2 py-1.5 text-sm dark:border-slate-700 dark:bg-slate-900">
            {SORTS.map((s) => <option key={s.key} value={s.key}>{s.label}</option>)}
          </select>
        </div>
      </div>
      {isLoading && <p className="mt-4 text-sm muted">加载中…</p>}
      {!isLoading && !data?.length && <p className="mt-8 text-sm muted">暂无数据，请先执行：docker compose exec worker node dist/cli.js demo</p>}
      <div className="mt-4 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
        {data?.map((p, i) => <PartCard key={p.mpn} p={p} rank={i + 1} />)}
      </div>
    </>
  );
}
EOF

cat > apps/web/app/layout.tsx <<'EOF'
import './globals.css';
import type { Metadata } from 'next';
import TopNav from '@/components/TopNav';
import Providers from '@/components/Providers';
import { getMeta } from '@/lib/api';

export const metadata: Metadata = {
  title: '元器件热搜行情 · 授权代理库存与价格',
  description: '免登录、无广告、全型号开放的元器件授权代理行情与中国市场报价聚合。',
};

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  let meta: any;
  try { meta = await getMeta(); }
  catch { meta = { fx: { usdCny: 7.1, date: '—' }, disclaimer: '' }; }
  return (
    <html lang="zh-CN" suppressHydrationWarning>
      <body>
        <Providers fx={meta.fx.usdCny}>
          <TopNav fx={meta.fx.usdCny} fxDate={meta.fx.date} />
          <main className="mx-auto max-w-7xl px-4 py-6">{children}</main>
          <footer className="mx-auto max-w-7xl px-4 py-10 text-xs muted">
            <p>{meta.disclaimer}</p>
            <p className="mt-1">开源项目 · MIT License · 无账号体系 · 数据仅存于你的浏览器</p>
          </footer>
        </Providers>
      </body>
    </html>
  );
}
EOF

cat > apps/web/app/page.tsx <<'EOF'
import { redirect } from 'next/navigation';
export default function Home() { redirect('/hot'); }
EOF

cat > apps/web/app/hot/page.tsx <<'EOF'
import HotBoard from '@/components/HotBoard';
import { getHot, getMeta } from '@/lib/api';
import { DATA_DISCLAIMER, type Meta } from '@iccp/shared';
export const revalidate = 60;

const FALLBACK_META: Meta = {
  siteName: '元器件热搜行情', demo: false,
  fx: { usdCny: 7.1, date: '—' }, categories: [],
  total: 0, latestDate: null, disclaimer: DATA_DISCLAIMER,
};

export default async function HotPage() {
  const [meta, initial] = await Promise.all([
    getMeta().catch(() => FALLBACK_META),
    getHot('all', 'hot', '', 60).catch(() => []),
  ]);
  return (
    <>
      <h1 className="text-2xl font-semibold">当下热搜</h1>
      <p className="mt-1 text-sm muted">
        这些型号的数据已经提前查好 —— 随便看，不扣任何查询次数。
        {meta.latestDate && ` 最新数据日期：${meta.latestDate}`}
      </p>
      <div className="mt-4"><HotBoard initial={initial} meta={meta} /></div>
    </>
  );
}
EOF

cat > apps/web/app/part/\[mpn\]/page.tsx <<'EOF'
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getPart } from '@/lib/api';
import { fmtInt, fmtWan } from '@iccp/shared';
import Sparkline from '@/components/Sparkline';
export const revalidate = 300;

export default async function PartPage({ params }: { params: { mpn: string } }) {
  const p = await getPart(decodeURIComponent(params.mpn)).catch(() => null);
  if (!p) notFound();
  return (
    <>
      <Link href="/hot" className="text-sm text-brand hover:underline">← 返回热搜</Link>
      <h1 className="mt-2 text-2xl font-semibold">{p.mpn}</h1>
      <p className="mt-1 text-sm muted">
        {p.manufacturer} · {p.categoryLabel}{p.leadWeeks ? ` · Factory Lead Time: ${p.leadWeeks} Weeks` : ''}
        {p.datasheetUrl && <> · <a className="text-brand hover:underline" href={p.datasheetUrl} target="_blank" rel="noopener noreferrer nofollow">Datasheet</a></>}
      </p>
      <section className="card mt-4">
        <h2 className="text-sm font-semibold">近 90 天授权库存</h2>
        <Sparkline data={p.stock90d} className="mt-2 h-16 w-full text-brand" />
        <p className="mt-2 text-xs muted">合计库存 {fmtInt(p.authStock)} · {p.authSellers} 家有货 · 本站近 90 天搜索 {fmtWan(p.search90d)} 次</p>
      </section>
      <section className="card mt-4 overflow-x-auto">
        <h2 className="mb-3 text-sm font-semibold">授权代理报价（{p.authDate}）</h2>
        <table className="w-full text-sm">
          <thead className="text-left text-xs muted">
            <tr><th className="py-2">代理商</th><th>库存</th><th>交期(天)</th><th>阶梯价 (USD)</th><th></th></tr>
          </thead>
          <tbody>
            {p.offers.map((o) => (
              <tr key={o.distributor} className="border-t border-slate-100 dark:border-slate-800">
                <td className="py-2">{o.distributor}</td><td>{fmtInt(o.stock)}</td><td>{o.leadDays ?? '—'}</td>
                <td className="text-xs">{o.breaks.map((b) => `${b.qty}: $${b.usd}`).join(' / ') || '—'}</td>
                <td>{o.url && <a className="text-brand hover:underline" href={o.url} target="_blank" rel="noopener noreferrer nofollow">前往</a>}</td>
              </tr>
            ))}
            {!p.offers.length && <tr><td colSpan={5} className="py-4 muted">暂无授权代理数据</td></tr>}
          </tbody>
        </table>
      </section>
      <section className="card mt-4">
        <h2 className="text-sm font-semibold">中国市场（{p.cnDate ?? '—'}）</h2>
        <p className="mt-2 text-sm">
          {p.cnOfferCount} 条报价 · {p.cnSource ?? '—'} {p.cnSellerCount} 家 · 合计 {fmtWan(p.cnStock)}
          {p.cnMinCny != null && ` · ¥${p.cnMinCny} – ¥${p.cnMaxCny}`}
        </p>
      </section>
    </>
  );
}
EOF

cat > apps/web/app/brand/\[slug\]/page.tsx <<'EOF'
import { getBrand } from '@/lib/api';
import PartCard from '@/components/PartCard';
export const revalidate = 300;

export default async function BrandPage({ params }: { params: { slug: string } }) {
  const { name, items } = await getBrand(params.slug).catch(() => ({ name: params.slug, items: [] as any[] }));
  return (
    <>
      <h1 className="text-2xl font-semibold">{name.toUpperCase()} 抢料王</h1>
      <p className="mt-1 text-sm muted">有现货优先、按日跌幅排序的公开看板，所有人可用，无需任何权限。</p>
      <div className="mt-4 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
        {items.map((p, i) => <PartCard key={p.mpn} p={p} rank={i + 1} />)}
      </div>
      {!items.length && <p className="mt-8 text-sm muted">该厂牌暂无现货数据。</p>}
    </>
  );
}
EOF

cat > apps/web/app/radar/page.tsx <<'EOF'
import Link from 'next/link';
import { getRadar } from '@/lib/api';
export const revalidate = 300;
const LABEL: Record<string, string> = { stock_drop: '库存骤降', price_jump: '价格跳涨', lead_up: '交期拉长' };

export default async function RadarPage() {
  const items = await getRadar().catch(() => []);
  return (
    <>
      <h1 className="text-2xl font-semibold">电子雷达</h1>
      <p className="mt-1 text-sm muted">每日自动扫描：库存跌 &gt;30% / 价格涨 ≥15% / 交期 +4 周。</p>
      <div className="card mt-4 overflow-x-auto">
        <table className="w-full text-sm">
          <thead className="text-left text-xs muted">
            <tr><th className="py-2">日期</th><th>型号</th><th>厂牌</th><th>类型</th><th>详情</th></tr>
          </thead>
          <tbody>
            {items.map((r, i) => (
              <tr key={i} className="border-t border-slate-100 dark:border-slate-800">
                <td className="py-2 text-xs muted">{r.d}</td>
                <td><Link className="text-brand hover:underline" href={`/part/${encodeURIComponent(r.mpn)}`}>{r.mpn}</Link></td>
                <td>{r.manufacturer}</td><td>{LABEL[r.kind] ?? r.kind}</td><td className="text-xs">{r.detail}</td>
              </tr>
            ))}
            {!items.length && <tr><td colSpan={5} className="py-4 muted">今日无异动</td></tr>}
          </tbody>
        </table>
      </div>
    </>
  );
}
EOF

cat > apps/web/app/watchlist/page.tsx <<'EOF'
'use client';
import { useEffect, useState } from 'react';
import Link from 'next/link';
import { getWatch, getAlerts, getMemos, removeAlert, removeMemo, addMemo, exportAll, exportWatchCsv, importAll, toggleWatch } from '@/lib/store';

export default function WatchlistPage() {
  const [, force] = useState(0);
  const [mpn, setMpn] = useState(''); const [qty, setQty] = useState('100'); const [note, setNote] = useState('');
  useEffect(() => {
    const sync = () => force((n) => n + 1);
    window.addEventListener('iccp-store', sync);
    return () => window.removeEventListener('iccp-store', sync);
  }, []);
  const watch = getWatch(), alerts = getAlerts(), memos = getMemos();
  const input = 'rounded border px-2 py-1 text-sm dark:border-slate-700 dark:bg-slate-900';

  return (
    <>
      <h1 className="text-2xl font-semibold">关注清单</h1>
      <p className="mt-1 text-sm muted">全部数据保存在你自己的浏览器里，没有账号、没有云端同步，可随时导出备份。</p>
      <div className="mt-3 flex flex-wrap gap-2">
        <button className="btn btn-ghost" onClick={exportAll}>导出全部 (JSON)</button>
        <button className="btn btn-ghost" onClick={exportWatchCsv}>导出关注 (CSV)</button>
        <label className="btn btn-ghost cursor-pointer">导入备份
          <input type="file" accept="application/json" className="hidden"
            onChange={(e) => e.target.files?.[0] && importAll(e.target.files[0])} />
        </label>
      </div>
      <section className="card mt-4">
        <h2 className="mb-2 text-sm font-semibold">关注型号（{watch.length}）</h2>
        {watch.map((w) => (
          <div key={w.mpn} className="flex items-center gap-3 border-t border-slate-100 py-2 text-sm dark:border-slate-800">
            <Link className="text-brand hover:underline" href={`/part/${encodeURIComponent(w.mpn)}`}>{w.mpn}</Link>
            <span className="text-xs muted">{w.manufacturer}</span>
            <button className="ml-auto text-xs muted hover:text-red-500"
              onClick={() => toggleWatch({ mpn: w.mpn, manufacturer: w.manufacturer })}>移除</button>
          </div>
        ))}
        {!watch.length && <p className="text-sm muted">还没有关注任何型号。</p>}
      </section>
      <section className="card mt-4">
        <h2 className="mb-2 text-sm font-semibold">监控规则（{alerts.length}）</h2>
        {alerts.map((a) => (
          <div key={a.id} className="flex items-center gap-3 border-t border-slate-100 py-2 text-sm dark:border-slate-800">
            <span className="font-medium">{a.mpn}</span>
            <span className="text-xs muted">
              {a.type === 'price_below' ? `低于 $${a.value} 提醒` : a.type === 'stock_above' ? `库存高于 ${a.value}` : `交期短于 ${a.value} 周`}
            </span>
            <button className="ml-auto text-xs muted hover:text-red-500" onClick={() => removeAlert(a.id)}>删除</button>
          </div>
        ))}
        {!alerts.length && <p className="text-sm muted">在卡片上点「设监控」即可添加。</p>}
      </section>
      <section className="card mt-4">
        <h2 className="mb-2 text-sm font-semibold">询价备忘（{memos.length}）</h2>
        <form className="flex flex-wrap gap-2" onSubmit={(e) => {
          e.preventDefault();
          if (!mpn.trim()) return;
          addMemo({ mpn: mpn.trim(), qty: Number(qty) || 0, note });
          setMpn(''); setNote('');
        }}>
          <input value={mpn} onChange={(e) => setMpn(e.target.value)} placeholder="型号" className={input} />
          <input value={qty} onChange={(e) => setQty(e.target.value)} placeholder="数量" type="number" className={`w-24 ${input}`} />
          <input value={note} onChange={(e) => setNote(e.target.value)} placeholder="备注" className={`flex-1 ${input}`} />
          <button className="btn btn-primary" type="submit">添加</button>
        </form>
        {memos.map((m) => (
          <div key={m.id} className="flex items-center gap-3 border-t border-slate-100 py-2 text-sm dark:border-slate-800">
            <span className="font-medium">{m.mpn}</span><span className="text-xs muted">× {m.qty}</span>
            <span className="text-xs">{m.note}</span>
            <button className="ml-auto text-xs muted hover:text-red-500" onClick={() => removeMemo(m.id)}>删除</button>
          </div>
        ))}
      </section>
    </>
  );
}
EOF

cat > apps/web/app/about/page.tsx <<'EOF'
import { DATA_DISCLAIMER } from '@iccp/shared';

export default function AboutPage() {
  return (
    <article className="max-w-3xl">
      <h1 className="text-2xl font-semibold">数据说明</h1>
      <p className="mt-3 text-sm">{DATA_DISCLAIMER}</p>
      <h2 className="mt-6 font-semibold">数据来源</h2>
      <ul className="mt-2 list-disc space-y-1 pl-5 text-sm">
        <li>授权代理库存 / 阶梯价 / 工厂交期：Nexar（Octopart）GraphQL API</li>
        <li>中国市场报价：CSV 导入，或用户自行开启的立创商城公开接口</li>
        <li>汇率：Frankfurter（ECB 数据，MIT 开源）</li>
        <li>搜索热度：本站自有埋点，90 天指数衰减</li>
      </ul>
      <h2 className="mt-6 font-semibold">热度计算口径（公开）</h2>
      <pre className="mt-2 overflow-x-auto rounded bg-slate-100 p-3 text-xs dark:bg-slate-800">{`hot = 0.40×归一化(90天衰减搜索量)
    + 0.20×归一化(中国市场报价条数)
    + 0.15×归一化(授权代理合计库存)
    + 0.15×归一化(价格波动率)
    + 0.10×厂牌先验权重`}</pre>
      <h2 className="mt-6 font-semibold">隐私</h2>
      <p className="mt-2 text-sm">
        本站不设账号、不收集个人信息。关注清单、监控规则、询价备忘全部保存在你的浏览器 localStorage 中；
        搜索埋点仅记录关键词与 IP 的不可逆哈希前 16 位，用于防刷与热度统计。
      </p>
    </article>
  );
}
EOF

# ============ CI ============
cat > .github/workflows/ci.yml <<'EOF'
name: ci
on: [push, pull_request]
jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with: { node-version: 20 }
      - run: npm install --no-package-lock
      - name: guard
        run: bash scripts/guard.sh
      - name: build api
        run: npm -w @iccp/api run build
      - name: build web
        run: npm -w @iccp/web run build
        env: { NEXT_TELEMETRY_DISABLED: 1 }
EOF

cat > .github/workflows/deploy.yml <<'EOF'
name: deploy
on:
  workflow_dispatch:
  push:
    branches: [main]
jobs:
  build-push:
    runs-on: ubuntu-latest
    permissions: { contents: read, packages: write }
    steps:
      - uses: actions/checkout@v4
      - uses: docker/setup-buildx-action@v3
      - uses: docker/login-action@v3
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}
      - uses: docker/build-push-action@v6
        with:
          context: .
          file: apps/api/Dockerfile
          push: true
          tags: ghcr.io/${{ github.repository_owner }}/iccp-api:latest
          cache-from: type=gha
          cache-to: type=gha,mode=max
      - uses: docker/build-push-action@v6
        with:
          context: .
          file: apps/web/Dockerfile
          push: true
          tags: ghcr.io/${{ github.repository_owner }}/iccp-web:latest
          cache-from: type=gha
          cache-to: type=gha,mode=max

  deploy:
    needs: build-push
    runs-on: ubuntu-latest
    if: ${{ vars.ENABLE_DEPLOY == 'true' }}
    steps:
      - uses: appleboy/ssh-action@v1
        with:
          host: ${{ secrets.VPS_HOST }}
          username: ${{ secrets.VPS_USER }}
          key: ${{ secrets.VPS_SSH_KEY }}
          script: |
            cd /opt/iccp
            docker compose pull
            docker compose up -d
            docker compose exec -T api node dist/migrate.js
            docker image prune -f
EOF

# ============ 收尾 ============
git init -q 2>/dev/null || true
ln -sf ../../scripts/pre-commit.sh .git/hooks/pre-commit 2>/dev/null || true

echo ""
echo "============================================"
echo " iccp 仓库已生成：$(pwd)"
echo "============================================"
echo "下一步："
echo "  1) npm install"
echo "  2) bash scripts/guard.sh"
echo "  3) npm -w @iccp/api run build && npm -w @iccp/web run build"
echo "  4) git add -A && git commit -m 'feat: iccp initial'"
echo "  5) gh repo create kemomi/iccp --public --source=. --remote=origin --push"
echo ""
