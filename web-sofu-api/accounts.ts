import { DurableObject } from "cloudflare:workers";

// 索服账号：手机号 + 短信验证码。第一次验证成功即注册。
// 存的只有：手机号、账号 id、时间和会话令牌的哈希。验证码和令牌都只存 SHA-256 哈希，不存明文。
// 短信经腾讯云短信（TC3-HMAC-SHA256 签名）发送；密钥只在后台环境变量里。

export interface AccountEnv {
  ACCOUNTS: DurableObjectNamespace<AccountDesk>;
  SOFU_PRIVATE_PREVIEW?: string;
  SOFU_TEST_HOST?: string;
  SOFU_TEST_A_HASH?: string;
  SOFU_TEST_B_HASH?: string;
  SOFU_TEST_AI?: string;
  SOFU_TEST_CALLS?: string;
  SOFU_TEST_IMAGES?: string;
  AUTH_PEPPER?: string;
  SOFU_AI_USER_ID?: string;
  TENCENT_SECRET_ID?: string;
  TENCENT_SECRET_KEY?: string;
  TENCENT_SMS_SDK_APP_ID?: string;
  TENCENT_SMS_SIGN_NAME?: string;
  TENCENT_SMS_TEMPLATE_ID?: string;
  TENCENT_SMS_REGION?: string;
  /** App Review 用的测试号：不发短信，用固定验证码登录。 */
  REVIEW_PHONE?: string;
  REVIEW_CODE?: string;
}

const CODE_TTL_MS = 5 * 60_000;
const RESEND_MS = 60_000;
const MAX_PER_PHONE_DAY = 10;
const MAX_PER_IP_HOUR = 20;
const MAX_ATTEMPTS = 5;
const SESSION_TTL_MS = 180 * 24 * 3600_000;

export type AccountUser = { id: string; phone: string; createdAt: number };

export type AuthResult =
  | { ok: true; status: number; body: Record<string, unknown> }
  | { ok: false; status: number; error: string; message: string; retryAfter?: number };

const fail = (status: number, error: string, message: string, retryAfter?: number): AuthResult => ({
  ok: false, status, error, message, retryAfter,
});

/** 中国大陆手机号，11 位，1 开头；接受 +86 / 86 前缀和空格横线。 */
export function normalisePhone(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  let p = raw.replace(/[\s-]/g, "");
  if (p.startsWith("+86")) p = p.slice(3);
  else if (p.startsWith("0086")) p = p.slice(4);
  else if (p.length === 13 && p.startsWith("86")) p = p.slice(2);
  return /^1[3-9]\d{9}$/.test(p) ? p : null;
}

export function maskPhone(p: string): string {
  return p.length === 11 ? `${p.slice(0, 3)}****${p.slice(7)}` : p;
}

async function sha256Hex(text: string): Promise<string> {
  const d = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)));
  return [...d].map((b) => b.toString(16).padStart(2, "0")).join("");
}

function randomCode(): string {
  const n = crypto.getRandomValues(new Uint32Array(1))[0] % 1_000_000;
  return n.toString().padStart(6, "0");
}

function randomToken(): string {
  const b = crypto.getRandomValues(new Uint8Array(32));
  return [...b].map((x) => x.toString(16).padStart(2, "0")).join("");
}

function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}

function shanghaiDay(now: number): string {
  return new Date(now + 8 * 3600_000).toISOString().slice(0, 10);
}

// MARK: 腾讯云短信

export function smsConfigured(env: AccountEnv): boolean {
  return !!(env.TENCENT_SECRET_ID && env.TENCENT_SECRET_KEY && env.TENCENT_SMS_SDK_APP_ID &&
    env.TENCENT_SMS_SIGN_NAME && env.TENCENT_SMS_TEMPLATE_ID);
}

async function hmac(key: ArrayBuffer | Uint8Array, msg: string): Promise<ArrayBuffer> {
  const k = await crypto.subtle.importKey("raw", key, { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return crypto.subtle.sign("HMAC", k, new TextEncoder().encode(msg));
}

const hex = (b: ArrayBuffer) => [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, "0")).join("");

async function tencentSend(env: AccountEnv, phone: string, params: string[]): Promise<{ ok: boolean; code: string; message: string }> {
  const host = "sms.tencentcloudapi.com";
  const payload = JSON.stringify({
    PhoneNumberSet: [`+86${phone}`],
    SmsSdkAppId: env.TENCENT_SMS_SDK_APP_ID,
    SignName: env.TENCENT_SMS_SIGN_NAME,
    TemplateId: env.TENCENT_SMS_TEMPLATE_ID,
    TemplateParamSet: params,
  });
  const ts = Math.floor(Date.now() / 1000);
  const date = new Date(ts * 1000).toISOString().slice(0, 10);
  const ct = "application/json; charset=utf-8";
  const canonical = `POST\n/\n\ncontent-type:${ct}\nhost:${host}\n\ncontent-type;host\n${await sha256Hex(payload)}`;
  const scope = `${date}/sms/tc3_request`;
  const toSign = `TC3-HMAC-SHA256\n${ts}\n${scope}\n${await sha256Hex(canonical)}`;
  const kDate = await hmac(new TextEncoder().encode(`TC3${env.TENCENT_SECRET_KEY}`), date);
  const kService = await hmac(kDate, "sms");
  const kSigning = await hmac(kService, "tc3_request");
  const signature = hex(await hmac(kSigning, toSign));
  const auth = `TC3-HMAC-SHA256 Credential=${env.TENCENT_SECRET_ID}/${scope}, SignedHeaders=content-type;host, Signature=${signature}`;

  try {
    const res = await fetch(`https://${host}`, {
      method: "POST",
      headers: {
        Authorization: auth,
        "Content-Type": ct,
        Host: host,
        "X-TC-Action": "SendSms",
        "X-TC-Timestamp": String(ts),
        "X-TC-Version": "2021-01-11",
        "X-TC-Region": env.TENCENT_SMS_REGION || "ap-guangzhou",
      },
      body: payload,
      signal: AbortSignal.timeout(10_000),
    });
    const data = (await res.json()) as {
      Response?: { Error?: { Code: string; Message: string }; SendStatusSet?: { Code: string; Message: string }[] };
    };
    const err = data.Response?.Error;
    if (err) return { ok: false, code: err.Code, message: err.Message };
    const st = data.Response?.SendStatusSet?.[0];
    if (!st) return { ok: false, code: "NoStatus", message: "no status" };
    return { ok: st.Code === "Ok", code: st.Code, message: st.Message };
  } catch (e) {
    return { ok: false, code: "Network", message: String(e) };
  }
}

/** 模板可能是一个参数（验证码）或两个（验证码 + 有效分钟），按腾讯云的回答自动适配。 */
async function sendCodeSms(env: AccountEnv, phone: string, code: string) {
  let r = await tencentSend(env, phone, [code]);
  if (!r.ok && /Template|ParamSet|Parameter/i.test(r.code)) {
    r = await tencentSend(env, phone, [code, String(CODE_TTL_MS / 60_000)]);
  }
  console.log(`auth_sms ok=${r.ok} code=${r.code}${r.ok ? "" : ` msg=${r.message.slice(0, 120)}`}`);
  return r;
}

// MARK: 存储

/** 一个实例（"global"）存所有账号、验证码和会话。 */
export class AccountDesk extends DurableObject<AccountEnv> {
  constructor(ctx: DurableObjectState, env: AccountEnv) {
    super(ctx, env);
    ctx.blockConcurrencyWhile(async () => {
      const sql = ctx.storage.sql;
      sql.exec("CREATE TABLE IF NOT EXISTS users (id TEXT PRIMARY KEY, phone TEXT NOT NULL UNIQUE, created_at INTEGER NOT NULL, last_login INTEGER NOT NULL)");
      sql.exec("CREATE TABLE IF NOT EXISTS codes (phone TEXT PRIMARY KEY, hash TEXT NOT NULL, expires_at INTEGER NOT NULL, sent_at INTEGER NOT NULL, attempts INTEGER NOT NULL, day TEXT NOT NULL, day_count INTEGER NOT NULL)");
      sql.exec("CREATE TABLE IF NOT EXISTS ip_hits (ip TEXT NOT NULL, hour INTEGER NOT NULL, count INTEGER NOT NULL, PRIMARY KEY (ip, hour))");
      sql.exec("CREATE TABLE IF NOT EXISTS sessions (token_hash TEXT PRIMARY KEY, user_id TEXT NOT NULL, created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL)");
      sql.exec("CREATE TABLE IF NOT EXISTS ai_proofs (proof TEXT PRIMARY KEY, expiry INTEGER NOT NULL)");
      sql.exec("CREATE TABLE IF NOT EXISTS ai_calls (request_id TEXT PRIMARY KEY, day TEXT NOT NULL, image INTEGER NOT NULL)");
      sql.exec("CREATE INDEX IF NOT EXISTS ai_day ON ai_calls(day)");
      sql.exec("CREATE INDEX IF NOT EXISTS sessions_user ON sessions (user_id)");
    });
  }

  // Called only on the host-specific preview object. Never insert a phone user or SMS proof.
  private previewDigest(slot: string): string | undefined {
    const { SOFU_TEST_A_HASH: a, SOFU_TEST_B_HASH: b } = this.env;
    if (this.env.SOFU_PRIVATE_PREVIEW !== "true" || !a || !b || a === b ||
        ![a,b].every(v => /^[0-9a-f]{64}$/.test(v))) return;
    return slot === "a" ? a : slot === "b" ? b : undefined;
  }

  async previewLogin(slot: string, credential: string): Promise<AuthResult> {
    const digest = this.previewDigest(slot);
    const sql = this.ctx.storage.sql, now = Date.now(), window = Math.floor(now / 600000);
    const key = "preview-" + (digest ? slot : "invalid");
    sql.exec("DELETE FROM ip_hits WHERE hour < ?", window);
    const n = sql.exec("SELECT count FROM ip_hits WHERE ip=? AND hour=?",key,window).toArray()[0];
    if (Number(n?.count ?? 0) >= 8) return fail(429,"limited","请稍后重试。");
    sql.exec("INSERT INTO ip_hits VALUES (?,?,1) ON CONFLICT(ip,hour) DO UPDATE SET count=count+1",key,window);
    if (!digest || !/^[0-9a-f]{64}$/.test(credential) || !safeEqual(await sha256Hex(credential),digest))
      return fail(401,"invalid","测试身份或凭证无效。");
    const token = "pt_" + slot + "_" + randomToken();
    const hash = await this.previewHash(token);
    const user = await this.previewUser(slot);
    sql.exec("DELETE FROM sessions WHERE expires_at <= ?",now);
    sql.exec("INSERT INTO sessions VALUES(?,?,?,?)",hash,user.id,now,now+3600000);
    return {ok:true,status:200,body:{user,token,isNew:false}};
  }

  private previewHash(token:string) {
    return sha256Hex([this.env.SOFU_TEST_HOST,this.previewDigest(token[3]),token].join(":"));
  }

  private async previewUser(slot:string) {
    const id = "preview_" + (await sha256Hex(this.env.SOFU_TEST_HOST + ":" + slot)).slice(0,32);
    return {id,phone:"测试 " + slot.toUpperCase(),createdAt:0};
  }

  async previewSession(token:string, revoke=false) {
    if (!/^pt_[ab]_[0-9a-f]{64}$/.test(token) || !this.previewDigest(token[3])) return null;
    const user = await this.previewUser(token[3]), hash = await this.previewHash(token);
    const sql = this.ctx.storage.sql;
    if (!sql.exec("SELECT 1 FROM sessions WHERE token_hash=? AND user_id=? AND expires_at>?",hash,user.id,Date.now()).toArray().length) return null;
    if (revoke) sql.exec("DELETE FROM sessions WHERE token_hash=?",hash);
    return user;
  }

  // One host ledger. Per account at most half the configured global calls (images round up).
  async previewQuota(token:string, image:boolean, calls:number, images:number, id?:string) {
    const hash = id ? await sha256Hex("preview:" + token[3] + ":" + id) : "";
    const user = await this.previewSession(token);
    if (!user || this.env.SOFU_TEST_AI !== "true") return "blocked";
    const sql = this.ctx.storage.sql, day = shanghaiDay(Date.now());
    const prefix = token[3] + ":";
    return this.ctx.storage.transactionSync(() => {
      if (id && sql.exec("SELECT 1 FROM ai_calls WHERE request_id=?",prefix+hash).toArray().length) return "duplicate";
      const used = sql.exec("SELECT count(*) n, sum(image) pics FROM ai_calls WHERE day=? AND substr(request_id,1,2)=?",day,prefix).toArray()[0];
      if (!this.hasCapacity(day,image,calls,images) || Number(used.n)>=Math.ceil(calls/2) ||
          (image && Number(used.pics)>=Math.ceil(images/2))) return "limit";
      if (id) sql.exec("INSERT INTO ai_calls VALUES(?,?,?)",prefix+hash,day,Number(image));
      return "ok";
    });
  }

  private pepper() {
    return this.env.AUTH_PEPPER ?? "sofu";
  }

  private codeHash(phone: string, code: string) {
    return sha256Hex(`${this.pepper()}:code:${phone}:${code}`);
  }

  private tokenHash(token: string) {
    return sha256Hex(`${this.pepper()}:token:${token}`);
  }

  private isReview(phone: string) {
    return !!this.env.REVIEW_PHONE && !!this.env.REVIEW_CODE && normalisePhone(this.env.REVIEW_PHONE) === phone;
  }

  async requestCode(rawPhone: unknown, ip: string): Promise<AuthResult> {
    const phone = normalisePhone(rawPhone);
    if (!phone) return fail(400, "invalid_phone", "请输入 11 位中国大陆手机号。");
    const now = Date.now();
    const sql = this.ctx.storage.sql;

    if (this.isReview(phone)) {
      console.log("auth_code review=1");
      return { ok: true, status: 200, body: { ok: true, resendAfter: 60 } };
    }

    // 每个 IP 每小时最多 20 条，防止批量刷短信。
    const hour = Math.floor(now / 3600_000);
    sql.exec("DELETE FROM ip_hits WHERE hour < ?", hour - 1);
    const ipRow = sql.exec("SELECT count FROM ip_hits WHERE ip = ? AND hour = ?", ip, hour).toArray()[0];
    if (ipRow && Number(ipRow.count) >= MAX_PER_IP_HOUR) {
      return fail(429, "too_many", "请求太频繁了，过一会儿再试。", 600);
    }

    const day = shanghaiDay(now);
    const prev = sql.exec("SELECT sent_at, day, day_count FROM codes WHERE phone = ?", phone).toArray()[0];
    if (prev) {
      const wait = Number(prev.sent_at) + RESEND_MS - now;
      if (wait > 0) return fail(429, "resend_wait", `${Math.ceil(wait / 1000)} 秒后可以重新获取。`, Math.ceil(wait / 1000));
      if (String(prev.day) === day && Number(prev.day_count) >= MAX_PER_PHONE_DAY) {
        return fail(429, "daily_limit", "这个号码今天获取验证码的次数用完了，明天再试。");
      }
    }

    if (!smsConfigured(this.env)) {
      return fail(503, "sms_not_configured", "短信服务还在开通中，暂时收不到验证码。");
    }

    // 先占住名额再发短信：发短信要等网络，等的时候并发请求会插进来，
    // 不先记下就能绕过 60 秒重发、每日和每 IP 的限制。
    const dayCount = prev && String(prev.day) === day ? Number(prev.day_count) + 1 : 1;
    sql.exec(
      "INSERT OR REPLACE INTO codes (phone, hash, expires_at, sent_at, attempts, day, day_count) VALUES (?, '', 0, ?, 0, ?, ?)",
      phone, now, day, dayCount,
    );
    sql.exec(
      "INSERT INTO ip_hits (ip, hour, count) VALUES (?, ?, 1) ON CONFLICT(ip, hour) DO UPDATE SET count = count + 1",
      ip, hour,
    );

    const code = randomCode();
    const sent = await sendCodeSms(this.env, phone, code);
    if (!sent.ok) {
      // 没发出去：退回这个号码的重发等待和当日次数（IP 计数保留，防刷）。
      if (prev) {
        sql.exec("UPDATE codes SET sent_at = ?, day = ?, day_count = ? WHERE phone = ?",
          Number(prev.sent_at), String(prev.day), Number(prev.day_count), phone);
      } else {
        sql.exec("DELETE FROM codes WHERE phone = ?", phone);
      }
      if (/LimitExceeded/i.test(sent.code)) return fail(429, "sms_limited", "这个号码收短信太频繁了，过一会儿再试。", 300);
      if (/PhoneNumber|InvalidParameterValue.Phone/i.test(sent.code)) return fail(400, "invalid_phone", "这个号码收不到短信，换个号码试试。");
      return fail(502, "sms_failed", "验证码没发出去，稍后再试。");
    }

    const proof = await this.codeHash(phone, code);
    sql.exec("DELETE FROM ai_proofs WHERE expiry < ? OR proof = ?", now, proof);
    sql.exec("INSERT INTO ai_proofs VALUES (?, ?)", proof, now + CODE_TTL_MS);
    sql.exec("UPDATE codes SET hash = ?, expires_at = ?, attempts = 0 WHERE phone = ?",
      proof, now + CODE_TTL_MS, phone);
    return {
      ok: true, status: 200,
      body: { ok: true, resendAfter: RESEND_MS / 1000 },
    };
  }

  async verify(rawPhone: unknown, rawCode: unknown): Promise<AuthResult> {
    const phone = normalisePhone(rawPhone);
    const code = typeof rawCode === "string" ? rawCode.trim() : "";
    if (!phone) return fail(400, "invalid_phone", "请输入 11 位中国大陆手机号。");
    if (!/^\d{6}$/.test(code)) return fail(400, "invalid_code", "验证码是 6 位数字。");
    const now = Date.now();
    const sql = this.ctx.storage.sql;

    let smsVerified = false;
    if (this.isReview(phone)) {
      // 固定验证码也要限制试错：每小时最多错 5 次。
      const hourStart = now - 3600_000;
      const lock = sql.exec("SELECT sent_at, attempts FROM codes WHERE phone = ?", phone).toArray()[0];
      const recent = lock && Number(lock.sent_at) > hourStart ? Number(lock.attempts) : 0;
      if (recent >= MAX_ATTEMPTS) return fail(429, "code_locked", "输错次数太多，过一会儿再试。", 3600);
      if (!safeEqual(code, String(this.env.REVIEW_CODE))) {
        sql.exec(
          "INSERT OR REPLACE INTO codes (phone, hash, expires_at, sent_at, attempts, day, day_count) VALUES (?, '', 0, ?, ?, ?, 0)",
          phone, recent > 0 ? Number(lock!.sent_at) : now, recent + 1, shanghaiDay(now),
        );
        return fail(400, "wrong_code", "验证码不对，再看一眼短信。");
      }
    } else {
      const row = sql.exec("SELECT hash, expires_at, attempts FROM codes WHERE phone = ?", phone).toArray()[0];
      if (!row || Number(row.expires_at) < now) return fail(400, "code_expired", "验证码过期了，重新获取一个。");
      if (Number(row.attempts) >= MAX_ATTEMPTS) return fail(400, "code_locked", "输错次数太多，重新获取一个验证码。");
      if (!safeEqual(await this.codeHash(phone, code), String(row.hash))) {
        sql.exec("UPDATE codes SET attempts = attempts + 1 WHERE phone = ?", phone);
        const left = MAX_ATTEMPTS - Number(row.attempts) - 1;
        return fail(400, "wrong_code", left > 0 ? `验证码不对，还可以试 ${left} 次。` : "输错次数太多，重新获取一个验证码。");
      }
      // Old, review and dev-echo sessions cannot spend the AI budget.
      smsVerified = sql.exec("DELETE FROM ai_proofs WHERE proof = ? AND expiry >= ? RETURNING proof", String(row.hash), now).toArray().length === 1;
      if (!smsVerified) return fail(400, "code_expired", "请重新获取短信验证码。");
      sql.exec("UPDATE codes SET hash = '', expires_at = 0 WHERE phone = ?", phone);
    }

    // Review sessions never address a real phone account, even if the configured numbers collide.
    const accountKey = smsVerified ? phone : "review:" + phone;
    let user = sql.exec("SELECT id, phone, created_at FROM users WHERE phone = ?", accountKey).toArray()[0];
    const isNew = !user;
    if (!user) {
      const id = `u_${randomToken().slice(0, 20)}`;
      sql.exec("INSERT INTO users (id, phone, created_at, last_login) VALUES (?, ?, ?, ?)", id, accountKey, now, now);
      user = { id, phone, created_at: now };
    } else {
      sql.exec("UPDATE users SET last_login = ? WHERE id = ?", now, String(user.id));
    }

    sql.exec("DELETE FROM sessions WHERE expires_at < ?", now);
    const token = randomToken();
    const sessionHash = await this.tokenHash(token);
    if (smsVerified) sql.exec("INSERT INTO ai_proofs VALUES (?, ?)", sessionHash, now + SESSION_TTL_MS);
    sql.exec(
      "INSERT INTO sessions (token_hash, user_id, created_at, expires_at) VALUES (?, ?, ?, ?)",
      sessionHash, String(user.id), now, now + SESSION_TTL_MS,
    );
    console.log(`auth_verify ok=1 new=${isNew ? 1 : 0}`);
    return {
      ok: true, status: 200,
      body: { token, isNew, user: this.publicUser({ id: String(user.id), phone, createdAt: Number(user.created_at) }) },
    };
  }

  /** 令牌对应的用户；有效期随使用顺延。 */
  async userForToken(token: string): Promise<AccountUser | null> {
    if (!/^[0-9a-f]{64}$/.test(token)) return null;
    const now = Date.now();
    const sql = this.ctx.storage.sql;
    const th = await this.tokenHash(token);
    const row = sql.exec(
      "SELECT u.id, u.phone, u.created_at, s.expires_at FROM sessions s JOIN users u ON u.id = s.user_id WHERE s.token_hash = ?",
      th,
    ).toArray()[0];
    if (!row || Number(row.expires_at) < now) return null;
    const review = String(row.phone).startsWith("review:");
    const phone = review ? String(row.phone).slice(7) : String(row.phone);
    if (review) {
      if (!this.isReview(phone)) return null;
    } else if (!sql.exec("SELECT 1 FROM ai_proofs WHERE proof = ? AND expiry >= ?", th, now).toArray().length) {
      return null;
    }
    if (Number(row.expires_at) - now < SESSION_TTL_MS - 24 * 3600_000) {
      sql.exec("UPDATE sessions SET expires_at = ? WHERE token_hash = ?", now + SESSION_TTL_MS, th);
    }
    return { id: String(row.id), phone, createdAt: Number(row.created_at) };
  }

  async authorizeAI(token: string): Promise<string> {
    const user = await this.userForToken(token);
    if (!user) return "";
    if (this.isReview(user.phone)) return "blocked";
    if (!this.env.AUTH_PEPPER || !smsConfigured(this.env)) return "unconfigured";
    const hash = await this.tokenHash(token);
    const proof = this.ctx.storage.sql.exec(
      "SELECT 1 FROM ai_proofs JOIN sessions ON proof = token_hash WHERE proof = ? AND expiry >= ? AND user_id = ?",
      hash, Date.now(), user.id).toArray();
    return proof.length ? user.id : "blocked";
  }

  private hasCapacity(day: string, image: boolean, calls: number, images: number): boolean {
    const used = this.ctx.storage.sql.exec(
      "SELECT count(*) AS n, sum(image) AS pics FROM ai_calls WHERE day = ?", day
    ).toArray()[0];
    return Number(used.n) < calls && (!image || Number(used.pics) < images);
  }

  // Read-only after bridge authorization. POST still reserves atomically, including on races.
  async aiCapacity(image: boolean, calls: number, images: number): Promise<boolean> {
    return this.hasCapacity(shanghaiDay(Date.now()), image, calls, images);
  }

  async reserveAI(token: string, id: string, image: boolean, calls: number, images: number): Promise<string> {
    const user = await this.authorizeAI(token);
    if (!user.startsWith("u_") || user !== this.env.SOFU_AI_USER_ID) return "blocked";
    const requestHash = await sha256Hex("ai:" + id);
    const sql = this.ctx.storage.sql;
    // One global AccountDesk. No await between checking and reserving. Never refund an uncertain call.
    const day = shanghaiDay(Date.now());
    return this.ctx.storage.transactionSync(() => {
      if (sql.exec("SELECT 1 FROM ai_calls WHERE request_id = ?", requestHash).toArray().length) return "duplicate";
      if (!this.hasCapacity(day, image, calls, images)) return "limit";
      sql.exec("INSERT INTO ai_calls VALUES (?, ?, ?)", requestHash, day, Number(image));
      return "ok";
    });
  }

  async me(token: string): Promise<AuthResult> {
    const user = await this.userForToken(token);
    if (!user) return fail(401, "signed_out", "登录已失效，请重新登录。");
    return { ok: true, status: 200, body: { user: this.publicUser(user) } };
  }

  async logout(token: string): Promise<AuthResult> {
    if (/^[0-9a-f]{64}$/.test(token)) {
      this.ctx.storage.sql.exec("DELETE FROM sessions WHERE token_hash = ?", await this.tokenHash(token));
    }
    return { ok: true, status: 200, body: { ok: true } };
  }

  /** 删除账号：账号和它的全部会话一起删除；之后同一号码再登录是一个新账号。 */
  async deleteAccount(token: string): Promise<AuthResult> {
    const user = await this.userForToken(token);
    if (!user) return fail(401, "signed_out", "登录已失效，请重新登录后再删除。");
    const sql = this.ctx.storage.sql;
    sql.exec("DELETE FROM sessions WHERE user_id = ?", user.id);
    sql.exec("DELETE FROM codes WHERE phone = ?", user.phone);
    sql.exec("DELETE FROM users WHERE id = ?", user.id);
    console.log("auth_delete ok=1");
    return { ok: true, status: 200, body: { deleted: true } };
  }

  private publicUser(u: AccountUser) {
    return { id: u.id, phone: maskPhone(u.phone), createdAt: u.createdAt };
  }
}
