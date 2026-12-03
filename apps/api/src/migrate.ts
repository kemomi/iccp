import { readFile, readdir } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import path from 'node:path';
import { pool, q } from './db.js';

const dir = [path.resolve('sql'), path.resolve('apps/api/sql')].find(existsSync)!;

async function main() {
  await q(`CREATE TABLE IF NOT EXISTS _migrations(name TEXT PRIMARY KEY, at TIMESTAMPTZ DEFAULT now())`);
  const done = new Set((await q<{ name: string }>('SELECT name FROM _migrations')).map((r) => r.name));
  for (const f of (await readdir(dir)).filter((x) => x.endsWith('.sql')).sort()) {
    if (done.has(f)) { console.log(`= skip ${f}`); continue; }
    await pool.query(await readFile(path.join(dir, f), 'utf8'));
    await q('INSERT INTO _migrations(name) VALUES($1)', [f]);
    console.log(`+ applied ${f}`);
  }
  await pool.end();
  console.log('migrate done');
}
main().catch((e) => { console.error(e); process.exit(1); });
