# 官网下载发布

DewShot 的官网提供下载入口，GitHub Releases 托管签名和公证后的 DMG。官网分发使用 [Developer ID 签名](signing-and-device-migration.md#developer-id-and-notarization-recovery)。已送审的 App Store 候选及其记录仍按[商店发包规范](release.md)追溯。

## 准备签名和公证

运行 `security find-identity -v -p codesigning`，核对发布 Mac 有带私钥的 `Developer ID Application`。如果没有可导入的 `.p12`，由 Apple Developer 团队的 Account Holder 签发证书，并在生成证书请求的 Mac 上安装。DMG 只需 Developer ID Application。使用 `xcrun notarytool store-credentials` 在本机保存公证凭据。[Apple Developer ID 指南](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/)

## 打包、验收和上架

1. 选定候选 SHA，确认 `FrameVersion.swift`、中英文版本说明和 CI。构建沿用 production bundle ID `dev.deweyou.dewshot`。复用同一产品版本的商店源代码时，官网包仍需独立构建和验收。核对本次包的遥测配置和官网隐私说明。
2. 在 Apple 芯片的发布 Mac 上运行以下命令。脚本输出 DMG、ZIP、SHA-256 和公证回执。检查失败时会提示所处阶段，公开分发用的产物目录只在全部检查成功后生成。

   ```bash
   FRAME_RELEASE_CODESIGN_IDENTITY='Developer ID Application: …' \
   FRAME_NOTARY_PROFILE='dewshot-notary' \
   scripts/package-release.sh
   ```

3. 在干净的 Mac 或测试账户验证下载、打开 DMG、拖入应用程序和首次启动。走通首次授权、截图、录屏、保存和历史。使用脚本输出目录中的 `SHA256SUMS` 核验准备上传的文件。全新安装和从其他签名版本更新时分别实测授权行为。
4. 核对版本 tag 是否已经存在以及指向哪个 SHA。以通过验收的 SHA 建 tag，在 GitHub 创建 Draft Release，上传 DMG、ZIP 和 `SHA256SUMS` 并核对文件。发布 GitHub Release 后，验证中文、英文首页的固定版本 URL 都可下载，再合入和部署官网入口。官网部署沿用 `website/wrangler.jsonc`。后续发布在两种语言里同时更新版本号和 DMG 链接。

首发候选使用 `v1.0.0/dewShot-1.0.0-build.4.dmg`。GitHub Releases 目前仍有历史 Frame 版本，官网应指向这次通过验收的文件。
