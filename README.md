# Scrcpy Desk

**v1.5.3** · macOS 上的 scrcpy 无线投屏控制台

把日常用 scrcpy 的那套命令行（插线读 IP → 切无线 → 调画质 → 投屏）包成图形界面，点两下就能用。
自用工具，不联网、不统计、不自动更新。

![Scrcpy Desk 主界面](docs/screenshot-v1.2.0.png)

## 这是什么

手机插一次线，它自动读出手机的 Wi-Fi IP、切到无线调试，之后**拔掉线也能投屏**。

它只做「调度」这一层：探测设备、记住上次那台、拼参数、起进程、显示日志。
**画面解码、控制、音频全部由 [scrcpy](https://github.com/Genymobile/scrcpy) 负责**，投屏画面是 scrcpy 自己的原生窗口，不是嵌在网页里的。

---

## 下载与安装

先确认芯片：`uname -m` → `arm64` 用第一段，`x86_64` 用第二段。

**Apple Silicon（M 系列）**

```bash
curl -L -o ScrcpyDesk.zip \
  https://github.com/xitihangto/scrcpy-desk/releases/latest/download/ScrcpyDesk-macos-arm64.zip
unzip -o ScrcpyDesk.zip -d /Applications
open /Applications/ScrcpyDesk.app
```

**Intel**

```bash
curl -L -o ScrcpyDesk.zip \
  https://github.com/xitihangto/scrcpy-desk/releases/latest/download/ScrcpyDesk-macos-x86_64.zip
unzip -o ScrcpyDesk.zip -d /Applications
open /Applications/ScrcpyDesk.app
```

**为什么用 `curl` 而不是浏览器**：浏览器下载会给文件打上 `com.apple.quarantine` 隔离标记，而这个 app 是自签名、没走 Apple 公证，双击会被 Gatekeeper 拦。`curl` 不打这个标记。

已经用浏览器下过了？补一条命令即可：

```bash
xattr -dr com.apple.quarantine /Applications/ScrcpyDesk.app
```

> 一般不需要 `sudo`：App 拖进「应用程序」后属主就是你，普通用户即可改属性。
> 如果报 `Operation not permitted`（比如你是用 `sudo cp` 装进去的，文件属主是 root），
> 那就前面加 `sudo` 再执行一次。

**校验（可选）**：同目录下有 `.sha256` 文件，`shasum -a 256 -c ScrcpyDesk-macos-arm64.zip.sha256` 可校验完整性。

---

## 使用须知（先看这里）

> [!IMPORTANT]
> ## ⚠️ 建议尽量别开 VPN（尤其是「全局代理 / TUN 模式」类的 VPN）
>
> **很多 VPN（如闪连、Clash、Surge 的 TUN 模式等）会劫持整个局域网网段**——
> 对网段里**每一个不存在**的 IP 都回 SYN-ACK，伪装成"端口全开"。
>
> 表现就是：**扫描时明明没几台设备，却显示几十上百台"僵尸设备"**，
> 或者**你自己的设备反而扫不到 / 连不上**。
>
> **所以建议：扫描 / 投屏期间尽量别开 VPN。**
>
> **如果一定要开，也没关系——只要你自己测一下：开着 VPN 时局域网扫描和投屏都正常，
> 那就可以继续用。**
>
> ### 👉 如果开着确实影响了（扫不到设备、连不上、投屏断），那就只能先关掉 VPN 再投屏。
>
> 本程序已内置僵尸网段拦截（一个 /24 里命中超过 200 个就整段丢弃）做兜底，
> 但这只是补救，不能替代"自己测一下是否受影响"。
> 僵尸网段清单**只在本次运行内存里有效，关闭 App 即释放**（不落盘）：万一开着 VPN 时
> 误判了真实网段，关掉 VPN 并重启 App 就能恢复扫描，不会被永久跳过。
> 若真实局域网整段被僵尸命中，App 会弹出提示并正常关闭；关掉 VPN 后重新打开即可。

> [!WARNING]
> **有线投屏不要用「仅充电」模式**，请在手机通知栏把 USB 用途改成 **「传照片」或「传文件」**。
>
> 实测同一台手机、同一根线、同样电量：**仅充电模式 5 分钟内必断，传照片模式 24 分钟零中断**。
> 原因是仅充电模式下系统会把 USB 链路降权、允许挂起，而低电量时充电电流大又会压低电压，数据信号余量随之变小。

其他几条：

- **手机要解锁并保持亮屏**：锁屏后系统会限制 Wi-Fi，扫描扫不到、连接也会断（app 里勾「保持唤醒」可减少锁屏）
- **手机和 Mac 要在同一个 Wi-Fi**（同一个 /24 网段），访客网络、跨网段都不行
- **切换 USB 用途会让设备重新枚举**：那一下 adb 会掉一次，属正常，连好之后再开始投屏
- **投屏时别去动数据线**：接口松动是大流量投屏掉线的头号原因，原生线或做工扎实的线优先
- **第一次必须插一次线**：HarmonyOS 和部分国产 ROM 没有「无线调试」开关，只能靠 USB 执行一次 `adb tcpip 5555`

---

## 怎么用

### 单台设备（主要用法）

1. 手机用数据线连上 Mac → app **自动**读出 Wi-Fi IP，写入记录并切到无线调试
2. 拔掉数据线，设备栏那一行右侧亮起 `WIFI 在线`，左侧「当前投屏方式」显示 `WIFI（无线）`
   —— 地址只显示 IP，**不带端口号**（`:5555` 对普通人没意义，还容易和 IP 末位看混）
3. 选好画质 → 点「启动投屏」

### 多台设备

局域网里有两台以上开启 adb 的设备时，app **不会**替你自动选：

- 「设备」分组列出每一台，每行有「选用」按钮
- 「局域网探测」会报出品牌、市场名、序列号、Android 版本；未授权设备标「未授权」并提示去手机点「允许 USB 调试」
- 你点选之前，「当前投屏方式」卡显示「请在右侧设备栏选择投屏设备」，「启动投屏」按钮保持禁用

识别靠连上后读 `getprop`（品牌 / 型号 / 市场名 / Android / 序列号，按序列号缓存）。
**设备身份只认序列号**，IP 只用来 `adb connect` —— 同一台设备换了 IP 也不会裂成两行。

---

## 常用快捷键

投屏窗口用 **左 Alt** 作为修饰键（scrcpy 的 MOD）：

| 快捷键 | 作用 |
|---|---|
| `Alt + F` | 切换全屏 |
| `Alt + H` | 回桌面 |
| `Alt + B` | 返回 |
| `Alt + S` | 多任务 |
| `Alt + P` | 电源键（熄屏 / 亮屏） |
| `Alt + O` | 关闭 / 打开手机屏幕（不影响投屏） |
| `Alt + ↑ / ↓` | 音量加 / 减 |
| `Alt + ← / →` | 屏幕左旋 / 右旋 |
| `Alt + Shift + ← / →` | 水平翻转画面 |
| `Alt + Shift + ↑ / ↓` | 垂直翻转画面 |

「保持唤醒」= `--stay-awake`，投屏期间不让手机自动锁屏；「启动即熄屏」= `-S`，连上后立刻关掉手机屏幕，画面照常传输。

---

## 系统要求

| 项 | 要求 |
|---|---|
| 芯片 | Apple Silicon 或 Intel（两个独立安装包，各自内嵌对应架构的 scrcpy） |
| 系统 | **macOS 15+**（用到了 `onScrollGeometryChange` 等新 API） |
| 手机 | Android 5.0+，能开 USB 调试；需先插一次线 |
| 其他 | 无需安装 adb / scrcpy，全部内嵌 |

**关于 Intel Mac**：v0.9.0 起支持，发布独立安装包。x86_64 包是在 Apple Silicon 上交叉编译的，用 Rosetta 跑过一轮（能启动、能识别设备），**没有在真 Intel 机器上实测过**，遇到问题欢迎提 issue。

---

## 常见问题

**扫不到设备**
先确认：手机已解锁、亮屏、和 Mac 在同一个 Wi-Fi、开着 USB 调试。锁屏是最常见的原因。

**扫得到但连不上**
手机大概率锁屏了。解锁后点「连接」或「重新探测」。

**投屏几分钟后自己断了**
- 如果你在有线模式且 USB 用途是「仅充电」→ 改成「传照片 / 传文件」（见上方须知）
- 如果是无线且 Wi-Fi 不稳定 → 建议插线；USB 链路和 Wi-Fi 完全独立，Wi-Fi 掉了不会影响 USB 投屏

**Wi-Fi 断了再打开，为什么没自动连？**
会自动连，而且不用等：app 每 2 秒轮询一次，掉线的无线设备每轮都重连一次。
**纯 USB 设备掉线后**，app 还会每 2 秒主动扫一遍本机网段找它（因为它从没走过 Wi-Fi，adb 不会凭空去连）。

**提示「已损坏」或打不开**
用 `xattr -dr com.apple.quarantine /Applications/ScrcpyDesk.app` 去掉隔离标记（见上方安装说明）。
若提示 `Operation not permitted`，说明 App 的属主不是当前用户，改用 `sudo xattr -dr com.apple.quarantine /Applications/ScrcpyDesk.app`。

---

## 已知限制

- **必须插线一次**：HarmonyOS / 部分国产 ROM 没有「无线调试」开关，只能靠 USB 执行 `adb tcpip 5555`；手机重启后 5555 失效，需要再插一次
- **扫描要解锁 + 同一 Wi-Fi**：锁屏时首包可能很慢（所以 TCP 探测给到 600ms 超时）；跨网段、访客网络扫不到
- **仅 macOS 15+**
- **未签名公证**：自用工具，没有 Apple 开发者证书
- **纯血鸿蒙（HarmonyOS NEXT）不支持**：没有 `app_process` / APK 运行时，scrcpy-server 起不来；连接层是 hdc 不是 adb。HarmonyOS 4.x 及更早（Android 底子）不受影响
- **虚拟网卡一律不扫描**：Tailscale / WireGuard / 虚拟机网卡（UTM、VMware、VirtualBox、ZeroTier）全部排除，这是故意的
- **不做多设备同时投屏**：一次只投一台
- **不做投屏中途切换链路**：换链路必须重启进程，会有 0.5~2 秒黑屏
- **电视（Android TV）的 adb 会"休眠"**：部分电视长时间没有 adb 活动后，`adb devices` 还能看到它（端口在），但连上去是 `offline`——不是网络断，是电视端的 adbd 被省电机制挂起。手动在电视「开发者选项」里关开一次「USB 调试」（或重启电视）即可恢复。这是电视系统行为，程序没法远程唤醒（offline 时连 shell 都进不去）
  - 补充：adbd 半死时，**不同平台的 adb 判定不一致**——可能一台显示 `offline`、另一台显示 `device` 但投屏照样失败。**`device` 状态不代表真能用，以实际能不能投屏为准**。

---

## 功能一览

| 能力 | 说明 |
|---|---|
| 设备状态 | 解析 `adb devices -l`，每 2 秒轮询；手机关机 / 断网后状态自动归位，**行位置固定不换位** |
| IP 探测 | 插线后自动从手机 `wlan0` 读真实 IPv4，写入记录并 `adb tcpip 5555` + `adb connect` |
| 无线重连 | 掉线的无线设备每 2 秒重连一次；连上先比对序列号，不是上次那台立刻断开 |
| 纯 USB 复活 | 纯 USB 设备掉线后，每 2 秒主动扫本机网段找它，找到就用 WiFi 身份认回来 |
| 局域网探测 | 纯 TCP 扫本机 /24（单轮 600ms 超时），带阶段文字与进度；僵尸网段整段跳过 |
| 型号识别 | 品牌、市场名（如 HUAWEI P50）、代号、Android 版本，按序列号缓存 |
| 多设备 | 多台在线时一律不自动选，列表点选；**只有一台在线时自动选中它**（不写「已选」标记） |
| 投屏目标 | 严格认你最后手选的那台；找不到就直说不可用，**绝不换一台投** |
| 有线兜底 | 无线走不通时自动走 USB 投屏，仍是同一个按钮 |
| adb 自愈 | 每轮轮询最前面做一次轻量探测；自己的 adb server 僵死时自动重启并把设备连回来 |
| 只认真实网口 | 用系统硬件网口白名单 + 名字黑名单，虚拟网卡绝不会被扫 |
| 画质参数 | 分辨率 / 码率 / 编码 / 帧率 / 静音 / 全屏 / 保持唤醒 / 启动即熄屏 |
| 运行日志 | scrcpy 实时输出，同时落盘，每条带时间戳 |
| 稳定性保护 | 投屏期间只读状态观察照常；端口探测 + disconnect、自动重连、`adb tcpip` 等主动操作一律跳过（这部分踩过坑，见 CHANGELOG） |
| 内嵌二进制 | scrcpy / adb / scrcpy-server / 图标全部打进 app 包 |

---

## 数据存放

全部在本机，不上传任何东西：

| 路径 | 内容 |
|---|---|
| `~/Library/Application Support/ScrcpyDesk/settings.json` | 画质参数 |
| `~/Library/Application Support/ScrcpyDesk/last.log` | 运行日志（超过 512KB 自动裁剪） |

**设备信息一律不落盘**（名、型号、SN、IP 只在内存里，重启即清空）。
**僵尸网段清单也不落盘**：只在内存里、仅本次运行有效，关闭 App 即释放（重置 App 也会清空）。
旧版本留下的 `device.json` / `known.json` / `zombie_prefixes.json` 会在启动或重置时被清掉。
app 内「重置 App」会清掉以上全部（唯一保留 app 自身位置 / 路径设置）。

---

## 更新日志

完整历史在 **[CHANGELOG.md](CHANGELOG.md)**。

最近版本：

- **v1.5.3** — VPN 弹窗新增「使用USB」仅 USB 模式（仅本次运行有效、不落盘）：踢出全部无线设备并关闭所有 WiFi 相关功能，只保留 USB 设备；控制台标题在仅 USB 模式下显示「控制台（仅USB模式）」
- **v1.5.2** — 僵尸网段清单改为仅本次运行内存有效（不落盘，旧遗留文件启动清理）；真实局域网 /24 命中 >200 时弹出最高优先级 VPN 提示（模糊背景），点「知道了」走正常退出；新增 `--demo-vpn-warn` 演示参数
- **v1.5.1** — 修复画质参数分段控件（分辨率 / 码率 / 编码 / 帧率）从左往右切换时旧选中文字先变灰、动画末尾才突然变细的闪现
- **v1.5.0** — 轮询 USB 检查收口为一条串联管线；USB 插上拿到 SN 即上屏、WiFi 三要素满足同帧乐观双上屏并锁定；每 2 秒并行网段扫描，读到真实 SN 的新设备自动加一行（改 IP 可救回，读不到真实 SN 下一轮再试、不设冷却）；移除独立自动重连/掉线复查/退避重试
- **v1.4.0** — 离线设备右侧类别图标替换为红色斜杠（电视 `tv.slash` / 手机 `iphone.slash`），左栏与零设备兜底改用 `circle.slash` 占位；2 号卡开关圆饼左右边距与上下一致；已选胶囊「点击取消选择」冒泡延迟 0.5s → 0.2s
- **v1.3.0** — 扫描期 USB 设备提前做 Wi-Fi 三要素预检并乐观上屏（假识别补试一次、首帧后第一轮保护轮询静默不踢）；扫描 connect 重试收紧为 1 次 × 2 秒；画质参数标签收窄；扫描耗时毫秒级 debug
- **v1.2.2** — 修复旧 SDK 构建的发布包标题栏与主体之间多出空隙 / 两条横线：自绘标题栏高度改为读窗口真实标题栏高度，并关闭系统分隔线
- **v1.2.1** — 清理 app 包内冗余文件：不再打包安卓机器人 `bin/icon.png`、重复的 `Resources/icon.png` 与约 7MB 的 dSYM（包体约 38M → 31M）；README 更新网段/切换链路说明
- **v1.2.0** — 投屏期间照常维护在线状态两拍确认（仅跳过 USB→Wi-Fi 主动探测），断 Wi-Fi 可正常识别恢复；修复 already connected 假连接；adb 改用官方 5.0.1 自带 37.0.1（与 scrcpy 同包同构建）；投屏方式开关图标选中侧原色、未选中侧 85% 白
- **v1.1.3** — 在线状态两拍确认与 USB 双条件；设备栏日志按上屏行差异同帧输出，真·无设备落 `😐 暂未探测到设备`；初始化与重新探测合并唯一总流程，重新探测先过健康闸门并作废旧自动重连任务
- **v1.0.9** — 多设备（≥4 台）窗口外框不再增高，改为右栏内部滚动、日志框固定为「2 台时」高度；底部留白吸底（两端一致，纯留白无边框）；修「重新探测吞设备」与离线行顺序不定；「发现 N 台」逐台显示、只数真正连上并读到序列号的设备；滚动条微调
- **v1.0.8** — USB 设备随扫描结果一起上屏；非扫描时段设备栏只更新不新增；修设备名重复品牌（「HUAWEI HUAWEI P50」）导致的设备名跳变；自动重连成功后先核对序列号
- **v1.0.7** — 初始化改为「预热 3 秒 + 扫描识别」（复用预热结果）；僵尸网段按 /24 落盘、重新探测不再判；转圈改 Core Animation 不再卡；离线行按 SN+IP 双重去重；掉线 1~2 秒响应并自动重连；启动/退出硬清理 adb server；慢扫描改 `--slow-scan=N` 参数
- **v1.0.6** — 僵尸网段拦截；扫描纯 TCP；固定流程；N 只增不减；选中/在线纳入总参数
- **v1.0.2** — 修复初始化扫描行与设备行同时出现；初始化清空记录；状态文案兜底；超时拆分
- **v1.0.0** — 左栏滚动条修复；探测前断开旧连接；识别超时 2 秒；快捷按钮 80% 高度 + 悬停描边
- **v0.10.9** — 三段式探测 + 彩色流动进度条；三态统一；投屏日志用户化；移除自动重连
- **v0.10.8** — 移除局域网分组；已选胶囊彩流边框；快捷提示粉色居中；高度动画
- **v0.10.7** — 1 号卡改为设备具象化；探测入口收敛；局域网纯展示；快捷操作改弹窗
- **v0.10.6** — 新增快捷操作工具条（发按键、横竖切换、带快捷键提示）
- **v0.10.5** — 禁用按钮更清楚；关于卡片排版重做；USB 文案与 Windows 版统一
- **v0.10.4** — 投屏窗口专属图标；区分「线掉了」和「adb 掉了」；日志加时间戳
- **v0.10.3** — Wi-Fi 掉线可自动重连；修复设备行被拆成两行
- **v0.10.2** — 投屏期间不再做任何网络探测（修掉“看着看着自己断”）

---

## 先感谢 scrcpy

这个 app 里**一行投屏代码都没有**。画面、音频、控制、编解码全部来自 [scrcpy](https://github.com/Genymobile/scrcpy)——由 **Romain Vimont（[@rom1v](https://github.com/rom1v)）** 开发和维护，Apache-2.0 许可。

Scrcpy Desk 做的只有一件事：把 `adb` 探测、`tcpip 5555`、`connect`、参数拼接这些琐碎步骤包成点击操作。所有真正的功劳都属于 scrcpy 和 adb；如果这个工具好用，请先去给 [scrcpy](https://github.com/Genymobile/scrcpy) 点 star。

> 本项目内嵌的 `scrcpy` / `scrcpy-server` / `adb` 二进制均来自上游官方 release，未做任何修改。

---

## 项目结构

```
ScrcpyDesk/
├── Sources/ScrcpyDesk/
│   ├── ScrcpyDeskApp.swift   # @main、窗口、退出时清理子进程
│   ├── ContentView.swift     # 界面、GlassPanel / GlassSegmented / 液态玻璃片
│   ├── AppModel.swift        # 状态机：设备解析、IP 探测、多设备选择、投屏、持久化
│   ├── MDNSProbe.swift       # NWBrowser 订阅 _adb._tcp
│   ├── USBProbe.swift        # IOKit：设备是否还在 USB 总线上
│   ├── ThinScroll.swift      # 自绘细滚动条（3pt）
│   ├── LocalNetwork.swift    # 本机网卡 / 网段 / 端口探测
│   ├── Shell.swift           # 子进程执行（带超时）与流式输出
│   └── Tools.swift           # 内嵌二进制的定位
├── Resources/                # Info.plist、AppIcon.icns、icon.png
├── design/                   # 图标生成脚本与预览
├── scripts/                  # fetch-scrcpy / build / install / bump / check-readme
├── docs/screenshot-v1.2.0.png
└── .github/workflows/        # tag 推送时自动构建并上传 release 资产
```

## 从源码构建

```bash
git clone https://github.com/xitihangto/scrcpy-desk
cd scrcpy-desk

scripts/fetch-scrcpy.sh --download                 # 拉 arm64 的 scrcpy 到 vendor/arm64
scripts/build.sh                                   # 默认 arm64
scripts/fetch-scrcpy.sh --arch x86_64 --download   # Intel 包所需
scripts/build.sh --arch x86_64
scripts/install.sh                                 # 装到 /Applications
```

> 每次编译后的固定收尾：先优雅退出旧实例（`osascript -e 'tell application "ScrcpyDesk" to quit'`，不强杀）→
> `scripts/install.sh` → `open -a /Applications/ScrcpyDesk.app` 打开。

二进制不进仓库（`vendor/` 与 `dist/` 已 ignore），所以**必须**先跑 `fetch-scrcpy.sh`，否则打包出来是个空壳。

调试参数（主要给自己用）：

| 参数 | 作用 |
|---|---|
| `--demo-two` | 演示模式：2 台模拟设备，真实 adb 与写盘全部禁用 |
| `--measure` | 把视口 / 内容高度写进日志 |
| `--auto-launch` | 启动后直接投屏 |
| `--allow-virtual-nic` | **仅调试**：放行虚拟网卡（虚拟机内测试用，正式使用不要带） |

---

## 遇到问题？把日志发给我

**「扫不到手机 / 连不上 / 投屏中断」这类问题，单看截图没法定位，需要日志。**

1. 打开 **访达（Finder）**
2. 按 <kbd>⌘ Command</kbd> + <kbd>⇧ Shift</kbd> + <kbd>G</kbd>
3. 粘贴路径，回车：

   ```
   ~/Library/Logs/ScrcpyDesk
   ```

4. 把里面的 **`debug.log`** 发给我（提 issue 或贴到对话里都行）

> `debug.log` 只记录本机与设备之间的连接过程，不含任何个人信息。
> 手机名 / 型号 / IP 会出现在里面，介意的话可以把这几项打码。

### 常见：扫不到设备

- **要求手机和电脑在同一个 `/24` 网段**
  （通俗说法：**IP 地址前三段相同**，例如都是 `192.168.1.xxx`；如果分别是192.168.1.xxx和192.168.2.xxx 就无法探测更无法投屏）
- 当前版本**只扫描 `/24` 网段**。`/16`、`/8` 这类大网段（大公司内网）不支持——
  一台手机配一个家用路由器就是 `/24`，几乎不会遇到这个限制。
- 如果日志里出现「跳过」字样（如网卡被过滤、网段不是 `/24`），那就是原因所在。

---

## 许可

Apache-2.0。内嵌的 scrcpy / adb 同样遵循各自上游许可。
