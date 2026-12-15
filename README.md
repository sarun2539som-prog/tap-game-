# tap-game-

钓鱼游戏的 GitHub 审核仓库。日常改动在这里用 Pull Request 合并，整段内容完成后再提交到 TapTap Maker 上架。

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
