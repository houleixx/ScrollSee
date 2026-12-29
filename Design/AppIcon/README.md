# ScrollSee 应用图标

[SVG 母版](ScrollSee.svg) 采用原创「长页下拉」形象。薄荷绿长颈表现纵向延伸，暖白色长页和青绿色向下箭头表现滚动截图，三枚杏黄色背鳍强化轮廓。保留完整正方形背景，交由系统裁切圆角。

| 标准 | 深色 | 着色底图 |
| --- | --- | --- |
| ![](Standard/120.png) | ![](Dark/120.png) | ![](Tinted/120.png) |

每种外观都包含以下像素尺寸。相同像素尺寸可复用，文件名表示实际边长。

| 用途 | 像素 |
| --- | --- |
| iPhone 通知 | 40、60 |
| iPhone 设置 | 58、87 |
| iPhone 搜索 | 80、120 |
| iPhone 主屏幕 | 120、180 |
| App Store 与 Xcode 通用母图 | 1024 |
| 补充的 iPad 和旧版 iOS 尺寸 | 20、29、57、72、76、100、114、144、152、167 |

应用目标仅支持 iPhone。Xcode 的 AppIcon 资源集使用三张 1024 × 1024 的 RGB 母图，按目标设备生成图标。深色和着色由支持相应外观的系统选取，着色底图为灰度，实际颜色由用户设置决定。

## 重新导出

在项目根目录使用 Node.js 22.2 或更新版本。渲染器仅用于导出，应用构建无需安装它。

```sh
npm install --prefix .build/icons @resvg/resvg-js@2.6.2 --no-audit --no-fund
NODE_PATH="$PWD/.build/icons/node_modules" node Scripts/export-icons.cjs
```

修改默认色时，同步调整导出脚本中的深色和灰度映射。
