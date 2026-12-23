import Fastify from 'fastify';
import cors from '@fastify/cors';
import rateLimit from '@fastify/rate-limit';
import { createHash } from 'node:crypto';
import { env, isDemo } from './env.js';
import { swr } from './cache.js';
import * as repo from './repo.js';
import { pool } from './db.js';
import { registerWorkspace } from './workspace.js';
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

if (process.env.WORKSPACE_ENABLED === 'true') registerWorkspace(app,pool,{origin:process.env.WORKSPACE_ORIGIN ?? 'http://localhost:3000'});

app.listen({ host: '0.0.0.0', port: env.PORT })
  .then(() => console.log(`api on :${env.PORT} mode=${env.DATA_MODE}`));
