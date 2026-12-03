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
