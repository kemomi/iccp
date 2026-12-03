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
