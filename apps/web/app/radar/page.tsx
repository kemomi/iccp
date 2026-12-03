import Link from 'next/link';
import { getRadar } from '@/lib/api';
export const revalidate = 300;
const LABEL: Record<string, string> = { stock_drop: '库存骤降', price_jump: '价格跳涨', lead_up: '交期拉长' };

export default async function RadarPage() {
  const items = await getRadar().catch(() => []);
  return (
    <>
      <h1 className="text-2xl font-semibold">电子雷达</h1>
      <p className="mt-1 text-sm muted">每日自动扫描：库存跌 &gt;30% / 价格涨 ≥15% / 交期 +4 周。</p>
      <div className="card mt-4 overflow-x-auto">
        <table className="w-full text-sm">
          <thead className="text-left text-xs muted">
            <tr><th className="py-2">日期</th><th>型号</th><th>厂牌</th><th>类型</th><th>详情</th></tr>
          </thead>
          <tbody>
            {items.map((r, i) => (
              <tr key={i} className="border-t border-slate-100 dark:border-slate-800">
                <td className="py-2 text-xs muted">{r.d}</td>
                <td><Link className="text-brand hover:underline" href={`/part/${encodeURIComponent(r.mpn)}`}>{r.mpn}</Link></td>
                <td>{r.manufacturer}</td><td>{LABEL[r.kind] ?? r.kind}</td><td className="text-xs">{r.detail}</td>
              </tr>
            ))}
            {!items.length && <tr><td colSpan={5} className="py-4 muted">今日无异动</td></tr>}
          </tbody>
        </table>
      </div>
    </>
  );
}
