# StylingCore Validation Package

This standalone Swift Package compiles the current `StylingCore` source files and runs deterministic unit/integration tests on a Swift 6 toolchain.

The `LegacyValidationStubs.swift` file provides a small compatibility surface for legacy app models. It makes the adapter contract testable outside Xcode, but it is not a replacement for compiling the real iOS app target.

Run:

```bash
swift test
swift build -c release
```

从仓库根目录另行运行 `python3 validation/scripts/check-weather.py`。脚本复用包清单，临时提取 App 的 City、天气解码方法和 WeatherForecastDecodingTests，用 Foundation 离线运行。为兼容 Swift 6.1，移除类型级 nonisolated 并用枚举容纳静态方法。普通 swift test 不包含这一组。此检查不覆盖定位、联网或 Xcode 目标。
