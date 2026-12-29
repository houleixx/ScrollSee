# ScrollSee

[![ScrollSee 设计预览](Design/Overview.png)](Design/index.html)

面向 iPhone 的本地滚动截图工具。支持控制中心录制、录屏导入和多张截图拼接，可在预览页裁剪、遮挡、标注、保存和分享。

用 Xcode 26.3 打开 [ScrollSee.xcodeproj](ScrollSee.xcodeproj)，选择 ScrollSee scheme。支持 iOS 17 及以上。真机需为主应用、Broadcast 和 Share 三个目标配置签名和同一个 App Group，详见[开发说明](Docs/Development.md)。

[使用流程与限制](Docs/Product.md) · [开发与测试](Docs/Development.md) · [架构说明](Docs/Architecture.md) · [设计与界面截图](Design/README.md)

## 目录

| 路径 | 内容 |
| --- | --- |
| Sources/ScrollSee | SwiftUI 应用入口、首页和编辑器 |
| Sources/Broadcast | ReplayKit 录屏扩展 |
| Sources/ScrollSeeCore | 图像处理、视频解码和长图拼接 |
| Sources/Shared | 主应用和录屏扩展共用的文件交接逻辑 |
| Tests/ScrollSeeCoreTests | Swift Testing 单元测试和合成录屏测试 |
| Config | Info.plist 和签名权限 |
| Docs | 产品、技术和测试文档 |
| Design | 设计源文件、图标、模拟器截图及本地导出稿（`Design/Deliverables/`） |

工程结构由 [project.yml](project.yml) 管理。修改目录后运行 `xcodegen generate`，同时提交配置和生成的 Xcode 工程。核心测试可在根目录执行 `swift test`。
