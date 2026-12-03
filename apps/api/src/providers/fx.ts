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
