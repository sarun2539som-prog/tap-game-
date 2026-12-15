# tap-game-

钓鱼游戏的 GitHub 审核仓库。日常改动在这里用 Pull Request 合并，整段内容完成后再提交到 TapTap Maker 上架。

## 玩法

- 抛竿 → 浮标落水 → 等待鱼儿上钩 → 限时收线 → 拉扯。
- 拉扯阶段，鱼标 `O` 在张力条内来回移动，绿色区域是安全区。鱼标在绿区内时点击收线扣鱼耐力，错位则涨鱼线张力。
- 鱼会挣扎，绿区按鱼的节奏跳动。耐力耗尽即捕获，鱼线张力满 5 次即断线。
- 三种稀有度：普通、稀有、传说，越稀有鱼标越快、绿区越小、挣扎越频繁。

## 目录结构

- `scripts/main.lua` — 游戏入口，基于 `urhox-libs/UI` 的界面与每帧刷新。
- `scripts/FishingSession.lua` — 纯 Lua 玩法规则，无引擎依赖，可独立单元测试。
- `scripts/FishData.lua` — 鱼类图鉴与难度参数。
- `.project/` — TapTap Maker 项目配置。

## 分支

- `main` 只保留已经合并的完整内容，不能直接推送。
- 每次修改从最新的 `main` 开一个短期分支，例如 `add-fishing-rod`。
- 不相关的修改分开开分支。合并后删除该分支。

## 修改流程

1. 从 `main` 创建分支并提交改动。
2. 打开 Pull Request，目标分支选择 `main`。
3. 等待检查和审阅。
4. 合并进 `main`，然后删除分支。

## 自动审查

每个 Pull Request 都会由 GitHub Actions 以 `github-actions[bot]` 的身份运行 `PR Review`。它检查疑似密钥、凭证文件和过大的文件，并在 Pull Request 里留下审查意见。发现疑似密钥时，这项检查失败。

## 导入 TapTap Maker

本仓库是 Maker 游戏的源码与配置。合并到 `main` 后，把内容放入 Maker 项目目录时：

- `.project/project.json` 里的 `project_id` 和 `author.id` 是占位值，由 Maker 平台生成后替换。
- 资源 `.meta` 文件（引擎 UUID）不在本仓库，导入 Maker 后由 `generate_resource_meta` 生成。
- `urhox-libs`、`engine-docs`、`templates` 等开发包文件由 Maker 初始化时拉取，不在这里提交。
