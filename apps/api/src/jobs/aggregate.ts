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
