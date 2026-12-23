import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import Fastify from 'fastify';
import rateLimit from '@fastify/rate-limit';
import { PGlite } from '@electric-sql/pglite';
import type { Pool } from 'pg';
import {registerWorkspace} from '../src/workspace.js';
import {passwordHash} from '../src/workspace-auth.js';

const origin='https://ic.oksakura.com', pass='Distinct demo user password only';
test('workspace API private-by-default, account isolation, explicit share/revoke, bulk import and deletes (PostgreSQL engine)',async()=>{
 const db=new PGlite();await db.exec(await readFile(new URL('../sql/002_workspace.sql',import.meta.url),'utf8'));await db.exec(await readFile(new URL('../sql/003_workspace_devices.sql',import.meta.url),'utf8'));
 const query=async(sql:string,params:any[]=[])=>{const r=await db.query(sql,params);return {...r,rowCount:r.affectedRows??r.rows.length}};
 // PGlite is a local PostgreSQL engine, not production pg networking. Sequential test clients share its connection.
 const pool={query,connect:async()=>({query,release(){}})} as unknown as Pool;
 await db.query("INSERT INTO workspace_users(username,password_hash,role) VALUES('admin',$1,'admin')",[await passwordHash('Distinct admin password only')]);
 const app=Fastify();await app.register(rateLimit,{max:500,timeWindow:'1 minute'});registerWorkspace(app,pool,{origin});await app.ready();
 type Auth={cookie?:string,csrf?:string,bearer?:string};
 const call=async(path:string,auth:Auth={},body?:unknown,from=origin)=>{
  const headers:Record<string,string>={};if(auth.cookie)headers.cookie=auth.cookie;if(auth.bearer)headers.authorization='Bearer '+auth.bearer;if(body!==undefined){headers.origin=from;headers['content-type']='application/json';headers['x-csrf-token']=auth.csrf??''}
  const r=await app.inject({method:body===undefined?'GET':'POST',url:'/api/workspace/'+path,headers,payload:body===undefined?undefined:JSON.stringify(body)});
  assert.match(String(r.headers['cache-control']),/no-store/);
  return r;
 };
 async function login(username:string,register=true,password=pass):Promise<Auth>{
  const r=await call(register?'register':'login',{}, {username,password});assert.equal(r.statusCode,200,r.body);
  assert.match(String(r.headers['set-cookie']),/HttpOnly; SameSite=Strict; Max-Age=43200; Secure/);
  const cookie=String(r.headers['set-cookie']).split(';')[0], m=await call('me',{cookie});
  return {cookie,csrf:m.json().user.csrf};
 }
 try{
  assert.equal((await call('inventory')).statusCode,401);
  const a=await login('demo-alice'),b=await login('demo-bob'),admin=await login('admin',false,'Distinct admin password only');
  let r=await call('import',a,{rows:[{part:'DEMO-01',qty:42,monthly:100,price:3.525},{part:'DEMO-02',qty:0,price:'--'}]});assert.equal(r.statusCode,200,r.body);
  assert.equal((await call('inventory',a)).json().rows.length,2);
  assert.equal((await call('inventory',b)).json().rows.length,0);
  assert.equal((await call('admin/summary',a)).statusCode,403);
  assert.equal((await call('admin/summary',admin)).json().users.length,0);
  assert.equal((await call('share',a,{enable:true,version:'share-v1'},'https://bad.example')).statusCode,403);
  assert.equal((await call('share',{cookie:a.cookie},{enable:true,version:'share-v1'})).statusCode,403);
  assert.equal((await call('share',a,{enable:true})).statusCode,400);
  assert.equal((await call('share',a,{enable:true,version:'share-v1'})).statusCode,200);
  const s=(await call('admin/summary',admin)).json();assert.equal(s.users[0].username,'demo-alice');assert.equal(s.users[0].total_qty,42);
  const id=s.users[0].id;
  assert.equal((await call('admin/inventory?uid='+id,admin)).json().rows[0].part,'DEMO-01');
  assert.equal((await call('admin/inventory?uid='+id,b)).statusCode,403);
  const dev=await call('devices/create',a,{label:'test Chrome',consent:'device-upload-v1'});assert.equal(dev.statusCode,200,dev.body);
  const secret=dev.json().token,deviceId=String(dev.json().id);assert.match(secret,/^[a-f0-9]{64}$/);assert.equal((await call('devices',b)).json().devices.length,0);
  assert.ok(!(await call('devices',a)).body.includes(secret));
  const ext='chrome-extension://aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', batch={consent:'device-upload-v1',batch_id:'00000000-0000-4000-8000-000000000001',rows:[{part:'DEMO-MARKET',qty:21,market_stock:450,monthly:85,price:1.25}]};
  assert.equal((await call('device/sync',{bearer:secret},batch,'https://evil.example')).statusCode,403);
  assert.equal((await call('device/sync',{},batch,ext)).statusCode,401);
  assert.equal((await call('inventory',{bearer:secret})).statusCode,401);
  assert.equal((await call('device/sync',{bearer:secret},batch,ext)).statusCode,200);
  assert.equal((await call('device/sync',{bearer:secret},batch,ext)).json().reused,true);
  assert.equal((await call('device/sync',{bearer:secret},{...batch,rows:[{part:'DEMO-OTHER',qty:99}]},ext)).statusCode,409);
  assert.equal((await call('history?part=DEMO-MARKET',a)).json().rows.length,1);
  assert.equal((await call('inventory',b)).json().rows.length,0);
  let market=(await call('admin/inventory?uid='+id,admin)).json().rows.find((r:any)=>r.part==='DEMO-MARKET');
  assert.equal(market.market_stock,null); // legacy consent doesn't disclose newly added data
  assert.equal((await call('admin/history?uid='+id+'&part=DEMO-MARKET',admin)).statusCode,404);
  assert.equal((await call('share',a,{enable:true,version:'share-v2'})).statusCode,200);
  market=(await call('admin/inventory?uid='+id,admin)).json().rows.find((r:any)=>r.part==='DEMO-MARKET');assert.equal(market.market_stock,450);
  assert.equal((await call('admin/history?uid='+id+'&part=DEMO-MARKET',admin)).json().rows.length,1);
  await call('devices/revoke',b,{id:deviceId}); // another user cannot revoke it
  assert.equal((await call('device/sync',{bearer:secret},batch,ext)).statusCode,200);
  assert.equal((await call('devices/revoke',a,{id:deviceId})).statusCode,200);
  assert.equal((await call('device/sync',{bearer:secret},batch,ext)).statusCode,401);

  assert.equal((await call('import',a,{rows:[{part:'DEMO-01',qty:84,monthly:101,price:3.6}]})).statusCode,200);
  assert.equal((await call('history?part=DEMO-01',a)).json().rows.length,2);
  assert.equal((await call('history?part=DEMO-01',b)).json().rows.length,0);
  assert.equal((await call('share',a,{enable:false})).statusCode,200);
  assert.equal((await call('admin/inventory?uid='+id,admin)).statusCode,404);
  assert.equal((await call('admin/history?uid='+id+'&part=DEMO-MARKET',admin)).statusCode,404);
  assert.equal((await call('admin/summary',admin)).json().users.length,0);
  assert.equal((await call('import',a,{rows:[{part:'DEMO-01',qty:-1}]})).statusCode,400);
  assert.equal((await call('import',a,{rows:[{part:'DEMO-01'},{part:'demo-01'}]})).statusCode,400);
  assert.match((await call('export',a)).body,/DEMO-01/);
  assert.equal((await call('delete-part',a,{part:'DEMO-01'})).statusCode,200);
  assert.equal((await call('history?part=DEMO-01',a)).json().rows.length,0);
  assert.equal((await call('delete-account',a,{password:pass})).statusCode,200);
  assert.equal((await call('inventory',a)).statusCode,401);
  assert.equal((await call('admin/audit',admin)).statusCode,200);
 }finally{await app.close();await db.close()}
});
