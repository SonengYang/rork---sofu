# Sofu 渐进式重构工作记录

## 已确认的产品与工程决策

- 采用渐进式重构，保护现有可用功能。
- 核心造型引擎重新设计，不沿用旧引擎的决策架构。
- 旧锚点、技巧、配饰、衣橱、数字形象、图集等作为可迁移资产评估。
- 生活优先、自然协调、保留用户风格；默认克制，不为复杂而复杂。
- 锚点描述可迁移的风格原则，不绑定固定单品组合。
- 单品再发现：允许将过大、过长、颜色难搭等属性转换为造型机会，但不得覆盖舒适性和用户明确偏好。
- AI 负责理解、创意和视觉辅助评价；代码负责数据真实性、硬约束、验证、排序和降级。
- 未知属性保留未知，并携带字段级置信度，不擅自补全。

## 当前基线审计

- 工程包含 iOS Swift 客户端与 Cloudflare Workers API。
- 原始快照包含 119 个 Swift 文件（113 个 App 源文件、6 个测试文件）；本工作副本新增 1 个测试文件后为 120 个。
- 原始 Swift 源码约 32,091 行；其中 `SofuStore.swift` 约 1,867 行。
- 原始测试声明约 255 处（不是 255 项已通过测试）。
- 核心推荐逻辑分布在 `FivePipeline`、`FreeCombinator`、`SixScore`、`OutfitScorer`、`StyleComposer`、`StyleCritic`、`AnchorReasoner` 等模块。
- 现有 `StyleComposer` 提示词要求每套候选必须融合杂志、博主/街拍、色彩理论、艺术风格四个来源，且将 5 套候选分为贴近用户与风格进阶。这与 Sofu 已确认的日常克制原则不完全一致。
- 现有 `StyleCritic` 使用文字描述评价候选，并采用多项全部通过的严格门槛；尚未形成数字形象上的视觉复评闭环。
- `SixScore` 中存在部分比例规则可能直接判失败的逻辑，需要区分硬约束、软偏好和可修正问题。
- Xcode 不在当前执行环境中，不能在此环境完成 iOS Simulator / Xcode 构建验收。

## 本轮建立的新核心基础

`ios-sofu/Sofu/Engine/StylingCore/`

- `StylingCoreModels.swift`：新引擎独立的衣物投影、用户偏好、身体比例、生活情境、风格原则、转换策略、候选、约束发现和评分模型。
- `StylingCoreProtocols.swift`：候选生成、候选评价和候选排序的职责边界。
- `LegacyItemAdapter.swift`：旧 `Item` 到新模型的单向投影边界；字段来源不明时不虚构置信度。
- `StylingHardConstraintChecker.swift`：第一版确定性约束检查；偏大单品只产生再发现提示，不直接淘汰；天气不匹配为软提示；用户明确排除、未拥有、洗护/脏衣/收纳和不存在的单品为硬约束。
- `SofuTests/StylingCoreTests.swift`：覆盖偏大衣物可重新利用、明确排除、不可用衣物、天气软约束、无效引用。

当前新模型不替代旧 `Item`，旧 `Item` 仍是迁移期间的数据源。Adapter 已建立单向投影，避免破坏旧数据解码。

## 本轮验证

- 使用 Swift 6.2 Linux 工具链对 `StylingCoreModels.swift`、`StylingCoreProtocols.swift`、`StylingHardConstraintChecker.swift` 编译并运行 smoke test：通过。
- Smoke test 验证：偏大衬衫不会被硬性淘汰、会产生再发现提示；评分权重模型可完成 Codable 往返。
- 当前环境没有 `xcodebuild`，不能运行 iOS 完整构建或 Xcode 测试套件。`LegacyItemAdapter.swift` 与 iOS 测试文件仍需在 Xcode 环境做完整编译验证。

## 下一步

1. 完成旧模型到新 `StylingGarment` 的 Adapter，并覆盖状态、属性未知、字段置信度。
2. 建立确定性硬约束检查器：衣物所有权、洗护状态、用户明确排除、基本安全和明显天气冲突。
3. 建立软评价器：风格、色彩、比例、场合、实用性、简单自然、衣橱发现。
4. 建立多方向候选生成器和多样性排序器。
5. 用旧引擎作为对照，构建固定衣橱测试集。
6. 完成离线验证后，再接入 Store 的单一推荐入口；旧 UI 和其他业务功能暂不改动。

## 本轮实施：新版核心造型流水线（2026-12-15）

### 新增模块

`ios-sofu/Sofu/Engine/StylingCore/`

- `StylingCandidateGenerator.swift`：确定性多方向衣橱组合搜索；支持连衣单品与上衣/下装两种基础结构，鞋、外套、包和配饰为可选项；同一组单品可以保留多个风格解读；偏大单品只附加可选再发现策略，不强制改变穿法。
- `StylingRuleEvaluator.swift`：首版透明规则评价器，输出个人风格、视觉协调、比例、生活情境、场合、实用性、衣橱再发现、简洁度和多样性维度；未知身体/衣物信息采用中性评价，不自动推断。
- `StylingCandidateRanker.swift`：综合评分、近期重复惩罚、单品重合惩罚和完全相同组合去重；不会为了凑够数量重复推荐同一套衣服。
- `StylingEngine.swift`：统一编排候选生成、评价和排序，保持生成器/评价器/排序器可替换，后续可注入 AI 视觉评价实现。

### 旧数据适配增强

`LegacyItemAdapter.swift` 继续只读投影旧 `Item`，本轮补充：
- 主色、辅色和强调色标记；
- 季节与场合标签；
- 用户多次标记“不想再推荐”的 `userDisliked` 状态。

`StylingHardConstraintChecker.swift` 将 `userDisliked` 作为硬约束。明确排除、未拥有、洗护/脏衣/收纳、无效引用仍然是硬约束；偏大、偏小、天气舒适范围和骑行衣摆检查不直接判定造型失败。

### 产品原则落实

- 锚点不作为固定单品组合；新引擎只把锚点转化为可迁移风格原则的入口，实际单品组合由衣橱搜索生成。
- 默认日常克制；配饰和外套可选，不因元素更多而自动加分。
- 相同单品组合不因更换风格名称就重复出现在多套推荐中。
- 身体信息置信度不足时不做身材缺陷推断。
- AI 尚未接入新引擎；本轮是确定性基础引擎，不宣称已具备 AI 审美能力。

### 本轮验证

- Swift 6.2.1 Linux：新核心模型、生成器、评价器、排序器和编排器编译通过。
- 通过临时 Swift Package 对 10 项 `StylingCoreTests` 进行执行：10/10 通过。
- 另一个独立 smoke test 验证可返回 3 套不同单品组合，并避免脏衣进入结果。
- `LegacyItemAdapter` 使用与工程旧 `Item` 字段结构一致的最小模型桩进行类型检查通过；适配器字段已对照工程 `Item` 定义核对。
- 以上不是 Xcode 工程构建结果。当前环境没有 `xcodebuild`，完整 iOS 工程、真实 Store 接入和模拟器运行仍待 Xcode 验证。

### 尚未接入的边界

- 新引擎尚未替换 `SofuStore.curateIfNeeded()` 的线上/用户可见推荐入口。
- 旧 `FivePipeline`、`FreeCombinator`、`SixScore`、`StyleComposer`、`StyleCritic` 暂时保留，作为现有功能和回滚基线；不会让新引擎调用旧造型决策链。
- 下一步先建立 `FiveInput` / `Profile` / `StyleTrack` / `City` 到新模型的单向适配层，再做影子对比和固定衣橱回归测试；通过后才切换单一 Store 推荐入口。

## 本轮实施：旧业务输入单向适配与影子运行边界（2026-12-15）

### 新增模块

- `LegacyStylingInputAdapter.swift`：将现有 `FiveInput`、`Profile`、`StyleTrack`、`City` 和 `InspirationAnchor` 转换为新引擎输入。
- `LegacyStylingShadowRunner.swift`：提供影子运行入口；可以用现有每日推荐上下文运行新引擎，但不会改动 Store 的用户可见推荐流程。

### 关键数据原则

- 旧 `Item` 仍是数据源，继续通过 `LegacyItemAdapter` 单向投影。
- 未知通勤方式、降雨概率、户外时长、风速不做猜测；`City.wind` 是风力等级，不误当 km/h。
- 用户身体关注项只作为自述关注点传递，不从不完整尺寸数据推算身体比例。
- 锚点仅迁移风格类别、设计参数和提示原则，不迁移固定 slots 为新引擎的搭配模板。
- “出挑”映射为 `.distinctive`，不自动升级为实验性造型。
- 旧输入中的临时避穿单品、锁定单品和近期整套记录映射到新请求。

### 验证

- 使用 Swift 6.2.1 Linux 工具链及最小旧模型类型桩，对全部 StylingCore 源文件（含两个新适配模块）执行 `swiftc -typecheck`：通过。
- 该类型检查不等同于完整 Xcode target 构建；仍需在 Rork/Xcode 工程中验证真实类型和 target 编译。
- 新影子运行器尚未接入 `SofuStore.curateIfNeeded()`，不会改变当前用户推荐结果。

### 下一步

1. 将影子运行结果与旧 `FivePipeline` 结果对照，建立固定衣橱测试夹具。
2. 检查候选生成的组合覆盖和性能，避免因衣橱规模扩大产生组合爆炸。
3. 调整偏大单品策略：生成器提供多个可选转换，而不是给每件偏大衣物默认强制同一动作。
4. 影子结果稳定后，再评估 Store 单一入口接入方案。

## 本轮实施：Phase 4 — 集成正确性与可复现验证（2026-12-15）

### 修复与增强

- `preferredGarmentIDs` 现在是必选单品约束，候选必须包含用户锁定的单品；如果指定单品缺失、未拥有、洗护中、收纳、被排除或被用户屏蔽，则不静默替换，并返回诊断。
- 新增 `excludedOutfitSignatures`，将旧 `FiveInput.excluding` 的当日拒绝整套映射为硬排除；`recentOutfitSignatures` 仍然只是近期重复惩罚。
- `LegacyStylingShadowRunner` 在未显式传入 `StyleTrack` 时，使用 `input.styleTrack`，避免丢失每日风格轨道。
- `LegacyItemAdapter` 将明确的 `fitExtreme=oversize/oversized` 映射为 `.tooLarge`，但不把泛化的 `fit=loose` 擅自判定为“买大了”。
- 排序器统一使用 `StylingEvaluation.weightedScore`，不再重复计算一套基础评分。
- `StylingRequest` 解码旧 JSON 时为新增字段提供默认值。

### 验证

- 新建独立 Swift Package 验证工程，编译 StylingCore 全部源文件（包括旧模型适配器和影子运行器），通过最小 legacy compatibility stubs 检查接口契约。
- 将 App 内 `StylingCoreTests.swift` 移植到验证工程，并增加旧输入锁定单品、当日拒绝整套、偏大识别、候选上限等测试。
- `swift test`：23 项通过，0 项失败。
- `swift build -c release`：通过。
- 仍未进行 Xcode 完整 iOS target 构建；当前环境没有 `xcodebuild`。
- 新引擎仍处于影子模式，没有切换用户可见推荐入口。
