import { pool } from './db.js';
import { runCollect } from './jobs/collect.js';
import { aggregate } from './jobs/aggregate.js';
import { radar } from './jobs/radar.js';
import { generateDemo } from './providers/demo.js';
import { refreshFx } from './providers/fx.js';

const cmd = process.argv[2] ?? 'collect';

async function main() {
  if (cmd === 'demo') { await generateDemo(90); await refreshFx(); }
  else await runCollect();
  await aggregate();
  await radar();
  await pool.end();
  console.log('cli done:', cmd);
}
main().catch((e) => { console.error(e); process.exit(1); });
