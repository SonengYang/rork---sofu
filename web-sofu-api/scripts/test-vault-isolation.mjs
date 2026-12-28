// Node 24, in-memory SQLite. Only sessions are seeded. No SMS, fetch or real credentials.
import {readFileSync} from 'node:fs'
import {stripTypeScriptTypes} from 'node:module'
import {DatabaseSync} from 'node:sqlite'
import assert from 'node:assert/strict'
const read = name=>readFileSync(new URL('../'+name+'.ts',import.meta.url),'utf8')
const index=read('index'), account=read('accounts')
function block(s,start,end='\n}') {
  const i=s.indexOf(start), j=s.indexOf(end,i)
  assert.ok(i>=0 && j>i,start)
  return s.slice(i,j+end.length)
}
const src=[
 'class DurableObject { constructor(ctx,env){this.ctx=ctx;this.env=env} }',
 read('vault').split('\n').slice(1).join('\n'),
 block(account,'const SESSION_TTL_MS',';'), block(account,'async function sha256Hex'),
 ...['export class AccountDesk','private isReview(', 'private pepper()', 'private tokenHash(', 'async userForToken('].map(k=>block(account,k,'\n  }')),
 '}', 'const CORS_HEADERS={}',block(index,'function json('),block(index,'function bearer('),
 block(index,'const noStore =',';'), block(index,'async function vaultRoute'),
 'export async function route(request,env,accounts) { const path=new URL(request.url).pathname',
 block(index,'if (path.startsWith("/v1/vault/"))','\n    }'),'}'
].join('\n')
const {AccountDesk,VaultDesk,route}=await import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(src)).toString('base64'))
function context(){
 const db=new DatabaseSync(':memory:')
 return {db,blockConcurrencyWhile:f=>f(),storage:{
   transactionSync(f){ db.exec('BEGIN'); try{ f(); db.exec('COMMIT') }catch(e){db.exec('ROLLBACK');throw e} },
   sql:{exec(q,...args){
     const rows=db.prepare(q).all(...args.map(x=>x instanceof ArrayBuffer?new Uint8Array(x):x))
     return {toArray:()=>rows}
   }}
 }}
}
const ctx=context(), desk=new AccountDesk(ctx,{AUTH_PEPPER:'synthetic-only'})
const a='a'.repeat(64),a2='c'.repeat(64),b='b'.repeat(64),expired='d'.repeat(64)
for(const [id,t] of [['A',a],['A',a2],['B',b],['B',expired]]){
 ctx.db.prepare('INSERT OR IGNORE INTO users VALUES(?,?,0,0)').run(id,'fake-'+id)
 ctx.db.prepare('INSERT INTO ai_proofs VALUES(?,?)').run(await desk.tokenHash(t),Date.now()+86400000)
 ctx.db.prepare('INSERT INTO sessions VALUES(?,?,0,?)').run(await desk.tokenHash(t),id,t===expired?1:Date.now()+86400000)
}
const vaults=new Map(),env={VAULTS:{idFromName:id=>id,get(id){
 if(!vaults.has(id))vaults.set(id,new VaultDesk(context(),{}))
 return vaults.get(id)
}}}
const call=(token,path='state',body,base=0)=>route(new Request('https://offline.invalid/v1/vault/'+path,{
 method:body?'PUT':'GET',body,headers:{Authorization:'Bearer '+token,'X-Base-Version':String(base)}
}),env,()=>desk)
const image='images/item-12345678.jpg',photo=Uint8Array.of(255,216,255,1)
const state=JSON.stringify({items:['coat'],logs:['coat'],tomorrowStyle:'minimal'})
for(const token of ['',expired,'e'.repeat(64)]) for(const [path,data] of [['state'],['state',state],[image],[image,photo]])
 assert.equal((await call(token,path,data)).status,401)
assert.equal(vaults.size,0)
assert.equal((await call(a,image,photo)).status,200)
assert.equal((await call(a,'state',state)).status,200)
assert.equal(await (await call(a2)).text(),state)
assert.deepEqual(new Uint8Array(await (await call(a2,image)).arrayBuffer()),photo)
assert.deepEqual(await (await call(b)).json(),{empty:true})
assert.equal((await call(b,image)).status,404)
assert.equal((await call(b,'state','{}')).status,200)
assert.equal((await call(b,image,Uint8Array.of(255,216,255,2))).status,200)
assert.deepEqual(new Uint8Array(await (await call(a,image)).arrayBuffer()),photo)
assert.equal(await (await call(a)).text(),state)
const replies=await Promise.all([call(a,'state','{"v":1}',1),call(a2,'state','{"v":2}',1)])
assert.deepEqual(replies.map(r=>r.status).sort(),[200,409])
assert.deepEqual(await (await call(a)).json(),{v:1+replies.findIndex(r=>r.status===200)})
assert.equal(await (await call(b)).text(),'{}')
console.log('PASS 12 unauthorized requests, 2 UIDs, 2 sessions for A, same photo name, competing writes 200/409')
