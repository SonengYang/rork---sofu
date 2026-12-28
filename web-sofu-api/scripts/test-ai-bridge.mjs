// Node 24; real route logic + AccountDesk SQL. No network, SMS, credentials or persistent files.
import { DatabaseSync } from "node:sqlite";
import { stripTypeScriptTypes } from "node:module";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import { bridge } from "../ai-bridge.ts";
const db = new DatabaseSync(":memory:");
const storage = {
  sql:{exec(q,...args){ const rows=db.prepare(q).all(...args); return {toArray:()=>rows}; }},
  transactionSync(fn){db.exec("BEGIN");try{const result=fn();db.exec("COMMIT");return result;}catch(e){db.exec("ROLLBACK");throw e;}}
};
const src=readFileSync(new URL("../accounts.ts",import.meta.url),"utf8")
  .replace('import { DurableObject } from "cloudflare:workers";','class DurableObject {constructor(ctx,env){this.ctx=ctx;this.env=env;}}')
  .replace("await sendCodeSms(this.env, phone, code)",'({ok:true,code:"fake"})')
  .replace("const code = randomCode();",'const code = "123456";');
const {AccountDesk}=await import("data:text/javascript;base64,"+Buffer.from(stripTypeScriptTypes(src)).toString("base64"));
const env={AUTH_PEPPER:"fake",REVIEW_PHONE:"13800000000",REVIEW_CODE:"999999",SOFU_AI_ENABLED:"true",
  SOFU_AI_DAILY_CALLS:"4",SOFU_AI_DAILY_IMAGES:"1",EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY:"synthetic"};
const desk=new AccountDesk({storage,blockConcurrencyWhile:fn=>fn()},env);
let forwards=0;
globalThis.fetch=async (url,opts)=>{
  forwards++;
  assert.match(url,/^https:\/\/toolkit\.rork\.com\/v2\/(exa\/search|vercel\/v1\/chat\/completions)$/);
  assert.equal(opts.headers.Authorization,"Bearer synthetic");
  assert.equal(opts.redirect,"error");
  if(opts.headers["idempotency-key"].endsWith("uncertain"))throw Error("timeout");
  return Response.json({ok:true});
};
db.prepare("INSERT INTO users VALUES(?,?,0,0)").run("real",env.REVIEW_PHONE);
const review=(await desk.verify(env.REVIEW_PHONE,env.REVIEW_CODE)).body;
const blocked=await desk.requestCode("13800000001","local",true);
assert.equal(blocked.status,503);
assert.equal(blocked.body?.devCode,undefined);
assert.notEqual(review.user.id,"real");
assert.equal((await desk.userForToken(review.token)).id,review.user.id);
const oldToken="a".repeat(64);
db.prepare("INSERT INTO sessions VALUES(?,?,0,?)").run(await desk.tokenHash(oldToken),"real",Date.now()+60000);
assert.equal(await desk.userForToken(oldToken),null);
for(const k of ["SECRET_ID","SECRET_KEY","SMS_SDK_APP_ID","SMS_SIGN_NAME","SMS_TEMPLATE_ID"])env["TENCENT_"+k]="fixture";
await desk.requestCode("13800000002","local");
const user=(await desk.verify("13800000002","123456")).body;
env.SOFU_AI_USER_ID=user.user.id;
const run=async(kind="status",body={},id="abc00001",token=user.token,settings={})=>{
 const data=JSON.stringify(body);
 const req=new Request("https://local.invalid/v1/ai/"+kind,kind.split("?")[0]==="status"?{}:{method:"POST",body:data,
 headers:{"content-length":String(Buffer.byteLength(data)),"content-type":"application/json","idempotency-key":id}});
 return (await bridge(req,{...env,...settings},desk,token)).status;
};
let checks=0;
function check(value,expected){assert.deepEqual(value,expected);checks++;}
check(await run(),200);
check(await run("status?kind=image",{},undefined,undefined,{SOFU_AI_DAILY_IMAGES:"0"}),503);
check(await run("status?kind=json",{},undefined,undefined,{SOFU_AI_DAILY_IMAGES:"0"}),200);
check(await run("status?kind=unknown"),400);
check(await run("status?kind=image",{},undefined,review.token),403);
check(await run("status?kind=image"),200);
env.TENCENT_SECRET_ID="";
check(await run(),503);
env.TENCENT_SECRET_ID="fixture";
check(await run(undefined,{},undefined,undefined,{SOFU_AI_USER_ID:"u_other"}),403);
check(await run(undefined,{},undefined,undefined,{EXPO_PUBLIC_TOOLKIT_URL:"https://external.invalid"}),503);
check(await run(undefined,{},undefined,""),401);
check(await run(undefined,{},undefined,"bad"),401);
check(await run(undefined,{},undefined,review.token,{SOFU_AI_USER_ID:review.user.id}),403);
check(await run(undefined,{},undefined,oldToken,{SOFU_AI_USER_ID:"real"}),401);
check(await run(undefined,{},undefined,undefined,{SOFU_AI_ENABLED:undefined}),503);
check(await run(undefined,{},undefined,undefined,{EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY:""}),503);
check(await run(undefined,{},undefined,undefined,{SOFU_AI_DAILY_IMAGES:undefined}),503);
const image={model:"google/gemini-3.1-flash-image",modalities:["text","image"],
 providerOptions:{gateway:{models:["google/gemini-3.1-flash-image","google/gemini-2.5-flash-image"]}},
 messages:[{role:"user",content:[{type:"text",text:"fixture"},{type:"image_url",image_url:{url:"data:image/jpeg;base64,AQ=="}}]}]};
const json={messages:image.messages,model:"google/gemini-3.8-flash",temperature:0,max_tokens:400,
 providerOptions:{gateway:{models:["google/gemini-3.8-flash","google/gemini-3.5-flash-lite"]}},
 response_format:{type:"json_schema",json_schema:{strict:true,name:"portrait",schema:{type:"object",properties:{text:{type:"string"}}}}}};
const search={type:"lite",query:"fixture",numResults:5,contents:{text:{maxCharacters:1500}}};
check(await run("image",{...image,model:"other"}),400);
check(await run("image",{...image,providerOptions:{gateway:{models:["other"]}}}),400);
check(await run("image",{...image,messages:[{role:"user",content:Array(13).fill(image.messages[0].content[1])}]}),400);
check(await run("image",JSON.parse(JSON.stringify(image).replace("data:image/jpeg;base64,AQ==","https://external.invalid"))),400);
check(await run("json",{...json,max_tokens:2801}),400);
check(await run("json",{...json,response_format:{}}),400);
check(await run("json",JSON.parse(JSON.stringify(json).replace("portrait","arbitrary"))),400);
check(await run("search",{...search,numResults:6}),400);
check(await run("search",{...search,query:"x".repeat(5000)}),413);
check(forwards,0);
check((await Promise.all([run("image",image),run("image",image)])).sort(),[200,409]);
check(await run("image",image,"secondimage"),429);
check(await run("status?kind=image"),429);
check(await run("status?kind=search"),200);
check(await run("status?kind=json"),200);
check(await run("json",json,"json0001"),200);
check(await run("search",search,"search001"),200);
check(await run("search",search,"uncertain"),502);
check(await run("search",search,"uncertain"),409);
check(await run("json",json,"daylimit"),429);
check(await run("status?kind=json"),429);
check(await run("status?kind=search"),429);
check(forwards,4);
await desk.logout(user.token);
check(await run(),401);
console.log("PASS",checks,"checks, fake forwards",forwards);
