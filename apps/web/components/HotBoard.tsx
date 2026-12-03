'use client';
import { useState } from 'react';
import useSWR from 'swr';
import clsx from 'clsx';
import { CATEGORIES, SORTS, type Meta, type PartStat } from '@iccp/shared';
import PartCard from './PartCard';
import { clientFetcher } from '@/lib/api';

export default function HotBoard({ initial, meta }: { initial: PartStat[]; meta: Meta }) {
  const [cat, setCat] = useState('all');
  const [sort, setSort] = useState('hot');
  const [q, setQ] = useState('');
  const [input, setInput] = useState('');

  const key = `/api/hot?category=${cat}&sort=${sort}&q=${encodeURIComponent(q)}&limit=60`;
  const { data = initial, isLoading } = useSWR<PartStat[]>(key, clientFetcher, {
    fallbackData: cat === 'all' && sort === 'hot' && !q ? initial : undefined,
    refreshInterval: 300_000, keepPreviousData: true,
  });

  function submit(e: React.FormEvent) {
    e.preventDefault(); setQ(input);
    if (input.trim()) fetch('/api/search', { method: 'POST', body: JSON.stringify({ q: input.trim() }) });
  }
  const counts = new Map(meta.categories.map((c) => [c.key, c.count]));

  return (
    <>
      {meta.demo && (
        <div className="mb-3 rounded border border-amber-300 bg-amber-50 px-3 py-2 text-xs text-amber-800 dark:bg-amber-900/20 dark:text-amber-200">
          当前为 <b>演示数据</b>（DATA_MODE=demo），数值由程序合成，仅用于验证功能。配置 Nexar Key 并设置 DATA_MODE=live 后即为真实采集数据。
        </div>
      )}
      <div className="rounded border border-violet-200 bg-brand-soft px-3 py-2 text-xs text-brand-dark dark:border-violet-800 dark:bg-violet-950/40 dark:text-violet-200">
        数据为每日定时采集的公开样本，全部型号免费开放、无查询次数限制；价格与库存以供应商页面为准。
      </div>
      <div className="mt-4 flex flex-wrap items-center gap-2">
        <button className={clsx('tab', cat === 'all' ? 'tab-on' : 'tab-off')} onClick={() => setCat('all')}>全部 {meta.total}</button>
        {CATEGORIES.map((c) => (
          <button key={c.key} className={clsx('tab', cat === c.key ? 'tab-on' : 'tab-off')} onClick={() => setCat(c.key)}>
            {c.label} {counts.get(c.key) ?? 0}
          </button>
        ))}
        <div className="ml-auto flex items-center gap-2">
          <form onSubmit={submit}>
            <input value={input} onChange={(e) => setInput(e.target.value)} placeholder="搜索型号 / 厂牌"
              className="rounded border border-slate-300 bg-white px-3 py-1.5 text-sm outline-none focus:border-brand dark:border-slate-700 dark:bg-slate-900" />
          </form>
          <select value={sort} onChange={(e) => setSort(e.target.value)}
            className="rounded border border-slate-300 bg-white px-2 py-1.5 text-sm dark:border-slate-700 dark:bg-slate-900">
            {SORTS.map((s) => <option key={s.key} value={s.key}>{s.label}</option>)}
          </select>
        </div>
      </div>
      {isLoading && <p className="mt-4 text-sm muted">加载中…</p>}
      {!isLoading && !data?.length && <p className="mt-8 text-sm muted">暂无数据，请先执行：docker compose exec worker node dist/cli.js demo</p>}
      <div className="mt-4 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
        {data?.map((p, i) => <PartCard key={p.mpn} p={p} rank={i + 1} />)}
      </div>
    </>
  );
}
