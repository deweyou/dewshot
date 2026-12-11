---
name: release
description: 在本机筹备或继续 DewShot 官网版发布，确认更新日志、打包签名公证、验收 DMG 和 Sparkle 更新、发布 GitHub Release 并回合 main。
---

在发布 Mac 上按[官网发布规范](../../../docs/website-release.md)执行。用户明确要恢复 TestFlight 或 Mac App Store 时，使用[商店发包规范](../../../docs/release.md)。

1. 继续已有版本时，先用 Git、`gh` 和官网清单核对版本、build、候选 SHA、Draft PR、CI 和已有产物，从最近已验证的阶段接着做。新版本先审阅上个正式官网 tag 到候选 SHA 的 diff、提交和关联 PR。沿用用户已确认的范围和版本。
2. 从审阅过的 SHA 创建 `release/X.Y.Z`，使用完整版本号，例如 `release/1.0.0`。在本机更新版本、build、仓库 `CHANGELOG.md` 和官网中英文 changelog。首批提交推送后，创建或复用指向 `main` 的 Draft PR，记录候选版本、build、SHA 和验收进度。候选返工留在同一分支，修改出包内容后递增 build。
3. 按[确认更新日志](../../../docs/website-release.md#确认更新日志)把实际新增或修改的文案发给用户。等待期间继续 Draft PR 和 CI 等独立步骤。
4. 文案确认且候选 SHA 的 CI 通过后，在[本机打包](../../../docs/website-release.md#本机发包)、签名和公证。恢复已有候选时先核对 SHA、build 和校验和，复用符合条件的本机产物。按 SOP 验收 DMG 安装和 Sparkle 更新。
5. 验收通过后，用 `gh` 上传产物到 Draft Release。获准发布后，将版本 tag 指向出包 SHA，公开 GitHub Release，下载公开产物并核验校验和。
6. 在同一条发布 PR 中提交 `latest.json`、签名的 `appcast.xml` 和更新日志。核对出包后补入的差异和最终 PR SHA 的 CI，转正并合入 `main`。等待 Cloudflare 自动部署，验收线上下载入口和 Sparkle 更新源。
7. 官网验收后，按 [GitHub Packages 同步流程](../../../docs/website-release.md#同步到-github-packages)启动并核对当版 DMG 和 ZIP 的镜像。记录同步结果，失败时单独重试或交接。
8. 按[清理发布分支](../../../docs/website-release.md#清理发布分支)核对发布分支的最新提交已合入远端 `main`，且远端 `vX.Y.Z` 指向实际出包提交。两项都满足后即可删除本地和远端发布分支，保留版本 tag 和 GitHub Release。
9. 按[持续推进与交接](../../../docs/website-release.md#持续推进与交接)执行。等待时继续独立步骤。需要用户登录、授权或真机操作时，说明卡在哪一步、具体要做什么、完成后如何继续。
