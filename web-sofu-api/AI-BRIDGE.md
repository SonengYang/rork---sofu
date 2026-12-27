# Sofu 单账号 AI 接入（默认关闭，未上线）

原 Rork 合法直连配置优先。仅空 key 的导出版本读取现有 SessionKeychain，不把服务密钥放进 App。Debug 使用 dojuuirdwahcwtvkk8ilb-web-sofu-api.rork.live，Release 使用 sofu-outfit.rork.app。两端账号与限额独立，不能互用会话。App 先以登录令牌 GET /v1/ai/status，只有返回 200 和 ready=true 才 POST 到同一主机。检查失败不会上传照片。服务器再次鉴权，拒绝重定向，禁用请求体、令牌和上游错误内容日志。网关及托管平台的日志和留存须在启用前单独核验。

| 路由 | 内容 | 固定上游 |
| --- | --- | --- |
| /v1/ai/json | 22 个既有 schema 名，单条 user 消息，含视觉识别、商品标题、文字分析 | toolkit.rork.com/v2/vercel/v1/chat/completions |
| /v1/ai/image | 文生图、画像、平铺、试穿，保留原提示词 | 同上 |
| /v1/ai/search | lite 搜索，最多 5 条，每条 1500 字符 | toolkit.rork.com/v2/exa/search |

请求使用 application/json、Content-Length 和 idempotency-key。文字及视觉请求最多 4400000 字节、64000 个文本字符、12 个内嵌 JPEG、2800 输出 token（JSON）；图片输出使用原图像模型约定，无独立美元上限。搜索请求最多 4096 字节。只允许 AIConfig 中的模型组合。验证消息结构与 schema 子集，不证明提示词来自官方客户端，故仅供单账号受控试用，不能开放注册用户通用调用。

## 启用前逐项核实

1. 托管方必须允许该项目在 Worker **运行时**合法使用现有 EXPO_PUBLIC_RORK_TOOLKIT_SECRET_KEY 和固定 Toolkit 主机，构建时存在不足以证明可用。禁止导出、复制隐藏密钥或在客户端补密钥。确认数据处理告知、授权、地区、日志与收费规则后再部署。保留原 ACCOUNTS SQLite Durable Object 绑定。
2. 后台需要 AUTH_PEPPER 及现有腾讯短信 TENCENT_SECRET_ID、TENCENT_SECRET_KEY、TENCENT_SMS_SDK_APP_ID、TENCENT_SMS_SIGN_NAME、TENCENT_SMS_TEMPLATE_ID，按现有账号设置保留区域。不要轮换已有 pepper。新版本成功发短信并校验后才标记该会话，旧登录需重新验证。审核固定码及调试回显均无权限。证明最长 180 天，登录失效即不可用。
3. 经用户单独批准费用、托管与短信后，按环境限制 SOFU_AI_USER_ID 为一个真实已验证内部用户 ID，显式设置 SOFU_AI_DAILY_CALLS（1 到 50）和 SOFU_AI_DAILY_IMAGES（0 到 8，且不超过前者）。最后才能设 SOFU_AI_ENABLED=true。移除开关即阻断新转接，不取消已发出的请求。
4. 上海自然日按环境全局计数，每次上游请求前在同一个 AccountDesk 事务内占位，图片同时占两类额度。只存请求 ID 摘要、日期和图片标记，跨日拒绝同键，失败不退回，不缓存私有结果。客户端转接不自动重试，用户重试产生新 ID 时可能再次计费。原有自动分析、平铺等也会消耗额度。历史费用不代表现价。限次数不能保证美元封顶，需另核供应商预算、自动充值和已有直连、定时任务费用。未经批准保持关闭。
5. 401 需登录，403 无权限，404 未部署，503 disabled 或 unconfigured，409 已受理，413 过大，429 达限，502 上游或服务异常。状态探测不扣调用次数，也不证明上游余额或可用性。

旧端口保持 /v1/auth/*、/v1/vault/*、/v1/library、/v1/brands/:id、/v1/product、/v1/anchors、/v1/trends、/v1/looks 和受控刷新。京东页面读取、淘宝网页读取、外部搜索跳转及 Open-Meteo 与 AI 转接独立。链接获取失败不能靠接通 AI 修复。

离线自检使用 Node 24 执行 node web-sofu-api/scripts/test-ai-bridge.mjs，另在仓库根执行 python3 -B validation/scripts/check-device-portrait.py。未包含真实云端、短信、Apple 构建或付费请求。
