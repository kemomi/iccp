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
