import { NextRequest, NextResponse } from 'next/server';
const API = process.env.API_INTERNAL ?? 'http://localhost:3001';
export const dynamic = 'force-dynamic';

async function proxy(req: NextRequest, params: { path: string[] }) {
  const url = `${API}/api/${params.path.map(encodeURIComponent).join('/')}${req.nextUrl.search}`;
  const isWorkspace = params.path[0] === 'workspace';
  const headers: Record<string,string> = {'content-type': 'application/json', 'x-forwarded-for': req.headers.get('x-real-ip') ?? ''};
  if(isWorkspace){
    for(const name of ['cookie','origin','x-csrf-token','authorization']){const value=req.headers.get(name);if(value)headers[name]=value}
  }
  const init: RequestInit = {method:req.method,headers,cache:'no-store',redirect:'manual'};
  if (req.method === 'POST') init.body = await req.text();
  const r = await fetch(url, init);
  const replyHeaders: Record<string,string>={'content-type':r.headers.get('content-type')??'application/json'};
  if(isWorkspace){
    replyHeaders['cache-control']='private, no-store, max-age=0';
    for(const name of ['set-cookie','content-disposition','vary','pragma']){const value=r.headers.get(name);if(value)replyHeaders[name]=value}
  }
  return new NextResponse(await r.arrayBuffer(), {status:r.status,headers:replyHeaders});
}
export async function GET(req: NextRequest, { params }: { params: { path: string[] } }) { return proxy(req, params); }
export async function POST(req: NextRequest, { params }: { params: { path: string[] } }) { return proxy(req, params); }
