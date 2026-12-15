# tap-game-

钓鱼游戏的 GitHub 审核仓库。日常改动在这里用 Pull Request 合并，整段内容完成后再提交到 TapTap Maker 上架。

## 玩法

- 抛竿 → 浮标落水 → 等待鱼儿上钩 → 限时收线 → 拉扯。
- 拉扯阶段，鱼标 `O` 在张力条内来回移动，绿色区域是安全区。鱼标在绿区内时点击收线扣鱼耐力，错位则涨鱼线张力。
- 鱼会挣扎，绿区按鱼的节奏跳动。耐力耗尽即捕获，鱼线张力满即断线。
- 6 个钓点（湖泊/河流/海岸/深海/沼泽/冰湖），60 种鱼，7 档稀有度（普通/少见/稀有/史诗/传说/神话/秘藏）。
- 钓竿/鱼线/鱼钩/浮标/鱼饵 五类装备，各自影响绿区、鱼线韧性、运气、咬钩窗口与等待时间。
- 钓竿可强化（最多 +10 级），每级提升绿区与运气，每 2 级加鱼线韧性。
- 鱼会变异：发光/巨型/金色/神话四种变异，价值和重量成倍提升，运气越高越容易触发。
- 鱼有随机重量，价值随重量浮动；图鉴记录每种鱼的最大重量与最高变异。
- 天气（晴/阴/雨）影响稀有鱼概率与咬钩速度；每晚限时鱼在深海出现。
- 金币经济：钓上来的鱼进背包，回岸边卖鱼换金币；也可把稀有鱼放进水族箱展示。
- 图鉴集齐奖励：集齐某个钓点的全部鱼获金币奖励；本地最佳记录（最大鱼/图鉴/金币/成就），成就系统，本地存档，咬钩/捕获震动。

## 目录结构

- `scripts/main.lua` — 游戏入口，基于 `urhox-libs/UI` 的界面与每帧刷新。
- `scripts/FishingSession.lua` — 纯 Lua 单局规则，无引擎依赖，可独立单元测试。
- `scripts/PlayerState.lua` — 金币、装备、图鉴、成就、背包、设置。
- `scripts/GameData.lua` — 钓点、鱼类、装备、天气、成就、限时鱼的静态数据。
- `scripts/SaveLoad.lua` — 本地存档（`File` + `cjson`）。
- `scripts/Weather.lua` — 基于服务器时间的天气。
- `scripts/Leaderboard.lua` — `clientCloud` 云排行榜。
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
