# Scrcpy Desk

macOS 上的 **scrcpy 无线投屏控制台**。把自己常用的 scrcpy 操作包成一个图形界面：探测手机 IP、切无线、选画质、一键开投屏。

> 只为自己用而写的，界面走 webUI 风格（卡片 + 徽标 + 分段选择器），不带任何联网/统计行为。

## 功能

- **设备状态**：读取 `adb devices -l`，显示型号 / 序列号 / USB 或无线 / 在线状态
- **IP 探测与记录**：插着数据线点一下，就从手机 `wlan0` 读出真实 IPv4，写进 `device.json`，并自动 `adb tcpip 5555` + `adb connect` 切到无线
- **无线重连**：拔线后点「连接无线」，连不上会自动重启 adb server 再试一次（解决 `No route to host` 这种 adb server 卡死）
- **画质参数**：分辨率（原生/1920/1600/1280/1024）、码率（100M/16M/12M/8M/4M）、编码（H.264/H.265）、帧率（不限/60/30）、静音、全屏、保持唤醒、启动即熄屏
- **运行日志**：scrcpy 的实时输出，同时落盘到 `~/Library/Application Support/ScrcpyDesk/last.log`
- **内嵌 scrcpy**：scrcpy / adb / scrcpy-server / icon 全部打进 app 包，不依赖系统里的任何安装

## 界面

左栏三张玻璃卡片：**连接状态**（当前 IP:端口 / 连接 / 断开）、**探测 IP**（插线后一键切无线）、**当前画质**（分辨率/码率/编码摘要）。
右栏是 Surge 风格的分组列表：设备、无线、画质与参数、启动投屏、运行日志。

视觉上走「淡雅 + 水晶玻璃」：`ultraThinMaterial` 叠加淡色渐变与白色高光描边，背景是一层很淡的靛蓝→薄荷渐变，所以面板有可折射的东西。

## 选中态（液态玻璃）

`GlassSegmented` 是自绘分段控件，替代系统 `Picker(.segmented)`：

- 选中块 = `ultraThinMaterial` + 白色上下渐变 + 上缘高光 + 白色渐变描边 + 投影
- 切换时用 `matchedGeometryEffect` + `spring(response: 0.33, dampingFraction: 0.72)` 让玻璃块滑动过去
- 所有圆角矩形（卡片、胶囊、按钮、分组、侧栏）都改用线性渐变填充，没有单色块

## 图标

`Resources/icon.svg` 是手写的纯黑白线稿：**白底 + 黑色图案**（白色圆角方块 + 黑色手机轮廓 + 播放三角 + 后面一层淡的「镜像屏」，外圈一条极淡灰边让白底在浅色桌面上也有边界）。

```bash
scripts/make-icon.sh     # SVG → 1024 PNG（headless Chrome）→ 各尺寸 iconset → AppIcon.icns
```

## 构建

```bash
# 1. 把 scrcpy 二进制放进 vendor/bin（不进 git）
scripts/fetch-scrcpy.sh                       # 从本机已有目录复制
scripts/fetch-scrcpy.sh /path/to/scrcpy-dir   # 或者指定目录
scripts/fetch-scrcpy.sh --download            # 或者从 GitHub release 下载

# 2. 编译打包
scripts/build.sh

# 3. 运行
open dist/ScrcpyDesk.app
```

依赖：macOS 13+、完整 Xcode（用 `swiftc` 直接编译，不需要 Xcode 工程文件）。

安装到应用程序目录（Dock / 启动台 / Spotlight 都能直接找到）：

```bash
make install     # 等价于 scripts/build.sh && scripts/install.sh
```

`install.sh` 会先优雅退出正在运行的实例，再 `ditto` 到 `/Applications/ScrcpyDesk.app`
（`/Applications` 不可写时自动退回 `~/Applications`），最后校验签名。

升级也是同一条命令：`make install`。卸载：`make uninstall`。

## 项目结构

```
ScrcpyDesk/
├── Sources/ScrcpyDesk/
│   ├── ScrcpyDeskApp.swift   # @main、窗口、退出时清理子进程
│   ├── ContentView.swift     # 界面与自定义样式（卡片/按钮/徽标）
│   ├── AppModel.swift        # 状态机：设备解析、IP 探测、启动投屏、持久化
│   ├── Shell.swift           # 子进程执行（带超时）与按行流式输出
│   └── Tools.swift           # 打包内二进制的路径与环境变量
├── Resources/
│   ├── Info.plist
│   ├── icon.svg              # 纯黑白手写 SVG 图标源
│   └── AppIcon.icns          # make-icon.sh 生成
├── scripts/
│   ├── fetch-scrcpy.sh       # 拉取 scrcpy 二进制
│   ├── make-icon.sh          # 图标生成
│   └── build.sh              # swiftc 编译 → 组装 .app → ad-hoc 签名
└── vendor/bin/               # git 忽略，存放 scrcpy/adb/scrcpy-server/icon.png
```

## 状态文件

两个 JSON 都在 `~/Library/Application Support/ScrcpyDesk/`：

- `device.json`：`{ ip, port, serial_usb, model, source, updated }`，与同目录外的 `scw.sh` 脚本格式一致，可共用
- `settings.json`：画质参数（自动保存）
- `last.log`：上一次运行的日志

## 为什么 subprocess 用绝对路径 + 环境变量

scrcpy 靠 `ADB` 和 `SCRCPY_SERVER_PATH` 两个环境变量定位 adb 与 server，所以 app 里不去改 `PATH`，直接：

```swift
e["ADB"] = <app>/Contents/Resources/bin/adb
e["SCRCPY_SERVER_PATH"] = <app>/Contents/Resources/bin/scrcpy-server
```

这样即使系统里装了别的版本 adb 也不会打架。

## 作者

- GitHub：[@xitihangto](https://github.com/xitihangto)
- 仓库：[xitihangto/scrcpy-desk](https://github.com/xitihangto/scrcpy-desk)
- 仅供个人自用，基于 [scrcpy](https://github.com/Genymobile/scrcpy)（Apache-2.0）二次封装

## 调试

分段控件的回弹幅度可以用隐藏参数逐帧观察：

```bash
dist/ScrcpyDesk.app/Contents/MacOS/ScrcpyDesk --bounce-demo   # 每 1.6s 在中间项与最后一项之间来回切
```

## 已知限制

- 华为 P50 / HarmonyOS 4.2 没有「无线调试」开关，手机重启后 `adb tcpip 5555` 失效，需要插一次线（点「探测 IP 并切无线」）
- app 未做代码签名公证（`codesign -s -`），本机自用没问题；分发到别的机器需要开发者证书 + notarization
- 内置二进制版权归 [scrcpy](https://github.com/Genymobile/scrcpy) 作者所有（Apache-2.0）

## 路线图

- [x] 应用图标（黑白 SVG）
- [x] Surge 风格双栏布局 + 水晶玻璃质感
- [ ] 一键把 `device.json` 与 `scw.sh` 的记录互通（当前各写各的）
- [ ] 多设备同时投屏的管理列表
- [ ] 发布到 GitHub Release（`fetch-scrcpy.sh --download` 已经适配）
