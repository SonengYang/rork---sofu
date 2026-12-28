// Node 24, in-memory SQLite. Only sessions are seeded. No SMS, fetch or real credentials.
import {readFileSync} from 'node:fs'
import {stripTypeScriptTypes} from 'node:module'
import {DatabaseSync} from 'node:sqlite'
import assert from 'node:assert/strict'
const read = name=>readFileSync(new URL('../'+name+'.ts',import.meta.url),'utf8')
function context(){
 const db=new DatabaseSync(':memory:')
 return {db,blockConcurrencyWhile:f=>f(),storage:{
   transactionSync(f){ db.exec('BEGIN'); try{ const value=f(); db.exec('COMMIT'); return value }catch(e){db.exec('ROLLBACK');throw e} },
   sql:{exec(q,...args){
     const rows=db.prepare(q).all(...args.map(x=>x instanceof ArrayBuffer?new Uint8Array(x):x))
     return {toArray:()=>rows}
   }}
 }}
}
import {randomBytes,createHash} from 'node:crypto'
const load=(name,pre='')=>import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(pre+'\n'+read(name)
 .replace(/^import .*$/gm,'').replace(/^export \{ TrendDesk.*$/gm,''))).toString('base64'))
const stub='class DurableObject { constructor(ctx,env){this.ctx=ctx;this.env=env} }'
const {AccountDesk}=await load('accounts',stub)
const vault=await load('vault',stub)
globalThis.fixture={...vault,...await load('ai-bridge')}
const {default:worker}=await load('index','const {bridge,IMAGE_NAME,MAX_STATE_BYTES,MAX_IMAGE_BYTES}=globalThis.fixture, charts=[],brands=[];')
let forwards=0
globalThis.fetch=async()=>{forwards++;return Response.json({results:[]})}
const secret=()=>randomBytes(32).toString('hex'), digest=x=>createHash('sha256').update(x).digest('hex')
const a=secret(),b=secret(),host='fixture.rork.live',env={}
function namespace(Type){
 const instances=new Map()
 return {idFromName:x=>x,get(id){
   if(!instances.has(id))instances.set(id,new Type(context(),env))
   return instances.get(id)
 }}
}
env.ACCOUNTS=namespace(AccountDesk)
env.VAULTS=namespace(vault.VaultDesk)
let checks=0
async function call(status,path,token='',data,id='',origin=host){
 const body=data&&JSON.stringify(data)
 const r=await worker.fetch(new Request('https://'+origin+'/v1/'+path,{
  method:body?path.startsWith('vault/')?'PUT':'POST':'GET',body,
  headers:{authorization:'Bearer '+token,'content-type':'application/json','content-length':String(body?.length||0),
   'x-base-version':'0','idempotency-key':id}
 }),env)
 assert.equal(r.status,status,path+' returned '+r.status)
 checks++
 return r.json()
}
const login=(status,slot,credential)=>call(status,'auth/private','',{slot,credential})
await login(404,'a',a)
Object.assign(env,{SOFU_TEST_HOST:host,SOFU_TEST_A_HASH:digest(a),SOFU_TEST_B_HASH:digest(b)})
await login(401,'a',a)
env.SOFU_PRIVATE_PREVIEW='true'
await login(401,'a',b)
await login(401,'c',a)
await call(401,'auth/code','',{})
const x=await login(200,'a',a), y=await login(200,'b',b), z=await login(200,'a',a)
assert.notEqual(x.user.id,y.user.id)
assert.equal(x.user.id,z.user.id)
await call(401,'auth/me',secret())
await call(401,'auth/me',x.token,undefined,'','other.rork.live')
await call(401,'auth/me',x.token.replace('pt_a_', 'pt_b_'))
await call(200,'vault/state',x.token,{items:['a']})
assert.equal((await call(200,'vault/state',y.token)).empty,true)
await call(200,'vault/state',y.token,{items:['b']})
assert.deepEqual((await call(200,'vault/state',z.token)).items,['a'])
env.TRENDS={idFromName:x=>x,get:id=>({latest:async()=>null})}
await call(404,'trends')
await call(403,'looks/refresh','',{})
await call(503,'ai/status',x.token)
Object.assign(env,{SOFU_TEST_AI:'true',SOFU_TEST_CALLS:'3',SOFU_TEST_IMAGES:'1',EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY:secret()})
const search=(n,t,id)=>call(n,'ai/search',t,{type:'lite',query:'fixture',numResults:5,contents:{text:{maxCharacters:1500}}},id)
await search(200,x.token,'search001')
await search(409,z.token,'search001')
const image={model:"google/gemini-3.1-flash-image",modalities:["text","image"],
 providerOptions:{gateway:{models:["google/gemini-3.1-flash-image","google/gemini-2.5-flash-image"]}},
 messages:[{role:"user",content:[{type:"text",text:"fixture"},{type:"image_url",image_url:{url:"data:image/jpeg;base64,AQ=="}}]}]};
const json={messages:image.messages,model:"google/gemini-3.8-flash",temperature:0,max_tokens:400,
 providerOptions:{gateway:{models:["google/gemini-3.8-flash","google/gemini-3.5-flash-lite"]}},
 response_format:{type:"json_schema",json_schema:{strict:true,name:"portrait",schema:{type:"object",properties:{text:{type:"string"}}}}}};
await call(200,'ai/image',z.token,image,'picture001')
await call(429,'ai/status?kind=image',y.token)
await call(429,'ai/status',x.token)
await call(200,'ai/json',y.token,json,'search001')
await search(429,y.token,'search002')
assert.equal(forwards,3)
await call(200,'auth/logout',z.token,{})
await call(401,'vault/state',z.token)
env.SOFU_TEST_A_HASH=digest(secret())
await call(401,'auth/me',x.token)
env.ACCOUNTS.get('preview:'+host).ctx.db.exec('UPDATE sessions SET expires_at=0')
await call(401,'auth/me',y.token)
for(let i=0;i<7;i++)await login(401,'b',a)
await login(429,'b',b)
console.log(checks,'preview route checks,',forwards,'mock forwards')
