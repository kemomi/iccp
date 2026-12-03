import { request } from 'undici';
import { env } from '../env.js';
import { mapCategory, type PriceBreak } from '@iccp/shared';

let cached = { token: '', exp: 0 };

async function getToken(): Promise<string> {
  if (cached.token && Date.now() < cached.exp) return cached.token;
  if (!env.NEXAR_CLIENT_ID || !env.NEXAR_CLIENT_SECRET) throw new Error('NEXAR credentials missing');
  const body = new URLSearchParams({
    grant_type: 'client_credentials',
    client_id: env.NEXAR_CLIENT_ID,
    client_secret: env.NEXAR_CLIENT_SECRET,
    scope: 'supply.domain',
  });
  const res: any = await request('https://identity.nexar.com/connect/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: body.toString(),
  }).then((r) => r.body.json());
  cached = { token: res.access_token, exp: Date.now() + (res.expires_in - 60) * 1000 };
  return cached.token;
}

function buildQuery(mpns: string[]) {
  return `{ ${mpns.map((m, i) => `p${i}: supSearchMpn(q: ${JSON.stringify(m)}, limit: 1) {
    results { part {
      mpn manufacturer { name } category { name } bestDatasheet { url }
      sellers { company { name } offers {
        clickUrl inventoryLevel factoryLeadDays
        prices { quantity price convertedPrice convertedCurrency }
      } }
    } } }`).join('\n')} }`;
}

export interface NormalizedPart {
  mpn: string; manufacturer: string; category: string; datasheetUrl: string | null;
  offers: { distributor: string; stock: number; leadDays: number | null; breaks: PriceBreak[]; url: string | null }[];
}

export async function fetchBatch(mpns: string[]): Promise<NormalizedPart[]> {
  const token = await getToken();
  const res: any = await request('https://api.nexar.com/graphql', {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify({ query: buildQuery(mpns) }),
    headersTimeout: 20_000,
    bodyTimeout: 25_000,
  }).then((r) => r.body.json());
  if (res.errors) throw new Error(`nexar: ${JSON.stringify(res.errors).slice(0, 300)}`);

  const out: NormalizedPart[] = [];
  for (const node of Object.values<any>(res.data ?? {})) {
    const part = node?.results?.[0]?.part;
    if (!part) continue;
    out.push({
      mpn: part.mpn,
      manufacturer: part.manufacturer?.name ?? '',
      category: mapCategory(part.category?.name),
      datasheetUrl: part.bestDatasheet?.url ?? null,
      offers: (part.sellers ?? []).flatMap((s: any) =>
        (s.offers ?? []).map((o: any) => ({
          distributor: s.company?.name ?? 'unknown',
          stock: o.inventoryLevel ?? 0,
          leadDays: o.factoryLeadDays ?? null,
          url: o.clickUrl ?? null,
          breaks: (o.prices ?? [])
            .map((p: any) => ({ qty: p.quantity, usd: p.convertedCurrency === 'USD' ? p.convertedPrice : p.price }))
            .filter((p: PriceBreak) => typeof p.usd === 'number')
            .sort((a: PriceBreak, b: PriceBreak) => a.qty - b.qty),
        })),
      ),
    });
  }
  return out;
}

export function chunk<T>(arr: T[], n: number): T[][] {
  const out: T[][] = [];
  for (let i = 0; i < arr.length; i += n) out.push(arr.slice(i, i + n));
  return out;
}
