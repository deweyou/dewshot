# 官网下载发布

DewShot 当前只通过官网分发。GitHub Releases 托管签名和公证后的 DMG，官网提供下载入口和版本更新清单。分发使用 [Developer ID 签名](signing-and-device-migration.md#developer-id-and-notarization-recovery)。TestFlight 和 App Store 流程暂停，旧候选仍可按[商店发包规范](release.md)追溯。

## 确认候选与 Draft PR

1. 用 `gh release list` 和官网版本清单定位上一正式官网版本。核对 tag、提交、完整 diff 和关联 PR。首发说明采用的比较起点。确认候选 SHA、三段版本号、中英文用户说明和 `CHANGELOG.md`。
2. 在已确认的发布分支提交并推送首批内容，使用 `gh pr list` 查重，再用 `gh pr create --draft` 建立指向 `main` 的 Draft PR。正文记录候选 SHA、版本、build、CI、产物和验收结果。发布期间继续更新这条 PR。
3. 用 `gh pr checks` 核对候选 SHA 对应的 CI。数字 build 在官网候选间递增，Sparkle 按 `CFBundleVersion` 比较版本。重试前先核对已有 SHA 和产物。复用同一候选时沿用原 build，修改出包内容后分配下一号。沿用 production bundle ID `dev.deweyou.dewshot`，并核对包的遥测配置与官网隐私说明。

## 确认更新日志

写好仓库 `CHANGELOG.md` 和官网中英文更新日志后，在对话中展示本次新增或修改的实际文案，请用户确认。收到明确确认后，记录确认的文案版本，再启动正式打包或上传已有候选。等待期间可以更新 Draft PR、检查 CI 和准备独立步骤。恢复发布时可以沿用对同一版文案的确认。若改动影响已确认的内容或发布范围，先展示差异并重新确认。补录实际发布日期和已核验的下载链接可继续按发布步骤完成。

## 云端发包

当前仓库的 GitHub Actions 已覆盖 CI 构建。正式发布 workflow 和发布凭据配置就绪后，默认使用 GitHub 托管的 Apple 芯片 macOS runner。配置期间按[本机发包](#本机发包)交付已授权的版本。

- 在受保护的 GitHub `release` Environment 配置 Developer ID Application 的加密 `.p12` 和密码、Apple 公证 API 凭据、现有 Sparkle EdDSA 私钥。把 Environment 的使用范围限制到受信任的发布 ref，按需启用审批。普通 PR 和 fork CI 跑常规构建，发布 job 才读取这些凭据。首次配置或更换凭据前取得授权。[GitHub 签名指南](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications) · [发布环境](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)
- 从受信任的 workflow 手动触发，指定已通过 CI 的候选 SHA。在临时钥匙串导入签名身份、建立公证 profile，沿用同一 Sparkle 签名账户和公钥。执行 `scripts/package-release.sh`，验证代码签名、公证票据、Gatekeeper 和 Sparkle 签名。发布 job 结束后清理临时凭据。
- 保留 workflow run、候选 SHA、DMG、更新 ZIP、`SHA256SUMS`、签名后的 `appcast.xml` 和公证回执。用 `gh run view` 核对结果。成功后用该候选产物创建或更新 GitHub Draft Release，等待验收及发布授权。

## 本机发包

运行 `security find-identity -v -p codesigning`，核对发布 Mac 有带私钥的 `Developer ID Application`。如果没有可导入的 `.p12`，由 Apple Developer 团队的 Account Holder 签发证书，并在生成证书请求的 Mac 上安装。DMG 只需 Developer ID Application。使用 `xcrun notarytool store-credentials` 在本机保存公证凭据。[Apple Developer ID 指南](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/)

通过 `swift package resolve` 获取锁定版本的 Sparkle 工具。首发前在授权的发布 Mac 执行 `.build/artifacts/sparkle/Sparkle/bin/generate_keys --account dewshot-website`，把更新私钥保存在本机钥匙串，并将输出的公钥用于打包。后续沿用同一公私钥和 bundle ID。按团队的凭据备份方式保护私钥。[Sparkle 签名说明](https://sparkle-project.org/documentation/#eddsa-ed25519-signatures)

在 Apple 芯片的发布 Mac 上从确认的 SHA 运行以下命令。脚本核对钥匙串里的公钥与包内公钥一致。全部检查成功后，产物写入 `.build/website-release/`。

```bash
FRAME_RELEASE_CODESIGN_IDENTITY='Developer ID Application: …' \
FRAME_NOTARY_PROFILE='dewshot-notary' \
FRAME_SPARKLE_PUBLIC_KEY="$SPARKLE_PUBLIC_KEY" \
scripts/package-release.sh
```

## 打包、验收和上架

1. 先核对 tag `vX.Y.Z` 和已有 Draft Release。用 `gh release create "v$VERSION" --draft --target "$CANDIDATE_SHA"` 为候选创建草稿，用 `gh release upload` 上传 DMG、ZIP 和 `SHA256SUMS`。保留同一候选和校验和。发现 tag 已指向其他提交时，先查明来源和发布状态。
2. 在干净的 Mac 或测试账户验证打开 DMG、安装、首次启动和授权，走通截图、录屏、保存和历史。用上一官网版本或同身份的较低 build 测 Sparkle 的发现、下载、替换和重启。使用本机测试源时，保留正式 ZIP 原样，并记录测试源和基线。全新安装与跨签名迁移分别记录权限结果。
3. 候选验收通过并获准公开后，创建或核对指向出包 SHA 的 tag，再公开 GitHub Release。下载公开的 DMG 和 ZIP 并校验 SHA-256。将签名的 `appcast.xml` 原样部署到官网，同时更新 `latest.json` 和[中文](../website/public/changelog/index.html)、[英文](../website/public/en/changelog/index.html)更新日志。两种语言都用实际发布日期，按新到旧排列。核对官网的下载入口、更新日志和 App 的实际更新源。
4. 确认官网上线后，核对 Draft PR 中候选 SHA 之后的提交，排除随版尚未发布的产品代码。把本次条目移到带实际日期的 changelog 版本段，保留其他 Unreleased 条目。转正 Draft PR，检查当前 PR SHA 的 CI，按仓库规则合回 `main`。

## 持续推进与交接

每次恢复先核对版本、build、SHA、CI、发布 workflow、Draft Release、官网清单和 Draft PR。用 `gh` 查询和推进支持的操作。返工或重试前先确认远端状态，以及能否复用现有候选和产物。

在 CI、构建、公证或部署等待期间推进独立步骤，并在本次目标要求跟进时持续核查。只有需要用户登录、审批、配置凭据或真机操作时交接，说明**版本和 build、已验证结果、卡点、具体操作、恢复后的下一步**。收到用户完成通知后先读回状态，再继续已授权的流程。

## 版本清单与检查更新

中英文首页共用 `website/public/updates/latest.json`。首个下载包可用前保留 `"release": null`，官网隐藏下载按钮。发布时将清单字段替换成实际通过验收的版本、数字构建号和 HTTPS 下载链接，例如：

```json
{
  "release": {
    "version": "1.0.0",
    "build": 4,
    "downloadURL": "https://github.com/deweyou/dewshot/releases/download/v1.0.0/dewShot-1.0.0-build.4.dmg"
  }
}
```

App 从同一官网的 `/updates/appcast.xml` 检查更新。Sparkle 验证更新源、ZIP 签名和 App 签名，再按用户确认安装并重启。更新下载期间仍可使用 App，安装和重启等当前捕获流程结束再继续。后台检查和无人值守安装均关闭。部署后核对两种语言的下载入口，再用前一版安装新版，检查版本、应用签名和原有设置。若需撤下更新，部署上一版留存的已签名 appcast 及其对应的官网版本清单，已升级的用户保持当前版本。

更新检查只在用户点击按钮时请求 appcast，不发送系统概况和安装标识。当前没有需要独立计算的产品指标，因此不开新埋点。

官网更新日志从 DewShot 1.0.0 开始记录。首发准备期间标记「待发布」，公开 GitHub Release 后再填实际发布日期与链接。维护时核对中英文版本、日期和 GitHub 链接一致。此页面没有独立的产品测量需求。
