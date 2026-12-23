import { randomBytes, createHash, scrypt, timingSafeEqual } from 'node:crypto';
import { promisify } from 'node:util';
const derive=promisify(scrypt);
export const token=()=>randomBytes(32).toString('hex');
export const hash=(s:string)=>createHash('sha256').update(s).digest('hex');
export const validName=(n:unknown):n is string=>typeof n==='string'&&/^[a-zA-Z0-9_.-]{3,32}$/.test(n);
export const validPass=(p:unknown):p is string=>typeof p==='string'&&p.length>=12&&p.length<=128;
export async function passwordHash(p:string,s=randomBytes(16).toString('hex')){
 return s+':'+(await derive(p,s,64) as Buffer).toString('hex');
}
export async function passwordOK(p:string,h:string){
 const [s,b]=h.split(':');if(!/^[a-f0-9]{32}$/.test(s||'')||!/^[a-f0-9]{128}$/.test(b||''))return false;
 return timingSafeEqual(Buffer.from((await passwordHash(p,s)).split(':')[1],'hex'),Buffer.from(b,'hex'));
}
