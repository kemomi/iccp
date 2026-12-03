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
