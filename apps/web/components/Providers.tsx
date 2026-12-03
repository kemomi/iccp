'use client';
import { createContext, useContext, useEffect, useState } from 'react';

interface Ctx { currency: 'USD' | 'CNY'; setCurrency: (c: 'USD' | 'CNY') => void; fx: number; dark: boolean; toggleDark: () => void }
const C = createContext<Ctx>({ currency: 'USD', setCurrency: () => {}, fx: 7.1, dark: false, toggleDark: () => {} });
export const useApp = () => useContext(C);

export default function Providers({ fx, children }: { fx: number; children: React.ReactNode }) {
  const [currency, setCurrency] = useState<'USD' | 'CNY'>('USD');
  const [dark, setDark] = useState(false);
  useEffect(() => {
    const c = localStorage.getItem('iccp:currency') as 'USD' | 'CNY' | null;
    if (c) setCurrency(c);
    const d = localStorage.getItem('iccp:dark') === '1';
    setDark(d);
    document.documentElement.classList.toggle('dark', d);
  }, []);
  return (
    <C.Provider value={{
      currency,
      setCurrency: (c) => { setCurrency(c); localStorage.setItem('iccp:currency', c); },
      fx, dark,
      toggleDark: () => {
        const n = !dark; setDark(n);
        localStorage.setItem('iccp:dark', n ? '1' : '0');
        document.documentElement.classList.toggle('dark', n);
      },
    }}>{children}</C.Provider>
  );
}
