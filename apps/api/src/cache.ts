import Redis from 'ioredis';
import { env } from './env.js';

const redis = new Redis(env.REDIS_URL, { maxRetriesPerRequest: 2 });
redis.on('error', (e) => console.error('[redis]', e.message));
const inflight = new Map<string, Promise<any>>();

export async function swr<T>(key: string, ttl: number, loader: () => Promise<T>): Promise<T> {
  const k = `c:${key}`;
  let snap: { at: number; data: T } | null = null;
  try { const raw = await redis.get(k); if (raw) snap = JSON.parse(raw); } catch {}
  if (snap && Date.now() - snap.at < ttl * 1000) return snap.data;

  if (!inflight.has(key)) {
    const p = (async () => {
      try {
        const data = await loader();
        await redis.set(k, JSON.stringify({ at: Date.now(), data }), 'EX', Math.max(ttl * 12, 3600));
        return data;
      } catch (e) { if (snap) return snap.data; throw e; }
      finally { inflight.delete(key); }
    })();
    inflight.set(key, p);
  }
  if (snap) return snap.data;
  return inflight.get(key)!;
}
