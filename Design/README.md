# ScrollSee 界面与交互

在浏览器打开 [交互原型](index.html)。选择「全部界面」查看 54 个状态，选择「操作流程」从 12 条路径中的任意节点开始。方向键切换界面，Esc 返回总览。右上角切换浅色和深色。「应用图标」提供[长页下拉图标](AppIcon/README.md)的 SVG 和各尺寸 PNG。

![设计总览](Overview.png)

| 编号 | 界面组 | 重点 |
| --- | --- | --- |
| 01–06 | 初次使用 | 教程、首页、通知申请 |
| 07–12 | 跨应用录制 | 控制中心、选择服务、倒计时、停止确认 |
| 13–18 | 返回与导入 | 通知、[最近截图](Screenshots/Recent.png)、选图与视频导入 |
| 19–24 | 拼接与编辑 | 预览、消除底部提示条、滚动条、裁剪、遮挡 |
| 25–30 | 调整与关闭 | 标注、撤销、去重或失配、退出、写入权限 |
| 31–36 | 保存与分享 | 相册、系统分享、微信发送、授权被拒 |
| 37–42 | 异常与恢复 | 无效输入、拼接与保存失败、超限 |
| 43–48 | 补充状态 | 启动、已授权、设置、空相册、视频确认、重新处理 |
| 49–54 | 相册拼接 | 拼接方式面板（[浅色](Screenshots/JoinPicker.png)、[深色](Screenshots/JoinPickerDark.png)）、竖拼去重、横拼预览、拖动接缝与确认 |

原型以 390 × 844 pt 为基准，使用虚构素材。可试选照片、切换消除选项、拖动剪刀、调整接缝和拖动标记。各场景独立演示，切换时可能重置编辑。系统和微信画面仅示意路径，不调用录屏、相册或分享服务。设计提案与实际开发版可能存在差异。界面符号使用 [Lucide](Prototype/Lucide-LICENSE.txt)。

## 导出交付文件

在项目根目录运行，需要 Node.js 22.2+ 和本机 Google Chrome。只查看原型无需安装依赖。

```sh
npm install --prefix .build/icons @resvg/resvg-js@2.6.2 playwright-core@1.57.0 lucide@0.468.0
export NODE_PATH="$PWD/.build/icons/node_modules"
node Scripts/export-icons.cjs
node Scripts/design-symbols.cjs
node Scripts/render-design.cjs
node Scripts/package-design.cjs
```

`Design/Deliverables/` 目录包含独立 HTML、40 页 PDF、浅深两套 1170 × 2532 PNG。PDF 第 3、4 页的流程节点可跳转到对应浅色画板。页脚可返回索引。导出目录不纳入版本控制。

## 开发版模拟器截图与原始流程

### 首次启动教程

| 1 · 长按屏幕录制 | 2 · 选择 ScrollSee | 3 · 滚动并停止 |
| --- | --- | --- |
| <img src="Screenshots/Tutorial-1.png" width="220" alt="找到录制按钮"> | <img src="Screenshots/Tutorial-2.png" width="220" alt="选择录屏扩展"> | <img src="Screenshots/Tutorial-3.png" width="220" alt="滚动和停止"> |

### 首版操作流程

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
    G --> K[关闭后保留到最近截图]
```

### 设计预览

首页「开始滚动截图」可打开系统录屏面板。倒计时结束后，仍在首页的用户会看到切换 App 的提示。查看模拟录制状态的[浅色提示](Screenshots/Active.png)和[深色提示](Screenshots/ActiveDark.png)。
打开 [index.html](index.html) 切换浅色与深色主题，或查看 [图标尺寸表与 SVG 母版](AppIcon/README.md)。配色和图形源文件在 SwiftUI 的 Brand.swift 与 CaptureCard.swift 中。

| 模式 | 首页 | 编辑器 |
| --- | --- | --- |
| 浅色 | <img src="Screenshots/Home.png" width="260" alt="浅色首页"> | <img src="Screenshots/Editor.png" width="260" alt="浅色长图预览"> |
| 深色 | <img src="Screenshots/HomeDark.png" width="260" alt="深色首页"> | <img src="Screenshots/EditorDark.png" width="260" alt="深色长图预览"> |

截图来自 iPhone 17 模拟器，iOS 26.3。编辑器使用合成中文测试画面，顶部仍可见滚动条残留。
