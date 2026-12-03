export default function Sparkline({ data, className = '' }: { data: number[]; className?: string }) {
  if (!data?.length) return <div className={className} />;
  const w = 160, h = 32;
  const max = Math.max(...data, 1), min = Math.min(...data, 0);
  const span = max - min || 1;
  const pts = data.map((v, i) => `${((i / Math.max(data.length - 1, 1)) * w).toFixed(1)},${(h - ((v - min) / span) * (h - 4) - 2).toFixed(1)}`);
  return (
    <svg viewBox={`0 0 ${w} ${h}`} className={className} role="img" aria-label="近90天库存走势">
      <polyline points={pts.join(' ')} fill="none" stroke="currentColor" strokeWidth="1.5" />
    </svg>
  );
}
