import { z } from 'zod';

const Schema = z.object({
  DATABASE_URL: z.string().default('postgres://iccp:iccp@localhost:5432/iccp'),
  REDIS_URL: z.string().default('redis://localhost:6379'),
  PORT: z.coerce.number().default(3001),
  CACHE_TTL: z.coerce.number().default(300),
  DATA_MODE: z.enum(['demo', 'live']).default('demo'),
  NEXAR_CLIENT_ID: z.string().optional(),
  NEXAR_CLIENT_SECRET: z.string().optional(),
  PARTS_PER_NIGHT: z.coerce.number().default(600),
  LCSC_ENABLED: z.string().default('false'),
  LCSC_MIN_INTERVAL_MS: z.coerce.number().default(3000),
  TZ: z.string().default('Asia/Shanghai'),
});

export const env = Schema.parse(process.env);
export const isDemo = () => env.DATA_MODE === 'demo';
export const today = () => new Date().toISOString().slice(0, 10);
