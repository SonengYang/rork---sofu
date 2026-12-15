# Sofu 新版核心造型引擎：集成说明

## 推荐工作方式

以 GitHub 代码库作为唯一源代码基准（source of truth），在独立分支集成补丁，再由 Rork 同步该分支。不要把整套代码粘贴到 Rork 对话框，也不要要求 Rork 自行重新生成这些文件；这会增加积分消耗和代码漂移风险。

当前交付由本地工程工作副本生成。助手不能直接向用户的 GitHub 仓库推送提交；需要用户或有权限的开发环境将补丁应用到 GitHub 分支。完成同步后，Rork 主要用于工程集成检查和运行验证。

## 新增文件路径

`ios-sofu/Sofu/Engine/StylingCore/`

- StylingCoreModels.swift
- StylingCoreProtocols.swift
- StylingHardConstraintChecker.swift
- LegacyItemAdapter.swift
- LegacyStylingInputAdapter.swift
- LegacyStylingShadowRunner.swift
- StylingCandidateGenerator.swift
- StylingRuleEvaluator.swift
- StylingCandidateRanker.swift
- StylingEngine.swift

测试文件：

`ios-sofu/SofuTests/StylingCoreTests.swift`

## 当前集成状态

- 新引擎可以独立运行。
- `LegacyStylingShadowRunner` 可将当前 `FiveInput`、`Profile`、`StyleTrack` 和锚点转换为新引擎输入。
- 尚未接入 `SofuStore.curateIfNeeded()`，不会改变用户可见推荐。
- 尚未完成旧引擎与新引擎的真实衣橱影子对照。

## 集成步骤

1. 在 GitHub 建立 `refactor/styling-core` 分支。
2. 将本补丁中的文件按路径加入该分支。
3. Rork 同步该分支；确认 `PBXFileSystemSynchronizedRootGroup` 自动包含新 Swift 文件，或手动确认 target membership。
4. 在 Xcode/Rork 工程构建 iOS target。
5. 运行 `StylingCoreTests`。
6. 验证旧衣橱数据解码、每日推荐 UI 和图集等旧功能未改变。
7. 只有通过后，才启用影子运行；不要立即替换旧推荐入口。

## 不要做的事

- 不要删除或覆盖 `FivePipeline`、`FreeCombinator`、`SixScore`、`StyleComposer`、`StyleCritic`。
- 不要修改 `SofuStore.curateIfNeeded()` 的用户可见推荐入口。
- 不要重命名旧 `Item`、`Profile`、`Curation` 等持久化模型。
- 不要让 Rork 自行重写整个工程或重新设计新引擎。

## Phase 4 更新

- 用户锁定单品现在必须出现在每个候选中；不可用时返回诊断，不静默替换。
- `FiveInput.excluding` 映射为当日拒绝整套硬排除；近期穿过的整套仍只做排序惩罚。
- `fitExtreme=oversize` 映射为偏大观察，普通 `fit=loose` 不会被误判。
- ShadowRunner 自动使用 `input.styleTrack` 作为回退。
- 排序器只基于评价器的统一综合分做多样性调整。
- 请求解码兼容缺少新增字段的旧 JSON。

可复现验证工程位于仓库根目录 `validation/`，在有 Swift 6 工具链的环境执行：

```bash
cd validation
swift test
swift build -c release
```

注意：验证包使用 legacy model stubs，验证核心引擎和适配器接口，不等同于 Xcode app target 构建。必须继续在 Rork/Xcode 中运行完整 iOS 构建和测试。
