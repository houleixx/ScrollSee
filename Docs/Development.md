# 开发与验证

## 运行

用 Xcode 26.3 或兼容 Swift 6.2 的新版 Xcode 打开 **ScrollSee.xcodeproj**，选择 ScrollSee scheme。Package.swift 只供核心测试使用。工程已生成，修改 project.yml 后可运行 `xcodegen generate` 更新。重新生成会覆盖在 Xcode 中手动修改的工程设置。

真机安装需要在 ScrollSee 和 Broadcast 两个 target 选择开发团队，设置可用的 Bundle ID 和同一个已注册的 App Group。默认 ID 为 com.holly.ScrollSee、com.holly.ScrollSee.Broadcast 和 group.com.holly.ScrollSee。扩展 ID 必须使用主应用 ID 加 .Broadcast，两个 target 的 GROUP_ID 应与签名中的 App Group 一致。本地团队和标识符可通过被 Git 忽略的 Config/LocalSigning.xcconfig 设置 DEVELOPMENT_TEAM 和 APP_ID，Config/Project.xcconfig 会在 Xcode 和命令行构建时自动读取本地设置。需要单独配置共享组时，可将 Config/ScrollSee.entitlements 复制到 Config/LocalScrollSee.entitlements，将其中的共享组替换为实际值，并在本地 xcconfig 中设置相同的 GROUP_ID，同时指定 CODE_SIGN_ENTITLEMENTS = Config/LocalScrollSee.entitlements。两个目标需要在开发者后台绑定同一个共享组。仓库中不要保存团队账号、描述文件或设备标识。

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
