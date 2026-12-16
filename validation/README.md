# StylingCore Validation Package

This standalone Swift Package compiles the current `StylingCore` source files and runs deterministic unit/integration tests on a Swift 6 toolchain.

The `LegacyValidationStubs.swift` file provides a small compatibility surface for legacy app models. It makes the adapter contract testable outside Xcode, but it is not a replacement for compiling the real iOS app target.

Run:

```bash
swift test
swift build -c release
```

从仓库根目录另行运行 `python3 validation/scripts/check-weather.py`。脚本复用包清单，临时提取 App 的 City、天气解码方法和 WeatherForecastDecodingTests，用 Foundation 离线运行。为兼容 Swift 6.1，移除类型级 nonisolated 并用枚举容纳静态方法。普通 swift test 不包含这一组。此检查不覆盖定位、联网或 Xcode 目标。

## 单独复核穿着历史（Linux，Swift 6.1）

在仓库根目录运行 `python3 -B validation/scripts/check-wear-history.py`。临时包直接提取 App 的 `wearInputs`、`wearAdjust`、`v8`、`DateKey`、`WearLog` 声明和 `sparseWardrobeUsesOnlyPriorHistory` 用例，复用验证包源码。找不到唯一声明、编译失败或未报告该用例通过时退出非零。

固定样例核对未来及错日选择、仅选中与已穿、含已删除包的历史签名，以及跳过首选后的可用搭配。脚本使用合成 Store、AppState、V8State、DayPlan 和包内旧模型替身，未验证存档解码、真实 Store 初始化、iOS 编译或界面。此命令独立于默认快速检查。

### 离线源码核对

在仓库根目录运行 `python3 -B validation/scripts/check_source_parity.py`。工具只读，检查 App 与验证包的核心副本是否逐字节一致，以及技巧库、预览结果、出行建议和穿着历史是否直接链接到指定 App 源文件。新增共享文件需更新脚本清单。缺失、漂移、断链或未分类文件会报告路径并以非零状态退出。

`LegacyValidationStubs.swift` 仅为验证包提供旧模型和配饰决定替身。此检查无法证明替身行为与 App 相同，也不检查 Xcode 编译条件。用 `python3 -B validation/scripts/test_source_parity.py` 在临时目录验证失败场景。

### 一条命令预检候选

从仓库根目录运行 `python3 -B validation/scripts/offline_gate.py`。默认核对源码、运行源码自检、用本机 swiftc 检查四种条件分支，并验证模拟测试报告的漏跑拦截。无需构建 Swift 包或打开 Xcode。

可追加 `--swift` 执行独立包测试和 Release 构建，追加 `--weather` 执行离线天气测试，两个选项可并用。首行记录完整 HEAD，DIRTY 表示包含未提交改动。未请求的项目标为 SKIP，失败时停止后续执行并返回非零。通过只代表所选离线项目成功，iOS 仍需单独验收。

运行 `python3 -B validation/scripts/test_offline_gate.py` 检查默认范围和失败行为。

验收固定候选时，运行 `python3 -B validation/scripts/offline_gate.py --expect-sha <事先核对的40位提交SHA>`。提交不匹配、格式错误、存在暂存或未暂存改动及未跟踪文件时，脚本在首项检查前以非零状态退出。省略该参数仍允许开发时检查本地改动。
