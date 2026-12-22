import { DurableObject } from "cloudflare:workers";

// 每个账号一个 VaultDesk（按用户 id 取名）：存这个人的衣橱数据（App 的完整状态 JSON）和照片。
// 只有带着这个账号有效登录令牌的请求才能读写（index.ts 先验令牌，再按用户 id 找到这份存储）。

const CHUNK = 1_000_000; // SQLite 单行上限 2MB，状态按 1MB 切块存。
export const MAX_STATE_BYTES = 20_000_000;
export const MAX_IMAGE_BYTES = 1_900_000;
export const IMAGE_NAME = /^[A-Za-z0-9_-]{1,40}-[A-Za-z0-9-]{8,64}\.jpg$/;

export type VaultMeta = { version: number; updatedAt: number; deviceId: string; bytes: number };

export class VaultDesk extends DurableObject {
  constructor(ctx: DurableObjectState, env: unknown) {
    super(ctx, env as never);
    ctx.blockConcurrencyWhile(async () => {
      const sql = ctx.storage.sql;
      sql.exec("CREATE TABLE IF NOT EXISTS meta (k TEXT PRIMARY KEY, version INTEGER NOT NULL, updated_at INTEGER NOT NULL, device_id TEXT NOT NULL, bytes INTEGER NOT NULL)");
      sql.exec("CREATE TABLE IF NOT EXISTS state_chunks (idx INTEGER PRIMARY KEY, data BLOB NOT NULL)");
      sql.exec("CREATE TABLE IF NOT EXISTS images (name TEXT PRIMARY KEY, data BLOB NOT NULL, created_at INTEGER NOT NULL)");
    });
  }

  meta(): VaultMeta | null {
    const r = this.ctx.storage.sql.exec("SELECT version, updated_at, device_id, bytes FROM meta WHERE k = 'state'").toArray()[0];
    if (!r) return null;
    return { version: Number(r.version), updatedAt: Number(r.updated_at), deviceId: String(r.device_id), bytes: Number(r.bytes) };
  }

  /** 状态和元数据；没有备份时为 null。 */
  readState(): { meta: VaultMeta; data: ArrayBuffer } | null {
    const meta = this.meta();
    if (!meta) return null;
    const rows = this.ctx.storage.sql.exec("SELECT data FROM state_chunks ORDER BY idx").toArray();
    const out = new Uint8Array(meta.bytes);
    let off = 0;
    for (const r of rows) {
      const part = new Uint8Array(r.data as ArrayBuffer);
      out.set(part, off);
      off += part.byteLength;
    }
    return { meta, data: out.buffer };
  }

  /**
   * 写入新状态。baseVersion 是客户端上次同步到的版本；对不上说明别的手机先改过，返回冲突。
   * force 用于用户明确选择“用这台手机的覆盖账号里的”。
   */
  writeState(data: ArrayBuffer, baseVersion: number, deviceId: string, force: boolean):
    { ok: true; meta: VaultMeta } | { ok: false; current: VaultMeta } {
    const current = this.meta();
    if (current && !force && current.version !== baseVersion) return { ok: false, current };
    const sql = this.ctx.storage.sql;
    const bytes = new Uint8Array(data);
    const meta: VaultMeta = { version: (current?.version ?? 0) + 1, updatedAt: Date.now(), deviceId, bytes: bytes.byteLength };
    this.ctx.storage.transactionSync(() => {
      sql.exec("DELETE FROM state_chunks");
      for (let i = 0, idx = 0; i < bytes.byteLength; i += CHUNK, idx++) {
        sql.exec("INSERT INTO state_chunks (idx, data) VALUES (?, ?)", idx, bytes.slice(i, i + CHUNK).buffer);
      }
      sql.exec(
        "INSERT OR REPLACE INTO meta (k, version, updated_at, device_id, bytes) VALUES ('state', ?, ?, ?, ?)",
        meta.version, meta.updatedAt, meta.deviceId, meta.bytes,
      );
    });
    return { ok: true, meta };
  }

  imageNames(): string[] {
    return this.ctx.storage.sql.exec("SELECT name FROM images").toArray().map((r) => String(r.name));
  }

  putImage(name: string, data: ArrayBuffer) {
    this.ctx.storage.sql.exec(
      "INSERT OR REPLACE INTO images (name, data, created_at) VALUES (?, ?, ?)", name, data, Date.now(),
    );
  }

  getImage(name: string): ArrayBuffer | null {
    const r = this.ctx.storage.sql.exec("SELECT data FROM images WHERE name = ?", name).toArray()[0];
    return r ? (r.data as ArrayBuffer) : null;
  }

  /** 删掉状态里已经不用的照片；一小时内新传的先留着（可能是另一台手机刚传、状态还没到）。 */
  prune(keep: string[]): number {
    const keepSet = new Set(keep);
    const cutoff = Date.now() - 3600_000;
    const sql = this.ctx.storage.sql;
    let removed = 0;
    for (const r of sql.exec("SELECT name, created_at FROM images").toArray()) {
      const name = String(r.name);
      if (!keepSet.has(name) && Number(r.created_at) < cutoff) {
        sql.exec("DELETE FROM images WHERE name = ?", name);
        removed++;
      }
    }
    return removed;
  }

  /** 删除账号时调用：这个人的全部备份一起删除。 */
  async wipe() {
    await this.ctx.storage.deleteAll();
  }
}
