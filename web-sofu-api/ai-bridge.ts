// Closed pilot. Network destinations and gateway options are never caller supplied.
export interface BridgeEnv {
  SOFU_AI_ENABLED?: string;
  SOFU_AI_USER_ID?: string;
  SOFU_AI_DAILY_CALLS?: string;
  SOFU_AI_DAILY_IMAGES?: string;
  EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY?: string;
  EXPO_PUBLIC_TOOLKIT_URL?: string;
}
type Desk = {
  authorizeAI(token: string): Promise<string>;
  aiCapacity(image: boolean, calls: number, images: number): Promise<boolean>;
  reserveAI(token: string, id: string, image: boolean, calls: number, images: number): Promise<string>;
};
const origin = "https://toolkit.rork.com";
const names = new Set("anchor_reasons compose critic curation daily_style directions gap_plan garment garment_attrs inspirations journal_praise outfit portrait portrait_check product sizechart style_dna style_dna_journal_evidence style_dna_journal_tags today_input trends trip".split(" "));
const vision = "google/gemini-3.8-flash", fast = "google/gemini-3.5-flash-lite";
const picture = "google/gemini-3.1-flash-image";
const exact = (v: any, keys: string) => v && typeof v === "object" && !Array.isArray(v)
  && Object.keys(v).sort().join(" ") === keys.split(" ").sort().join(" ");
const bounded = (n: number, cap: number) => Number.isSafeInteger(n) && n > 0 && n <= cap;

function validSchema(s: any, depth = 0): boolean {
  if (!s || depth > 10 || typeof s !== "object" || Array.isArray(s)) return false;
  if (Object.keys(s).some(k => !["type","properties","required","items","additionalProperties","enum","minimum","maximum","minItems","maxItems","description"].includes(k))) return false;
  if (s.additionalProperties !== undefined && s.additionalProperties !== false) return false;
  if (s.enum !== undefined && (!Array.isArray(s.enum) || !s.enum.every((v: unknown) => ["number","boolean","string"].includes(typeof v)))) return false;
  if (s.description !== undefined && typeof s.description !== "string") return false;
  if (s.type === "object") {
    const p = s.properties;
    return p && typeof p === "object" && !Array.isArray(p) && Object.keys(p).length <= 100
      && Object.keys(p).every(k => /^[a-zA-Z0-9_]{1,80}$/.test(k) && validSchema(p[k], depth+1))
      && (!s.required || (Array.isArray(s.required) && s.required.every((k: unknown) => typeof k === "string" && Object.hasOwn(p,k))));
  }
  if (s.type === "array") return validSchema(s.items, depth+1);
  return ["string","number","integer","boolean"].includes(s.type);
}

function payload(kind: string, b: any) {
  if (kind === "search") {
    if (!exact(b,"query type numResults contents") || typeof b.query !== "string" || !bounded(b.query.trim().length,512)
      || !bounded(b.numResults,5) || b.type !== "lite" || b.contents?.text?.maxCharacters !== 1500) return;
    return {query:b.query, type:"lite", numResults:b.numResults, contents:{text:{maxCharacters:1500}}};
  }
  const image = kind === "image";
  if (!exact(b, image ? "model modalities providerOptions messages" : "model messages max_tokens temperature providerOptions response_format")) return;
  const model = b.model;
  if (image ? model !== picture : model !== vision && model !== fast) return;
  const fallback = image ? "google/gemini-2.5-flash-image" : model === vision ? fast : "google/gemini-3.1-flash-lite";
  const providerOptions = {gateway:{models:[model, fallback]}};
  if (JSON.stringify(b.providerOptions) !== JSON.stringify(providerOptions)) return;
  const msg = b.messages?.[0];
  if (!Array.isArray(b.messages) || b.messages.length !== 1 || !exact(msg,"role content") || msg.role !== "user" || !Array.isArray(msg.content)) return;
  let photos = 0, text = 0;
  for (const part of msg.content) {
    if (part?.type === "text" && exact(part,"type text") && typeof part.text === "string") text += part.text.length;
    else if (part?.type === "image_url" && exact(part,"type image_url") && exact(part.image_url,"url")
      && typeof part.image_url.url === "string" && /^data:image\/jpeg;base64,[A-Za-z0-9+/]+={0,2}$/.test(part.image_url.url)) photos++;
    else return;
  }
  if (!bounded(text,64000) || photos > 12 || msg.content.length > 32) return;
  const base = {model, providerOptions, messages:b.messages};
  if (image) return JSON.stringify(b.modalities) === '["text","image"]' ? {...base,modalities:["text","image"]} : undefined;
  const fmt = b.response_format, spec = fmt?.json_schema;
  if (!bounded(b.max_tokens,2800) || typeof b.temperature !== "number" || b.temperature < 0 || b.temperature > 0.6
    || !exact(fmt,"type json_schema") || fmt.type !== "json_schema" || !exact(spec,"name strict schema")
    || !names.has(spec.name) || spec.strict !== true || spec.schema?.type !== "object"
    || JSON.stringify(spec.schema).length > 32000 || !validSchema(spec.schema)) return;
  return {...base, max_tokens:b.max_tokens, temperature:b.temperature, response_format:fmt};
}

const error = (status: number, code: string) => Response.json({error:code},{status,headers:{"Cache-Control":"no-store"}});
export async function bridge(req: Request, env: BridgeEnv, desk: Desk, token: string, scope: "production" | "preview" = "production"): Promise<Response> {
  try {
    const kind = new URL(req.url).pathname.split("/").pop()!;
    if (!["json","image","search","status"].includes(kind) || req.method !== (kind === "status" ? "GET" : "POST")) return error(404,"not_found");
    if (!token) return error(401,"login");
    if (env.SOFU_AI_ENABLED !== "true") return error(503,"disabled");
    const key = env.EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY, calls = Number(env.SOFU_AI_DAILY_CALLS), images = Number(env.SOFU_AI_DAILY_IMAGES);
    if (!key || !/^[A-Za-z0-9._~+/-]+=*$/.test(key) || /^(empty|null|undefined)$/i.test(key)
      || (env.EXPO_PUBLIC_TOOLKIT_URL || origin) !== origin || !env.SOFU_AI_USER_ID
      || !bounded(calls,50) || !Number.isInteger(images) || images < 0 || images > Math.min(calls,8)) return error(503,"unconfigured");
    const user = await desk.authorizeAI(token);
    if (!user) return error(401,"login");
    if (user === "unconfigured") return error(503,"unconfigured");
    const allowed = scope === "preview" ? /^preview_[a-f0-9]{32}$/ : /^u_[a-f0-9]{20}$/;
    if (!allowed.test(user) || user !== env.SOFU_AI_USER_ID) return error(403,"forbidden");
    if (kind === "status") {
      const requested = new URL(req.url).searchParams.get("kind");
      if (requested !== null && !["json","image","search"].includes(requested)) return error(400,"invalid");
      if (requested === "image" && images === 0) return error(503,"images_disabled");
      if (!await desk.aiCapacity(requested === "image",calls,images)) return error(429,"limit");
      return Response.json({ready:true},{headers:{"Cache-Control":"no-store"}});
    }
    const id = req.headers.get("idempotency-key") || "";
    if (!/^[a-zA-Z0-9_-]{8,96}$/.test(id) || req.headers.get("content-type") !== "application/json" || req.headers.has("content-encoding")) return error(400,"invalid");
    const limit = kind === "search" ? 4096 : 4400000;
    if (!bounded(Number(req.headers.get("content-length")),limit)) return error(413,"size");
    const raw = await req.arrayBuffer();
    if (raw.byteLength > limit) return error(413,"size");
    let body;
    try { body = payload(kind, JSON.parse(new TextDecoder().decode(raw))); } catch { return error(400,"invalid"); }
    if (!body) return error(400,"invalid");
    const result = await desk.reserveAI(token,id,kind === "image",calls,images);
    if (result === "blocked") return error(403,"forbidden");
    if (result !== "ok") return result === "duplicate" ? error(409,"duplicate") : error(429,"limit");
    const path = kind === "search" ? "/v2/exa/search" : "/v2/vercel/v1/chat/completions";
    const upstream = await fetch(origin+path,{method:"POST",redirect:"error",headers:{
      "Content-Type":"application/json",Authorization:"Bearer "+key,"idempotency-key":"sofu-"+user+"-"+id
    },body:JSON.stringify(body)});
    if (!upstream.ok) return error(502,"provider");
    return new Response(upstream.body,{headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
  } catch { return error(502,"unavailable"); }
}
