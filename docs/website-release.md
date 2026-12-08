# 官网下载发布

DewShot 当前只通过官网分发。GitHub Releases 托管签名和公证后的 DMG，官网提供下载入口和版本更新清单。分发使用 [Developer ID 签名](signing-and-device-migration.md#developer-id-and-notarization-recovery)。TestFlight 和 App Store 流程暂停，旧候选仍可按[商店发包规范](release.md)追溯。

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
4. 核对版本 tag 是否已经存在以及指向哪个 SHA。以通过验收的 SHA 建 tag，在 GitHub 创建 Draft Release，上传 DMG、ZIP 和 `SHA256SUMS`。发布 GitHub Release 后，用实际下载的文件核对 SHA-256，再更新版本清单和部署官网。

## 版本清单与检查更新

中英文首页和 App 共用 `website/public/updates/latest.json`。首个下载包可用前保留 `"release": null`，官网隐藏下载按钮。发布时将清单字段替换成实际通过验收的版本、数字构建号和 HTTPS 下载链接，例如：

```json
{
  "release": {
    "version": "1.0.0",
    "build": 4,
    "downloadURL": "https://github.com/deweyou/dewshot/releases/download/v1.0.0/dewShot-1.0.0-build.4.dmg"
  }
}
```

通过 `website/wrangler.jsonc` 部署后，从两个语言的首页验证按钮与版本，再在官网包里点「设置 → 通用 → 软件更新 → 检查更新」。验收同版本、较新版本和网络失败三种情况。App 按三段产品版本比较，同版本再比较 build。发现新版时打开对应语言的官网，由用户下载安装。回滚下载时将清单恢复到仍可下载的上一版，较新安装不会提示降级。

更新检查只在用户点击按钮时请求静态清单。请求不上传本机版本、构建号或安装标识。本功能目前没有需要独立计算的产品指标，因此不开新埋点。
