'use client';
import { useEffect, useState } from 'react';
import Link from 'next/link';
import { getWatch, getAlerts, getMemos, removeAlert, removeMemo, addMemo, exportAll, exportWatchCsv, importAll, toggleWatch } from '@/lib/store';

export default function WatchlistPage() {
  const [, force] = useState(0);
  const [mpn, setMpn] = useState(''); const [qty, setQty] = useState('100'); const [note, setNote] = useState('');
  useEffect(() => {
    const sync = () => force((n) => n + 1);
    window.addEventListener('iccp-store', sync);
    return () => window.removeEventListener('iccp-store', sync);
  }, []);
  const watch = getWatch(), alerts = getAlerts(), memos = getMemos();
  const input = 'rounded border px-2 py-1 text-sm dark:border-slate-700 dark:bg-slate-900';

  return (
    <>
      <h1 className="text-2xl font-semibold">关注清单</h1>
      <p className="mt-1 text-sm muted">全部数据保存在你自己的浏览器里，没有账号、没有云端同步，可随时导出备份。</p>
      <div className="mt-3 flex flex-wrap gap-2">
        <button className="btn btn-ghost" onClick={exportAll}>导出全部 (JSON)</button>
        <button className="btn btn-ghost" onClick={exportWatchCsv}>导出关注 (CSV)</button>
        <label className="btn btn-ghost cursor-pointer">导入备份
          <input type="file" accept="application/json" className="hidden"
            onChange={(e) => e.target.files?.[0] && importAll(e.target.files[0])} />
        </label>
      </div>
      <section className="card mt-4">
        <h2 className="mb-2 text-sm font-semibold">关注型号（{watch.length}）</h2>
        {watch.map((w) => (
          <div key={w.mpn} className="flex items-center gap-3 border-t border-slate-100 py-2 text-sm dark:border-slate-800">
            <Link className="text-brand hover:underline" href={`/part/${encodeURIComponent(w.mpn)}`}>{w.mpn}</Link>
            <span className="text-xs muted">{w.manufacturer}</span>
            <button className="ml-auto text-xs muted hover:text-red-500"
              onClick={() => toggleWatch({ mpn: w.mpn, manufacturer: w.manufacturer })}>移除</button>
          </div>
        ))}
        {!watch.length && <p className="text-sm muted">还没有关注任何型号。</p>}
      </section>
      <section className="card mt-4">
        <h2 className="mb-2 text-sm font-semibold">监控规则（{alerts.length}）</h2>
        {alerts.map((a) => (
          <div key={a.id} className="flex items-center gap-3 border-t border-slate-100 py-2 text-sm dark:border-slate-800">
            <span className="font-medium">{a.mpn}</span>
            <span className="text-xs muted">
              {a.type === 'price_below' ? `低于 $${a.value} 提醒` : a.type === 'stock_above' ? `库存高于 ${a.value}` : `交期短于 ${a.value} 周`}
            </span>
            <button className="ml-auto text-xs muted hover:text-red-500" onClick={() => removeAlert(a.id)}>删除</button>
          </div>
        ))}
        {!alerts.length && <p className="text-sm muted">在卡片上点「设监控」即可添加。</p>}
      </section>
      <section className="card mt-4">
        <h2 className="mb-2 text-sm font-semibold">询价备忘（{memos.length}）</h2>
        <form className="flex flex-wrap gap-2" onSubmit={(e) => {
          e.preventDefault();
          if (!mpn.trim()) return;
          addMemo({ mpn: mpn.trim(), qty: Number(qty) || 0, note });
          setMpn(''); setNote('');
        }}>
          <input value={mpn} onChange={(e) => setMpn(e.target.value)} placeholder="型号" className={input} />
          <input value={qty} onChange={(e) => setQty(e.target.value)} placeholder="数量" type="number" className={`w-24 ${input}`} />
          <input value={note} onChange={(e) => setNote(e.target.value)} placeholder="备注" className={`flex-1 ${input}`} />
          <button className="btn btn-primary" type="submit">添加</button>
        </form>
        {memos.map((m) => (
          <div key={m.id} className="flex items-center gap-3 border-t border-slate-100 py-2 text-sm dark:border-slate-800">
            <span className="font-medium">{m.mpn}</span><span className="text-xs muted">× {m.qty}</span>
            <span className="text-xs">{m.note}</span>
            <button className="ml-auto text-xs muted hover:text-red-500" onClick={() => removeMemo(m.id)}>删除</button>
          </div>
        ))}
      </section>
    </>
  );
}
