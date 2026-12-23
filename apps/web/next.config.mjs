import path from 'node:path';
import { fileURLToPath } from 'node:url';
const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '../..');
/** @type {import('next').NextConfig} */
export default {
  output: 'standalone',
  transpilePackages: ['@iccp/shared'],
  experimental: { outputFileTracingRoot: root },
  async redirects() {
    return [{source:'/watch',destination:'/ic-workspace/index.html',permanent:false}];
  },
  async headers() {
    return [{source:'/ic-workspace/:path*',headers:[
      {key:'Content-Security-Policy',value:"default-src 'self'; script-src 'self'; style-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'; img-src 'self' data:"},
      {key:'Referrer-Policy',value:'no-referrer'},
      {key:'X-Content-Type-Options',value:'nosniff'},
    ]}];
  },
  poweredByHeader: false,
  reactStrictMode: true,
};
