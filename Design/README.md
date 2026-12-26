# 界面与交互

## 首次启动教程

| 1 · 长按屏幕录制 | 2 · 选择 ScrollSee | 3 · 滚动并停止 |
| --- | --- | --- |
| <img src="Screenshots/Tutorial-1.png" width="220" alt="找到录制按钮"> | <img src="Screenshots/Tutorial-2.png" width="220" alt="选择录屏扩展"> | <img src="Screenshots/Tutorial-3.png" width="220" alt="滚动和停止"> |

## 首版操作流程

```mermaid
flowchart TD
    A[控制中心录制] --> B[停止录制]
    B --> C[点击通知或返回应用]
    C --> D[拼接]
    E[首页] --> F[选择截图或录屏]
    F --> D
    D -->|成功| G[长图预览]
    D -->|失败| H[重试或关闭]
    G --> I[消除、裁剪、遮挡、标注]
    I --> G
    G --> J[保存、复制、分享]
    G --> K[确认关闭并清除临时素材]
```

## 设计预览

打开 [index.html](index.html) 切换浅色与深色主题，或查看 [图标尺寸表与 SVG 母版](AppIcon/README.md)。配色和图形源文件在 SwiftUI 的 Brand.swift 与 CaptureCard.swift 中。

| 模式 | 首页 | 编辑器 |
| --- | --- | --- |
| 浅色 | <img src="Screenshots/Home.png" width="260" alt="浅色首页"> | <img src="Screenshots/Editor.png" width="260" alt="浅色长图预览"> |
| 深色 | <img src="Screenshots/HomeDark.png" width="260" alt="深色首页"> | <img src="Screenshots/EditorDark.png" width="260" alt="深色长图预览"> |

截图来自 iPhone 17 模拟器，iOS 26.3。编辑器使用合成中文测试画面，顶部仍可见滚动条残留。
