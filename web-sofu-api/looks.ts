import { EN_DOMAINS, ZH_DOMAINS, exa, host, readStream, type Hit, type TrendEnv } from "./trends";

// 参考库: real outfits that editors, street-style photographers and outfit bloggers have published,
// broken down into pieces, layer order, colours, silhouette and the technique that makes them work.
// Once a week every style family is searched again and new outfits are added; nothing is replaced,
// so the library keeps growing. Shared by everyone; nothing about any user is sent or stored.

export const LOOKS_MAX = 2000;

const MODEL = "anthropic/claude-sonnet-5.5";
const FALLBACKS = ["google/gemini-3.8-flash", "anthropic/claude-sonnet-5"];

// Menswear and womenswear writers who show and explain real outfits, beside the magazines.
// Daily-wear bloggers matter most: their clothes are meant to be worn, not photographed.
const BLOG_DOMAINS = [
  "permanentstyle.com", "putthison.com", "dieworkwear.com", "gentlemansgazette.com", "articlesofstyle.com",
  "thecoveteur.com", "thezoereport.com", "instyle.com", "glamour.com", "esquire.com", "mrporter.com",
  "ssense.com", "hypebeast.com", "grailed.com", "popeyemagazine.com", "the-gentleman-blogger.com",
  "onedapperstreet.com", "effortlessgent.com", "themodestman.com", "mensflair.com",
];

// Chinese daily-outfit writing beside the big magazines.
const ZH_BLOGS = ["zhuanlan.zhihu.com", "www.sohu.com", "www.douban.com"];

export type LookItem = { name: string; color: string; layer: string };
export type Look = {
  id: string;
  family: string;
  title: string;
  items: LookItem[];
  order: string;
  palette: string[];
  silhouette: string;
  technique: string;
  why: string;
  season: string;
  formality: string;
  daily: number;
  source: { publisher: string; url: string; title: string; date: string };
};

// The same sixteen families the app knows, with what to search for each.
const FAMILIES: { id: string; zh: string; en: string[]; alt: string; cn: string }[] = [
  { id: "minimal", zh: "干净利落的通勤", en: ["minimalist workwear outfit street style how to wear", "clean minimal outfit ideas editors wear trousers knit"], alt: "capsule wardrobe outfit formulas column dressing", cn: "极简 通勤 穿搭 质感 街拍" },
  { id: "street", zh: "街头", en: ["streetwear outfit street style hoodie sneakers layered look", "how to style oversized hoodie outfit street style"], alt: "skate wear outfit baggy jeans sneakers lookbook", cn: "街头 穿搭 卫衣 球鞋 街拍" },
  { id: "utility", zh: "工装与机能", en: ["workwear utility outfit chore jacket cargo trousers street style", "gorpcore utility look how to wear"], alt: "carhartt detroit jacket outfit worn workwear", cn: "工装 机能 穿搭 外套 街拍" },
  { id: "prep", zh: "学院", en: ["preppy outfit oxford shirt sweater vest loafers how to wear", "ivy style outfit street style knit cardigan"], alt: "rugby shirt baracuta g9 outfit trad style", cn: "学院风 穿搭 针织背心 乐福鞋" },
  { id: "vintage", zh: "复古", en: ["vintage inspired outfit corduroy suede street style", "70s inspired outfit how to wear today"], alt: "levis 501 vintage denim outfit harrington jacket", cn: "复古 穿搭 灯芯绒 古着" },
  { id: "relaxed", zh: "日系松弛", en: ["japanese city boy style outfit layering wide trousers", "relaxed layered outfit popeye style"], alt: "united arrows beams outfit loose silhouette japanese", cn: "日系 松弛感 叠穿 穿搭" },
  { id: "korean", zh: "韩系干净", en: ["korean street style seoul fashion week outfit clean", "seoul street style coat knit trousers"], alt: "korean layering scarf coat outfit soft tone", cn: "韩系 穿搭 干净 大衣" },
  { id: "french", zh: "随性精致", en: ["french girl style outfit breton stripe trench how to wear", "parisian street style outfit effortless"], alt: "sandra semburg french wardrobe five piece", cn: "法式 穿搭 风衣 条纹" },
  { id: "british", zh: "英伦", en: ["british country style outfit tweed chelsea boots", "london street style tailoring knitwear outfit"], alt: "barbour waxed jacket outfit british country", cn: "英伦 穿搭 粗花呢 切尔西靴" },
  { id: "americana", zh: "美式休闲", en: ["americana outfit denim chore jacket workwear how to wear", "classic american casual outfit chinos flannel"], alt: "flannel shirt jeans white tee outfit americana", cn: "美式 休闲 穿搭 牛仔 夹克" },
  { id: "neochinese", zh: "新中式", en: ["modern chinese style fashion mandarin collar outfit street style", "new chinese style fashion outfit"], alt: "qipao inspired modern outfit silk jacket chinese elements", cn: "新中式 穿搭 立领 盘扣 街拍" },
  { id: "soft", zh: "柔和甜美", en: ["soft feminine outfit cardigan skirt pastel how to wear", "romantic outfit ideas knit midi skirt ballet flats"], alt: "coquette bow outfit soft girl styling", cn: "温柔 穿搭 针织 半身裙" },
  { id: "sporty", zh: "运动", en: ["athleisure outfit street style track pants how to wear", "sporty outfit trainers polo street style"], alt: "blokecore football jersey outfit terrace style", cn: "运动风 日常 穿搭 运动裤" },
  { id: "outdoor", zh: "户外", en: ["outdoor gear city outfit fleece shell jacket street style", "how to wear a fleece jacket outfit"], alt: "arc teryx shell city outfit hiking boots urban", cn: "户外 城市 穿搭 冲锋衣 抓绒" },
  { id: "avant", zh: "设计感", en: ["avant garde street style outfit asymmetric black layers", "designer street style outfit sculptural silhouette"], alt: "rick owens comme des garcons outfit styling street", cn: "设计师 穿搭 廓形 黑色 街拍" },
  { id: "quiet", zh: "低调质感", en: ["quiet luxury outfit cashmere camel coat how to wear", "tonal outfit cream camel knit tailoring street style"], alt: "loretta caponi total look cashmere tonal dressing", cn: "低调 质感 穿搭 羊绒 驼色" },
];

const SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["looks"],
  properties: {
    looks: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["source", "title", "items", "order", "palette", "silhouette", "technique", "why", "season", "formality", "daily"],
        properties: {
          source: { type: "integer" },
          title: { type: "string" },
          items: {
            type: "array",
            items: {
              type: "object",
              additionalProperties: false,
              required: ["name", "color", "layer"],
              properties: {
                name: { type: "string" },
                color: { type: "string" },
                layer: { type: "string", enum: ["base", "mid", "outer", "bottom", "onepiece", "shoes", "accessory"] },
              },
            },
          },
          order: { type: "string" },
          palette: { type: "array", items: { type: "string" } },
          silhouette: { type: "string" },
          technique: { type: "string" },
          why: { type: "string" },
          season: { type: "string", enum: ["spring", "summer", "fall", "winter", "all"] },
          formality: { type: "string", enum: ["casual", "smart", "formal"] },
          daily: { type: "integer" },
        },
      },
    },
  },
};

async function shortHash(s: string): Promise<string> {
  const d = await crypto.subtle.digest("SHA-1", new TextEncoder().encode(s));
  return [...new Uint8Array(d)].slice(0, 8).map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function extract(env: TrendEnv, family: (typeof FAMILIES)[number], hits: Hit[]): Promise<Look[]> {
  const corpus = hits.map((h, i) => `[${i}] ${host(h.url)} ${h.date}《${h.title}》\n${h.text.slice(0, 2300)}`).join("\n\n");
  const prompt = `你在为一个中文穿搭 App 建一个“真实穿搭参考库”。下面的文章摘录里，穿搭博主自己日常穿的、街拍里普通路人和编辑的通勤装最有价值；杂志大片和品牌 lookbook 其次。主题是“${family.zh}”这一类穿法。每篇有编号。

任务：从文章里找出“真实存在、明天就能穿出门的整套穿搭”（博主自己穿的、街拍里某人穿的、编辑或文章明确推荐的一整套搭配），拆解成结构化记录，最多 16 套。
规则：
1. 只记文章里真的写出来的穿搭，单品、颜色和穿法都要有原文依据；文章没写颜色的单品，color 写“未注明”。不要编造，不要把几篇拼成一套。只讲单品趋势、没有成套搭配的文章跳过。
2. 博主和普通人的日常穿法优先收；杂志大片里为了拍照效果的（夸张廓形、大面积皮草羽毛、戏剧化主题、秀场造型、普通人明天穿不出去的）不要收。每套打一个日常分 daily（1–5）：5＝明天穿去上班或逛街毫不奇怪，1＝只能拍片穿；只保留 3 分及以上的。
2. 每套至少 3 件衣物（不算配饰）。items 用中文写单品名（具体到版型或面料，如“宽松灰色重磅连帽卫衣”“直筒深蓝牛仔裤”）；layer：base＝贴身那层（T 恤、衬衫、polo、高领打底），mid＝套在外面的针织/卫衣/马甲/开衫，outer＝外套大衣，bottom＝裤裙，onepiece＝连衣裙或连体，shoes＝鞋，accessory＝包帽围巾首饰腰带等。
3. order：从里到外的真实穿法，写清楚领子、下摆、袖子怎么处理（如“白T打底→衬衫敞开当外套→下摆不塞→裤脚卷一折”），不超过 50 字。
4. palette：这套的 2–4 个主要颜色（中文）。silhouette：廓形和比例，不超过 20 字。technique：这套最值得借的一个手法，不超过 30 字。why：为什么好看，落到具体单品和颜色，不超过 40 字。
5. title：这套的中文短名，不超过 12 字，不要人名和品牌名。season：适合的季节。formality：casual 休闲、smart 体面休闲、formal 正式。
6. 不要求男女：穿搭本身就是参考，不要写性别。
7. 尽量覆盖不同文章，同一篇最多 4 套。

文章摘录：
${corpus}`;

  const base = env.EXPO_PUBLIC_TOOLKIT_URL || "https://toolkit.rork.com";
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const res = await fetch(`${base}/v2/vercel/v1/chat/completions`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${env.EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY}`,
          "idempotency-key": `looks-${family.id}-${new Date().toISOString().slice(0, 13)}`,
        },
        body: JSON.stringify({
          model: MODEL,
          max_tokens: 16000,
          reasoning: { effort: "low" },
          temperature: 0.2,
          stream: true,
          providerOptions: { gateway: { models: [MODEL, ...FALLBACKS] } },
          response_format: { type: "json_schema", json_schema: { name: "looks", strict: true, schema: SCHEMA } },
          messages: [{ role: "user", content: prompt }],
        }),
        signal: AbortSignal.timeout(170_000),
      });
      if (!res.ok) console.log(`looks_http family=${family.id} status=${res.status}`);
      if ([401, 402, 413].includes(res.status)) return [];
      if (!res.ok) {
        await new Promise((r) => setTimeout(r, 2000 * (attempt + 1)));
        continue;
      }
      const text = await readStream(res);
      const raw = JSON.parse(text.slice(text.indexOf("{"), text.lastIndexOf("}") + 1)) as {
        looks: (Omit<Look, "id" | "family" | "source"> & { source: number })[];
      };
      const out: Look[] = [];
      const perSource = new Map<number, number>();
      for (const l of raw.looks) {
        const h = hits[l.source];
        if (!h) continue;
        const wearables = l.items.filter((i) => i.layer !== "accessory" && i.name.trim());
        if (wearables.length < 3) continue;
        if (!Number.isFinite(l.daily) || l.daily < 3) continue;
        const n = (perSource.get(l.source) ?? 0) + 1;
        if (n > 4) continue;
        perSource.set(l.source, n);
        const url = h.url.split("?")[0];
        out.push({
          id: await shortHash(`${url}#${l.title}`),
          family: family.id,
          title: l.title.trim().slice(0, 16),
          items: l.items.slice(0, 10).map((i) => ({ name: i.name.trim().slice(0, 30), color: i.color.trim().slice(0, 12), layer: i.layer })),
          order: l.order.trim().slice(0, 70),
          palette: l.palette.slice(0, 4),
          silhouette: l.silhouette.trim().slice(0, 30),
          technique: l.technique.trim().slice(0, 40),
          why: l.why.trim().slice(0, 50),
          season: l.season,
          formality: l.formality,
          daily: Math.min(5, Math.max(1, Math.round(l.daily))),
          source: { publisher: host(h.url), url, title: h.title.slice(0, 80), date: h.date },
        });
      }
      console.log(`looks_extract family=${family.id} hits=${hits.length} raw=${raw.looks.length} kept=${out.length}`);
      return out;
    } catch (e) {
      console.log(`looks_extract_error family=${family.id} attempt=${attempt} ${String(e).slice(0, 200)}`);
    }
  }
  return [];
}

async function harvestFamily(env: TrendEnv, family: (typeof FAMILIES)[number], known: Set<string>, since: Date): Promise<Look[]> {
  const domains = [...EN_DOMAINS, ...BLOG_DOMAINS];
  // The second English query rotates weekly, so repeated harvests keep finding new articles.
  const turn = Math.floor(Date.now() / (7 * 86_400_000)) % 2;
  const second = turn === 0 ? family.en[1] : family.alt;
  const zhDomains = [...ZH_DOMAINS, ...ZH_BLOGS];
  const searches = await Promise.all([
    exa(env, family.en[0], domains, since, 12),
    exa(env, second, domains, since, 10),
    exa(env, family.cn, zhDomains, since, 8),
  ]);
  const seen = new Set<string>();
  const hits: Hit[] = [];
  for (const h of searches.flat()) {
    const key = h.url.split("?")[0];
    if (seen.has(key) || known.has(key)) continue;
    seen.add(key);
    hits.push(h);
  }
  if (hits.length === 0) return [];
  return extract(env, family, hits.slice(0, 22));
}

/// Searches every family for outfits the library does not have yet.
export async function harvestLooks(env: TrendEnv, known: Set<string>): Promise<Look[]> {
  // A young library reaches further back; after that each week only reads what is new.
  const days = known.size < 150 ? 720 : 90;
  const since = new Date(Date.now() - days * 86_400_000);
  const all: Look[] = [];
  for (let i = 0; i < FAMILIES.length; i += 4) {
    const batch = await Promise.all(FAMILIES.slice(i, i + 4).map((f) => harvestFamily(env, f, known, since)));
    all.push(...batch.flat());
  }
  console.log(`looks_harvest days=${days} found=${all.length}`);
  return all;
}
