# Scrcpy Desk

**v0.10.4** · macOS 上的 scrcpy 无线投屏控制台

把日常用 scrcpy 的那套命令行（插线读 IP → 切无线 → 调画质 → 投屏）包成一个图形界面。自用工具，界面走「淡雅 + 水晶玻璃」风格，不联网、不统计、不自动更新。

![Scrcpy Desk 主界面](docs/screenshot.png)

---

## 先感谢 scrcpy

这个 app 里**一行投屏代码都没有**。画面、音频、控制、编解码全部来自 [scrcpy](https://github.com/Genymobile/scrcpy)——由 **Romain Vimont（[@rom1v](https://github.com/rom1v)）** 开发和维护，Apache-2.0 许可，是全网最好用的安卓投屏工具，没有之一。

Scrcpy Desk 做的只有一件事：把 `adb` 探测、`tcpip 5555`、`connect`、参数拼接这些琐碎步骤包成点击操作。所有真正的功劳都属于 scrcpy 和 adb；如果这个工具好用，请先去给 [scrcpy](https://github.com/Genymobile/scrcpy) 点 star、给作者赞助。

> 上游项目：<https://github.com/Genymobile/scrcpy> · Apache-2.0
> 本项目内嵌的 `scrcpy` / `scrcpy-server` / `adb` 二进制均来自上游官方 release，未做任何修改。

---

## 安装

### 推荐：直接下载打包好的 app

**Apple Silicon（M 系列）**：

```bash
curl -L -o ScrcpyDesk.zip \
  https://github.com/xitihangto/scrcpy-desk/releases/latest/download/ScrcpyDesk-macos-arm64.zip
unzip -o ScrcpyDesk.zip -d /Applications
open /Applications/ScrcpyDesk.app
```

**Intel 芯片**：

```bash
curl -L -o ScrcpyDesk.zip \
  https://github.com/xitihangto/scrcpy-desk/releases/latest/download/ScrcpyDesk-macos-x86_64.zip
unzip -o ScrcpyDesk.zip -d /Applications
open /Applications/ScrcpyDesk.app
```

不确定自己的机器是哪种：`uname -m` → `arm64` 用第一个，`x86_64` 用第二个。

**为什么要用 `curl`**：Safari/Chrome 下载的文件会带上 `com.apple.quarantine` 隔离属性，而这个 app 是自签名、没有走 Apple 公证，双击会被 Gatekeeper 拦下。`curl` 不会打这个标记，所以能直接打开。

如果已经用浏览器下载了，补一条命令即可：

```bash
xattr -dr com.apple.quarantine /Applications/ScrcpyDesk.app
```

### 从源码编译（可以，但不推荐）

```bash
git clone https://github.com/xitihangto/scrcpy-desk
cd scrcpy-desk

scripts/fetch-scrcpy.sh --download              # 拉 arm64 的 scrcpy 到 vendor/arm64
scripts/build.sh                                # 默认 arm64
# Intel：
scripts/fetch-scrcpy.sh --arch x86_64 --download  # 同上，拉 x86_64
scripts/build.sh --arch x86_64
make install                         # 装到 /Applications
```

二进制不进仓库（`vendor/bin` 与 `dist/` 已 ignore），所以**必须**先跑 `fetch-scrcpy.sh`，否则打包出来是个空壳。

### 系统要求

| 项 | 要求 | 说明 |
|---|---|---|
| 芯片 | **Apple Silicon（M 系列）或 Intel** | 两个架构都有独立安装包，内嵌的 scrcpy 与包架构一致 |
| 系统 | **macOS 15+** | 用了 `onScrollGeometryChange` 等新 API |
| 手机 | Android 5.0+ 且能开 USB 调试 | 需要先插一次线（见下方限制） |
| 其他 | 无需安装 adb / scrcpy | 全部内嵌在 app 包里 |

**关于 Intel Mac**：**已支持**（v0.9.0 起）。发布两个独立安装包，各自内嵌对应架构的 `scrcpy`：

| 机器 | 下载 |
|---|---|
| Apple Silicon | `ScrcpyDesk-macos-arm64.zip` |
| Intel | `ScrcpyDesk-macos-x86_64.zip` |

需要说明的是：x86_64 包是在 Apple Silicon 上**交叉编译**的，我用 Rosetta 跑过一轮（能启动、能识别设备），但**没有在真 Intel 机器上实测过**。如果遇到问题欢迎提 issue。

两个平台都不是 universal 包，一是体积翻倍没必要，二是内嵌的 `scrcpy` 本身就是独立编译产物，只能随包走。

---

## 用来做什么

### 单台设备（主要用法）

1. 手机用数据线和 Mac 连上 → app **自动**读出手机的 Wi-Fi IP，写入记录并 `adb tcpip 5555` 切到无线
2. 拔掉数据线，左上角显示 `无线已连接 192.168.x.x:5555`
3. 选好画质 → 点「启动投屏」

### 多台设备

局域网里如果有两台以上开着 adb 的设备，app **不会**替你自动连其中任何一台：

- 「设备」分组会列出每一台，并给每行一个「选用」按钮
- 「局域网探测」会报出每台的品牌、型号、序列号、Android 版本；没授权的设备会标成「未授权」并提示去手机上点「允许 USB 调试」
- **在用户点选之前，左上角不显示任何 IP**，只显示「N 台设备在线 / 请在右侧选用」，连接与投屏按钮都保持禁用
- 选定之后，投屏目标可以随时切换

设备识别依靠两层信息：连上后读 `getprop`（品牌/型号/Android/序列号，按序列号缓存到 `known.json`），以及 mDNS 订阅 `_adb._tcp`（未连接也能拿到 adb 序列号）。

---

## 常用快捷键

投屏窗口里默认用 **左 Alt** 作为修饰键（scrcpy 的 MOD）：

| 快捷键 | 作用 |
|---|---|
| `Alt + F` | **切换全屏**（全屏后按它退出，勾选「全屏」时按钮下方会红字提醒） |
| `Alt + H` | 手机回桌面 |
| `Alt + B` | 返回 |
| `Alt + S` | 多任务 |
| `Alt + P` | 电源键（熄屏 / 亮屏） |
| `Alt + O` | 关闭 / 打开手机屏幕（不影响投屏） |
| `Alt + ←/→` | 音量减 / 加 |

「保持唤醒」= scrcpy 的 `--stay-awake`，投屏期间不让手机自动锁屏（否则 Wi-Fi 进省电，adb 会掉）；
「启动即熄屏」= `-S`，连上后立刻关掉手机屏幕，画面照常传输。两个都勾最省电也最稳。

## 功能

| 能力 | 说明 |
|---|---|
| 设备状态 | 解析 `adb devices -l`；每 2 秒轮询 + TCP 存活校验，手机关机/断网后 2 秒内状态归位 |
| IP 探测与记录 | 插线后自动（或手动）从手机 `wlan0` 读出真实 IPv4，写入 `device.json`，并 `adb tcpip 5555` + `adb connect` 切无线 |
| 无线重连 | 连不上会自动 `kill-server` 重启 adb 再试（治 `No route to host` 这种 adb server 卡死） |
| 局域网探测 | 两轮扫描本机所在 /24 的 5555 端口（600ms 快扫 → 1.5s 慢扫），带阶段文字与确定进度条 |
| 型号识别 | 连上后读 `ro.product.brand/model`、`ro.build.version.release`、`ro.serialno`，按序列号缓存，下次没连也能显示 |
| 多设备 | 一律不自动连，列清单由用户点选；未选定前不显示 IP；投屏目标可切换 |
| 有线兜底 | 无线走不通（手机走流量、不在同一网段、connect 失败）时自动走 USB 投屏，仍是同一个按钮 |
| 启动即识别 | 启动后对在线设备立刻读一次 `getprop`，不用先扫描就能看到品牌 / 型号 / Android / 序列号 |
| 只认真实网络 | 用 `getifaddrs` 读网卡标志位，跳过所有 `IFF_POINTOPOINT`（Tailscale / WireGuard / OpenVPN 的 utun），探测时还绑定源地址，虚拟网段绝不会被扫 |
| 画质参数 | 分辨率（原生/1920/1600/1280/1024）、码率（100M/16M/12M/8M/4M）、编码（H.264/H.265）、帧率（不限/60/30）、静音、全屏、保持唤醒、启动即熄屏 |
| 运行日志 | scrcpy 实时输出，同时落盘 `~/Library/Application Support/ScrcpyDesk/last.log` |
| 重置 | 带确认框，一键清空 IP 记录、机型缓存、画质设置，恢复成刚安装的状态 |
| 内嵌 scrcpy | scrcpy / adb / scrcpy-server / icon 全部打进 app 包，不依赖系统里任何安装 |

界面细节：两栏布局。左栏四张卡片用 iOS 系统色实色渐变（Teal→Mint / Purple→Indigo / Green / Pink），深色环境让文字统一转白，按钮统一白底黑字；右栏分组是 crisp 渲染（无外发光）+ 1px 边框。分段控件是自绘的「液态玻璃」胶囊（`spring` 位移 + 缩放过冲）；滚动条也是自绘的 3pt 细条，实时跟随滚动（系统滚动条太粗太深，已隐藏）。

---

## 已知限制

- **必须插线一次**：HarmonyOS / 部分国产 ROM 没有「无线调试」开关，只能靠 USB 打开 `adb tcpip 5555`。手机重启后 5555 会失效，需要再插一次线（或者用无线调试的手机则无此问题）
- **扫描要亮屏 + 同一 Wi-Fi**：手机息屏时首包可能很慢，所以扫描做了两轮超时；跨网段 / 访客网络扫不到
- **仅 macOS 15+**：需要新版系统（用到了 `onScrollGeometryChange` 等 API），Intel 与 Apple Silicon 均可
- **未签名公证**：自用工具，没有 Apple 开发者证书，浏览器下载会被 Gatekeeper 拦（用 `curl` 或 `xattr` 解决）
- **纯血鸿蒙（HarmonyOS NEXT）不支持**：没有 `app_process` / APK 运行时，scrcpy-server 起不来；连接层是 hdc 不是 adb。HarmonyOS 4.x 及更早（Android 底子）不受影响
- **VPN / Tailscale 的网段不会被扫描**：这是故意的。虚拟网段上也不会投屏（手机在虚拟网里投出来也是糊的）
- **不做多设备同时投屏**：一次只投一台

---

## 数据存放

全部在本机，不上传任何东西：

| 路径 | 内容 |
|---|---|
| `~/Library/Application Support/ScrcpyDesk/device.json` | 上次连接的 IP / 端口 / 序列号 / 型号 |
| `~/Library/Application Support/ScrcpyDesk/known.json` | 按序列号缓存的机型信息 |
| `~/Library/Application Support/ScrcpyDesk/settings.json` | 画质参数 |
| `~/Library/Application Support/ScrcpyDesk/last.log` | 最近一次运行的日志 |

app 内「重置 App」会清掉以上全部。

---

## 项目结构

```
ScrcpyDesk/
├── Sources/ScrcpyDesk/
│   ├── ScrcpyDeskApp.swift   # @main、窗口、退出时清理子进程
│   ├── ContentView.swift     # 界面、GlassPanel / GlassSegmented / 液态玻璃片
│   ├── AppModel.swift        # 状态机：设备解析、IP 探测、多设备选择、投屏、持久化
│   ├── MDNSProbe.swift       # NWBrowser 订阅 _adb._tcp，拿 adb 序列号
│   ├── ThinScroll.swift      # 自绘细滚动条（3pt，实时跟随）
│   ├── LocalNetwork.swift    # 本机 IPv4 / 网段 / 端口探测（POSIX socket）
│   ├── Shell.swift           # 子进程执行（带超时）与按行流式输出
│   └── Tools.swift           # 内嵌二进制的定位
├── Resources/                # Info.plist、icon.svg、AppIcon.icns
├── scripts/                  # fetch-scrcpy / build / install / make-icon / build-demo
├── docs/screenshot.png
└── .github/workflows/        # tag 推送时自动构建并上传 release 资产
```

## 开发与调试

```bash
scripts/build.sh                 # 编译到 dist/ScrcpyDesk.app
scripts/install.sh               # 装到 /Applications
scripts/build-demo.sh            # 生成演示包（两台模拟设备，不碰真实数据）
```

隐藏参数（主要给我自己用）：

| 参数 | 作用 |
|---|---|
| `--demo-two` | 演示模式：注入 2 台在线设备 + 1 台未授权；所有真实 adb 动作与写盘全部禁用 |
| `--measure` | 把「视口/内容高度」和滚动几何写进日志与 `/tmp/thinscroll.log` |
| `--scan-test` | 只跑一次局域网扫描然后退出 |
| `--reset-test` | 启动后自动执行一次重置再退出 |

---

## 更新日志

### v0.10.4

- **投屏窗口有了自己的图标**：白底 + scrcpy + 黑底「投屏中」，通过 `SCRCPY_ICON_PATH` 生效，
  在 Dock 和窗口里都能和主程序区分开
- 标题旁的胶囊改成按链路显示「有线投屏中」/「无线投屏中」
- **能区分“线掉了”和“adb 掉了”**：新增 USB 总线探测（IOKit），
  线材断开与 adb/adbd 丢传输分别记日志
- 若是“线还在、adb 里没有”——投屏结束后会自动重启 adb server 并重试
- 投屏期间进一步收紧：不再执行 `adb start-server`，也不再 `kill-server`
- 修复：投屏意外中断后重连时误把 USB 串号当地址 `adb connect`，会造出 `SN:5555`
  的垃圾条目，导致下次启动报 `Multiple ADB devices` 失败
- 日志每条都带时间戳（`[HH:mm:ss]`），方便事后对齐事件顺序

### 使用须知（有线连接）

- 手机 USB 用途**请选「传照片」或「传文件」，不要用「仅充电」**：
  实测同一台手机、同一根线，仅充电模式 5 分钟内必断，传照片模式 24 分钟零中断
- 切换 USB 用途会让设备重新枚举，连好之后再开始投屏
- 线材用原装或做工扎实的：接口松动是大流量投屏掉线的头号原因
- 无线投屏同理，建议保持手机解锁、屏幕常亮

### v0.10.3

- **Wi-Fi 掉线恢复后会自动把设备连回来**：首次等 3 秒，失败按 10/30/60 秒退避，
  之后每 60 秒静默重试；你手动点过「断开」则全程不自动连
- 自动重连前会验明身份（比对 SN / 机型），连上的不是上次那台就立刻断开，
  避免 IP 被别的手机占用时误连
- **修复插着 USB 时自动重连不触发**：原判断要求「一台设备都没有」，USB 在时永远不成立
- **修复设备行偶尔被拆成两行**：无线刚连上、机型缓存还没写入时拿不到 SN，
  现在按 adb 报的机型再兜一次底（且只在方向互补、候选唯一时合并）
- 设备行同时显示有线与无线两个图标（有线在左），图标占位随连接数量收缩
- 右侧状态改为「USB 已连接」「WiFi 在线」，不再用含糊的「USB / 在线」
- 探测行状态「空闲」改为「暂无设备」
- 日志里的机型统一显示市场名（如 HUAWEI P50），拿不到时才用内部代号
- 修正 `--measure` 调试输出每 2 秒刷屏的问题

### v0.10.2

- **修重大稳定性问题：投屏期间不再做任何网络干预**
  - 原来每 2 秒对在线设备做一次 600ms 端口探测，负载高时超时一次就 `adb disconnect`，
    等于把正在用的传输砍掉 —— 现象就是「看着看着自己断了」
  - 现在投屏运行中：不探测端口、不 disconnect、不重启 adb server、不 `adb tcpip`、不扫描局域网；
    只读 `adb devices` 与刷新界面
  - 投屏中途插数据线也不再自动切无线（`adb tcpip` 会重启 adbd，直接掐断投屏）
  - 「重新探测」按钮在投屏期间变灰
- 投屏意外中断（设备或 Wi-Fi 真的掉线）现在会被识别：日志写明「意外中断」，
  并自动尝试重连一次，成功失败都有结论
- 日志超过 512KB 自动裁剪到末尾 128KB（跨会话追加，方便事后排查）
- 实测：长时间投屏不再断线

### v0.10.1

- 文案：扫描失败提示从「息屏」改为「锁屏」——实测亮屏但未解锁时 Wi-Fi 仍受限制，
  「解锁」才是用户该做的动作
- 涉及：底部提示、探测行、扫不到设备时的说明、扫描中的提示行、日志
- 圆点颜色判定同时兼容“锁屏 / 息屏”两种说法，避免只看关键词的旧逻辑失效

### v0.10.0

- **网卡识别彻底重做**：只认真实硬件网口（`networksetup -listallhardwareports` 白名单）+ 名字前缀黑名单，
  不再用「网段」判断网卡真伪——现实中真有人拿 `192.168.64.x` 当家庭网段，按网段拒会误伤
- 补齐常见虚拟网卡：ZeroTier（`feth*`）、VMware（`vmnet*`）、VirtualBox（`vboxnet*`）、Parallels（`vnic*`）、
  Tailscale/WARP/WireGuard（`utun*`）、AirDrop/连续性（`awdl*`/`llw*`）、雷雳网桥（`bridge0`）
- 过滤模拟器与回环的 adb 条目（`emulator-5554`、`127.0.0.1:*`、`10.0.2.*`）
- 自动断开 adb 里的僵尸条目（离线 + TCP + 不在记录里），界面不再莫名多出假设备
- 新增调试参数 `--allow-virtual-nic`：仅供**在虚拟机里验证**时放行虚拟网卡；
  正式使用不带该参数（虚拟网卡上不会有要投屏的真机）
- 左下角状态改为「已就绪 · 可投屏」，前置小圆点（初始化=琥珀 / 就绪=绿 / 投屏中=蓝）
- 连接与断开按状态互斥禁用，禁用态整体变灰、文字同步变灰
- 按钮悬停反馈：小按钮每边外扩 1px 并弹性回弹，投屏大按钮改为压暗
- 移除工具栏「刷新」按钮（状态本来就每 2 秒自动轮询，这个入口只会误导）

### v0.9.1

- 修 README 的过时说明：v0.9.0 已支持 Intel，但「系统要求」仍写着仅 Apple Silicon
- 新增 Intel 支持方式的说明（两个独立包 + 交叉编译，Rosetta 验证过但未上真 Intel 机）

### v0.9.0

- **支持 Intel Mac**：新增 `ScrcpyDesk-macos-x86_64.zip`，与 Apple Silicon 版并行发布
- `scripts/build.sh` 新增 `--arch arm64|x86_64`；`scripts/fetch-scrcpy.sh` 新增 `--arch both`
- 外带二进制按架构分目录（`vendor/arm64`、`vendor/x86_64`），构建时会自检架构，
  防止把 arm64 的 scrcpy 误打进 Intel 包里
- CI 在同一个 arm64 runner 上交叉编译两个架构，产物各带 sha256

### v0.8.0

- **设备名显示市场名**：优先读 `ro.config.marketing_name` 等 9 个属性（华为 / 小米 / vivo / OPPO / 一加），
  显示「HUAWEI P50」而不是内部代号「ABR-AL00」；代号保留在副标题
- **同一台设备只显示一行**：USB 与无线按 SN 归并，右侧用 `USB` 胶囊标出有线连接
- 码率上限 100M → **20M**（投屏再高没有收益）；旧设置里的 100M 会自动收敛
- 「控制台」标题改为工具栏内水平 + 垂直居中
- 卡片圆角统一 12.5，分组 / 按钮同步收到原来的 85%
- USB 卡「当前没有 USB 设备」与说明文字提亮（实色底上原来看不清）
- 新增 `scripts/bump.sh`：一条命令改齐 plist + README 版本号

### v0.7.0

- **左栏视觉重做**：四张卡片换成 iOS 系统色实色渐变（Teal→Mint / Purple→Indigo / Green / Pink），
  去掉玻璃材质与白蒙版，文字统一白色、按钮白底黑字，外发光收小
- 右栏三个分组改 crisp 渲染 + 1px 边框，与运行日志框统一
- 隐藏标题栏文字（Dock 名称不受影响）；品牌行改「图标 + Scrcpy Desk + 黑底白字胶囊」
- 「当前画质」卡新增帧率胶囊（不限帧率 / 30FPS / 60FPS）
- 修：设备重新连上后，底部提示与「局域网探测」状态行仍停在「可能息屏」，界面自相矛盾
- 修：设备连上后，探测列表里残留的旧 IP / 端口不通的死行不被清理
- 已连接时按钮显示「重新探测」，减少误点

### v0.6.0

- **彻底排除虚拟网络**：网卡识别改用 `getifaddrs` 标志位，跳过 `IFF_POINTOPOINT`（Tailscale / WireGuard / OpenVPN）；
  只扫真实网卡所在的 /24，探测 socket 还会绑定源地址，防止流量被 VPN 接走导致「整段端口都开着」
- 探测候选上限 5 台，列表同样截断，异常时不会刷出几百行
- 编码/帧率那一行改成随窗口自适应变宽；最小窗口宽度 940 → 1010，保证开关文字不被挤掉
- 左上角品牌图标换成 app 自身图标（纯白圆角块，无描边），鼠标悬停有弹性缩放；移除右侧版本号胶囊

### v0.5.0

- **有线兜底**：无线不可用时自动改走 USB 投屏，判断依据是拿不到 wlan0 地址 / 与 Mac 不同网段 / connect 失败
- **启动即识别型号**：启动和轮询发现新设备时各读一次 `getprop`，写入 `known.json`
- **设备行显示品牌 + 型号**（HUAWEI ABR-AL00），USB 卡同步
- **息屏提示**：设备失联或扫到端口却连不上时，底部提示「手机可能已息屏，点亮屏幕后重试」
- **窗口布局重做**：1040×700（比 4:3 更扁）；「设备」与「无线」合并、同 IP 不再重复出现、探测列表按需展开
- 标题栏统一底色并在下方加分割线；左栏可滚动但默认一屏放下
- 关于卡改粉紫风格、文字深灰近黑；日志框底边与左栏对齐
- 修：停止投屏后按钮卡在「停止投屏」（进程退出回调丢失）
- 修：启动瞬间闪一下滚动条（改为首帧即目标尺寸）

### v0.4.1

- README 重写：截图、安装走 Release 产物、系统要求、致谢 scrcpy
- 新增 GitHub Actions：推 tag 自动构建并上传 `ScrcpyDesk-macos-arm64.zip`
- 侧栏「清除 IP 记录 / 重置 App」等宽平分
- 脚本移除本机绝对路径

### v0.4.0

- 局域网探测：两轮扫描（600ms 快扫 → 1.5s 慢扫），带阶段文字与进度条
- mDNS 发现（`_adb._tcp`），未连接也能拿到 adb 序列号
- 连上后抓取品牌/型号/Android 版本/序列号，按序列号缓存进 `known.json`
- 多设备：一律不自动连，列出清单由用户点选；未选定前左上角不显示 IP
- 投屏目标：多台在线时可选设备
- 每 2 秒轮询 + TCP 存活校验：手机消失/关机后 2 秒内状态归位
- 插上数据线自动触发「探测 IP 并切无线」，USB 状态归到第二张卡
- 自绘 3pt 淡色滚动条，实时跟随滚动
- 新增「重置 App」（带确认框）
- 图标改为纯黑白（无灰边、无半透明层）

### v0.3.0

- 全部 adb 操作移出主线程（消灭彩虹圈）
- 局域网扫描 + 记录与实时状态区分
- 合并重复入口、USB 探测去歧义、补亮屏提示

### v0.2.0

- 液态玻璃分段控件、Surge 风格两栏布局
- 画质参数持久化、运行日志落盘

### v0.1.0

- 首个可用版本：USB 读 IP → 切无线 → 启动投屏

---

## 许可

- 本项目（GUI 外壳、脚本、图标）：MIT，见 [LICENSE](LICENSE)
- 内嵌的 scrcpy / scrcpy-server：Apache-2.0，© Romain Vimont
- 内嵌的 adb：来自 Android SDK Platform Tools，按 Google 的许可分发

scrcpy 的许可与版权声明随二进制一并分发，请勿移除。