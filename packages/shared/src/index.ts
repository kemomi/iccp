export interface PriceBreak { qty: number; usd: number }

export const CATEGORIES: { key: string; label: string }[] = [
  { key: 'power', label: '电源' },
  { key: 'mcu', label: 'MCU/处理器' },
  { key: 'analog', label: '模拟/运放' },
  { key: 'dataconv', label: '数据转换' },
  { key: 'interface', label: '接口/隔离' },
  { key: 'memory', label: '存储' },
  { key: 'sensor', label: '传感器' },
  { key: 'discrete', label: '分立器件' },
];

export const CATEGORY_LABEL: Record<string, string> =
  Object.fromEntries(CATEGORIES.map((c) => [c.key, c.label]));

export const SORTS: { key: string; label: string }[] = [
  { key: 'hot', label: '按热度' },
  { key: 'stock', label: '按库存' },
  { key: 'price', label: '按最低价' },
  { key: 'change', label: '按日涨幅' },
];

export const DATA_DISCLAIMER =
  '本站数据为每日定时采集的公开样本，仅供参考；价格、库存与交期以供应商官方页面为准。演示模式（DATA_MODE=demo）下数值由程序合成，仅用于验证功能。';

export function mapCategory(name?: string | null): string {
  const s = (name ?? '').toLowerCase();
  if (/power|regulator|dc.?dc|ldo/.test(s)) return 'power';
  if (/microcontroller|mcu|processor|dsp|fpga/.test(s)) return 'mcu';
  if (/adc|dac|converter|data acquisition/.test(s)) return 'dataconv';
  if (/interface|isolat|transceiver|uart|ethernet/.test(s)) return 'interface';
  if (/memory|flash|eeprom|dram|sram/.test(s)) return 'memory';
  if (/sensor/.test(s)) return 'sensor';
  if (/discrete|transistor|mosfet|diode|igbt/.test(s)) return 'discrete';
  return 'analog';
}

export interface PartStat {
  mpn: string; manufacturer: string; category: string; categoryLabel: string;
  leadWeeks: number | null; datasheetUrl: string | null;
  authStock: number; authSellers: number;
  minUsd: number | null; bulkUsd: number | null; topDistributor: string | null;
  priceChangePct: number | null;
  cnOfferCount: number; cnSellerCount: number; cnStock: number;
  cnMinCny: number | null; cnMaxCny: number | null; cnSource: string | null;
  search90d: number; hotScore: number;
  authDate: string | null; cnDate: string | null;
  stock90d: number[];
}

export interface PartDetail extends PartStat {
  offers: { distributor: string; stock: number; leadDays: number | null; breaks: PriceBreak[]; url: string | null }[];
  priceHistory: { d: string; minUsd: number | null; authStock: number }[];
}

export interface RadarItem {
  mpn: string; manufacturer: string; kind: string; detail: string; delta: number; d: string;
}

export interface Meta {
  siteName: string; demo: boolean;
  fx: { usdCny: number; date: string };
  categories: { key: string; label: string; count: number }[];
  total: number; latestDate: string | null; disclaimer: string;
}

export const fmtInt = (n: number) => Math.round(n ?? 0).toLocaleString('en-US');
export const fmtWan = (n: number) => (n >= 10000 ? `${(n / 10000).toFixed(1)} 万` : fmtInt(n));
export function fmtMoney(v: number | null, currency: 'USD' | 'CNY', fx: number): string {
  if (v == null) return '—';
  return currency === 'CNY' ? `¥${(v * fx).toFixed(2)}` : `$${v.toFixed(2)}`;
}
export const fmtPct = (v: number) => `${v > 0 ? '+' : ''}${v.toFixed(1)}%`;
