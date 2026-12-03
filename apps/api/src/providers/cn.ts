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
