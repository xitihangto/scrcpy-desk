# Scrcpy Desk

**v0.4.0** · macOS 上的 scrcpy 无线投屏控制台

把日常用 scrcpy 的那套命令行（插线读 IP → 切无线 → 调画质 → 投屏）包成一个图形界面。
自用工具，界面走「淡雅 + 水晶玻璃」风格，不联网、不统计、不自动更新。

- 仓库：<https://github.com/xitihangto/scrcpy-desk>
- 作者：[@xitihangto](https://github.com/xitihangto)
- 基于 [scrcpy](https://github.com/Genymobile/scrcpy)（Apache-2.0）

---

## 功能

| 能力 | 说明 |
|---|---|
| 设备状态 | 解析 `adb devices -l`，显示型号 / 序列号 / USB 或无线 / 在线状态 |
| IP 探测与记录 | 插着线点一下，从手机 `wlan0` 读出真实 IPv4，写入 `device.json`，并自动 `adb tcpip 5555` + `adb connect` 切到无线 |
| 无线重连 | 连不上会自动重启 adb server 再试一次（治 `No route to host` 这种 adb server 卡死） |
| 画质参数 | 分辨率（原生/1920/1600/1280/1024）、码率（100M/16M/12M/8M/4M）、编码（H.264/H.265）、帧率（不限/60/30）、静音、全屏、保持唤醒、启动即熄屏 |
| 运行日志 | scrcpy 实时输出，同时落盘 `~/Library/Application Support/ScrcpyDesk/last.log` |
| 内嵌 scrcpy | scrcpy / adb / scrcpy-server / icon 全部打进 app 包，不依赖系统里任何安装 |

## 界面

两栏布局（左侧状态与操作，右侧 Surge 风格分组列表）：

- **左栏**：品牌行 → 连接状态卡（IP:端口 / 连接 / 断开）→ 探测 IP 卡 → 当前画质卡（白底深琥珀胶囊）→ 关于卡 → 底部提示条
- **右栏**：设备 / 无线（记录 IP · 来源 · 更新时间 三列横排）/ 画质与参数 / 启动投屏 / 运行日志

视觉：`ultraThinMaterial` 玻璃 + 淡色斜向渐变 + 白色高光描边，窗口背景是一层极淡的靛蓝→薄荷渐变，面板才有东西可折射。

## 选中态（液态玻璃分段控件）

系统 `Picker(.segmented)` 换成了自绘的 `GlassSegmented`：

- **定位**：用 `GeometryReader` 按选项数均分宽度，玻璃片比轨道大 3pt 并上移，压到轨道外沿（视觉上是盖在凹槽上的玻璃透镜，而不是凹槽里的一格）
- **选中块**：几乎不填充（白 13% → 2%），靠斜向折射高光 + 上亮下暗的 1pt 棱边 + 底缘内阴影 + 1px 扩散阴影立起来，所以轨道颜色能透过去
- **文字**：选中用主题靛蓝，未选中次级灰
- **动效**：位移 `spring(response: 0.32, dampingFraction: 0.72)`（边缘保留 ~3.8pt 过冲），缩放 1.0 → 1.08（中间项）/ 1.06（边缘项）→ 1.0，两个动画在独立事务里执行

> 曾经的坑：玻璃片上的 `.animation(_:value:)` 会接管整棵子树的动画事务，把缩放动画覆盖成位移动画的曲线；`scaleEffect` 用朝内锚点则会让边缘「刹车」完全没有冲出感。现在全部改用显式 `withAnimation`，锚点为中心。

## 图标

`Resources/icon.svg` 手写**纯黑白**线稿：白色圆角方块 + 黑色手机轮廓 + 听筒 + 播放三角 + Home 条。没有灰边、没有半透明层、没有阴影。

```bash
scripts/make-icon.sh     # SVG → 1024 PNG（headless Chrome）→ 各尺寸 iconset → AppIcon.icns
```

## 构建与安装

```bash
# 1. 把 scrcpy 二进制放进 vendor/bin（不进 git）
scripts/fetch-scrcpy.sh                       # 从本机已有目录复制
scripts/fetch-scrcpy.sh /path/to/scrcpy-dir   # 指定目录
scripts/fetch-scrcpy.sh --download            # 从 GitHub release 下载

# 2. 编译打包
scripts/build.sh

# 3. 装到 /Applications（Dock / 启动台 / Spotlight 可直接找到）
make install
```

- 依赖：macOS 13+、完整 Xcode（直接用 `swiftc` 编译，不需要 Xcode 工程文件）
- `install.sh`：先优雅退出运行实例 → `ditto` 到 `/Applications/ScrcpyDesk.app`（不可写时退回 `~/Applications`）→ 校验签名
- 升级：`make install`；卸载：`make uninstall`

## 项目结构

```
ScrcpyDesk/
├── Sources/ScrcpyDesk/
│   ├── ScrcpyDeskApp.swift   # @main、窗口、退出时清理子进程
│   ├── ContentView.swift     # 界面、GlassPanel / GlassSegmented / 液态玻璃片
│   ├── AppModel.swift        # 状态机：设备解析、IP 探测、启动投屏、持久化
│   ├── Shell.swift           # 子进程执行（带超时）与按行流式输出
│   └── Tools.swift           # 打包内二进制路径与环境变量
├── Resources/
│   ├── Info.plist
│   ├── icon.svg              # 纯黑白手写 SVG 图标源
│   └── AppIcon.icns          # make-icon.sh 生成
├── scripts/
│   ├── fetch-scrcpy.sh       # 拉取 scrcpy 二进制
│   ├── make-icon.sh          # 图标生成
│   ├── build.sh              # swiftc 编译 → 组装 .app → ad-hoc 签名
│   └── install.sh            # 安装到 /Applications
├── Makefile                  # fetch / build / run / install / uninstall
└── vendor/bin/               # git 忽略：scrcpy、adb、scrcpy-server、icon.png
```

## 状态文件

都在 `~/Library/Application Support/ScrcpyDesk/`：

- `device.json`：`{ ip, port, serial_usb, model, source, updated }`，与同目录外的 `scw.sh` 脚本格式一致，可共用
- `settings.json`：画质参数（改动即自动保存）
- `last.log`：上一次运行的日志

## 实现要点

**子进程用绝对路径 + 环境变量**：scrcpy 认 `ADB` 与 `SCRCPY_SERVER_PATH` 两个环境变量，所以 app 里不改 `PATH`：

```swift
e["ADB"] = <app>/Contents/Resources/bin/adb
e["SCRCPY_SERVER_PATH"] = <app>/Contents/Resources/bin/scrcpy-server
```

系统里装了别的 adb 也不会打架。

**所有 adb 调用都带超时**：对不可达地址 `adb connect` 会挂很久，`Shell.run` 里统一用 `terminationHandler` + 信号量限时并兜底 `SIGKILL`。

## 调试

```bash
/Applications/ScrcpyDesk.app/Contents/MacOS/ScrcpyDesk --bounce-demo
# 每 1.6s 在中间项与最后一项之间来回切，方便逐帧看回弹幅度
```

## 已知限制

- 华为 P50 / HarmonyOS 4.2 的开发者选项里没有「无线调试」开关（`adb_wifi_enabled` 这个键存在但被系统锁定写不进去），所以手机重启后 `adb tcpip 5555` 会失效，需要插一次线点「探测 IP 并切无线」
- 未做代码签名公证（ad-hoc `codesign -s -`），本机自用没问题；分发到别的机器需要开发者证书 + notarization
- 内置二进制版权归 scrcpy 作者所有（Apache-2.0）

## 更新日志

### v0.4.0

- 局域网探测：两轮扫描（600ms 快扫 → 1.5s 慢扫），扫描过程有阶段文字与进度条
- mDNS 发现（`_adb._tcp`），未连接也能拿到 adb 序列号
- 连上后抓取品牌/型号/Android 版本/序列号，按序列号缓存进 `known.json`
- 多设备：一律不自动连，列出清单（型号/序列号/未授权）由用户点选；未选定前左上角不显示 IP
- 投屏目标：多台在线时可选设备
- 每 2 秒轮询 + TCP 存活校验：手机消失/关机后 2 秒内状态归位
- 插上数据线自动触发「探测 IP 并切无线」，USB 状态归到第二张卡
- 自绘 3pt 淡色滚动条，实时跟随滚动
- 新增「重置 App」（带确认框），一键清空 IP 记录、机型缓存、画质设置
- 图标改为纯黑白（无灰边、无半透明层）

### v0.3.0

- 修复分段控件边缘回弹：去掉覆盖全局动画的 `.animation` 修饰符，位移与缩放拆成独立事务；恢复中心锚点，边缘保留约 3.8pt 过冲
- 运行日志卡去掉扩散阴影，改为 1.5pt 阴影 + 0.8pt 深灰细边
- 关于卡改淡紫色系，渐变只作背景，文字提高对比度；补功能介绍与许可证说明
- 日志卡底边与左栏提示文字底边对齐（按像素测量后微调）
- 新增 `scripts/install.sh` 与 `make install` / `make uninstall`

### v0.2.0

- 界面改为 Surge 风格双栏 + 水晶玻璃质感
- 选中态换成自绘液态玻璃分段控件，选中块外凸到轨道外沿
- 图标改为白底黑图案 SVG
- 无线信息（记录 IP / 来源 / 更新时间）改为三列横排；设备「在线」去掉胶囊边框
- 窗口默认 940×706，首屏内容全部可见

### v0.1.0

- 首版：SwiftUI 界面、内嵌 scrcpy、IP 探测与记录、无线重连、画质参数、运行日志
- `swiftc` 直接构建 `.app`，无 Xcode 工程文件
