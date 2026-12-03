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
