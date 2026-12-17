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

### 第一阶段 · 有效画像读取

从仓库根目录执行 `python3 -B validation/scripts/check-effective-profile.py`。临时 Swift 包直接提取 App 的 Profile、PortraitInfo、风格标签类型和 Profile 扩展，复用 SofuTests/EffectiveProfileTests.swift 的合成样例。Swift 6.1 下移除类型级 nonisolated 并替换测试模块名。该检查不验证 iOS 隔离、SwiftUI 或文件与云端生命周期。

旧版缺少 measured 时沿用 1.0 实填约定，只认存档中实际存在的三围值。已保存完整数字但来源不可区分的旧数据无法事后还原。照片观察只代表现有记录，不证明来源仍有效。

下一阶段待做（本阶段未实施）：来源世代与服务端删除凭证独立。立即停用旧来源、缓存和结果，新来源可用后即可生成，不等待物理清理。旧请求与旧设备不能恢复已停用资料。分别核实本地 Documents、当前 Sofu 账号 Vault 的清理状态与第三方服务商尚未验证的留存，不能以其中一项证明其余两项。

### 第二阶段 2a · 本机文字画像请求

运行 `python3 -B validation/scripts/check-portrait-text.py`。从 SofuStore.swift 提取文字请求、本人照片更换/增删、授权和日记确认方法，用内存字符串、空文件操作和手动恢复的异步请求验证。测试不访问相册、不联网，不编译完整 Store 或 SwiftUI。原照片前四个引用及单次请求 ID 用来核对写入资格。接受发型也会改变 portraitVersion，因此该版本不能单独判断文字分析是否过期。

本阶段只保证这些本机入口的文字结果隔离。旧请求可能仍在服务端执行，未新增重试。删除单张不会自动付费重算。延后清理旧文件不代表删除成功。跨设备恢复、云端删除、已启动的风格学习和生成图任务、历史图缓存、同一来源下多次日记检查的先后顺序仍需另行验证或处理。

### 第二阶段 2b · 本机头肩图和全身图

同一命令 `python3 -B validation/scripts/check-portrait-text.py` 还提取 SofuStore+V4.swift 的本人图方法。以 MainActor 假 Store、非隔离异步生成入口、可控返回顺序和内存写入记录核对换照、撤回、显式删除、部分失败与重复点击。测试使用字符串替代图片，不验证 UIKit、真实磁盘、图片质量或服务商行为。

本人图只依赖原有前四个来源引用。来源改变时解除旧图的当前引用，不批量删除历史文件。未改变来源的旧缓存继续兼容，无法追溯历史存档里原本缺失的来源证明。每张图独立保存，共享日期只在同一请求两张均保存成功时更新，表示最近一次整对更新。没有单图生成日期。已发出的旧请求仍可能执行；本阶段只拦截本机过期写入，不保证历史文件清理、云端同步或第三方删除。

### 第二阶段 2c · 普通试穿与方向试穿

运行 `python3 -B validation/scripts/check-portrait-text.py`。从 Store 提取两个试穿方法、任务归属检查、方向键与跨日复用查询。TryOnFixture.swift 用虚构引用、固定单品、假生成和校色服务及内存写入记录，分别控制两个异步返回点。覆盖校色期间撤回或换源、撤回重授权后的迟到失败、换源后故意复用同一键的新任务及其缓存命中。

本机写入前检查任务 ID、授权、实际取用范围内的前三个照片引用、形象版本与已有结果。旧服务请求可能继续执行。未改历史缓存键、衣物内容识别、提示词、云端保留或删除流程。完整 App 编译、界面、真实图片与磁盘仍待单独验证。
