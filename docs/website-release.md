# 官网下载发布

DewShot 只通过官网分发。从发布 Mac 运行 `release` skill，在本机打包、签名、公证和验收。GitHub Actions 跑常规 CI，GitHub Releases 托管通过验收的 DMG 和更新 ZIP，官网提供下载入口与版本更新清单。分发使用 [Developer ID 签名](signing-and-device-migration.md#developer-id-and-notarization-recovery)。TestFlight 和 App Store 流程暂停，旧候选仍可按[商店发包规范](release.md)追溯。

## 确认候选与 Draft PR

1. 用 `gh release list` 和官网版本清单定位上一正式官网版本。核对 tag、提交、完整 diff 和关联 PR。首发说明采用的比较起点。在发布分支更新 `Sources/FrameCore/FrameVersion.swift` 的版本和 build，并起草仓库 `CHANGELOG.md` 与官网中英文更新日志。
2. 按完整产品版本号命名新发布分支 `release/X.Y.Z`，例如 `release/1.0.0`。提交并推送首批内容后，使用 `gh pr list` 查重，再用 `gh pr create --draft` 建立指向 `main` 的 Draft PR。正文记录候选 SHA、版本、build、CI、产物和验收结果。发布期间继续更新这条 PR。
3. 用 `gh pr checks` 核对候选 SHA 对应的 CI。数字 build 在官网候选间递增，Sparkle 按 `CFBundleVersion` 比较版本。重试前先核对已有 SHA 和产物。复用同一候选时沿用原 build，修改出包内容后分配下一号。沿用 production bundle ID `dev.deweyou.dewshot`，并核对包的遥测配置与官网隐私说明。
   官网打包需要 `.local/telemetry/` 或 `FRAME_TELEMETRY_ROOT` 中的 `GoogleService-production.plist` 和 `sentry-production.txt`。缺失或项目不匹配会阻止打包。验收时检查签名包的 `FrameWebsiteDistribution` 为真，资源仅含生产环境的遥测配置。详见[开发指南](development.md#usage-analytics-and-diagnostics)。

## 确认更新日志

写好仓库 `CHANGELOG.md` 和官网中英文更新日志后，在对话中展示本次新增或修改的实际文案，请用户确认。收到明确确认后，记录确认的文案版本，再启动正式打包或上传已有候选。等待期间可以更新 Draft PR、检查 CI 和准备独立步骤。恢复发布时可以沿用对同一版文案的确认。若改动影响已确认的内容或发布范围，先展示差异并重新确认。补录实际发布日期和已核验的下载链接可继续按发布步骤完成。

## 本机发包

更换发布 Mac 时，先[备份和恢复官网签名身份](signing-and-device-migration.md#transfer-website-signing-credentials)。运行 `security find-identity -v -p codesigning`，核对发布 Mac 有带私钥的 `Developer ID Application`。如果没有可导入的 `.p12`，由 Apple Developer 团队的 Account Holder 签发证书，并在生成证书请求的 Mac 上安装。DMG 只需 Developer ID Application。使用 `xcrun notarytool store-credentials` 在本机保存公证凭据。[Apple Developer ID 指南](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/)

通过 `swift package resolve` 获取锁定版本的 Sparkle 工具。首发前在授权的发布 Mac 执行 `.build/artifacts/sparkle/Sparkle/bin/generate_keys --account dewshot-website`，把更新私钥保存在本机钥匙串，并将输出的公钥用于打包。后续沿用同一公私钥和 bundle ID。按团队的凭据备份方式保护私钥。[Sparkle 签名说明](https://sparkle-project.org/documentation/#eddsa-ed25519-signatures)

文案确认且候选 SHA 的 CI 通过后，在 Apple 芯片的发布 Mac 上从该 SHA 运行以下命令。脚本核对钥匙串里的公钥与包内公钥一致，并验证代码签名、公证票据、Gatekeeper 和 Sparkle 签名。全部检查成功后，DMG、更新 ZIP、`SHA256SUMS`、已签名的 `appcast.xml` 和公证回执写入 `.build/website-release/`。把出包 SHA 和产物校验和记在 Draft PR。

```bash
FRAME_RELEASE_CODESIGN_IDENTITY='Developer ID Application: …' \
FRAME_NOTARY_PROFILE='dewshot-notary' \
FRAME_SPARKLE_PUBLIC_KEY="$SPARKLE_PUBLIC_KEY" \
scripts/package-release.sh
```

## 打包、验收和上架

1. 在干净的 Mac 或测试账户验证打开 DMG、安装、首次启动和授权，走通截图、录屏、保存和历史。用上一官网版本或同身份的较低 build 测 Sparkle 的发现、下载、替换和重启。使用本机测试源时，保留正式 ZIP 原样，并记录测试源和基线。全新安装与跨签名迁移分别记录权限结果。
2. 验收通过后，核对 tag `vX.Y.Z` 和已有 Draft Release。用 `gh release create "v$VERSION" --draft --target "$CANDIDATE_SHA"` 为候选创建草稿，用 `gh release upload` 上传验收过的 DMG、ZIP 和 `SHA256SUMS`。发现 tag 已指向其他提交时，先查明来源和发布状态。
3. 候选验收通过并获准公开后，创建或核对指向出包 SHA 的 tag，再公开 GitHub Release。下载公开的 DMG 和 ZIP 并校验 SHA-256。
4. 把签名的 `appcast.xml` 原样放入 `website/public/updates/`，用已核验的公开下载地址更新 `latest.json`，填写[双语更新日志](../website/app/content/changelog.json)的发布日期和 GitHub Release 链接。把仓库本次条目移到带实际日期的 changelog 版本段，保留其他 Unreleased 条目。将这些文件提交到同一条 Draft PR。
5. 核对出包 SHA 之后的提交，确认发布 PR 的产品代码与验收的候选一致。生成并检查官网静态产物，检查最终 PR SHA 的 CI 后转正并合入 `main`。按[官网部署流程](development.md#product-website)跟进 Cloudflare 生产构建，核对部署对应的 `main` 提交、两种语言的下载入口和正式 `/updates/appcast.xml`。如部署失败，检查构建日志和当前线上版本，再修复并重新触发部署。

## 同步到 GitHub Packages

官网验收后，用当前版本号（例如 `1.0.1`）触发同步。若恢复已有发布，先通过 `gh run list --workflow mirror-release-packages.yml -R deweyou/dewshot` 查找当版的运行记录。

```bash
gh workflow run mirror-release-packages.yml -R deweyou/dewshot --ref main -f version="$VERSION"
```

用 `gh run list` 找到名称为 `Mirror DewShot <版本号> to GitHub Packages` 的本次运行，再用 `gh run watch <run-id> -R deweyou/dewshot --exit-status` 跟进。工作流用仓库的 `GITHUB_TOKEN` 将公开 GitHub Release 的 DMG、ZIP 和 `SHA256SUMS` 同步到 `ghcr.io/deweyou/dewshot:<版本号>`，并匿名拉取校验。每版新增自己的标签，保留旧版本。重跑时校验已有标签，发现同版本内容不一致时停止并报告。

记录成功的运行链接和[仓库关联的 Packages 页面](https://github.com/deweyou/dewshot/pkgs/container/dewshot)。如同步失败，排查日志后单独重试，并在交接中说明镜像状态。官网与 Sparkle 继续使用 GitHub Releases，网站发布可独立验收。

## 清理发布分支

发布 PR 合入后，刷新远端引用，核对发布分支的最新提交已包含在远端 `main` 中，以及远端版本 tag `vX.Y.Z` 指向实际出包提交。两项都满足后即可删除本地和远端的 `release/X.Y.Z`，保留版本 tag 和 GitHub Release。

## 持续推进与交接

每次恢复先核对版本、build、SHA、CI、本机产物和验收结果、Draft Release、官网清单与 Draft PR。用 `gh` 查询和推进支持的操作。返工或重试前先确认远端状态，以及能否复用现有候选和产物。

在 CI、构建、公证或部署等待期间推进独立步骤，并在本次目标要求跟进时持续核查。只有需要用户登录、审批、配置凭据或真机操作时交接，说明**版本和 build、已验证结果、卡点、具体操作、恢复后的下一步**。收到用户完成通知后先读回状态，再继续已授权的流程。

## 版本清单与检查更新

中英文网站共用 `website/public/updates/latest.json`。首页主按钮展开最新版下载菜单，更新日志按条目的 `vX.Y.Z` 匹配下载链接。首个下载包可用前保留 `"release": null`。发布时填入已验收的版本、数字构建号和 DMG、ZIP 的 HTTPS 链接，并核对两种语言的所有下载入口。例如：

```json
{
  "release": {
    "version": "X.Y.Z",
    "build": 8,
    "downloadURL": "https://github.com/deweyou/dewshot/releases/download/vX.Y.Z/DewShot-X.Y.Z-build.8.dmg",
    "zipURL": "https://github.com/deweyou/dewshot/releases/download/vX.Y.Z/DewShot-X.Y.Z-build.8.zip"
  }
}
```

发布后续版本时，把仍提供下载的上一版 `release` 对象移入同级的 `previousReleases` 数组，再更新 `release`。核对清单中的每个链接都指向对应版本的 GitHub Release 资产。更新日志的每个版本由相应的清单条目提供下载链接。

App 从同一官网的 `/updates/appcast.xml` 检查更新。Sparkle 验证更新源、ZIP 签名和 App 签名，再按用户确认安装并重启。更新下载期间仍可使用 App，安装和重启等当前捕获流程结束再继续。后台检查和无人值守安装均关闭。部署后核对两种语言的下载入口，再用前一版安装新版，检查版本、应用签名和原有设置。若需撤下更新，通过 PR 恢复上一版留存的已签名 appcast 及其对应的官网版本清单，让 Cloudflare 随合入部署，已升级的用户保持当前版本。

更新检查只在用户点击按钮时请求 appcast，不发送系统概况和安装标识。当前没有需要独立计算的产品指标，因此不开新埋点。

官网更新日志从 DewShot 1.0.0 开始记录，按新到旧排列。用 `version` 记录版本号，其下的 `notes` 包含 `zh-Hans` 和 `en` 两份正文。公开 GitHub Release 后填写实际发布日期 `publishedAt`（`YYYY-MM-DD`）和 `githubURL`。此页面没有独立的产品测量需求。

本机打包按版本读取同一份双语更新日志，将正文嵌入对应 build 的 `appcast.xml` 并重新签名。官网包声明英语和简体中文，Sparkle 按 macOS 语言偏好选用说明。验收时检查弹窗显示的版本和语言。检查更新沿用同一个 appcast 请求，说明展示无需新增埋点。
