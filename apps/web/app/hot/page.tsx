import HotBoard from '@/components/HotBoard';
import { getHot, getMeta } from '@/lib/api';
import { DATA_DISCLAIMER, type Meta } from '@iccp/shared';
export const revalidate = 60;

const FALLBACK_META: Meta = {
  siteName: '元器件热搜行情', demo: false,
  fx: { usdCny: 7.1, date: '—' }, categories: [],
  total: 0, latestDate: null, disclaimer: DATA_DISCLAIMER,
};

export default async function HotPage() {
  const [meta, initial] = await Promise.all([
    getMeta().catch(() => FALLBACK_META),
    getHot('all', 'hot', '', 60).catch(() => []),
  ]);
  return (
    <>
      <h1 className="text-2xl font-semibold">当下热搜</h1>
      <p className="mt-1 text-sm muted">
        这些型号的数据已经提前查好 —— 随便看，不扣任何查询次数。
        {meta.latestDate && ` 最新数据日期：${meta.latestDate}`}
      </p>
      <div className="mt-4"><HotBoard initial={initial} meta={meta} /></div>
    </>
  );
}
