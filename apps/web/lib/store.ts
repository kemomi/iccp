'use client';
export interface WatchItem { mpn: string; manufacturer: string; addedAt: number }
export interface AlertRule { id: string; mpn: string; type: 'price_below' | 'stock_above' | 'lead_below'; value: number; createdAt: number }
export interface Memo { id: string; mpn: string; qty: number; note: string; createdAt: number }

const K = { watch: 'iccp:watch', alert: 'iccp:alerts', memo: 'iccp:memos' };

function read<T>(k: string): T[] {
  if (typeof window === 'undefined') return [];
  try { return JSON.parse(localStorage.getItem(k) ?? '[]'); } catch { return []; }
}
function write<T>(k: string, v: T[]) {
  localStorage.setItem(k, JSON.stringify(v.slice(0, 3000)));
  window.dispatchEvent(new Event('iccp-store'));
}

export const getWatch = () => read<WatchItem>(K.watch);
export const isWatched = (mpn: string) => getWatch().some((w) => w.mpn === mpn);
export function toggleWatch(it: Omit<WatchItem, 'addedAt'>) {
  const cur = getWatch();
  const i = cur.findIndex((w) => w.mpn === it.mpn);
  i >= 0 ? cur.splice(i, 1) : cur.unshift({ ...it, addedAt: Date.now() });
  write(K.watch, cur);
  return i < 0;
}

export const getAlerts = () => read<AlertRule>(K.alert);
export function addAlert(r: Omit<AlertRule, 'id' | 'createdAt'>) {
  const cur = getAlerts();
  cur.unshift({ ...r, id: crypto.randomUUID(), createdAt: Date.now() });
  write(K.alert, cur);
}
export const removeAlert = (id: string) => write(K.alert, getAlerts().filter((a) => a.id !== id));

export const getMemos = () => read<Memo>(K.memo);
export function addMemo(m: Omit<Memo, 'id' | 'createdAt'>) {
  const cur = getMemos();
  cur.unshift({ ...m, id: crypto.randomUUID(), createdAt: Date.now() });
  write(K.memo, cur);
}
export const removeMemo = (id: string) => write(K.memo, getMemos().filter((m) => m.id !== id));

function download(name: string, content: string, type: string) {
  const url = URL.createObjectURL(new Blob([content], { type }));
  const a = Object.assign(document.createElement('a'), { href: url, download: name });
  a.click(); URL.revokeObjectURL(url);
}
export function exportAll() {
  download('iccp-backup.json', JSON.stringify({ exportedAt: new Date().toISOString(), watch: getWatch(), alerts: getAlerts(), memos: getMemos() }, null, 2), 'application/json');
}
export function exportWatchCsv() {
  const rows = [['mpn', 'manufacturer', 'addedAt'], ...getWatch().map((w) => [w.mpn, w.manufacturer, new Date(w.addedAt).toISOString()])];
  download('iccp-watchlist.csv', rows.map((r) => r.join(',')).join('\n'), 'text/csv');
}
export function importAll(file: File) {
  const fr = new FileReader();
  fr.onload = () => {
    try {
      const d = JSON.parse(String(fr.result));
      if (d.watch) write(K.watch, d.watch);
      if (d.alerts) write(K.alert, d.alerts);
      if (d.memos) write(K.memo, d.memos);
      alert('导入完成');
    } catch { alert('文件格式不正确'); }
  };
  fr.readAsText(file);
}
