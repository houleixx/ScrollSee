# 开发与验证

## 运行

用 Xcode 26.3 或兼容 Swift 6.2 的新版 Xcode 打开 **ScrollSee.xcodeproj**，选择 ScrollSee scheme。Package.swift 只供核心测试使用。工程已生成，修改 project.yml 后可运行 `xcodegen generate` 更新。重新生成会覆盖在 Xcode 中手动修改的工程设置。

真机安装涉及 ScrollSee 主应用、Broadcast 录屏扩展和 Share 分享扩展。三个目标使用同一个开发团队和 App Group。主应用使用 `APP_ID`，两个扩展分别追加 `.Broadcast` 和 `.Share`。

在 Xcode 登录有权限的开发者账号，使用自动签名。开发证书及配对私钥保存在登录钥匙串，Xcode 管理开发描述文件。真机调试无需 TestFlight 的分发证书、App Store 描述文件或 API 私钥。

本机配置由 `Config/Project.xcconfig` 加载。以下两份文件已被 Git 忽略。

- `Config/LocalSigning.xcconfig` 设置 `DEVELOPMENT_TEAM`、`APP_ID`、`GROUP_ID` 和 `CODE_SIGN_STYLE = Automatic`。如使用下面的本地权限文件，设置 `CODE_SIGN_ENTITLEMENTS = Config/LocalScrollSee.entitlements`。
- `Config/LocalScrollSee.entitlements` 可从 `Config/ScrollSee.entitlements` 复制，确保共享组与 `GROUP_ID` 一致。

若已在本地 `Signing/Device/` 备份上述文件，配置丢失时可将它们复制回 `Config/`。该目录不随 Git 同步。不要把本地配置、私钥、描述文件或设备标识提交到仓库。

## 测试

在项目根目录执行以下命令。FFmpeg 仅供测试生成和独立解码 H.264 样片。

```sh
swift test
SCROLLSEE_FFMPEG="$(command -v ffmpeg)" swift test
SCROLLSEE_AV_TEST=1 SCROLLSEE_FFMPEG="$(command -v ffmpeg)" swift test --filter recordingPipeline
xcodebuild -project ScrollSee.xcodeproj -scheme ScrollSee -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project ScrollSee.xcodeproj -scheme ScrollSee -destination 'generic/platform=iOS' -configuration Release CODE_SIGNING_ALLOWED=NO build
```

前两项验证合成数据、旧 JPEG 帧、原始分辨率 PNG 帧（1170×2532）与相册截图拼接及可选的独立解码结果。第三项额外运行应用实际使用的 AVFoundation 视频导入。最后两项只编译，不安装或运行应用。

### 首次启动测试

在 Xcode 中选择 iPhone 模拟器，使用 Product → Test 运行 ScrollSeeUITests。该测试复位教程状态，检查三个步骤、返回、完成后重启、首页重看和跳过。测试报告保留三个页面截图。

## 模拟器预览

在模拟器安装并运行一次应用。下面的命令把测试生成的 21 张中文画面放入模拟器的共享目录。仅在只启动一台测试模拟器、且应用没有未保存编辑时运行。关闭后可在「最近截图」中删除该样本。

```sh
group=$(xcrun simctl get_app_container booted com.holly.ScrollSee groups | awk '$1=="group.com.holly.ScrollSee"{print $2}')
test -d "$group" && SCROLLSEE_SAMPLE_DIR="$group/$(uuidgen).ready" swift test --filter recordingPipeline && xcrun simctl launch --terminate-running-process booted com.holly.ScrollSee
```

## 真机验收

- 在控制中心选择 ScrollSee，完成一次跨应用录制。分别检查点击通知和主动回到首页时的预览。
- 在浅色和深色页面测试有无辅助触控的情况，检查接缝、重复文字和首尾内容。
- 导入一段真实 iPhone 录屏，确认方向、画质、长度及内存占用；比较采集帧和保存/分享 PNG 的像素宽度，测量采集帧写入时间、拼接耗时及峰值内存，检查录屏是否因扩展资源限制中断。
- 对同一张长图做裁剪、遮挡、标注，核对保存到相册、复制和微信分享的结果。拒绝相册或通知权限后，其他入口应仍可用。

### Browser share extension

The Share target (`$(APP_ID).Share`) uses the same App Group as ScrollSee and Broadcast. Enable the group on the new App ID when provisioning TestFlight/device builds. In Safari or another browser, share a web URL to ScrollSee, tap Send, then open the app. The app loads the URL via its existing web capture view; browser login cookies are not transferred. No private application-launch APIs are used.

### 复测最近截图打开时的栈溢出

编辑器、工具栏、套壳和水印选项各自实现 SwiftUI `View`，避免一次求值时在主线程栈上展开所有控件。默认模拟器的栈较大，可能漏掉真机的 `Editor.body` 栈溢出。以下命令仅在测试构建中将模拟器主应用的栈限制到 1 MiB，不修改真机工程配置。启动一台 iPhone 模拟器后运行。

```sh
mkdir -p .build
cat > .build/checkStack.xcconfig <<'STACK'
LIMIT_ScrollSee = -Wl,-stack_size,0x100000
OTHER_LDFLAGS = $(inherited) $(LIMIT_$(PRODUCT_NAME))
STACK
device=$(xcrun simctl list devices booted | awk -F '[()]' '/iPhone.*Booted/ {print $(NF-3); exit}')
xcodebuild test -project ScrollSee.xcodeproj -scheme ScrollSee \
  -destination "platform=iOS Simulator,id=$device" -parallel-testing-enabled NO \
  -configuration Release SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG \
  -xcconfig .build/checkStack.xcconfig -derivedDataPath .build/toolbar18 \
  -only-testing:ScrollSeeUITests/TutorialTests/testOpenRecentAndReopenEditedFrame \
  -only-testing:ScrollSeeUITests/TutorialTests/testToolbarSwitching \
  -only-testing:ScrollSeeUITests/TutorialTests/testSilverFrameOnDarkImage \
  -only-testing:ScrollSeeUITests/TutorialTests/testCustomWatermarkPicker
```

重开测试使用临时目录中的合成长图，连续打开同一条记录三次，检查关闭后再次进入时仍保留银色外壳。

## TestFlight 发布

电脑端仍可在 main 的目标提交上创建并推送 `testflight-YYYYMMDD-N` 标签；原有标签触发流程不变。

没有直接打标签权限的协作者可单独修改 main 上的 `.github/testflight-request.txt`，写入一个尚未使用的完整标签，例如 `testflight-20261229-2`。Request TestFlight 工作流只响应这个文件在 main 的非强制推送变更，自动在最近的代码提交上创建标签，再显式调度原验证工作流。只有连续的、仅修改发布请求文件的单父提交会被排除；任何源代码、工程、测试、工作流或其他文件改动都不能被忽略。不要在普通功能提交中修改该文件；混合修改会拒绝自动发布。仅修改请求文件不会再次申请 macOS Runner。现有同名标签不会被覆盖。两种路径仍检查标签属于 main，并且只复用对应 SHA 已成功完成的 main apple 验证；没有对应验证时运行完整测试。

若标签已创建但调度失败，可由有权限的维护者在 Actions → Validate ScrollSee 中选择该标签，并明确勾选 publish_testflight 后运行；不要删除或覆盖已有标签。普通 main 推送、PR 或默认手动验证不会上传。

### 一台发布 Runner

通常的 PR 和 main 提交仍使用 Xcode 26.3 验证。确实要立即发布的已通过测试的同仓库 PR，可通过普通 merge（两个父提交）合并，合并提交标题以 `[testflight-next] ` 开头，再单独提交发布请求文件。Linux release_defer 只在找到与合并父提交一致、已通过 apple 测试的同仓库 PR 时延期 main 的完整验证，否则照常运行 main 测试。标签仍指向实际代码提交。发布工作流会判断精确 SHA 的 main 验证是否通过；明确延期或没有 main 验证时，在同一台 Xcode 27.2 Runner 完成全部测试、编译、签名和上传，失败立即停止。直接在电脑上推送标签仍受相同验证保护。普通合并不需要使用该标题前缀。
