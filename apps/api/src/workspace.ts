import type { FastifyInstance, FastifyRequest, FastifyReply } from 'fastify';
import type { Pool } from 'pg';
import { hash, token, validName, validPass, passwordHash, passwordOK } from './workspace-auth.js';
type User={id:string;username:string;role:'user'|'admin';shared:boolean;csrf:string;sid:string};
type Inv={part:string;brand:string;qty:number|null;monthly:number|null;price:number|null;updated:string};
const normalize=(r:any):Inv=>({part:r.part,brand:r.brand,qty:r.qty===null?null:Number(r.qty),monthly:r.monthly===null?null:Number(r.monthly),price:r.price===null?null:Number(r.price),updated:new Date(r.updated_at).toISOString()});
const str=(x:unknown)=>typeof x==='string'?x.trim():'';
const num=(v:unknown,integer:boolean)=>{if(v===null||v===undefined||v===''||v==='--')return null;if(typeof v!=='number'&&typeof v!=='string')throw Error('无效数值');const s=String(v).replace(/,/g,'').trim(),n=Number(s);if(!/^\d+(?:\.\d{1,6})?$/.test(s)||!Number.isFinite(n)||n>1e12||(integer&&!Number.isSafeInteger(n)))throw Error('数量或价格格式无效');return n};
function rows(input:unknown){
 if(!Array.isArray(input)||!input.length||input.length>10000)throw Error('每批1–10000行');
 const seen=new Set<string>();return input.map(v=>{if(!v||typeof v!=='object')throw Error('无效记录');const part=str(v.part).toUpperCase(),brand=str(v.brand);if(!/^[A-Z0-9][A-Z0-9 ._+/#:-]{0,98}$/.test(part)||brand.length>80||/[\x00-\x1f]/.test(brand))throw Error('无效料号或品牌');if(seen.has(part))throw Error('重复料号：'+part);seen.add(part);return{part,brand,qty:num(v.qty,true),monthly:num(v.monthly,true),price:num(v.price,false)}})
}
const csv=(v:unknown)=>{let s=String(v??'');if(/^\s*[=+\-@]/.test(s))s="'"+s;return '"'+s.replaceAll('"','""')+'"'};
export function registerWorkspace(app:FastifyInstance,pool:Pool,{origin}:{origin:string}){
 const o=new URL(origin);if(o.origin!==origin||!['https:','http:'].includes(o.protocol)||o.protocol==='http:'&&!['127.0.0.1','localhost'].includes(o.hostname))throw Error('WORKSPACE_ORIGIN 仅允许 HTTPS 或本地开发地址');
 const secure=o.protocol==='https:'?'; Secure':'';
 const cookie=(id:string,max=43200)=>'iccp_workspace='+id+'; Path=/api/workspace; HttpOnly; SameSite=Strict; Max-Age='+max+secure;
 const q=async(sql:string,params:any[]=[])=>(await pool.query(sql,params)).rows;
 const one=async(sql:string,params:any[]=[])=> (await q(sql,params))[0];
 const readSession=async(req:FastifyRequest):Promise<User|null>=>{const id=(req.headers.cookie??'').match(/(?:^|;\s*)iccp_workspace=([a-f0-9]{64})(?:;|$)/)?.[1];if(!id)return null;return (await one('SELECT u.id,u.username,u.role,u.shared,s.csrf,s.token_hash sid FROM workspace_sessions s JOIN workspace_users u ON u.id=s.user_id WHERE s.token_hash=$1 AND s.expires_at>NOW()',[hash(id)]))??null};
 const fail=(rep:FastifyReply,status:number,error:string)=>rep.code(status).send({error});
 const audit=async(uid:string,action:string,detail='')=>q('INSERT INTO workspace_audit(actor_id,action,detail) VALUES($1,$2,$3)',[uid,action,detail]);
 app.register(async sub=>{
  sub.addHook('onRequest',async(req,rep)=>{rep.header('Cache-Control','private, no-store, max-age=0').header('Pragma','no-cache').header('Vary','Cookie, Origin').header('X-Content-Type-Options','nosniff');if(req.method==='POST'&&req.headers.origin!==origin)return fail(rep,403,'请求来源不允许')});
  // Keep auth credentials separate from ICNET; all other routes need a valid session and writes need a session CSRF token.
  const authLimits={config:{rateLimit:{max:12,timeWindow:'5 minutes'},cors:false}};
  for(const route of ['register','login'] as const)sub.post('/'+route,authLimits,async(req,rep)=>{
   const body=req.body as any,username=body?.username,password=body?.password;
   if(!validName(username)||!validPass(password))return fail(rep,400,'独立用户名3–32字符、密码12–128字符');
   const name=username.toLowerCase();
   if(route==='register'){
    const r=await pool.query("INSERT INTO workspace_users(username,password_hash) VALUES($1,$2) ON CONFLICT(username) DO NOTHING RETURNING id",[name,await passwordHash(password)]);
    if(!r.rowCount)return fail(rep,409,'用户名不可用');
   }
   const u=await one('SELECT id,password_hash FROM workspace_users WHERE username=$1',[name]);
   if(!u||!await passwordOK(password,u.password_hash))return fail(rep,401,'账号或密码不正确');
   const old=await readSession(req);if(old)await q('DELETE FROM workspace_sessions WHERE token_hash=$1',[old.sid]);
   const id=token();await q("DELETE FROM workspace_sessions WHERE expires_at<=NOW()");
   await q("INSERT INTO workspace_sessions(token_hash,user_id,csrf,expires_at) VALUES($1,$2,$3,NOW()+INTERVAL '12 hours')",[hash(id),u.id,token()]);
   rep.header('Set-Cookie',cookie(id));return {ok:true};
  });
  sub.get('/me',async req=>{const u=await readSession(req);return{user:u?{username:u.username,role:u.role,shared:u.shared,csrf:u.csrf}:null}});
  const access=(admin=false,write=false,handler:(u:User,req:FastifyRequest,rep:FastifyReply)=>Promise<any>)=>async(req:FastifyRequest,rep:FastifyReply)=>{
   const u=await readSession(req);if(!u)return fail(rep,401,'请先登录 IC Sakura 独立账号');if(admin&&u.role!=='admin')return fail(rep,403,'仅管理员可用');if(write&&req.headers['x-csrf-token']!==u.csrf)return fail(rep,403,'CSRF 验证失败');return handler(u,req,rep);
  };
  sub.post('/logout',access(false,true,async(u,_,rep)=>{await q('DELETE FROM workspace_sessions WHERE token_hash=$1',[u.sid]);rep.header('Set-Cookie',cookie('',0));return{ok:true}}));
  sub.get('/inventory',access(false,false,async u=>({rows:(await q('SELECT part,brand,qty,monthly,price,updated_at FROM workspace_inventory WHERE user_id=$1 ORDER BY updated_at DESC,part',[u.id])).map(normalize)})));
  sub.post('/import',{bodyLimit:4_000_000},access(false,true,async(u,req,rep)=>{
   let items;try{items=rows((req.body as any)?.rows)}catch(e){return fail(rep,400,(e as Error).message)}
   const client=await pool.connect();try{
    await client.query('BEGIN');
    await client.query('SELECT id FROM workspace_users WHERE id=$1 FOR UPDATE',[u.id]);
    const count=Number((await client.query('SELECT COUNT(*) n FROM workspace_inventory WHERE user_id=$1',[u.id])).rows[0].n);
    if(count+items.length>100000){await client.query('ROLLBACK');return fail(rep,400,'库存容量已满')}
    const data=JSON.stringify(items);
    await client.query(`INSERT INTO workspace_inventory(user_id,part,brand,qty,monthly,price)
      SELECT $1,r.part,r.brand,r.qty,r.monthly,r.price FROM jsonb_to_recordset($2::jsonb) AS r(part text,brand text,qty bigint,monthly bigint,price numeric)
      ON CONFLICT(user_id,part) DO UPDATE SET brand=EXCLUDED.brand,qty=EXCLUDED.qty,monthly=EXCLUDED.monthly,price=EXCLUDED.price,updated_at=NOW()`,[u.id,data]);
    await client.query(`INSERT INTO workspace_snapshots(user_id,part,qty,monthly,price)
      SELECT $1,r.part,r.qty,r.monthly,r.price FROM jsonb_to_recordset($2::jsonb) AS r(part text,qty bigint,monthly bigint,price numeric)`,[u.id,data]);
    await client.query('COMMIT');return{count:items.length};
   }catch(e){await client.query('ROLLBACK');throw e}finally{client.release()}
  }));
  sub.get('/history',access(false,false,async(u,req)=>({rows:(await q("SELECT part,'' AS brand,qty,monthly,price,updated_at FROM workspace_snapshots WHERE user_id=$1 AND part=$2 ORDER BY id DESC LIMIT 100",[u.id,str((req.query as any)?.part)])).map(normalize)})));
  sub.post('/share',access(false,true,async(u,req,rep)=>{
    const d=req.body as any;if(typeof d?.enable!=='boolean'||(d.enable&&d.version!=='share-v1'))return fail(rep,400,'需要明确确认共享授权');
    await q('UPDATE workspace_users SET shared=$1,shared_at=CASE WHEN $1 THEN NOW() ELSE NULL END WHERE id=$2',[d.enable,u.id]);await audit(u.id,d.enable?'share_enable':'share_revoke','share-v1');return{ok:true};
  }));
  sub.post('/delete-part',access(false,true,async(u,req)=>{await q('DELETE FROM workspace_inventory WHERE user_id=$1 AND part=$2',[u.id,str((req.body as any)?.part)]);return{ok:true}}));
  sub.post('/delete-account',authLimits,access(false,true,async(u,req,rep)=>{
   if(u.role==='admin')return fail(rep,403,'管理员账户须由部署者管理');const p=(req.body as any)?.password,r=await one('SELECT password_hash FROM workspace_users WHERE id=$1',[u.id]);if(!r||!validPass(p)||!await passwordOK(p,r.password_hash))return fail(rep,403,'密码不正确');
   await q('DELETE FROM workspace_users WHERE id=$1',[u.id]);rep.header('Set-Cookie',cookie('',0));return{ok:true};
  }));
  sub.get('/export',access(false,false,async(u,_,rep)=>{const data=(await q('SELECT part,brand,qty,monthly,price,updated_at FROM workspace_inventory WHERE user_id=$1 ORDER BY part',[u.id])).map(normalize);rep.type('text/csv;charset=utf-8').header('Content-Disposition','attachment; filename=inventory.csv');return '\ufeff'+['料号,品牌,自有库存量,月搜索量,参考价（元）,更新时间',...data.map(r=>[r.part,r.brand,r.qty,r.monthly,r.price,r.updated].map(csv).join(','))].join('\r\n')}));
  sub.get('/admin/summary',access(true,false,async u=>{
   await audit(u.id,'view_shared_summary');
   const users=(await q("SELECT u.id,u.username,u.shared_at,COUNT(i.part) parts,COALESCE(SUM(i.qty),0) total_qty,COALESCE(SUM(i.qty*i.price),0) estimate FROM workspace_users u LEFT JOIN workspace_inventory i ON i.user_id=u.id WHERE u.shared AND u.role='user' GROUP BY u.id ORDER BY COUNT(i.part) DESC")).map(r=>({id:r.id,username:r.username,share_at:new Date(r.shared_at).toISOString(),parts:Number(r.parts),total_qty:Number(r.total_qty),estimate:Number(r.estimate)}));
   const hot=(await q("SELECT i.part,COUNT(*) users,COALESCE(SUM(i.qty),0) total_qty,MAX(i.monthly) monthly FROM workspace_inventory i JOIN workspace_users u ON u.id=i.user_id WHERE u.shared AND u.role='user' GROUP BY i.part ORDER BY COUNT(*) DESC,MAX(i.monthly) DESC NULLS LAST LIMIT 100")).map(r=>({part:r.part,users:Number(r.users),total_qty:Number(r.total_qty),monthly:r.monthly===null?null:Number(r.monthly)}));return{users,hot};
  }));
  sub.get('/admin/inventory',access(true,false,async(u,req,rep)=>{
   const id=str((req.query as any)?.uid);if(!/^\d{1,18}$/.test(id))return fail(rep,400,'无效用户');
   // In the same query the consent predicate is checked again, so an already-revoked user's rows never leak.
   const allowed=await one("SELECT id FROM workspace_users WHERE id=$1 AND shared AND role='user'",[id]);if(!allowed)return fail(rep,404,'用户未共享或已撤回');
   const data=await q("SELECT i.part,i.brand,i.qty,i.monthly,i.price,i.updated_at FROM workspace_inventory i JOIN workspace_users u ON u.id=i.user_id WHERE u.id=$1 AND u.shared AND u.role='user' ORDER BY i.monthly DESC NULLS LAST,i.part",[id]);await audit(u.id,'view_shared_inventory',id);return{rows:data.map(normalize)};
  }));
  sub.get('/admin/audit',access(true,false,async u=>({rows:(await q('SELECT action,detail,created_at FROM workspace_audit WHERE actor_id=$1 ORDER BY id DESC LIMIT 100',[u.id])).map(r=>({action:r.action,detail:r.detail,time:new Date(r.created_at).toISOString()}))})));
 },{prefix:'/api/workspace'});
}
