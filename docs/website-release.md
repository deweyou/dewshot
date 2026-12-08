# 官网下载发布

DewShot 当前只通过官网分发。GitHub Releases 托管签名和公证后的 DMG，官网提供下载入口和版本更新清单。分发使用 [Developer ID 签名](signing-and-device-migration.md#developer-id-and-notarization-recovery)。TestFlight 和 App Store 流程暂停，旧候选仍可按[商店发包规范](release.md)追溯。

## 准备签名和公证

运行 `security find-identity -v -p codesigning`，核对发布 Mac 有带私钥的 `Developer ID Application`。如果没有可导入的 `.p12`，由 Apple Developer 团队的 Account Holder 签发证书，并在生成证书请求的 Mac 上安装。DMG 只需 Developer ID Application。使用 `xcrun notarytool store-credentials` 在本机保存公证凭据。[Apple Developer ID 指南](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/)

通过 `swift package resolve` 获取锁定版本的 Sparkle 工具。首发前在授权的发布 Mac 执行 `.build/artifacts/sparkle/Sparkle/bin/generate_keys --account dewshot-website`，把更新私钥保存在本机钥匙串，并将输出的公钥用于打包。后续沿用同一公私钥和 bundle ID。按团队的凭据备份方式保护私钥。[Sparkle 签名说明](https://sparkle-project.org/documentation/#eddsa-ed25519-signatures)

## 打包、验收和上架

1. 选定候选 SHA，确认 `FrameVersion.swift`、中英文版本说明和 CI。公开官网构建的数字 build 必须递增，Sparkle 用 `CFBundleVersion` 判断更新。沿用 production bundle ID `dev.deweyou.dewshot`。核对本次包的遥测配置和官网隐私说明。
2. 在 Apple 芯片的发布 Mac 上运行以下命令。脚本核对钥匙串里的公钥与包内公钥一致，输出 DMG、公证后的更新 ZIP、已签名的 `appcast.xml`、SHA-256 和公证回执。公开分发用的产物目录在全部检查成功后生成。

   ```bash
   FRAME_RELEASE_CODESIGN_IDENTITY='Developer ID Application: …' \
   FRAME_NOTARY_PROFILE='dewshot-notary' \
   FRAME_SPARKLE_PUBLIC_KEY="$SPARKLE_PUBLIC_KEY" \
   scripts/package-release.sh
   ```

3. 在干净的 Mac 或测试账户验证下载、打开 DMG、拖入应用程序和首次启动。走通首次授权、截图、录屏、保存和历史。使用脚本输出目录中的 `SHA256SUMS` 核验准备上传的文件。全新安装和从其他签名版本更新时分别实测授权行为。
4. 核对版本 tag 是否已经存在以及指向哪个 SHA。以通过验收的 SHA 建 tag，在 GitHub 创建 Draft Release，上传 DMG、ZIP 和 `SHA256SUMS`。发布 GitHub Release 后，用实际下载的文件核对 SHA-256，再把生成的 `appcast.xml` 原样放到 `website/public/updates/appcast.xml`，同时更新官网版本清单并部署。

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
