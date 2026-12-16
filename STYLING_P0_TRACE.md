# Sofu P0 推荐对照核验记录

初版检查点 `d90b828` 之后，`wearInputs` 已按请求日期筛选历史选择。未来选中的方案不计为近期重复，仅选中不产生穿着罚分。正式推荐仍用旧入口。当前没有 iOS 构建或装机结论。

## 第八版实测 · 品类与简洁度

Linux 独立 Swift 包使用虚构通勤衣橱，体感 6°C。藏蓝亚麻裙记录了“复古”，舒适下限 15°C。羊毛大衣保暖等级 4，舒适范围 0–12°C。下表为影子引擎原始输出，总分四舍五入到两位。

| 输入变化 | 按推荐顺序列出的搭配 | 风格方向 | 简洁度 | 天气适配 | 加权总分 |
|---|---|---|---:|---:|---:|
| 基础 | 裙＋平底鞋 | 复古 | 87 | 79 | 81.03 |
| 加入并锁定托特包 | 裙＋平底鞋＋包 | 复古 | 87 | 79 | 81.03 |
| 保持锁包，加入大衣 | ① 裙＋平底鞋＋包＋大衣　② 裙＋平底鞋＋包 | 两套均为复古 | 87 | 79 | 81.03 |

大衣在同分时优先，裙装的低温提醒仍在。品类代码不作为风格依据，增加包或大衣没有抬高简洁度。复现用例为 `SmallClosetTests.retroDressKeepsStyleAndWarmthWithLockedTote`。5 组 24 个 iOS 方法仍待执行，表格不代表页面显示了分项分数。

## 第七版新增核验

- `a147084` 保留原日期键，午夜缺失时取同一本地日期的首个有效时刻，穿着间隔按自然日计算。`check-wear-history.py` 在开罗时区提取日期与历史逻辑，验证跳时前后和稀疏历史。没有启动完整 Store。
- `8d01d7f` 的 `coldShirtTiePrefersOnlyAnEvidencedCoat` 使用 6°C 体感、舒适下限 16°C 的薄衬衫、0–12°C 且保暖等级 4 的大衣。首选同分、同风格、同风险且只多这件可用外套时，大衣排在单穿之前。两套天气分仍为 79，保留偏薄提醒。
- 临时扩展样例加入舒适下限 2°C 的针织衫。未跳过时前三名依次为针织衫（82.37）、薄衬衫（81.17）、针织衫加大衣（82.37），均配同一条裤子和同一双鞋。括号内为加权总分，后续位置还考虑多样性。无跳过和三种整套跳过各测正逆序，首选均含针织衫，偏薄提醒仅出现在薄衬衫搭配。临时样例不计入常驻套件。
- 5 组 24 个 iOS 方法仍待运行，以上独立包和提取验证不覆盖真实设备切日及页面显示。

## 第六版性能与取消边界

`96c9c8c` 的 Linux 独立包合成衣橱测量，每档正序、逆序各一次。以下为近似毫秒数，含临时计数开销，不能推算 iPhone 页面延迟。

| 可用件数 | 候选 | 评分与硬检查建索引次数 | 改前 ms | 改后 ms |
|---|---|---|---|---|
| 20 | 312 | 624 → 1 | 36–38 | 28 |
| 100 | 900 | 1800 → 1 | 201–213 | 113 |
| 400 | 900 | 1800 → 1 | 574–642 | 202–209 |

资格与分数摘要、前三套顺序一致。`usableWardrobesKeepStableFirstScreen` 检查数量和逆序稳定性，不设时间门槛。独立测试覆盖逐套评分取消和旧任务取消传播。两个 Store 调用仍走默认关闭取消检查的 `FivePipeline.run(input)`。新增待验 `legacyCancellationIsPreviewOnly` 使用已取消的任务对照真实旧入口和预览入口，页面关闭与重开仍须手测。

## 自 `0fdd316` 至 `7567dc2` 的离线证据

- 日期历史和天气共用 Swift 声明提取工具。核对干净提交后运行 `python3 -B validation/scripts/offline_gate.py --expect-sha <完整提交SHA> --swift --weather`，再单独运行 `python3 -B validation/scripts/check-wear-history.py`。天气使用固定 JSON，历史使用下表中的合成模型，两者均未启动 App。
- `SmallClosetTests` 检查受天气限制的白裤排第一时仍保留提醒，去掉冲突的适用性描述。锁定只约束选件，`pinnedShirtDoesNotEstablishStylePreference` 对照相同组合的个人风格分、置信度和解释。
- `pinnedShirtRespectsAppStyleTrackThreshold` 验证权重 0.19 和 0.20 对应个人风格分 75 和 94。只修正了独立包替身的阈值和同分顺序，App 已有该阈值。
- 源码审查见 `toggleWear`、`learn` 和 `rejectToday`。普通换套记录当日排除和次数，不产生风格负偏好。关闭学习与雨天锁定的临时合成检查未执行真实 Store 写入，也不计入下方 24 个待验 iOS 方法。

## 从首页计划到对照结果

**App 源码审查**　普通 Debug 的「我的 → 推荐对照」打开 `StylingPreviewView`。主线程上的 `StylingPreviewSnapshot` 取 `SofuStore.displayKey`，核对计划日期后调用 `fiveInput`，保留锁定、出行和同日天气。旧侧调用 `FivePipeline.run`，新侧调用 `LegacyStylingShadowRunner.run`，共用一次快照。旧侧不执行正式流程后续兜底。比较的是输入与约束，两侧无需给出相同搭配。四种条件编译检查只核对入口，未对 SwiftUI 和 Store 做 Apple SDK 类型检查。

**独立包证据**　下列方法位于 `validation/Tests/StylingCoreTests`。生产核心和适配器由源码一致性检查核对。旧模型使用 `LegacyValidationStubs.swift`，不能据此证明真实 Store 没有写入。

| 核对点 | 生产路径与可验证结果 | 独立测试方法 |
| --- | --- | --- |
| 快照与取消 | `StylingPreviewResults.compare` 分侧展示，取消后不回写，重复比较不累加输入 | `repeatedPreviewStartsFromUnmodifiedDailyInputs`、`cancellationSuppressesLateResult` |
| 当天拒绝 | `rejectToday` 按当前计划签名记录，`matchingPlan` 拒绝错日记录。包内只验证日期匹配与排除，不模拟真实时钟切换 | `rejectionBelongsToTheLocalPlanEvenAcrossMidnight` |
| 生成与硬条件 | `StylingCandidateGenerator` 限制搜索，`StylingHardConstraintChecker` 复核可用性。显式锁定不恢复脏衣或已拒整套 | `largeClosetBoundsRawSearchAndKeepsDistinctLooks`、`explicitLockDoesNotOverrideAvailabilityOrRejectedOutfit` |
| 软评分与备选 | `StylingRuleEvaluator` 区分舒适度和硬排除。`StylingEngine` 在末位替换有软性问题或不可用时复评保留项 | `tinyBudgetKeepsPracticalFallbackUntilEvaluation` |
| 排序与复用 | `StylingCandidateRanker` 按评分和主体变化排序，近期重复只计一次。换鞋包不等于换裙，同鞋仍可配不同裙 | `firstChoiceUsesOnlyTheExplainedRepeatCost`、`changingShoesOrBagDoesNotCountAsChangingTheDress`、`dressesShareShoesAndSkipOnlyTheExactLook` |
| 锚点与技巧 | `LegacyStylingInputAdapter.principles` 提取表达，`LegacyTechniqueAdvice` 按证据追加可选技巧，不强制某件衣服或改标签 | `principleCanUseEitherTopWithoutInferringSize`、`textureAdviceTransfersAcrossStyleLabelsWithoutRelabelingTheLook` |

## 连身衣与部分搭配检查点

- 源码核对覆盖 `GarmentRecognizer` 的识别约定、`SlotRules.classify` 和手动编辑的 `Item.setKind`。虽然连体裤归入裤类、连衣裙归入裙类，`GarmentKind.slot` 对两者都返回 `.top`，并由 `setKind` 写入 `onepiece`。
- `Item.isOnePiece` 只读标签。旧存档经 `SlotRules.normalize` 和 `GarmentKind.infer(keepSlot: true)` 不会自动修正矛盾槽位。未找到将其他槽位定义为合法连身衣的路径。不能据此保证所有旧记录都正确，也不按名字猜测或重写存档。
- 独立包的 `legacyDressAndFiledJumpsuitRemainStandaloneFoundations` 使用上述存储字段，分别锁定无细分类的旧连衣裙和有细分类的连体裤。`staleDressTagCannotTurnExtrasIntoAnOutfit` 检查鞋包残留标签、锁定鞋洗护、缺下装和缺鞋。这些合成输入不执行真实识别或迁移。

## 旧数据回归的证据范围

旧数据修复截至 `fd6adfe`，本次候选继承 `5d92465`。以下证据分开计数，避免把提取片段和宿主测试混在一起。

| 来源 | 固定样例与判据 |
| --- | --- |
| 独立 Swift 包 | `WearHistoryTests` 核对仅选中、确认穿着和缺失历史。仅选中保留整套参考，只有确认穿着产生单品罚分，日志空白不能证明闲置。 |
| 独立 Swift 包 | `duplicateShoeCannotChangeTheDisplayedPairsTravelAdvice` 核对 `sceneInput` 按 Store 顺序保留首条同 ID 记录。平底鞋在前时，后面的高跟鞋不能把罚分从 2 改为 6，也不能触发累脚提示。首条已脏且锁定时不能借后条绕过限制。原数组仍有四条。 |
| Linux 提取验证 | `python3 -B validation/scripts/check-wear-history.py` 直接提取 `wearInputs`、`wearAdjust`，配合合成模型运行。对 5 月 18 日请求，19 日的选择及误存于 17 日的 19 日计划均不计入过去，17 日的实际穿着仍有效。15 日的历史含已删除包，不能缩成今天三件套的重复。固定样例的两套多样性分为 75、0。单独运行，不计入完整独立包或 iOS 测试数量。 |
| iOS 待运行 | `RecommendationComparisonTests.sparseWardrobeUsesOnlyPriorHistory` 在真实 Store 测试宿主复核以上历史和跳过首选后的备选。重复鞋 ID 的独立包回归不在 24 个 iOS 方法内，实际页面另验。 |

## 三项联测试穿（普通 Debug 待验）

用虚构测试资料，每次更改后重开对照。分值只供核对独立测试，页面不要求显示分数。

1. **裙长**　同一衬衫和平底鞋，比较直筒裤、明确拖地半身裙、裙长未知的半身裙。切换开车与骑行。仅拖地裙的骑行实用性从 88 降至 66，未知长度可提醒检查，不断言拖地。见 `cyclingUsesRecordedSkirtHemWithoutGuessingFromFabricOrFit`。
2. **偏大反馈**　同版型先只记录鞋偏大，再记录上衣偏大。鞋仍可用，不应获得宽松廓形加分。只有上衣可成为宽松处理对象，单有宽松设计不能推断本人穿大。见 `largeShoesCannotEarnOversizeStylingCredit`。
3. **只有一套**　保留偏大上衣、半身裙、偏大平底鞋，使用同日体感 12°C、骑行、关闭引导。核对新栏仍有搭配，低温与骑行提醒同时可读，裙长未知时也不丢提醒。见 `coldCyclingFallbackKeepsHemCheckAlongsideWarmthWarnings`。

## 验收边界

- 离线复核可在干净仓库执行 `python3 -B validation/scripts/offline_gate.py --expect-sha "$(git rev-parse HEAD)" --swift --weather`。复核指定版本时请把动态值换成已核实的完整提交号。
- 获授权后才在 Mac 按[试用单](STYLING_ACCEPTANCE.md)运行手动模拟器脚本。以 `ios-sofu/scripts/validate_preview.py` 的 `SUITES` 为准，当前 5 组共 24 个必过方法（含新增的稀疏历史回归）均待运行。重点包括 `commute`、`previewLeavesStoreAndSaveQueueUntouched`、`mismatchedPlanCannotRejectAnotherDatesOutfit`。脚本自检只验证结果识别。
- 再用不带离线宿主标记的普通 Debug 复核上面三项、20:00 与午夜的计划切换、手动换裤后返回首页、快速退出重开与本地图片。核对穿着、偏好、日历和原计划未因打开对照改变。真机显示和试穿体验需另行获准装机后确认。
