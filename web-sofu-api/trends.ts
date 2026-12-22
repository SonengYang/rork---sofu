import { DurableObject } from "cloudflare:workers";
import { harvestLooks, LOOKS_MAX } from "./looks";
import seedAnchors from "./anchors.json";

// 当季灵感: once a week the backend reads the newest runway, street-style and trend reporting
// from established fashion media, and an AI editor distils it into a few elements an ordinary
// wardrobe can borrow. One shared report for everyone; nothing about any user is sent or stored.

export interface TrendEnv {
  TRENDS: DurableObjectNamespace<TrendDesk>;
  EXPO_PUBLIC_TOOLKIT_URL?: string;
  EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY?: string;
  CRON_SECRET?: string;
  ANCHORS_ADMIN_KEY?: string;
}

export type TrendSource = { title: string; url: string; publisher: string; date: string };
export type TrendElement = {
  name: string;
  kind: string;
  stage: "emerging" | "rising" | "mainstream";
  what: string;
  howToWear: string;
  pairsWith: string;
  avoid: string;
  sources: TrendSource[];
};
export type TrendReport = {
  version: number;
  updated: string;
  season: string;
  summary: string;
  elements: TrendElement[];
  fading: string[];
  sourceCount: number;
};

const MODEL = "anthropic/claude-sonnet-5.5";
const FALLBACKS = ["google/gemini-3.8-flash", "anthropic/claude-sonnet-5"];
const STALE_MS = 8 * 86_400_000;
const RETRY_MS = 6 * 3_600_000;

// Established fashion media only: runway reviews, trade press, editors' trend reports.
export const EN_DOMAINS = [
  "vogue.com", "wwd.com", "businessoffashion.com", "harpersbazaar.com", "elle.com", "whowhatwear.com",
  "theguardian.com", "nytimes.com", "dazeddigital.com", "highsnobiety.com", "gq.com", "fashionista.com",
  "wgsn.com", "pantone.com", "i-d.co", "anothermag.com", "marieclaire.com", "refinery29.com",
];
export const ZH_DOMAINS = ["vogue.com.cn", "harpersbazaar.com.cn", "ellechina.com", "gq.com.cn", "cosmopolitan.com.cn", "thepaper.cn", "jiemian.com", "huxiu.com"];

function seasonOf(d: Date): { zh: string; en: string; next: string; year: number } {
  const m = d.getUTCMonth() + 1;
  const y = d.getUTCFullYear();
  if (m >= 3 && m <= 5) return { zh: "春季", en: "spring", next: `Fall/Winter ${y}`, year: y };
  if (m >= 6 && m <= 8) return { zh: "夏季", en: "summer", next: `Fall/Winter ${y}`, year: y };
  if (m >= 9 && m <= 11) return { zh: "秋季", en: "fall", next: `Spring/Summer ${y + 1}`, year: y };
  return { zh: "冬季", en: "winter", next: m === 12 ? `Spring/Summer ${y + 1}` : `Spring/Summer ${y}`, year: y };
}

export type Hit = { title: string; url: string; text: string; date: string };

export async function exa(env: TrendEnv, query: string, domains: string[] | null, since: Date, n = 6): Promise<Hit[]> {
  const base = env.EXPO_PUBLIC_TOOLKIT_URL || "https://toolkit.rork.com";
  const body: Record<string, unknown> = {
    query,
    type: "auto",
    numResults: n,
    startPublishedDate: since.toISOString(),
    contents: { text: { maxCharacters: 2400 } },
  };
  if (domains) body.includeDomains = domains;
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const res = await fetch(`${base}/v2/exa/search`, {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: `Bearer ${env.EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY}` },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(30_000),
      });
      if (res.status === 401 || res.status === 402) return [];
      if (!res.ok) continue;
      const j = (await res.json()) as { results?: { title?: string; url?: string; text?: string; publishedDate?: string }[] };
      return (j.results ?? [])
        .filter((r) => r.url && (r.text ?? "").length > 300)
        .map((r) => ({ title: r.title ?? "", url: r.url!, text: r.text ?? "", date: (r.publishedDate ?? "").slice(0, 10) }));
    } catch {
      // retry once
    }
  }
  return [];
}

export function host(url: string): string {
  try {
    return new URL(url).hostname.replace(/^www\./, "");
  } catch {
    return "";
  }
}

const SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["season", "summary", "elements", "fading"],
  properties: {
    season: { type: "string" },
    summary: { type: "string" },
    elements: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["name", "kind", "stage", "what", "howToWear", "pairsWith", "avoid", "sources"],
        properties: {
          name: { type: "string" },
          kind: { type: "string", enum: ["color", "piece", "silhouette", "material", "technique", "accessory", "beauty"] },
          stage: { type: "string", enum: ["emerging", "rising", "mainstream"] },
          what: { type: "string" },
          howToWear: { type: "string" },
          pairsWith: { type: "string" },
          avoid: { type: "string" },
          sources: { type: "array", items: { type: "integer" } },
        },
      },
    },
    fading: { type: "array", items: { type: "string" } },
  },
};

/// Joins the content deltas of an OpenAI-style server-sent event stream.
export async function readStream(res: Response): Promise<string> {
  const reader = res.body!.pipeThrough(new TextDecoderStream()).getReader();
  let buffer = "";
  let text = "";
  let finish = "";
  let model = "";
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    buffer += value;
    const lines = buffer.split("\n");
    buffer = lines.pop() ?? "";
    for (const line of lines) {
      const data = line.trim();
      if (!data.startsWith("data:")) continue;
      const payload = data.slice(5).trim();
      if (payload === "[DONE]") continue;
      try {
        const j = JSON.parse(payload) as { model?: string; choices?: { delta?: { content?: string }; finish_reason?: string | null }[] };
        text += j.choices?.[0]?.delta?.content ?? "";
        finish = j.choices?.[0]?.finish_reason ?? finish;
        model = j.model ?? model;
      } catch {
        // keep-alive or partial line
      }
    }
  }
  console.log(`trends_distil_stream chars=${text.length} finish=${finish} model=${model}`);
  return text;
}

async function distil(env: TrendEnv, hits: Hit[], previous: TrendReport | null, now: Date): Promise<TrendReport | null> {
  const s = seasonOf(now);
  const corpus = hits
    .map((h, i) => `[${i}] ${host(h.url)} ${h.date}《${h.title}》\n${h.text.slice(0, 2200)}`)
    .join("\n\n");
  const prev = previous?.elements.length
    ? `上一期（${previous.updated}）的元素和阶段，用来判断谁在升温、谁已普及：${previous.elements.map((e) => `${e.name}(${e.stage})`).join("、")}`
    : "没有上一期。";
  const prompt = `你是一位时装周和街拍都跟得很紧的趋势编辑，为一个中文穿搭 App 的 AI 造型师写本周的“当季趋势报告”。今天是 ${now.toISOString().slice(0, 10)}（北半球${s.year}年${s.zh}）。
下面是最近 45 天权威时尚媒体的报道摘录（秀场评论、行业媒体、编辑趋势报告、街拍报道），每篇有编号。

任务：提炼 8–12 个“普通人衣橱可以借用”的当季元素，让 App 走在潮流前面，但推荐的东西用户穿得出门。
规则：
1. 每个元素必须有至少 2 篇来自不同媒体的报道支持，sources 填这些报道的编号；只有一篇提到的不要。不要编造报道里没有的内容。
2. stage：emerging＝刚在最新一季秀场（${s.next}）或街拍里出现、还没普及，最值得抢先；rising＝正在升温、街上开始看到；mainstream＝已经很普遍。至少一半是 emerging 或 rising。
3. 优先选可以用现有衣服表达的元素：颜色、颜色组合、廓形、比例、穿法、面料质感、配饰、妆发。必须买某件特定单品才能实现的放在后面，最多 3 个。
4. name：中文短名，不超过 8 个字，具体（如“黄油黄”“裙叠裤”“超长围巾绕两圈”），不要用“老钱风”“静奢”“多巴胺”这类泛风格标签，不要品牌名和人名。
5. what：它是什么、为什么现在流行，不超过 40 字。howToWear：用普通人衣橱怎么借用，具体到单品和做法，不超过 40 字。pairsWith：和什么颜色或单品搭最好，不超过 20 字。avoid：借用时最容易出错的地方，不超过 20 字。
6. fading：3–5 个正在退潮、现在穿会显得过时的元素（同样要有报道依据），每个不超过 12 字；没有依据就少写。
7. season 写“${s.year} ${s.zh}”；summary 一句话概括本季气氛，不超过 40 字。
${prev}

报道摘录：
${corpus}`;

  const base = env.EXPO_PUBLIC_TOOLKIT_URL || "https://toolkit.rork.com";
  for (let attempt = 0; attempt < 3; attempt++) {
    try {
      const res = await fetch(`${base}/v2/vercel/v1/chat/completions`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${env.EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY}`,
          "idempotency-key": `trends-${now.toISOString().slice(0, 13)}`,
        },
        body: JSON.stringify({
          model: MODEL,
          // Room for the whole report even when the model thinks first.
          max_tokens: 24000,
          reasoning: { effort: "low" },
          temperature: 0.3,
          // Streamed: a long report takes over a minute, and a single response is cut off before it ends.
          stream: true,
          providerOptions: { gateway: { models: [MODEL, ...FALLBACKS] } },
          response_format: { type: "json_schema", json_schema: { name: "trend_report", strict: true, schema: SCHEMA } },
          messages: [{ role: "user", content: prompt }],
        }),
        signal: AbortSignal.timeout(180_000),
      });
      if (!res.ok) console.log(`trends_distil_http status=${res.status} body=${(await res.text()).slice(0, 300)}`);
      if ([401, 402, 413].includes(res.status)) return null;
      if (!res.ok) {
        await new Promise((r) => setTimeout(r, 2000 * (attempt + 1)));
        continue;
      }
      const text = await readStream(res);
      const raw = JSON.parse(text.slice(text.indexOf("{"), text.lastIndexOf("}") + 1)) as {
        season: string;
        summary: string;
        elements: (Omit<TrendElement, "sources"> & { sources: number[] })[];
        fading: string[];
      };
      const elements: TrendElement[] = [];
      for (const e of raw.elements) {
        const sources = [...new Set(e.sources)]
          .filter((i) => Number.isInteger(i) && i >= 0 && i < hits.length)
          .map((i) => ({ title: hits[i].title, url: hits[i].url, publisher: host(hits[i].url), date: hits[i].date }));
        // Two different publications at least, or it is not a trend yet.
        if (new Set(sources.map((x) => x.publisher)).size < 2) continue;
        elements.push({ ...e, name: e.name.trim(), sources });
      }
      console.log(`trends_distil_parsed raw=${raw.elements.length} kept=${elements.length}`);
      if (elements.length < 4) return null;
      return {
        version: 2,
        updated: now.toISOString().slice(0, 10),
        season: raw.season,
        summary: raw.summary,
        elements: elements.slice(0, 12),
        fading: raw.fading.slice(0, 5),
        sourceCount: new Set(elements.flatMap((e) => e.sources.map((x) => x.url))).size,
      };
    } catch (e) {
      console.log(`trends_distil_error attempt=${attempt} ${String(e).slice(0, 200)}`);
    }
  }
  return null;
}

export async function buildReport(env: TrendEnv, previous: TrendReport | null, now = new Date()): Promise<TrendReport | null> {
  const s = seasonOf(now);
  const since = new Date(now.getTime() - 45 * 86_400_000);
  const month = now.toLocaleString("en-US", { month: "long", timeZone: "UTC" });
  const searches = await Promise.all([
    exa(env, `${s.next} runway trends key colors silhouettes`, EN_DOMAINS, since, 8),
    exa(env, `emerging fashion trends ${month} ${s.year} street style`, EN_DOMAINS, since, 8),
    exa(env, `${s.en} ${s.year} trend report what to wear now`, EN_DOMAINS, since, 6),
    exa(env, `new micro trend fashion editors are wearing ${month} ${s.year}`, EN_DOMAINS, since, 6),
    exa(env, `color trend forecast ${s.year + (now.getUTCMonth() >= 8 ? 1 : 0)} fashion`, EN_DOMAINS, since, 5),
    exa(env, `${s.year}年${s.zh} 流行趋势 秀场 街拍 单品 颜色`, ZH_DOMAINS, since, 6),
    exa(env, `${s.next} 秀场 趋势 关键词`, ZH_DOMAINS, since, 5),
  ]);
  const seen = new Set<string>();
  const hits: Hit[] = [];
  for (const list of searches) {
    for (const h of list) {
      const key = h.url.split("?")[0];
      if (seen.has(key)) continue;
      seen.add(key);
      hits.push(h);
    }
  }
  console.log(`trends_search hits=${hits.length} publishers=${new Set(hits.map((h) => host(h.url))).size}`);
  if (hits.length < 6) return null;
  const report = await distil(env, hits.slice(0, 30), previous, now);
  console.log(`trends_distil ok=${!!report} elements=${report?.elements.length ?? 0}`);
  return report;
}

/// One instance ("global") holds the latest report and a short history, and runs the weekly build in an alarm.
export class TrendDesk extends DurableObject<TrendEnv> {
  constructor(ctx: DurableObjectState, env: TrendEnv) {
    super(ctx, env);
    ctx.blockConcurrencyWhile(async () => {
      ctx.storage.sql.exec(
        "CREATE TABLE IF NOT EXISTS reports (id INTEGER PRIMARY KEY AUTOINCREMENT, created_at INTEGER NOT NULL, body TEXT NOT NULL)",
      );
      ctx.storage.sql.exec("CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)");
      ctx.storage.sql.exec(
        "CREATE TABLE IF NOT EXISTS looks (key TEXT PRIMARY KEY, url TEXT NOT NULL, family TEXT NOT NULL, created_at INTEGER NOT NULL, body TEXT NOT NULL)",
      );
      // 灵感锚点表：每行一条锚点 JSON，原样保存。表空时放入内置种子（任务一后种子为空）。
      ctx.storage.sql.exec("CREATE TABLE IF NOT EXISTS anchors (id TEXT PRIMARY KEY, body TEXT NOT NULL, created_at INTEGER NOT NULL)");
      const count = Number(ctx.storage.sql.exec("SELECT COUNT(*) AS n FROM anchors").toArray()[0]?.n ?? 0);
      if (count === 0) {
        const now = Date.now();
        (seedAnchors as Record<string, unknown>[]).forEach((a, i) => {
          ctx.storage.sql.exec("INSERT OR REPLACE INTO anchors (id, body, created_at) VALUES (?, ?, ?)", String(a.id), JSON.stringify(a), now + i);
        });
      }
    });
  }

  /// All anchors, oldest first, exactly as they were added.
  anchorList(): { body: string; tag: string } {
    const rows = this.ctx.storage.sql.exec("SELECT body FROM anchors ORDER BY created_at ASC").toArray();
    const body = "[" + rows.map((r) => String(r.body)).join(",") + "]";
    let h = 2166136261;
    for (let i = 0; i < body.length; i++) { h ^= body.charCodeAt(i); h = Math.imul(h, 16777619); }
    return { body, tag: `"an-${rows.length}-${(h >>> 0).toString(16)}"` };
  }

  /// Adds or replaces anchors by id. New format only: id, category, scene[], slots[{slot,type,color,fit}], tips; other fields kept as given.
  upsertAnchors(list: unknown[]): { added: number; skipped: string[] } {
    let added = 0;
    const skipped: string[] = [];
    const now = Date.now();
    list.forEach((raw, i) => {
      const a = raw as Record<string, unknown>;
      const ok = a && typeof a === "object" && typeof a.id === "string" && a.id.length > 0 && a.id.length <= 64
        && typeof a.category === "string" && Array.isArray(a.scene) && typeof a.tips === "string"
        && Array.isArray(a.slots) && a.slots.length > 0
        && (a.slots as unknown[]).every((s) => {
          const o = s as Record<string, unknown>;
          return o && typeof o === "object" && ["slot", "type", "color", "fit"].every((k) => typeof o[k] === "string");
        });
      if (!ok) { skipped.push(typeof a?.id === "string" ? a.id : `#${i}`); return; }
      const old = this.ctx.storage.sql.exec("SELECT created_at FROM anchors WHERE id = ?", a.id).toArray()[0];
      this.ctx.storage.sql.exec("INSERT OR REPLACE INTO anchors (id, body, created_at) VALUES (?, ?, ?)",
        a.id as string, JSON.stringify(a), old ? Number(old.created_at) : now + i);
      added++;
    });
    return { added, skipped };
  }

  removeAnchor(id: string): boolean {
    const before = this.ctx.storage.sql.exec("SELECT id FROM anchors WHERE id = ?", id).toArray().length;
    this.ctx.storage.sql.exec("DELETE FROM anchors WHERE id = ?", id);
    return before > 0;
  }

  private meta(key: string): string | null {
    const row = this.ctx.storage.sql.exec("SELECT value FROM meta WHERE key = ?", key).toArray()[0];
    return row ? String(row.value) : null;
  }

  private setMeta(key: string, value: string) {
    this.ctx.storage.sql.exec("INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)", key, value);
  }

  latest(): { body: string; createdAt: number } | null {
    const row = this.ctx.storage.sql.exec("SELECT body, created_at FROM reports ORDER BY id DESC LIMIT 1").toArray()[0];
    return row ? { body: String(row.body), createdAt: Number(row.created_at) } : null;
  }

  /// Schedules a build unless one is running or was tried recently (force skips the recent check).
  async requestRefresh(force: boolean): Promise<boolean> {
    const now = Date.now();
    const started = Number(this.meta("started_at") ?? 0);
    if (started && now - started < 15 * 60_000) return false;
    if (!force) {
      const tried = Number(this.meta("tried_at") ?? 0);
      const last = this.latest()?.createdAt ?? 0;
      // With no report at all, a failed first build is retried sooner.
      const retry = last ? RETRY_MS : 10 * 60_000;
      if (now - last < STALE_MS || now - tried < retry) return false;
    }
    this.setMeta("tried_at", String(now));
    await this.ctx.storage.setAlarm(now + 100);
    return true;
  }

  // MARK: 参考库 · real outfits, only ever added to

  lookCount(): number {
    return Number(this.ctx.storage.sql.exec("SELECT COUNT(*) AS n FROM looks").toArray()[0]?.n ?? 0);
  }

  /// The whole library as one JSON body, with a tag that changes whenever a look is added.
  looks(): { body: string; tag: string } {
    const rows = this.ctx.storage.sql.exec("SELECT body, created_at FROM looks ORDER BY created_at DESC").toArray();
    const newest = rows.length ? Number(rows[0].created_at) : 0;
    const list = rows.map((r) => JSON.parse(String(r.body)) as unknown);
    const body = JSON.stringify({ version: 1, count: list.length, updated: new Date(newest || Date.now()).toISOString().slice(0, 10), looks: list });
    return { body, tag: `"lk-${list.length}-${newest}"` };
  }

  /// Grows the library (alone, without a new trend report): used to seed it and by the weekly alarm.
  async requestLooks(): Promise<boolean> {
    const now = Date.now();
    const started = Number(this.meta("started_at") ?? 0);
    if (started && now - started < 15 * 60_000) return false;
    this.setMeta("looks_only", "1");
    await this.ctx.storage.setAlarm(now + 100);
    return true;
  }

  private async growLooks() {
    const known = new Set(this.ctx.storage.sql.exec("SELECT url FROM looks").toArray().map((r) => String(r.url)));
    const added = await harvestLooks(this.env, known);
    const now = Date.now();
    for (const look of added) {
      this.ctx.storage.sql.exec(
        "INSERT OR IGNORE INTO looks (key, url, family, created_at, body) VALUES (?, ?, ?, ?, ?)",
        look.id, look.source.url, look.family, now, JSON.stringify(look),
      );
    }
    // A generous ceiling; the oldest go first only once it is reached.
    this.ctx.storage.sql.exec(`DELETE FROM looks WHERE key NOT IN (SELECT key FROM looks ORDER BY created_at DESC LIMIT ${LOOKS_MAX})`);
    console.log(`looks_grow added=${added.length} total=${this.lookCount()}`);
  }

  async alarm() {
    this.setMeta("started_at", String(Date.now()));
    const looksOnly = this.meta("looks_only") === "1";
    this.setMeta("looks_only", "0");
    try {
      if (!looksOnly) {
        const prev = this.latest();
        const previous = prev ? (JSON.parse(prev.body) as TrendReport) : null;
        const report = await buildReport(this.env, previous);
        if (report) {
          this.ctx.storage.sql.exec("INSERT INTO reports (created_at, body) VALUES (?, ?)", Date.now(), JSON.stringify(report));
          this.ctx.storage.sql.exec("DELETE FROM reports WHERE id NOT IN (SELECT id FROM reports ORDER BY id DESC LIMIT 12)");
        }
      }
      try {
        await this.growLooks();
      } catch (e) {
        console.log(`looks_grow_error ${String(e).slice(0, 200)}`);
      }
    } finally {
      this.setMeta("started_at", "0");
    }
  }
}
