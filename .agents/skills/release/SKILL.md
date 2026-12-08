---
name: release
description: 筹备或继续 DewShot 官网版发布，审阅版本范围、跟进签名公证、验收 DMG 和 Sparkle 更新、发布 GitHub Release 并回合 main。
---

默认走[官网发布规范](../../../docs/website-release.md)。用户明确要恢复 TestFlight 或 Mac App Store 时，使用[商店发包规范](../../../docs/release.md)。

1. 继续已有版本时，先用 Git、`gh` 和官网清单核对版本、build、候选 SHA、Draft PR、CI 和已有产物，从最近已验证的阶段接着做。新版本先审阅上个正式官网 tag 到候选 SHA 的 diff、提交和关联 PR。沿用用户已确认的范围和版本。
2. 从审阅过的 SHA 建发布分支。首批提交推送后，创建或复用指向 `main` 的 Draft PR，记录候选版本、build、SHA 和验收进度。候选返工留在同一分支，重新出包时递增 build。
3. 更新仓库 `CHANGELOG.md` 和官网中英文 changelog 后，按[确认更新日志](../../../docs/website-release.md#确认更新日志)把实际新增或修改的文案发给用户。等待期间继续 Draft PR 和 CI 等独立步骤。收到对这版文案的明确确认后，再启动正式打包或上传已有候选。
4. 等候选 SHA 的 CI 通过。云端发布 workflow 和凭据就绪时，优先通过 GitHub Actions 构建、签名、公证和上传 Draft Release。配置尚未就绪时，按 SOP 复用已验收的同一候选，或使用本机签名出包。用 `gh` 核对 run、产物和 Release。
5. 按 SOP 验证候选 DMG 安装和 Sparkle 更新。获准发布后，检查 tag 指向、公开 GitHub Release、核验下载，再部署官网清单。确认官网上线后，核对候选 SHA 之后的改动，转正 Draft PR 并合入 `main`。
6. 按[持续推进与交接](../../../docs/website-release.md#持续推进与交接)执行。等待时继续独立步骤。需要用户登录、授权或真机操作时，说明卡在哪一步、具体要做什么、完成后如何继续。
