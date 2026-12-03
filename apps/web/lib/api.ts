import type { Meta, PartStat, PartDetail, RadarItem } from '@iccp/shared';

const BASE = typeof window === 'undefined' ? (process.env.API_INTERNAL ?? 'http://localhost:3001') : '';

async function j<T>(path: string, revalidate = 60): Promise<T> {
  const res = await fetch(`${BASE}${path}`, { next: { revalidate } } as RequestInit);
  if (!res.ok) throw new Error(`${path} -> ${res.status}`);
  return res.json();
}

export const getMeta = () => j<Meta>('/api/meta', 60);
export const getHot = (category = 'all', sort = 'hot', q = '', limit = 60) =>
  j<PartStat[]>(`/api/hot?category=${category}&sort=${sort}&q=${encodeURIComponent(q)}&limit=${limit}`, 60);
export const getPart = (mpn: string) => j<PartDetail>(`/api/part/${encodeURIComponent(mpn)}`, 300);
export const getBrand = (slug: string) => j<{ name: string; items: PartStat[] }>(`/api/brand/${slug}`, 300);
export const getRadar = () => j<RadarItem[]>('/api/radar', 300);
export const clientFetcher = (u: string) => fetch(u).then((r) => r.json());
