import { pool } from './db.js';
import { validName, validPass, passwordHash } from './workspace-auth.js';
async function main(){
 const username=process.env.WORKSPACE_ADMIN_USERNAME?.toLowerCase(), password=process.env.WORKSPACE_ADMIN_PASSWORD;
 if(!validName(username)||!validPass(password))throw Error('配置独立管理员用户名及至少12字符的强密码');
 const r=await pool.query("INSERT INTO workspace_users(username,password_hash,role) VALUES($1,$2,'admin') ON CONFLICT(username) DO NOTHING RETURNING id",[username,await passwordHash(password)]);
 if(!r.rowCount)throw Error('用户名已存在；不会提升任何已有普通账号权限');
 console.log('管理员账号创建完成。');
}
main().catch(e=>{console.error(e.message);process.exitCode=1}).finally(()=>pool.end());
