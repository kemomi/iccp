import { request } from 'undici';

export const UA = 'ICCP/1.0 (+https://github.com/kemomi/iccp; open-source aggregator)';

export async function httpGet<T = any>(
  url: string,
  opts: { json?: boolean; headers?: Record<string, string>; retries?: number } = {},
): Promise<T> {
  const retries = opts.retries ?? 3;
  for (let i = 0; i < retries; i++) {
    try {
      const res = await request(url, {
        method: 'GET',
        headers: { 'user-agent': UA, 'accept-language': 'zh-CN,zh;q=0.9', ...opts.headers },
        headersTimeout: 10_000,
        bodyTimeout: 15_000,
      });
      if (res.statusCode >= 400) throw new Error(`HTTP ${res.statusCode} ${url}`);
      return (opts.json === false ? await res.body.text() : await res.body.json()) as T;
    } catch (e) {
      if (i === retries - 1) throw e;
      await new Promise((r) => setTimeout(r, 600 * 2 ** i));
    }
  }
  throw new Error('unreachable');
}
export const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
