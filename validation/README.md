# StylingCore Validation Package

This standalone Swift Package compiles the current `StylingCore` source files and runs deterministic unit/integration tests on a Swift 6 toolchain.

The `LegacyValidationStubs.swift` file provides a small compatibility surface for legacy app models. It makes the adapter contract testable outside Xcode, but it is not a replacement for compiling the real iOS app target.

Run:

```bash
swift test
swift build -c release
```

Expected current result: the deterministic unit/integration tests pass; release build succeeds.
