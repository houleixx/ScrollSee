# 采集与拼接

主应用和录屏扩展是两个独立进程。它们都编译 Sources/Shared 中的 Inbox，通过 App Group 交接文件。扩展不引入编辑器或拼接代码。

```mermaid
flowchart LR
    A[ReplayKit] --> B[Broadcast]
    B --> C[App Group 内的 JPEG 序列]
    C --> D[Source]
    E[相册截图] --> D
    F[录屏文件] --> G[AVAssetReader]
    G --> D
    D --> H[Frame]
    H --> I[Stitcher]
    I --> J[Editor]
    J --> K[保存、复制或分享]
```

## 数据生命周期

1. SampleHandler 对画面做 48 × 192 灰度采样，忽略状态栏和屏幕边缘的局部变化，连续 2 秒无明显内容变化时停止写入 JPEG，继续检测以便滚动时恢复。采集文件放在以 .pending 结尾的目录。结束时改名为 .ready，再请求系统发送完成通知。
2. Home 在前台空闲时检查已完成目录。点通知时按录制标识打开，避免覆盖尚未保存的编辑。Source 在后台解码视频，按顺序将像素交给 Stitcher。相册图片由 PhotoStrip 按方向统一宽度或高度，保存每张图的自动保留区间。接缝编辑只修改相邻区间的边界，确认后合成为同一张预览和导出底图。
3. Frame 生成行特征并检测可能的遮挡区域。Stitcher 在候选位移中寻找匹配，逐行校准后拼接。遮挡恢复依赖相邻帧，无法保证所有像素都可恢复。
4. Editor 保留裁剪比例和归一化标注坐标。切换消除选项会重新读取原素材，导出时合成裁剪和标注。
5. 关闭预览后清除相应录制目录或导入视频的临时副本。原相册文件不变。

## 工程边界

Xcode 主应用目标直接编译 Sources/ScrollSeeCore。Swift Package Manager 用同一份源码构建测试模块，避免单元测试依赖模拟器、签名或 UIKit。新增核心文件放入该目录，避免引入仅 iOS 可用的界面依赖。
