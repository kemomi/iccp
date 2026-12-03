import { getBrand } from '@/lib/api';
import PartCard from '@/components/PartCard';
export const revalidate = 300;

export default async function BrandPage({ params }: { params: { slug: string } }) {
  const { name, items } = await getBrand(params.slug).catch(() => ({ name: params.slug, items: [] as any[] }));
  return (
    <>
      <h1 className="text-2xl font-semibold">{name.toUpperCase()} 抢料王</h1>
      <p className="mt-1 text-sm muted">有现货优先、按日跌幅排序的公开看板，所有人可用，无需任何权限。</p>
      <div className="mt-4 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
        {items.map((p, i) => <PartCard key={p.mpn} p={p} rank={i + 1} />)}
      </div>
      {!items.length && <p className="mt-8 text-sm muted">该厂牌暂无现货数据。</p>}
    </>
  );
}
