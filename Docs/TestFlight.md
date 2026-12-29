# 用 GitHub Actions 上传 TestFlight

只有新建并推送 `testflight-YYYYMMDD-N` 标签才会触发发布。日期按北京时间计算，N 是当天从 1 开始的递增序号。标签指向已合入 `main` 的提交。推送 `main`、PR 和手动运行仅做验证。其他标签不会触发该工作流。

发布时先在 Linux 上确认标签提交属于 main，再查询同一工作流在 main 上由 push 触发的最新同 SHA 验证。PR、手动运行和其他标签的结果不参与复用。

- 运行和 apple 测试任务均成功时，复用测试结果。发布检查摘要会链接原始运行。
- 仍在排队或测试时，每 30 秒检查一次。检查任务最长运行 60 分钟。
- 没有记录时，为当前标签执行完整测试。
- 验证失败、取消、超时或查询异常时阻止发布。先解决问题，再重试原标签的失败任务。若原提交的 main 验证失败，先重跑该次 main 验证。

通过后由独立的 GitHub 托管 macOS 任务归档、签名并上传。不会提交 App Store 审核或自动邀请测试者。

日常模拟器验证使用 Xcode 26.3 和 iOS 26，正式归档使用 GitHub 托管的 `xcode-27` 运行器。上传前检查主应用和两个扩展均使用 iOS 27 或更高版本 SDK 构建，最低支持系统仍为 iOS 17。

## 一次性设置

在 GitHub 的 **Settings → Environments → testflight** 中将部署来源设为 Selected branches and tags，仅允许类型为 Tag 的 `testflight-*`，不保留分支规则。将以下内容分别存入 **Environment secrets**。不要把真实值、截图或私钥提交到仓库。

| 名称 | 内容 |
| --- | --- |
| `APP_ID` | 与 App Store Connect 记录一致的主应用 Bundle ID |
| `GROUP_ID` | 三个目标共用的完整 App Group 标识 |
| `DEVELOPMENT_TEAM` | Apple Developer Team ID |
| `ASC_KEY_ID` | App Store Connect 团队 API 密钥的 Key ID |
| `ASC_ISSUER_ID` | 团队密钥页面上的 Issuer ID |
| `ASC_PRIVATE_KEY` | 同一把密钥的 .p8 完整原文，包含首尾行和原始换行，无需再次编码 |
| `DIST_P12_BASE64` | 一张含私钥的 Apple Distribution 证书，导出为带密码的 .p12 后编码为 Base64 |
| `DIST_P12_PASSWORD` | 上述 .p12 的导出密码原文 |
| `PROFILE_APP_BASE64` | 主应用的 App Store Connect 描述文件，编码为 Base64 |
| `PROFILE_BROADCAST_BASE64` | Broadcast 扩展的 App Store Connect 描述文件，编码为 Base64 |
| `PROFILE_SHARE_BASE64` | Share 扩展的 App Store Connect 描述文件，编码为 Base64 |

三个描述文件须使用同一张 Apple Distribution 证书，启用对应 App Group。使用 `base64 -i "文件路径" | pbcopy` 复制单个文件的编码，直接粘贴到 GitHub 环境密钥。不要将证书、密码、密钥或编码结果写入仓库。Git 忽略规则只保护未跟踪文件。分发签名只在 GitHub 托管的 macOS 运行器上进行，不会请求自动创建或撤销证书。团队密钥可访问该团队的其他应用，建议此工作流专用并限制访问。

在 [App Store Connect](https://appstoreconnect.apple.com/access/integrations/api) 创建团队密钥，确保有上传构建的权限。开发者后台应有主应用及其 `.Broadcast`、`.Share` 标识，三者绑定同一 App Group。首次发布前检查开发者协议和 App 记录。只允许可信人员修改主分支和发布工作流。

发布版本默认使用 `1.0`。切换版本时，在同一环境的 **Environment variables** 设置 `RELEASE_VERSION`。构建号取自工作流运行序号和重试次数，所有目标使用同一构建号。开发版项目设置不变。

## 出口合规与内部测试

当前版本通过系统 WebKit 访问 HTTPS 页面，未引入独立加密实现。主应用在 Info.plist 和 project.yml 中将 `ITSAppUsesNonExemptEncryption` 声明为布尔值 `false`，上传前校验归档中的值。引入加密功能、第三方 SDK 或更改加密用途时，重新评估声明并同步更新校验。此设置不追溯已上传的构建。

在 App Store Connect 的 TestFlight 中为本应用创建内部测试组，勾选「启用自动分发」，只添加指定的测试账号。测试者首次接受邀请并允许 TestFlight 通知。Apple 处理完成且构建可用后，测试者可在 TestFlight 更新。上传成功不代表已完成分发。

## 发布与重试

按 [AGENTS.md](../AGENTS.md) 在目标提交上创建一个新标签并只推送该标签。标签用于触发发布，不改变应用版本号。

- 签名失败时检查环境密钥、三个 Bundle ID、团队和 App Group。修复环境配置后，在原标签的运行页选择 Re-run failed jobs。若修复涉及代码，则合入后创建新标签。
- 上传状态不明时，先查 [App Store Connect](https://appstoreconnect.apple.com/apps) 避免重复上传。看到 **TestFlight upload accepted by Apple** 表示已接收，后续处理和测试组可用性仍需在 TestFlight 查看。
- 不要上传签名文件或原始归档日志作为公开附件。
