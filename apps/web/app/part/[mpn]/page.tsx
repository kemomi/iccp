import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getPart } from '@/lib/api';
import { fmtInt, fmtWan } from '@iccp/shared';
import Sparkline from '@/components/Sparkline';
export const revalidate = 300;

export default async function PartPage({ params }: { params: { mpn: string } }) {
  const p = await getPart(decodeURIComponent(params.mpn)).catch(() => null);
  if (!p) notFound();
  return (
    <>
      <Link href="/hot" className="text-sm text-brand hover:underline">← 返回热搜</Link>
      <h1 className="mt-2 text-2xl font-semibold">{p.mpn}</h1>
      <p className="mt-1 text-sm muted">
        {p.manufacturer} · {p.categoryLabel}{p.leadWeeks ? ` · Factory Lead Time: ${p.leadWeeks} Weeks` : ''}
        {p.datasheetUrl && <> · <a className="text-brand hover:underline" href={p.datasheetUrl} target="_blank" rel="noopener noreferrer nofollow">Datasheet</a></>}
      </p>
      <section className="card mt-4">
        <h2 className="text-sm font-semibold">近 90 天授权库存</h2>
        <Sparkline data={p.stock90d} className="mt-2 h-16 w-full text-brand" />
        <p className="mt-2 text-xs muted">合计库存 {fmtInt(p.authStock)} · {p.authSellers} 家有货 · 本站近 90 天搜索 {fmtWan(p.search90d)} 次</p>
      </section>
      <section className="card mt-4 overflow-x-auto">
        <h2 className="mb-3 text-sm font-semibold">授权代理报价（{p.authDate}）</h2>
        <table className="w-full text-sm">
          <thead className="text-left text-xs muted">
            <tr><th className="py-2">代理商</th><th>库存</th><th>交期(天)</th><th>阶梯价 (USD)</th><th></th></tr>
          </thead>
          <tbody>
            {p.offers.map((o) => (
              <tr key={o.distributor} className="border-t border-slate-100 dark:border-slate-800">
                <td className="py-2">{o.distributor}</td><td>{fmtInt(o.stock)}</td><td>{o.leadDays ?? '—'}</td>
                <td className="text-xs">{o.breaks.map((b) => `${b.qty}: $${b.usd}`).join(' / ') || '—'}</td>
                <td>{o.url && <a className="text-brand hover:underline" href={o.url} target="_blank" rel="noopener noreferrer nofollow">前往</a>}</td>
              </tr>
            ))}
            {!p.offers.length && <tr><td colSpan={5} className="py-4 muted">暂无授权代理数据</td></tr>}
          </tbody>
        </table>
      </section>
      <section className="card mt-4">
        <h2 className="text-sm font-semibold">中国市场（{p.cnDate ?? '—'}）</h2>
        <p className="mt-2 text-sm">
          {p.cnOfferCount} 条报价 · {p.cnSource ?? '—'} {p.cnSellerCount} 家 · 合计 {fmtWan(p.cnStock)}
          {p.cnMinCny != null && ` · ¥${p.cnMinCny} – ¥${p.cnMaxCny}`}
        </p>
      </section>
    </>
  );
}
