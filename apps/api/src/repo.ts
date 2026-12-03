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
