# 将 Sofu Phase 4 补丁上传到 GitHub（Windows 推荐 GitHub Desktop）

> 推荐上传到 Rork 实际连接的仓库。根据此前提供的信息，通常是 `SonengYang/rork---sofu`；上传前请在 GitHub Desktop 顶部确认当前仓库确实是 Rork 连接的那个仓库，不要误传到另一个 `Sofu` 仓库。

## 1. 先建立安全分支

1. 打开 GitHub Desktop。
2. 左上角 `Current repository` 选择 Rork 连接的 `rork---sofu` 仓库。
3. 点击 `Fetch origin`，确认本地已同步远端。
4. 点击 `Current branch` → `New branch`。
5. 分支名填写：`refactor/styling-core-phase4`。
6. 从 `main`（或 Rork 当前使用的默认分支）创建分支，不要直接在 main 上改。

## 2. 将补丁复制到本地仓库

1. 下载 `sofu-phase4-integration-patch.zip` 并解压。
2. 在 GitHub Desktop 点击 `Repository` → `Show in Explorer`。
3. 将补丁解压出来的内容复制到仓库根目录，保留文件夹结构。
4. 如果 Windows 提示同名文件，选择替换。补丁只包含本阶段明确列出的核心文件和测试文件，不会覆盖整个项目。

补丁中的主要路径：

- `ios-sofu/Sofu/Engine/StylingCore/`：新版核心文件（完整目录）。
- `ios-sofu/SofuTests/StylingCoreTests.swift`：新增回归测试。
- `validation/`：独立 Swift Package 验证工程，供开发者复跑；它不属于 iOS App target。
- `PHASE4_CHANGELOG.md`、`GITHUB_UPLOAD_STEPS.md`：说明文档。

## 3. 检查并提交

1. 回到 GitHub Desktop 的 `Changes`。
2. 检查文件列表，确认没有意外删除、Assets 大批变化或用户数据文件变化。
3. Summary 填写：`Add StylingCore Phase 4 integration safeguards`。
4. 点击 `Commit to refactor/styling-core-phase4`。
5. 点击 `Push origin`。

## 4. 让 Rork 使用这批代码

1. 打开 Rork 的 Sofu 项目，确认它连接的是同一个 GitHub 仓库。
2. 如果 Rork 支持选择分支，切换到 `refactor/styling-core-phase4` 并同步。
3. 先让 Rork 做工程同步和编译检查，不要让它重新生成或重写这些文件。
4. 如果 Rork 只跟踪默认分支，则先在 GitHub 创建 Pull Request，将该分支合并到默认分支；合并前先检查 diff，再让 Rork 同步默认分支。
5. 在 Rork/Xcode 中运行 `SofuTests`，尤其是 `StylingCoreTests`。

## 5. 给 Rork 的最小指令

“请同步当前 GitHub 分支中的代码。不要重写、重命名或删除 `StylingCore` 文件，也不要修改 `SofuStore.curateIfNeeded()` 的用户可见推荐入口。请只检查 iOS target 是否包含 `StylingCore` 目录和 `StylingCoreTests.swift`，然后执行构建及测试。若有编译错误，请报告具体文件、行号和错误，不要自行大范围重构。”

## Rollback

如构建失败，不要合并 Pull Request。回到 GitHub Desktop 切换原分支即可；本次工作都在独立分支中，原有默认分支不受影响。
