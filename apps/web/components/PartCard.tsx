'use client';
import Link from 'next/link';
import { useEffect, useState } from 'react';
import { Star, Bell } from 'lucide-react';
import clsx from 'clsx';
import { fmtInt, fmtWan, fmtMoney, fmtPct, type PartStat } from '@iccp/shared';
import { useApp } from './Providers';
import Sparkline from './Sparkline';
import { isWatched, toggleWatch, addAlert } from '@/lib/store';

export default function PartCard({ p, rank }: { p: PartStat; rank: number }) {
  const { currency, fx } = useApp();
  const [watched, setWatched] = useState(false);
  useEffect(() => {
    const sync = () => setWatched(isWatched(p.mpn));
    sync();
    window.addEventListener('iccp-store', sync);
    return () => window.removeEventListener('iccp-store', sync);
  }, [p.mpn]);

  const money = (v: number | null) => fmtMoney(v, currency, fx);

  function onAlert() {
    const input = prompt(`为 ${p.mpn} 设置降价监控：低于多少美元时提醒？`, String(p.minUsd ?? 1));
    const v = Number(input);
    if (input && Number.isFinite(v) && v > 0) {
      addAlert({ mpn: p.mpn, type: 'price_below', value: v });
      alert('已保存到本机监控清单（关注清单页查看）');
    }
  }

  return (
    <article className="card flex flex-col">
      <header className="flex items-baseline gap-2">
        <span className="text-xs muted">#{rank}</span>
        <Link href={`/part/${encodeURIComponent(p.mpn)}`} className="font-semibold hover:text-brand hover:underline">{p.mpn}</Link>
        <button className="ml-auto muted hover:text-brand" aria-label="加入关注"
          onClick={() => toggleWatch({ mpn: p.mpn, manufacturer: p.manufacturer })}>
          <Star className={clsx('h-4 w-4', watched && 'fill-amber-400 text-amber-500')} />
        </button>
      </header>
      <p className="mt-1 text-xs muted">
        {p.manufacturer} · {p.categoryLabel}{p.leadWeeks ? ` · Factory Lead Time: ${p.leadWeeks} Weeks` : ''}
      </p>
      <dl className="mt-3 space-y-1.5 text-xs">
        <Row label="授权代理">合计库存 <b>{fmtInt(p.authStock)}</b> · <b>{p.authSellers}</b> 家有货</Row>
        <Row label="授权价">
          最低 <b>{money(p.minUsd)}</b>
          {p.priceChangePct != null && (
            <span className={clsx('ml-1', p.priceChangePct > 0 ? 'text-emerald-600' : 'text-red-500')}>{fmtPct(p.priceChangePct)}</span>
          )}
          {' '}· 批量 {money(p.bulkUsd)}{p.topDistributor ? ` · ${p.topDistributor}` : ''}
        </Row>
        <Row label="中国市场">
          {p.cnOfferCount} 条报价
          {p.cnMinCny != null && ` · ¥${p.cnMinCny}–${p.cnMaxCny}`}
          {p.cnSource && ` · ${p.cnSource} ${p.cnSellerCount} 家`}
          {' '}· 合计 {fmtWan(p.cnStock)} · 本站近 90 天搜索 {fmtWan(p.search90d)} 次
        </Row>
      </dl>
      <div className="mt-3 flex items-center gap-2">
        <Sparkline data={p.stock90d} className="h-8 w-40 text-brand" />
        <span className="text-[11px] muted">近 90 天授权库存</span>
      </div>
      <p className="mt-3 text-[11px] muted">数据时间：授权代理 {p.authDate ?? '—'} · 中国市场 {p.cnDate ?? '—'}</p>
      <div className="mt-3 flex flex-wrap gap-2">
        <Link href={`/part/${encodeURIComponent(p.mpn)}`} className="btn btn-primary">看完整数据</Link>
        <button className="btn btn-ghost" onClick={() => toggleWatch({ mpn: p.mpn, manufacturer: p.manufacturer })}>
          {watched ? '取消关注' : '加入关注'}
        </button>
        <button className="btn btn-ghost" onClick={onAlert}><Bell className="h-3 w-3" />设监控</button>
        <Link href={`/brand/${p.manufacturer.toLowerCase()}`} className="btn btn-ghost">加进 {p.manufacturer} 抢料王</Link>
      </div>
    </article>
  );
}

function Row({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div className="flex gap-2">
      <dt className="w-16 shrink-0 muted">{label}</dt>
      <dd className="flex-1 leading-relaxed">{children}</dd>
    </div>
  );
}
