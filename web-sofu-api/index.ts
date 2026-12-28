import { bridge, type BridgeEnv } from "./ai-bridge";
import { charts } from "./charts";
import { brands } from "./brands";
import { TrendDesk, type TrendEnv } from "./trends";
import { AccountDesk, type AccountEnv, type AuthResult } from "./accounts";
import { privacyPage, termsPage } from "./legal";
import { VaultDesk, IMAGE_NAME, MAX_IMAGE_BYTES, MAX_STATE_BYTES } from "./vault";

export { TrendDesk, AccountDesk, VaultDesk };

type Env = BridgeEnv & TrendEnv & AccountEnv & { VAULTS: DurableObjectNamespace<VaultDesk> };

// Backend for the Sofu app: the read-only size library, the weekly trend report,
// phone-number accounts, and each account's wardrobe backup (state + photos), readable only with its own login.

const VERSION = 1;
const UPDATED = "2026-12";
const SOURCE = "按各品牌公开的尺码体系和常见版型说明整理，仅供参考，不是品牌官方尺码表。";

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, PUT, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, If-None-Match, Authorization, X-Base-Version, X-Device-Id, X-Force",
};

const library = { version: VERSION, updated: UPDATED, source: SOURCE, charts, brands };
const libraryBody = JSON.stringify(library);
const libraryTag = `"lib-${VERSION}-${hash(libraryBody)}"`;

function hash(text: string): string {
  let h = 2166136261;
  for (let i = 0; i < text.length; i++) {
    h ^= text.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return (h >>> 0).toString(16);
}

function json(body: unknown, status = 200, extra: Record<string, string> = {}): Response {
  return new Response(typeof body === "string" ? body : JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", ...CORS_HEADERS, ...extra },
  });
}

const cache = { "Cache-Control": "public, max-age=86400" };

async function verifyCron(request: Request, secret: string | undefined): Promise<string | null> {
  const body = await request.text();
  const header = request.headers.get("X-Rork-Cron-Signature") ?? "";
  if (!secret || !header.startsWith("sha256=")) return null;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const mac = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(body)));
  const expected = [...mac].map((b) => b.toString(16).padStart(2, "0")).join("");
  const given = header.slice(7).toLowerCase();
  if (given.length !== expected.length) return null;
  let diff = 0;
  for (let i = 0; i < expected.length; i++) diff |= expected.charCodeAt(i) ^ given.charCodeAt(i);
  return diff === 0 ? body : null;
}

function authReply(r: AuthResult): Response {
  if (r.ok) return json(r.body, r.status, { "Cache-Control": "no-store" });
  const extra: Record<string, string> = { "Cache-Control": "no-store" };
  if (r.retryAfter) extra["Retry-After"] = String(r.retryAfter);
  return json({ error: r.error, message: r.message, retryAfter: r.retryAfter ?? null }, r.status, extra);
}

function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function bearer(request: Request): string {
  const h = request.headers.get("Authorization") ?? "";
  return h.startsWith("Bearer ") ? h.slice(7).trim() : "";
}

async function readBody(request: Request): Promise<Record<string, unknown>> {
  try {
    const text = await request.text();
    if (text.length > 2000) return {};
    const v = JSON.parse(text);
    return v && typeof v === "object" ? (v as Record<string, unknown>) : {};
  } catch {
    return {};
  }
}

function html(body: string): Response {
  return new Response(body, {
    headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "public, max-age=3600" },
  });
}

// A preview worker never falls through to production authentication or the global account object.
async function privateRoute(request: Request, path: string, env: Env): Promise<Response> {
  const host = env.SOFU_TEST_HOST, url = new URL(request.url);
  const denied = () => json({error:"signed_out",message:"测试会话不可用。"},401,noStore);
  if (env.SOFU_PRIVATE_PREVIEW !== "true" || !host || !/^[a-z0-9-]+\.rork\.live$/.test(host)
      || url.origin !== "https://" + host) return denied();
  const desk = env.ACCOUNTS.get(env.ACCOUNTS.idFromName("preview:" + host));
  if (path === "/v1/auth/private" && request.method === "POST") {
    const length = Number(request.headers.get("content-length"));
    if (!(length > 0 && length <= 256) || request.headers.has("content-encoding")) return denied();
    const body = await readBody(request);
    if (typeof body.slot !== "string" || typeof body.credential !== "string") return denied();
    return authReply(await desk.previewLogin(body.slot,body.credential));
  }
  const token = bearer(request);
  const logout = path === "/v1/auth/logout" && request.method === "POST";
  const user = await desk.previewSession(token, logout);
  if (!user) return denied();
  if (logout) return json({ok:true},200,noStore);
  if (path === "/v1/auth/me" && request.method === "GET") return json({user},200,noStore);
  if (path.startsWith('/v1/vault/'))
    return vaultRoute(request,path,env.VAULTS.get(env.VAULTS.idFromName("preview:"+host+":"+user.id)));
  if (path.startsWith("/v1/ai/")) {
    // An internal bridge principal only, never an AccountDesk phone/vault ID.
    const principal = user.id;
    const settings: BridgeEnv = {
      SOFU_AI_ENABLED: env.SOFU_TEST_AI, SOFU_AI_USER_ID: principal,
      SOFU_AI_DAILY_CALLS: env.SOFU_TEST_CALLS, SOFU_AI_DAILY_IMAGES: env.SOFU_TEST_IMAGES,
      EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY: env.EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY,
      EXPO_PUBLIC_TOOLKIT_URL: env.EXPO_PUBLIC_TOOLKIT_URL
    };
    return bridge(request,settings,{
      authorizeAI: async t => (await desk.previewSession(t))?.id === user.id ? principal : "",
      aiCapacity: async (image,calls,images) => (await desk.previewQuota(token,image,calls,images)) === "ok",
      reserveAI: (t,id,image,calls,images) => desk.previewQuota(t,image,calls,images,id)
    },token,"preview");
  }
  return denied();
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const path = new URL(request.url).pathname.replace(/\/+$/, "") || "/";
    const preview = env.SOFU_PRIVATE_PREVIEW === "true" || !!env.SOFU_TEST_HOST;
    if (preview && (path.endsWith("/refresh") || (path.startsWith("/v1/anchors") && request.method !== "GET")))
      return json({error:"disabled"},403,noStore);
    if (preview &&
        ["/v1/auth/","/v1/vault/","/v1/ai/"].some(prefix => path.startsWith(prefix))) {
      return privateRoute(request,path,env);
    }
    const desk = () => env.TRENDS.get(env.TRENDS.idFromName(preview ? "preview:" + env.SOFU_TEST_HOST : "global"));
    const accounts = () => env.ACCOUNTS.get(env.ACCOUNTS.idFromName("global"));

    if (path.startsWith("/v1/ai/")) {
      return bridge(request, env, accounts(), bearer(request));
    }

    // 账号：手机号 + 短信验证码。
    if (path.startsWith("/v1/auth/")) {
      const route = `${request.method} ${path}`;
      if (route === "POST /v1/auth/code") {
        const body = await readBody(request);
        const ip = request.headers.get("CF-Connecting-IP") ?? "unknown";
        return authReply(await accounts().requestCode(body.phone, ip));
      }
      if (route === "POST /v1/auth/verify") {
        const body = await readBody(request);
        return authReply(await accounts().verify(body.phone, body.code));
      }
      if (route === "GET /v1/auth/me") return authReply(await accounts().me(bearer(request)));
      if (route === "POST /v1/auth/logout") return authReply(await accounts().logout(bearer(request)));
      if (route === "DELETE /v1/auth/account") {
        // 先删这个人的衣橱备份，再删账号。
        const user = await accounts().userForToken(bearer(request));
        if (user) await env.VAULTS.get(env.VAULTS.idFromName(user.id)).wipe();
        return authReply(await accounts().deleteAccount(bearer(request)));
      }
      return json({ error: "not_found" }, 404);
    }

    // 衣橱备份：只有登录令牌对应的账号能读写自己那一份。
    if (path.startsWith("/v1/vault/")) {
      const user = await accounts().userForToken(bearer(request));
      if (!user) return json({ error: "signed_out", message: "登录已失效，请重新登录。" }, 401, { "Cache-Control": "no-store" });
      return vaultRoute(request, path, env.VAULTS.get(env.VAULTS.idFromName(user.id)));
    }

    if (path === "/privacy") return html(privacyPage);
    if (path === "/terms") return html(termsPage);

    // Weekly cron: build a fresh 当季趋势 report.
    if (path === "/v1/trends/refresh" && request.method === "POST") {
      if ((await verifyCron(request, env.CRON_SECRET)) === null) return json({ error: "unauthorized" }, 401);
      const scheduled = await desk().requestRefresh(true);
      return json({ ok: true, scheduled });
    }

    // Mid-week cron (and the first seed): grow the 参考库 without a new trend report.
    if (path === "/v1/looks/refresh" && request.method === "POST") {
      if ((await verifyCron(request, env.CRON_SECRET)) === null) return json({ error: "unauthorized" }, 401);
      const scheduled = await desk().requestLooks();
      return json({ ok: true, scheduled });
    }

    // 9.0 灵感锚点：只有带管理密钥的人能添加或删除。
    if (path === "/v1/anchors" && (request.method === "POST" || request.method === "DELETE")) {
      const key = env.ANCHORS_ADMIN_KEY ?? "";
      const given = bearer(request);
      if (!key || !safeEqual(given, key)) return json({ error: "unauthorized" }, 401, { "Cache-Control": "no-store" });
      if (request.method === "DELETE") {
        const id = new URL(request.url).searchParams.get("id") ?? "";
        return json({ ok: await desk().removeAnchor(id) }, 200, { "Cache-Control": "no-store" });
      }
      let parsed: unknown;
      try {
        const text = await request.text();
        if (text.length > 200_000) return json({ error: "too_large" }, 413);
        parsed = JSON.parse(text);
      } catch {
        return json({ error: "bad_json" }, 400);
      }
      const list = Array.isArray(parsed) ? parsed : [parsed];
      return json(await desk().upsertAnchors(list), 200, { "Cache-Control": "no-store" });
    }

    if (request.method !== "GET" && request.method !== "HEAD") {
      return json({ error: "method_not_allowed" }, 405, { Allow: "GET, OPTIONS" });
    }

    // The latest report. A missing or stale one also schedules a build, so the feed heals itself.
    if (path === "/v1/trends") {
      const d = desk();
      const latest = await d.latest();
      if (!preview) await d.requestRefresh(false);
      if (!latest) return json({ error: "not_ready" }, 404, { "Cache-Control": "no-store" });
      const tag = `"tr-${latest.createdAt}"`;
      const headers = { "Cache-Control": "public, max-age=3600", ETag: tag };
      if (request.headers.get("If-None-Match") === tag) {
        return new Response(null, { status: 304, headers: { ...CORS_HEADERS, ...headers } });
      }
      return json(latest.body, 200, headers);
    }

    // 参考库: every real outfit collected so far, growing each week.
    if (path === "/v1/looks") {
      const { body, tag } = await desk().looks();
      const headers = { "Cache-Control": "public, max-age=3600", ETag: tag };
      if (request.headers.get("If-None-Match") === tag) {
        return new Response(null, { status: 304, headers: { ...CORS_HEADERS, ...headers } });
      }
      return json(body, 200, headers);
    }

    if (path === "/v1/anchors") {
      const { body, tag } = await desk().anchorList();
      const headers = { "Cache-Control": "public, max-age=600", ETag: tag };
      if (request.headers.get("If-None-Match") === tag) {
        return new Response(null, { status: 304, headers: { ...CORS_HEADERS, ...headers } });
      }
      return json(body, 200, headers);
    }

    if (path === "/ping") {
      return json({ ok: true, version: VERSION, now: new Date().toISOString() });
    }

    if (path === "/v1/library") {
      if (request.headers.get("If-None-Match") === libraryTag) {
        return new Response(null, { status: 304, headers: { ...CORS_HEADERS, ...cache, ETag: libraryTag } });
      }
      return json(libraryBody, 200, { ...cache, ETag: libraryTag });
    }

    if (path === "/v1/product") {
      const target = new URL(request.url).searchParams.get("url") ?? "";
      return json(await readProduct(target));
    }

    const match = path.match(/^\/v1\/brands\/([a-z0-9-]+)$/);
    if (match) {
      const brand = brands.find((b) => b.id === match[1]);
      if (!brand) return json({ error: "brand_not_found" }, 404);
      return json({ version: VERSION, updated: UPDATED, source: SOURCE, brand }, 200, cache);
    }

    // A friendly answer for anyone opening the address in a browser: this is the app's backend, not a website.
    if (path === "/") {
      return json({ ok: true, name: "索服 API", version: VERSION, now: new Date().toISOString() });
    }

    return json({ error: "not_found" }, 404);
  },
} satisfies ExportedHandler<Env>;

// MARK: Vault

const noStore = { "Cache-Control": "no-store" };

async function vaultRoute(request: Request, path: string, vault: DurableObjectStub<VaultDesk>): Promise<Response> {
  const m = request.method;

  if (path === "/v1/vault/state" && m === "GET") {
    const s = await vault.readState();
    if (!s) return json({ empty: true }, 200, noStore);
    return new Response(s.data, {
      headers: {
        "Content-Type": "application/json", ...CORS_HEADERS, ...noStore,
        "X-Version": String(s.meta.version), "X-Updated-At": String(s.meta.updatedAt), "X-Device-Id": s.meta.deviceId,
      },
    });
  }

  if (path === "/v1/vault/meta" && m === "GET") {
    return json({ meta: await vault.meta() }, 200, noStore);
  }

  if (path === "/v1/vault/state" && m === "PUT") {
    const len = Number(request.headers.get("Content-Length") ?? "0");
    if (len > MAX_STATE_BYTES) return json({ error: "too_large", message: "数据太大了。" }, 413);
    const data = await request.arrayBuffer();
    if (data.byteLength === 0 || data.byteLength > MAX_STATE_BYTES) return json({ error: "bad_body", message: "数据不对。" }, 400);
    try {
      JSON.parse(new TextDecoder().decode(data));
    } catch {
      return json({ error: "bad_body", message: "数据不对。" }, 400);
    }
    const base = Number(request.headers.get("X-Base-Version") ?? "0");
    const device = (request.headers.get("X-Device-Id") ?? "").slice(0, 64);
    const force = request.headers.get("X-Force") === "1";
    const r = await vault.writeState(data, Number.isFinite(base) ? base : 0, device, force);
    if (!r.ok) return json({ error: "conflict", message: "另一台手机刚更新过。", meta: r.current }, 409, noStore);
    return json({ meta: r.meta }, 200, noStore);
  }

  if (path === "/v1/vault/images" && m === "GET") {
    return json({ names: await vault.imageNames() }, 200, noStore);
  }

  if (path === "/v1/vault/prune" && m === "POST") {
    let keep: string[] = [];
    try {
      const body = (await request.json()) as { keep?: unknown };
      if (Array.isArray(body.keep)) keep = body.keep.filter((x): x is string => typeof x === "string").slice(0, 20000);
    } catch {
      return json({ error: "bad_body" }, 400);
    }
    return json({ removed: await vault.prune(keep) }, 200, noStore);
  }

  const img = path.match(/^\/v1\/vault\/images\/([^/]+)$/);
  if (img) {
    const name = decodeURIComponent(img[1]);
    if (!IMAGE_NAME.test(name)) return json({ error: "bad_name" }, 400);
    if (m === "PUT") {
      const data = await request.arrayBuffer();
      if (data.byteLength === 0 || data.byteLength > MAX_IMAGE_BYTES) return json({ error: "too_large", message: "照片太大了。" }, 413);
      const head = new Uint8Array(data.slice(0, 3));
      if (head[0] !== 0xff || head[1] !== 0xd8 || head[2] !== 0xff) return json({ error: "not_jpeg" }, 400);
      await vault.putImage(name, data);
      return json({ ok: true }, 200, noStore);
    }
    if (m === "GET") {
      const data = await vault.getImage(name);
      if (!data) return json({ error: "not_found" }, 404);
      return new Response(data, { headers: { "Content-Type": "image/jpeg", ...CORS_HEADERS, "Cache-Control": "private, max-age=31536000, immutable" } });
    }
  }

  return json({ error: "not_found" }, 404);
}

// MARK: Product page reader (JD). Reads the public product page only; nothing about the user is sent or stored.

const MOBILE_UA =
  "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";

const ALLOWED_HOSTS = ["jd.com", "3.cn", "jd.hk"];

type ProductResult = { ok: boolean; title: string; images: string[]; price: string };

async function readProduct(raw: string): Promise<ProductResult> {
  const empty: ProductResult = { ok: false, title: "", images: [], price: "" };
  let url: URL;
  try {
    url = new URL(raw);
  } catch {
    return empty;
  }
  const host = url.hostname.toLowerCase();
  if (url.protocol !== "https:" && url.protocol !== "http:") return empty;
  if (!ALLOWED_HOSTS.some((h) => host === h || host.endsWith("." + h))) return empty;

  // Normalise item.jd.com/<id>.html to the mobile page, which carries the title and images in HTML.
  const id = url.pathname.match(/(\d{5,})\.html/)?.[1] ?? url.searchParams.get("sku") ?? url.searchParams.get("wareId");
  const target = id ? `https://item.m.jd.com/product/${id}.html` : url.toString();

  let html = "";
  try {
    const res = await fetch(target, {
      headers: { "User-Agent": MOBILE_UA, "Accept-Language": "zh-CN,zh;q=0.9" },
      redirect: "follow",
      signal: AbortSignal.timeout(9000),
    });
    html = (await res.text()).slice(0, 600_000);
  } catch {
    return empty;
  }

  let title =
    html.match(/<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']+)/i)?.[1] ??
    html.match(/<title[^>]*>([^<]{2,200})<\/title>/i)?.[1] ??
    "";
  for (const cut of ["-京东", "- 京东", "_京东", "【行情 报价 价格 评测】", "【图片 价格 品牌 报价】"]) {
    const i = title.indexOf(cut);
    if (i > 0) title = title.slice(0, i);
  }
  title = title.replace(/&amp;/g, "&").replace(/&quot;/g, '"').trim();
  if (["京东", "京东商城", "安全验证", "登录"].includes(title)) title = "";

  const seen = new Set<string>();
  const images: string[] = [];
  const og = html.match(/<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)/i)?.[1];
  const candidates = [og ?? "", ...(html.match(/(?:https?:)?\/\/[a-z0-9.]*360buyimg\.com\/[^"'\s)>]+?\.(?:jpg|jpeg|png|webp)/gi) ?? [])];
  for (let c of candidates) {
    if (!c) continue;
    if (c.startsWith("//")) c = "https:" + c;
    if (!/jfs\//.test(c)) continue;
    // Ask for a large rendition of the same picture.
    c = c.replace(/\/s\d+x\d+_jfs\//, "/s800x800_jfs/").replace(/\.(jpg|jpeg|png)\.avif$/i, ".$1");
    const key = c.replace(/^.*jfs\//, "");
    if (seen.has(key)) continue;
    seen.add(key);
    images.push(c);
    if (images.length >= 4) break;
  }
  const price = html.match(/"(?:jdPrice|price)"\s*:\s*"?(\d+(?:\.\d+)?)/)?.[1] ?? "";
  return { ok: title.length >= 2 || images.length > 0, title, images, price };
}
