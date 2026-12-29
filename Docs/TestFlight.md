# 用 GitHub Actions 上传 TestFlight

推送到 `main`（包括合并 PR）后，`Validate ScrollSee` 先运行现有测试。测试通过后，独立的 macOS 任务归档主应用、Broadcast 和 Share，校验三个包的标识、共享组、版本和可执行文件，再用 Xcode 自动签名并上传。PR 只运行验证。工作流不会提交 App Store 审核或自动邀请测试者。

## 一次性设置

在 GitHub 的 **Settings → Environments → testflight** 中只允许 `main` 分支部署。将以下内容分别存入 **Environment secrets**。不要把真实值、截图或私钥提交到仓库。

| 名称 | 内容 |
| --- | --- |
| `APP_ID` | 与 App Store Connect 记录一致的主应用 Bundle ID |
| `GROUP_ID` | 三个目标共用的完整 App Group 标识 |
| `DEVELOPMENT_TEAM` | Apple Developer Team ID |
| `ASC_KEY_ID` | App Store Connect 团队 API 密钥的 Key ID |
| `ASC_ISSUER_ID` | 团队密钥页面上的 Issuer ID |
| `ASC_PRIVATE_KEY` | 同一把密钥的 .p8 完整原文，包含首尾行和原始换行，无需再次编码 |

在 [App Store Connect](https://appstoreconnect.apple.com/access/integrations/api) 创建团队密钥，确保有管理签名资源、云签名及上传构建的权限。开发者后台应有主应用及其 `.Broadcast`、`.Share` 标识，三者绑定同一 App Group。首次发布前检查开发者协议和 App 记录。只允许可信人员修改主分支和发布工作流。

发布版本默认使用 `1.0`。切换版本时，在同一环境的 **Environment variables** 设置 `RELEASE_VERSION`。构建号取自工作流运行序号和重试次数，上传时允许 Xcode 管理构建号。开发版项目设置不变。

## 首次验证与重试

- 三项 ASC 密钥全部缺失时，自动推送仅执行无签名归档，摘要标记 **Not uploaded**。密钥不完整或签名、上传出错时任务失败。
- 配齐后，可在 **Actions → Validate ScrollSee → Run workflow** 选择 `main`，勾选 **Upload to TestFlight** 立即发布。默认不勾选，仅跑验证。修改密钥本身不会触发上传。
- 发布成功的任务显示 **TestFlight upload accepted by Apple**。在 [App Store Connect](https://appstoreconnect.apple.com/apps) 的 TestFlight 标签查看处理结果，按实际情况完成出口合规和测试组设置。
- 签名错误时检查团队权限、三个 Bundle ID 和 App Group。密钥只在发布任务中写入临时目录，结束时清理。不要把签名文件或导出日志作为公开附件上传。
