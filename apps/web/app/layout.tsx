import './globals.css';
import type { Metadata } from 'next';
import TopNav from '@/components/TopNav';
import Providers from '@/components/Providers';
import { getMeta } from '@/lib/api';

export const metadata: Metadata = {
  title: '元器件热搜行情 · 授权代理库存与价格',
  description: '免登录、无广告、全型号开放的元器件授权代理行情与中国市场报价聚合。',
};

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  let meta: any;
  try { meta = await getMeta(); }
  catch { meta = { fx: { usdCny: 7.1, date: '—' }, disclaimer: '' }; }
  return (
    <html lang="zh-CN" suppressHydrationWarning>
      <body>
        <Providers fx={meta.fx.usdCny}>
          <TopNav fx={meta.fx.usdCny} fxDate={meta.fx.date} />
          <main className="mx-auto max-w-7xl px-4 py-6">{children}</main>
          <footer className="mx-auto max-w-7xl px-4 py-10 text-xs muted">
            <p>{meta.disclaimer}</p>
            <p className="mt-1">开源项目 · MIT License · 公开行情无需登录 · 库存工作台独立登录，默认私有</p>
          </footer>
        </Providers>
      </body>
    </html>
  );
}
