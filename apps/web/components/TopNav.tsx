'use client';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { Moon, Sun } from 'lucide-react';
import clsx from 'clsx';
import { useApp } from './Providers';

const NAV = [
  { href: '/hot', label: '当下热搜' },
  { href: '/watchlist', label: '关注清单' },
  { href: '/ic-workspace/index.html', label: '库存工作台' },
  { href: '/radar', label: '电子雷达' },
  { href: '/brand/ti', label: 'TI 抢料王' },
  { href: '/brand/adi', label: 'ADI 抢料王' },
  { href: '/about', label: '数据说明' },
];

export default function TopNav({ fx, fxDate }: { fx: number; fxDate: string }) {
  const path = usePathname();
  const { currency, setCurrency, dark, toggleDark } = useApp();
  return (
    <header className="sticky top-0 z-30 bg-brand-dark text-white">
      <div className="mx-auto flex max-w-7xl flex-wrap items-center gap-3 px-4 py-2 text-xs">
        <span className="font-semibold">授权代理行情</span>
        <select value={currency} onChange={(e) => setCurrency(e.target.value as 'USD' | 'CNY')}
          className="rounded bg-white/10 px-2 py-1 outline-none" aria-label="币种">
          <option value="USD">USD</option><option value="CNY">CNY</option>
        </select>
        <span className="opacity-80">1U = {fx.toFixed(4)}¥ · {fxDate}</span>
        <button onClick={toggleDark} className="ml-auto rounded p-1 hover:bg-white/10" aria-label="切换暗色">
          {dark ? <Sun className="h-4 w-4" /> : <Moon className="h-4 w-4" />}
        </button>
      </div>
      <nav className="mx-auto flex max-w-7xl gap-1 overflow-x-auto px-4 pb-2">
        {NAV.map((n) => (
          <Link key={n.href} href={n.href}
            className={clsx('whitespace-nowrap rounded px-3 py-1.5 text-sm',
              path?.startsWith(n.href) ? 'bg-white/15 font-medium' : 'hover:bg-white/10')}>
            {n.label}
          </Link>
        ))}
      </nav>
    </header>
  );
}
