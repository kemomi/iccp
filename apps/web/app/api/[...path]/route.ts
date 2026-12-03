import { NextRequest, NextResponse } from 'next/server';
const API = process.env.API_INTERNAL ?? 'http://localhost:3001';

async function proxy(req: NextRequest, params: { path: string[] }) {
  const url = `${API}/api/${params.path.join('/')}${req.nextUrl.search}`;
  const init: RequestInit = {
    method: req.method,
    headers: { 'content-type': 'application/json', 'x-forwarded-for': req.headers.get('x-real-ip') ?? '' },
    cache: 'no-store',
  };
  if (req.method === 'POST') init.body = await req.text();
  const r = await fetch(url, init);
  return new NextResponse(await r.text(), {
    status: r.status,
    headers: { 'content-type': r.headers.get('content-type') ?? 'application/json' },
  });
}
export async function GET(req: NextRequest, { params }: { params: { path: string[] } }) { return proxy(req, params); }
export async function POST(req: NextRequest, { params }: { params: { path: string[] } }) { return proxy(req, params); }
