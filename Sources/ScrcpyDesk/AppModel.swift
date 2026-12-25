import Foundation
import SwiftUI
import AppKit

extension Notification.Name {
    /// 重置 App 后请求把窗口恢复成默认大小
    static let scrcpyDeskResetWindow = Notification.Name("ScrcpyDeskResetWindow")
}

// MARK: - 数据模型

/// 显示名的**唯一**拼法（与 Windows 端 composeDisplayName 规则一致）：
/// market 优先 —— 已带品牌就直接用，不带品牌则补上 brand；
/// market 为空退回 brand + model；全空返回 fallback。
///
/// 以前这里有六处各拼各的，其中「扫描确认无线设备」那一处漏了去重，
/// 会把 brand「HUAWEI」+ market「HUAWEI P50」拼成「HUAWEI HUAWEI P50」，
/// 上屏那一帧先显示错名、约 1 秒后才被后续识别纠正 —— 表现为设备名跳变。
func composeDisplayName(brand: String, model: String, market: String, fallback: String) -> String {
    let mk = market.trimmingCharacters(in: .whitespaces)
    let br = brand.trimmingCharacters(in: .whitespaces)
    if !mk.isEmpty {
        if br.isEmpty { return mk }
        return mk.lowercased().hasPrefix(br.lowercased()) ? mk : "\(br) \(mk)"
    }
    let parts = [br, model].filter { !$0.isEmpty }
    return parts.isEmpty ? fallback : parts.joined(separator: " ")
}

/// 界面展示用的地址：只留 IP，去掉冒号和端口。
/// 2026-12-12 用户要求：本 App 给普通人用，端口号看不懂，而且 IP 末位和 5555 连在一起容易看错。
/// 只用于「给人看的字」，内部逻辑（adb connect / 字典 key）一律继续用完整 ip:port。
func displayAddr(_ raw: String) -> String {
    let s = raw.trimmingCharacters(in: .whitespaces)
    let parts = s.split(separator: ":")
    if parts.count == 2,
       parts[0].split(separator: ".").count == 4,
       Int(parts[1]) != nil {
        return String(parts[0])
    }
    return s
}

struct Device: Identifiable, Hashable {
    let serial: String
    let state: String
    let model: String
    let isUSB: Bool

    var id: String { serial }
    var online: Bool { state == "device" }
    /// **握手状态**：设备还在 adb 列表里，只是调试服务正在重新握手 / 重新要授权。
    ///
    /// 手机插上数据线的一瞬间必然走一遍（2026-12-14 真机实测，app 全程关闭也一样）：
    /// `offline → authorizing → offline → device`，4~8 秒后自己恢复。
    /// 这期间**不当掉线处理** —— 用户定：持续握手就持续在线，不做任何掉线判定。
    /// ⛔ 只对 USB 生效：无线设备掉线有端口探测兜底，不能套这条。
    var handshaking: Bool {
        isUSB && (state == "offline" || state == "authorizing" || state == "unauthorized")
    }
    var label: String { model.isEmpty ? serial : model }
}

/// 2 号卡开关的两档：USB 有线 / WiFi 无线（2026-12-15 用户定）。
/// 第一行文案（2026-12-15 用户定）：无线 = 「WIFI（无线）」，有线 = 「USB（有线）」。
/// ⚠️ 第三行「当前设备支持投屏方式：」后面那截**保持纯英文**（见 LinkSupport.label），别跟着改。
enum LinkMode {
    case usb, wifi
    var label: String { self == .usb ? "USB（有线）" : "WIFI（无线）" }
}

/// adb server 状态（1 号卡第三行用，2026-12-15 用户定）。
/// ⚠️ 三态的语义是用户定的，别自己改：
/// · ok      —— 正常（系统绿）
/// · healing —— 恢复中（左下角那个橙黄，**真自愈专用**）
/// · stuck   —— 失去响应（系统红，别人的 server 僵死 / 自愈失败 / 投屏中不自愈 / 试满 2 次放弃）
enum ADBServerState {
    case ok, healing, stuck

    var label: String {
        switch self {
        // ⚠️ 2026-12-16 用户定：去掉端口号 5037（含它前面那个空格）。
        case .ok: return "adb server · 正常"
        case .healing: return "adb server · 恢复中"
        case .stuck: return "adb server · 失去响应"
        }
    }
}

/// 僵死修复弹窗当前阶段（2026-12-16 用户定）。
enum StuckPhase {
    case stuck      // 僵死中，等用户处理
    case cleaning   // ③「帮我清理」执行中
    case failed     // ③ 失败 —— 弹窗留着，让用户自己关
    case recovered  // 服务已恢复，倒计时自动关闭
}

/// 当前选中设备支持哪几种投屏方式（2 号卡第二行文案用）。
enum LinkSupport {
    case none        // 还没选设备
    case usbOnly     // 只有 USB
    case wifiOnly    // 只有 WiFi
    case both        // 两条链路都在

    var label: String {
        switch self {
        case .none: return ""
        case .usbOnly: return "USB"
        case .wifiOnly: return "WIFI"
        case .both: return "USB / WIFI"
        }
    }
}

/// 与 scw.sh 的 device.json 同构
struct DeviceRecord: Codable {
    var ip: String
    var port: Int
    var model: String
}

/// 连上之后抓到的真机型，按序列号缓存，下次即使没连也能显示
struct KnownDevice: Codable {
    var serial: String
    var brand: String
    var model: String
    var market: String?          // ro.config.marketing_name，比如 "HUAWEI P50"
    var android: String
    var lastIP: String
    var lastSeen: String
    var isTV: Bool? = false      // 电视判定结果（兼容旧数据，缺省 false）
}

/// 扫描结果里的一行
struct DiscoveredDevice: Identifiable, Hashable {
    var ip: String
    var port: Int
    var serial: String
    var brand: String
    var model: String
    var market: String = ""    // 市场名（HUAWEI P50），有就优先显示，没有回落品牌+代号
    var android: String
    var state: String          // 待验证 / device / unauthorized / 连不上

    var id: String { "\(ip):\(port)" }
    var addr: String { "\(ip):\(port)" }
    var verified: Bool { state == "device" }

    var title: String {
        let n = composeDisplayName(brand: brand, model: model, market: market, fallback: "")
        if !n.isEmpty { return n }
        if !serial.isEmpty { return "序列号 \(serial)" }
        if state == "unauthorized" { return "未授权设备" }
        return "未识别的设备"
    }

    var subtitle: String {
        var parts: [String] = [addr]
        if !serial.isEmpty && !title.contains(serial) { parts.append("SN \(serial)") }
        if !android.isEmpty { parts.append("Android \(android)") }
        switch state {
        case "device": break
        case "unauthorized": parts.append("需要在手机上点「允许 USB 调试」")
        case "端口未开": parts.append("端口不通，设备可能休眠了")
        default: parts.append(state)
        }
        return parts.joined(separator: " · ")
    }
}

/// 扫描阶段「插着 USB 且有可用 WiFi」的候选（2026-12-19 用户定）。
/// 三要素（WiFi 已开且已连 + wlan0 有 IP + 与电脑同网段）满足就记录并乐观上屏，
/// connect 失败与否都不影响上屏；扫描期试一次 connect，假识别期再试一次。
private struct USBWifiCandidate {
    let sn: String
    let usbSerial: String
    let ip: String
    let port: Int
    let brand: String
    let model: String
    let market: String
    let android: String
    let isTV: Bool
    var connected: Bool
}

struct Prefs: Codable {
    var maxSize: String = "1920"
    var bitrate: String = "8M"
    var fps: String = "0"
    var codec: String = "h264"
    var noAudio: Bool = false
    var fullscreen: Bool = false
    var stayAwake: Bool = true
    var turnScreenOff: Bool = false
}

private enum Timeout {
    static let adbShort: TimeInterval = 2
    /// **启动 / 退出清理专用**（kill-server / start-server）。
    ///
    /// ⚠️ 不能用 `adbShort`（2 秒）：2026-12-14 在 Windows 真机实测，启动时机器正忙，
    /// kill-server 要 2.3 秒、start-server 要 5.3 秒 —— 2 秒会被截断。
    /// mac 现在的预热稳定在 4.79 秒，这两步也正好卡在 2 秒边缘，机器再忙一点就会被截断。
    /// 与 Windows 端 `ResetServer` / `ShutdownServer` 的 8 秒对齐。
    static let adbStartup: TimeInterval = 8
    static let adbConnect: TimeInterval = 6
    static let adbDevices: TimeInterval = 5      // adb devices 基础查询，太短会被截断出脏数据
    static let adbProbe: TimeInterval = 3        // 识别阶段单台设备探测
}

// MARK: - 主控制器

final class AppModel: ObservableObject {
    // 设备与记录
    @Published var devices: [Device] = []
    /// 本轮投屏（从点「启动投屏」起，含自动换编码重试）里**已经失败过**的编码档。
    /// 换档时排除它们 —— 设备可能「清单里列了但实际不可用」，不排除就会无限重试同一个。
    private var failedCodecs: Set<String> = []
    /// 本轮失败时 scrcpy 打出的「List of video encoders」解析结果（空 = 没解析到 → 退回固定优先级）。
    private var listedCodecs: Set<String> = []
    /// 兜底链给的**一次性**编码覆盖（不落盘）。nil = 按用户偏好 prefs.codec 投。
    /// ⚠️ 2026-12-16 用户定（测试报告）：兜底落到 **h264 / h265**（界面有的那两档）时，
    ///    **界面选中态要自动转移过去并落盘** —— 否则界面显示的编码和实际投的不一致。
    ///    vp8 / vp9 / av1 界面没有对应档位，**不写回偏好**，仍然只走这里。
    private var codecOverride: String?
    /// 最近一条错误是否来自编码器创建失败（用来区分「不支持编码」和「真掉线」）
    private var lastErrorWasCodec = false
    /// 本轮实际用的编码档 / 设备 SN / 起始时间 —— 收尾时判断「是否真的投成功了」
    private var runCodec = ""
    private var runSN = ""
    private var runStartedAt = Date()
    /// 本轮是否走了「该设备只能用某兜底编码」的落盘记录（走了就不再往下降）
    private var runFromRecord = false
    /// 每次 startScrcpy 自增：延迟 1 秒的「✅ 投屏已启动」靠它确认自己还属于当前这一轮
    private var runToken = 0
    /// 落盘记录：**只能走兜底编码的设备**（SN → 编码档）。下次投屏直接用它，不用再白等一次失败。
    private var codecPins: [String: String] = [:]

    /// 本 app 提供给 scrcpy 的编码档，按**换档优先级**排列（2026-12-16 用户定）。
    ///
    /// ⚠️ 界面只给 H.264 / H.265 两档（选择过多不是好事）；其余三档**纯后台兜底**，
    ///    只有前面全都不行时才会用到 —— scrcpy 5.0.1 的 `--video-codec` 本来就支持这五个。
    ///
    /// 顺序理由：
    ///   h265  效率最高，用户偏好里就有它；
    ///   h264  兼容性之王，设备端硬编 + 电脑端硬解都有（实测电视上它才是最优解）；
    ///   vp8   老设备 / 盒子友好，用户原定顺序里它是第一个兜底；
    ///   vp9   效率接近 H.265，但电脑端硬解不如 H.264/H.265 普遍；
    ///   av1   效率最好但设备端硬编极罕见、软编极慢 —— 只当最后一道保险。
    static let appCodecs = ["h265", "h264", "vp8", "vp9", "av1"]

    /// 这条输出是不是"编码器创建失败"（设备不支持该编码）。
    /// 只认 scrcpy 明确说的这两类，避免把真断线误判成编码问题。
    static func isCodecFailure(_ line: String) -> Bool {
        line.contains("Could not create default video encoder")
            || line.contains("Failed to initialize video/")
    }

    /// 编码档的展示名。界面上只会出现 H.264 / H.265，其余三档只在日志里出现。
    static func codecLabel(_ raw: String) -> String {
        switch raw {
        case "h265": return "H.265"
        case "vp8":  return "VP8"
        case "vp9":  return "VP9"
        case "av1":  return "AV1"
        default:     return "H.264"
        }
    }

    /// 换编码重试：**只打一行**，3 秒后自动重投。
    /// （原版每秒刷一行 + 等 5 秒，2026-12-16 用户定：太啰嗦，改成一行、3 秒。）
    private func retryWithCodec(failed: String, next: String, seconds: Int) {
        append("⚠️ 这台设备不支持 \(Self.codecLabel(failed)) 编码，\(seconds) 秒后改用 \(Self.codecLabel(next)) 重试")
        codecOverride = next
        // ── 界面自动转移（2026-12-16 用户定，测试报告）──
        // 兜底落到界面有的那两档（h264 / h265）时，**偏好跟着改过去并落盘**：
        // 否则界面显示的编码和实际投的不一致，下次启动还要白等一次失败。
        // vp8 / vp9 / av1 界面没有对应档位，**不动 UI** —— 那三档只走 codecOverride + codecPins。
        if next == "h264" || next == "h265" {
            main { [weak self] in
                guard let self, self.prefs.codec != next else { return }
                self.prefs.codec = next      // didSet 会落盘
            }
        }
        let token = runToken
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(seconds)) { [weak self] in
            // 期间用户又点了一次投屏 / 已经在投了 → 这次重试作废
            guard let self, self.runToken == token, !self.running else { return }
            self.startScrcpy(isRetry: true)
        }
    }
    @Published var record: DeviceRecord?
    @Published var log: [String] = []
    @Published var busy = false
    @Published var running = false
    @Published var mirroringOverUSB = false       // 本次投屏走的是有线还是无线

    /// 2 号卡「投屏方式」开关（2026-12-15 用户定的改版）。
    /// **默认无线、且不落盘** —— 每次开 app 都从无线起步（本 app 以无线投屏为初衷）。
    /// adb server 三态（1 号卡第三行）。只在确诊僵死 / 开始自愈 / 恢复这三处改，
    /// 平时恒为 .ok —— 用户明确「后台怎么样不必让用户全知道」，所以这一行平时是绿的。
    @Published var adbServerState: ADBServerState = .ok

    // MARK: 别人的 server 僵死 · 修复弹窗（2026-12-16 用户定，设计稿 v0.10）
    //
    // ⛔ 三条红线：绝不无感自发执行 / 授权只对本次生效（勾选不落盘、不记忆）/
    //    先摆事实（进程名 + 进程号 + 路径 + 完整命令）再让用户勾。
    // 弹窗只挂在「别人的 server」这一支；投屏中不弹；试满 2 次（自己的 server）也不弹。
    @Published var stuckDialogShown = false
    @Published var stuckPhase: StuckPhase = .stuck
    @Published var stuckPID: Int32? = nil
    @Published var stuckPath = ""              // 完整路径；空 = 拿不到
    @Published var stuckDetectedAt: Date? = nil
    @Published var stuckRecoveredAt: Date? = nil
    /// ③「帮我清理」是否由 app 代执行过。
    /// 用来区分「③ 成功恢复」（按钮变绿「清理成功」）与「① 用户自己清理后恢复」（按钮保持「帮我清理」）。
    /// ⚠️ 任何恢复都要出绿色胶囊「已恢复端口响应」—— 不限于 ③（2026-12-16 用户定）。
    @Published var stuckCleanedByApp = false
    @Published var stuckCountdown = 3
    /// 本轮僵死是否已经弹过 / 已被用户关掉 —— 防频繁弹起（服务恢复后才重置）
    private var stuckRoundDone = false
    /// 端口释放后补起 adb server 失败、已把僵死标志还原过一次（与 win 对齐）。
    /// ⚠️ 必须有这道闸：还原会把 `stuckRoundDone` 重新置真，下一轮轮询探到端口还是空的
    ///    就会**再收口一次 → 再补起 → 再失败 → 再还原**，变成每 2 秒一圈的死循环。
    ///    置真后本轮不再自动收口；服务若被别的 adb 客户端拉起来，探到 alive 照常复位；
    ///    新一轮僵死弹窗时也会清掉。
    private var stuckReleaseGaveUp = false
    /// 初始化前的闸门拦下过（别人的 server 占着 5037 且不回应）→ 恢复后要补做初始化
    private var initBlockedByForeign = false
    private var stuckCountdownTimer: Timer?
    @Published var linkMode: LinkMode = .wifi
    /// 点开关但该设备只支持另一种方式时，从 app 顶部下沉的提示（1 秒后自动消失）。
    @Published var linkTip: String? = nil
    private var linkTipWork: DispatchWorkItem?

    /// 手机当前的 USB 用途，例如 "ptp,adb,hdb"（传照片）、"mtp,adb"（传文件）、"hdb"（仅充电）
    @Published var usbConfig = ""
    private var lastUSBConfigAt = Date.distantPast
    private var stopRequested = false           // 是否由用户主动停止
    private var lastRunSerial = ""              // 本次投屏用的地址
    @Published var hint = "初始化中…"
    @Published var version = "?"
    /// 首次自动扫描是否已结束（结束就显示"已就绪 · 可投屏"，不管有没有扫到设备）
    @Published var booted = false
    @Published var ready = false

    // 局域网探测
    @Published var scanRunning = false
    /// 重新探测期间为 true：设备列表强制为空，直到扫描结束才填充
    @Published var redetecting = false
    @Published var scanScanned = 0
    /// 扫描结束、开始"匀速补间"后置 true：屏蔽迟到的 onProgress 覆盖进度
    private var progressLocked = false
    /// 本轮扫描开始时间（用于计算平均推进速度）
    private var scanStartAt: Date?
    /// 真实扫描进度（内部使用，不直接显示）；显示值 scanScanned 平滑追赶它
    private var rawScanned = 0
    /// 显示值首次到达 75% 的时刻（用于取"0→75% 显示耗时"）
    private var display75At: Date?
    /// 显示值进度钟是否在跑
    private var displayTickerOn = false
    /// 本轮扫描期**已真正连上并读到 SN** 的无线设备。识别阶段直接沿用，不再兜底重试。
    /// 连不上的地址一律不进这里 —— 探测行不显示它们，只由收尾那句提示承接。
    private var pendingVerified: [DiscoveredDevice] = []
    /// 真实扫描已结束、但进度条还在补到 100%（此期间 UI 仍需显示进度条）
    @Published var progressFilling = false
    /// 补间开始 0.5 秒后才显示「正在结束扫描…」（避免 75% 处文案就跳）
    @Published var showFinishingText = false
    /// 识别阶段（第三段）：进度条改为彩色渐变循环流动
    @Published var identifying = false
    @Published var scanTotal = 254
    @Published var discovered: [DiscoveredDevice] = []
    // 初始为空：app 一起来就兜底显示"正在预热，请稍后…"，不会先闪"正在扫描"。
    @Published var scanPhase = ""
    /// true = 初始化预热阶段（固定 3.5 秒）：界面只显示"正在预热，请稍后" + 满格占位进度条，
    /// 不参与总参数、不显示设备。预热结束（进入扫描）时置 false。
    // 初始 true：app 一起来界面就是"正在预热 + 满格橙色条"，不会先空 1 秒再变。
    // 非初始化的重新探测会在 runDetect 里立刻置 false。
    @Published var warmingUp = true
    @Published var targetSerial = ""          // 投屏目标（多设备时用）
    @Published var userSelectedSerial = ""    // 用户手点选定的设备，空 = 还没选
    @Published var wakeHint = false           // 设备失联/端口不通 → 很可能息屏了
    /// wakeHint 为 true 时界面底部那句提示的正文（按设备类型说话，见 unreachableTexts）
    private var wakeHintText = ""
    @Published var wiredFallback = false      // 无线不可用 → 改走 USB 有线投屏
    @Published var wiredReason = ""

    /// 快捷操作工具条（独立悬浮窗）是否可见
    /// 工具条方向：true = 竖排，false = 横排

    @Published var prefs = Prefs() {
        didSet { savePrefs() }
    }

    private var scrcpyProc: StreamingProcess?
    private var watchTimer: Timer?
    /// adb server 僵死的提示已经发过了（避免每 2 秒刷一次屏）。服务恢复后重置，
    /// 下次再僵死还能再提示。
    private var serverStuckNotified = false
    /// 上一轮轮询还没跑完（adbQueue 是串行的，定时器却每 2 秒触发一次）。
    /// 为 true 时本轮直接放弃 —— 僵死时一个任务要 6 秒，不防堆积会把队列堵死、
    /// 界面点不动（彩虹圈）。
    private var isPolling = false
    /// 自愈进行中（2026-12-13 用户定）。期间**拦截功能类按钮的点击，但按钮不禁用**——
    /// 用户不操作的话界面完全无感地过去；万一点了，日志说一声即可。
    /// 投屏参数（画质 / 码率 / 帧率）不碰 adb，照常可用。
    private var healing = false
    /// 自愈已尝试次数。上限 2 次：第 3 次还僵死就放弃、改出短文案，
    /// 免得 server 起来又僵死时无限循环重启（用户 2026-12-13 定）。
    private var healAttempts = 0
    /// 自愈期间静默常规日志（2026-12-13 用户定）：恢复过程中会重复跑
    /// 「检测到 WiFi / 检测到 USB / 有线兜底 / 列表加入设备」这些常规流程，
    /// 同一件事在日志里出现两三遍，看着像出问题了。恢复期间一律不写，
    /// 只留自愈自己的两句话。
    /// ⚠️ 用**时间戳**而不是布尔值 —— 万一恢复流程卡住，静默也会自己到期，
    /// 不会永久闭嘴。被静默的行仍进 debug.log，排查不受影响。
    private var logMuteUntil: Date?
    /// 自愈成功后的重连宽限：这段时间轮询直接跳过，设备栏保持自愈前那一帧（仍显示在线）。
    /// 不加的话会出现「自愈成功后瞬间两台全离线」——新 server 刚起、无线连接还没重建，
    /// 轮询读到空列表就把设备全标离线，1~2 秒后才连回来（闪一下）。
    private var healGraceUntil = Date.distantPast

    // ── 僵死期间记住设备栏选择（2026-12-14 用户定，与 win 逐条对齐）──
    //
    // 背景：僵死时 adb server 不回应，设备被判「离线」是**假的** ——
    // 不是设备真的走了，是 app 看不见它了。原来一看手选那台离线就清空全部标记，
    // 等服务恢复设备回来，用户得重新选一遍。
    //
    // 规则：确诊僵死那一刻（自己的 / 别人的 / 投屏中，**全都算**）拍一张快照；
    // 僵死期间 + 恢复后一段宽限内**不判掉线**；服务恢复后设备回来 → 自动还原；
    // 设备真的没回来 → 宽限过了照旧清掉（不留孤儿标记）；
    // 用户期间手动改选 / 取消 → 快照作废，**不许**拿旧的覆盖回去。
    // 快照只在内存、不落盘；重置 App / 重新探测也作废。

    /// 僵死确诊那一刻「最后选的那台」（身份 SN）。空串 = 当时无人被选中。
    private var stuckPickSN = ""
    /// 快照是否有效。false = 没拍过 / 已被用户操作作废。
    private var stuckPickValid = false
    /// 服务恢复后的一段宽限：到它之前一律不判掉线。
    private var stuckPickHoldUntil = Date.distantPast
    /// 恢复后不判掉线的宽限时长。设备重连通常几秒内完成，8 秒足够宽松。
    private static let stuckPickHoldDuration: TimeInterval = 8

    /// 重置后为 true：暂停一切自动行为（轮询、探测、自动切无线、USB 监听），
    /// 直到用户手动点「开始探测」/「连接」或重启 App
    private var autoPaused = false
    private var lastMeasureSig = ""
    private var lastUSBOnBus: Bool?          // nil = 还没测过
    private var lastUSBProbedSN = ""         // 上次跟踪的 USB 设备 SN（避免 known 顺序误报）
    private var identifiedThisSession = Set<String>()
    private var lastLoggedHint = ""
    private var identifiedSerials = Set<String>()
    /// 补识别时「连续读不到」的计数（2026-12-14 用户定）：
    /// 品牌 / 内部机型 / 市场名里任一项**连续 2 次**读不到，就不再补识别了 ——
    /// 否则每 2 秒白跑一次 getprop，永远不收敛。某一项读到了就把那一项清零（必须是「连续」）。
    /// 有 SN 就按 SN 记；SN 本身读不到时没有身份可用，就按这台设备当前的 serial 记。
    private var metaMissStreak: [String: (brand: Int, model: Int, market: Int)] = [:]
    /// 整条读取全空（**连 SN 都读不到**）时的连续失败计数（按设备当前的 serial 记）：
    /// 连续 2 次就定案，不再每 2 秒重试（用户定：SN 索性也加 2 次上限）。读到了就清零。
    private var snMissStreak: [String: Int] = [:]
    /// 已经「定案」的设备：上面任一项连续 2 次读不到，之后不再补识别。
    /// 重新探测 / 重置 App / 新一轮扫描都会清空，给设备一次重新来过的机会。
    private var metaSettled = Set<String>()
    /// 本轮新出现、**还没识别完**的设备（按总参数 key 记）。
    ///
    /// 新设备必须等机型信息拿全了再一起上屏 —— 先上屏一个退化的型号代号（ABR-AL00）、
    /// 识别完再变成真名字（HUAWEI P50），界面上就是一次「信息闪」（2026-12-14 用户复测抓到）。
    /// 固定流程的铁律是「设备栏与卡片同一帧出现、不许跳变不许闪」，这里同理。
    /// 识别完（或识别失败）就放行，放行那一刻行与「列表加入」日志同一帧出。
    private var pendingIdentify = Set<String>()
    /// 设备栏信息快照（调试用）：内容变了才打一行，避免每 2 秒刷屏。
    private var lastRowSignature = ""
    private let adbBin = Tools.adb
    /// 演示模式：--demo-two 用两台假的设备展示多设备界面，绝不写真实状态文件
    private let demoVpnWarn = CommandLine.arguments.contains("--demo-vpn-warn")
    private let demo = CommandLine.arguments.contains("--demo-two")
        || CommandLine.arguments.contains("--demo-three")
        || CommandLine.arguments.contains("--demo-four")
        || CommandLine.arguments.contains("--demo-five")
        || CommandLine.arguments.contains("--demo-vpn-warn")
    /// 演示设备数：three=3 / four=4 / five=5，其他(如 demo-two)=0 走旧逻辑
    private var demoCount: Int {
        if CommandLine.arguments.contains("--demo-five") { return 5 }
        if CommandLine.arguments.contains("--demo-four") { return 4 }
        if CommandLine.arguments.contains("--demo-three") { return 3 }
        return 0
    }
    var isDemo: Bool { demo }
    /// 验证用：--fake-usb-two / --fake-usb-six 在**扫描阶段**额外注入 2 / 6 台假 USB 手机
    /// （不去真跑 adb）。真实设备照常扫描、照常轮询；假设备只在扫描期存在，上屏后轮询会把它们判掉线。
    /// 用途只有一个：验证「开场就有好几台 USB」时 N 的逐台显示节奏。正式使用不要带这个参数。
    private let fakeUSBCount: Int = {
        let a = CommandLine.arguments
        if a.contains("--fake-usb-six") { return 6 }
        if a.contains("--fake-usb-two") { return 2 }
        return 0
    }()
    private var fakeUSB: Bool { fakeUSBCount > 0 }
    /// 假 USB 设备的固定档案。序列号故意用 FAKE 开头，绝不会和真实设备撞 SN。
    /// 档案按台数取前缀：--fake-usb-two 取前 2 条，--fake-usb-six 取全部 6 条。
    private var fakeUSBDevices: [(sn: String, brand: String, model: String, market: String, android: String)] {
        Array([
            (sn: "FAKEUSB00000001", brand: "Google", model: "GVF6C", market: "Pixel 7", android: "14"),
            (sn: "FAKEUSB00000002", brand: "samsung", model: "SM-S918B", market: "Galaxy S23 Ultra", android: "14"),
            (sn: "FAKEUSB00000003", brand: "Xiaomi", model: "23127PN0CC", market: "Xiaomi 14", android: "14"),
            (sn: "FAKEUSB00000004", brand: "HUAWEI", model: "ALN-AL00", market: "HUAWEI Mate 60 Pro", android: "12"),
            (sn: "FAKEUSB00000005", brand: "OPPO", model: "PHZ110", market: "OPPO Find X7", android: "14"),
            (sn: "FAKEUSB00000006", brand: "vivo", model: "V2309A", market: "vivo X100 Pro", android: "14")
        ].prefix(fakeUSBCount))
    }
    private let adbQueue = DispatchQueue(label: "scrcpy.adb", qos: .userInitiated)

    /// serial → 真实 SN 的稳定映射：一旦写入就不再变，避免合并 key 在 IP 和 SN 之间反复横跳
    private var serialAlias: [String: String] = [:]
    /// 重新探测/扫描**清空 presence 之前**留下的底：这一轮「扫到端口但读不到 SN」的地址，
    /// 收尾时靠它恢复成离线行（与 Windows 端 prevPresence / prevAlias 同构）。
    /// 不留这个底的话，电视这类 adb 时好时坏的设备会在设备栏里反复消失又出现。
    private var prevPresence: [String: DevicePresence] = [:]
    private var prevAlias: [String: String] = [:]
    /// 地址（ip:port 或 USB 序列号）→ 上次识别到的「是不是电视/盒子」。
    /// 只在内存，**不落盘**；startScan 清 presence 时不清它（与 serialAlias 同理），
    /// 这样「上次认得出、这次连不上」的设备，提示文案还能说对话。重置 App 时清空。
    private var lastKnownIsTV: [String: Bool] = [:]
    /// 本轮扫描里「端口通但 adb 连不上 / 读不到 SN」的地址，供收尾提示用。
    private var pendingUnreachable: [String] = []
    /// 轮询网段扫描正在跑（单飞，不阻塞轮询）。**只在 adbQueue 上读写。**
    private var pollScanInFlight = false
    /// 轮询网段扫描「开始扫描」日志去重键：目标数量没变就不重复打（否则 2 秒一轮刷满 debug.log）。
    private var lastPollScanSig = ""
    // 2026-12-21 用户定：取消陌生地址冷却表。每个轮询只试一次，读不到真实 SN 就顺延下一轮自然再试；
    // 读到真实 SN 的新设备直接自动上屏（与网段扫描/重新探测发现效果一致）。
    /// 已确认的僵尸 /24 前缀（如 "172.19.0"）。**只在内存、仅本次运行有效**，关闭 App 即释放；
    /// 绝不落盘：VPN 期间可能把真实 LAN 段误判为僵尸，一旦持久化会导致关掉 VPN 后也永远扫不到。
    /// 存 /24 而不是 /8：避免 192.168.65.x 这类僵尸把真网卡所在的 /8 一起误杀。
    private var zombiePrefixes: Set<String> = []
    // ——— VPN 干扰局域网探测提示（2026-12-24 用户定，与 win 对齐）———
    // 真实局域网 /24 命中僵尸阈值 → 弹窗并冻结全部流程；单向、不可逆。
    // 扫描/轮询在后台队列，用锁保护冻结标志；vpnWarnShown 只驱动界面弹窗（主线程更新）。
    private let vpnLock = NSLock()
    private var vpnFrozenFlag = false
    private var vpnWarnClosing = false
    /// 本次运行仅 USB 模式（2026-12-25 用户定，与 win 对齐）：
    /// VPN 弹窗点「使用USB」后置真，关闭全部 WiFi 相关功能，只允许 USB 设备进入设备栏。
    /// ⛔ 仅本次运行有效，绝不落盘、绝不跨启动（重启 App 即恢复）。
    private var usbOnlyFlag = false
    var usbOnly: Bool {
        vpnLock.lock()
        defer { vpnLock.unlock() }
        return usbOnlyFlag
    }
    @Published var vpnWarnShown = false
    @Published private(set) var usbOnlyShown = false
    var vpnFrozen: Bool {
        vpnLock.lock()
        defer { vpnLock.unlock() }
        return vpnFrozenFlag
    }
    /// 扫描阶段最后一次显示的设备台数（识别阶段直接沿用，保证前后数字一致）
    private var scanDeviceCount = 0
    /// 界面上**真正显示**的台数：每 0.5 秒 +1 追上 scanDeviceCount，绝不一次跳多台、绝不回退。
    /// 真实计数照旧只增不减；显示计数只是把「已经确认了几台」这件事按看得见的节奏放出来。
    private var scanShownCount = 0
    private var shownTickerOn = false
    /// 数字在屏幕上**至少**要停留这么久才能再变、也才能被「正在识别」顶掉。
    /// 这是铁律，不允许任何"加速追平"的例外 —— 加速等于闪现，用户看不见。
    private let minShownHold: TimeInterval = 0.5
    /// 上一次数字变化的时刻（开场那个数也算一次变化）。用来保证相邻两拍 ≥ minShownHold。
    private var shownLastChangeAt: Date?
    /// 切到「正在识别 N 台」之后，显示计数不再改文案（那一段文案已经换成识别了）
    private var shownTextLocked = false
    /// 本轮扫描的轮次号。扫描被新一轮顶掉时，靠它让上一轮残留的定时器全部作废。
    private var scanEpoch = 0
    /// 已经探测过 Wi-Fi 的 USB 设备（本轮掉线周期内只探测一次）
    /// 设备栏的"总状态"——一切判断以它为准（有无 USB、有无 WiFi 绿字、是否已探测过）
    /// 设备栏的总参数。**这台设备的一切已知信息都在这里**，
    /// 界面与提示一律从这里读，不要去 known / record / 局部变量里另取一份。
    private struct DevicePresence {
        // ——— 链路状态 ———
        var hasUSB = false
        var hasWifi = false          // 绿字：adb 里有这台机器的无线链路
        var isOnline = false         // 当前是否在线，"在不在"一律看它
        // ——— 两拍确认（同一异常连续两个轮询周期才真正改变状态） ———
        var offlinePending = false   // 整台设备本轮不在 adb 里，等下一轮确认
        var usbDropPending = false   // USB 本轮不满足「总线 + adb 可见」双条件，等下一轮确认
        var wifiDropPending = false  // 无线本轮不在 adb 里，等下一轮确认

        // ——— 设备参数（识别到的就一次性写全，不分批） ———
        var serial = ""              // SN
        var brand = ""
        var model = ""
        var market = ""              // HUAWEI P50
        var android = ""
        var lastIP = ""
        var name = ""                // 显示名（拼好的） 
        var isTV = false             // 电视（含机顶盒/投影等非手机大屏设备）

        // ——— 交互/流程状态 ———
        // 新上屏锁定（2026-12-21 用户定）：本轮新上屏的 USB / WiFi 状态本轮不做待确认，
        // 状态机下一次观察才开始两拍确认。每拍由状态机消费（清掉）。
        var usbFresh = false
        var wifiFresh = false
        /// 本次 USB 插着期间是否已尝试过 USB→WiFi（tcpip + connect）：
        /// 每次插线只试一次，失败不重试（2026-12-21 用户定）。确认 USB 断开 / 重新插线时复位。
        var wifiProbeTried = false
        var isPicked = false         // 用户是否已选定这台

        /// 从一份识别结果整块灌进来（一次性写完，避免"分批写入→界面先看到半截"）
        mutating func apply(_ k: KnownDevice, displayName: String) {
            if !k.serial.isEmpty { serial = k.serial }
            if !k.brand.isEmpty { brand = k.brand }
            if !k.model.isEmpty { model = k.model }
            if let mk = k.market, !mk.isEmpty { market = mk }
            if !k.android.isEmpty { android = k.android }
            if !k.lastIP.isEmpty { lastIP = k.lastIP }
            if (k.isTV ?? false) { isTV = true }
            if !displayName.isEmpty { name = displayName }
        }
    }

    /// 用当前设备列表把总参数的"骨架"建起来（链路状态 + 已知参数），
    /// 让界面一显示设备就能立刻响应「选用」，不必等下一次轮询。
    private func seedPresence(_ list: [Device]) {
        var usbKeys = Set<String>()
        var wifiKeys = Set<String>()
        var ipByKey: [String: String] = [:]
        for d in list where d.online {
            let key = deviceKey(d)
            if d.isUSB {
                usbKeys.insert(key)
            } else {
                wifiKeys.insert(key)
                let ip = String(d.serial.split(separator: ":").first ?? "")
                if !ip.isEmpty { ipByKey[key] = ip }
            }
        }
        debugLog("[seedPresence] 输入 list=\(list.map { "\($0.serial):\($0.state)" }.joined(separator: ","))")
        var seen = Set<String>()
        for key in usbKeys.union(wifiKeys) {
            seen.insert(key)
            var st = presence[key] ?? DevicePresence()
            st.hasUSB = usbKeys.contains(key)
            st.hasWifi = wifiKeys.contains(key)
            st.isOnline = true
            st.offlinePending = false
            st.usbDropPending = false
            st.wifiDropPending = false
            st.usbFresh = false
            st.wifiFresh = false
            st.wifiProbeTried = false
            if let ip = ipByKey[key] { st.lastIP = ip }
            if let d = list.first(where: { deviceKey($0) == key }), st.name.isEmpty {
                st.name = displayName(for: d)
            }
            presence[key] = st
            debugLog("[seedPresence] key=\(key) hasUSB=\(st.hasUSB) hasWifi=\(st.hasWifi) name=\(st.name)")
        }
        for key in presence.keys where !seen.contains(key) {
            presence.removeValue(forKey: key)
        }
        lastRowCount = presence.count
    }

    private var presence: [String: DevicePresence] = [:]   // key = SN
    /// 上一轮"设备栏行数"（合并后的行数）。行数变化也属于总变量的一部分，
    /// 单独记一份方便在误合并/漏合并时排查。
    private var lastRowCount = 0
    /// 本轮扫描中已由 USB 预检处理过的 IP：串行 TCP 确认时跳过，避免重复 connect
    private var scanUSBWifiSkipIPs = Set<String>()
    /// 扫描期 USB WiFi 首次 connect 失败的候选：假识别阶段再试一次
    private var pendingUSBWifiRetry: [USBWifiCandidate] = []
    /// 上屏第一帧之后的第一轮完整轮询（2 秒）走特殊保护（2026-12-19 用户定）：
    /// 后台轮询照常、待确认照记，但本轮 UI 日志完全静音、且不踢任何单个在线状态（USB / WiFi 分开算）；
    /// 消费一次后自动清除，下一轮恢复正常（真掉线再踢）。
    private var specialPollPending = false
    /// 设备栏上屏变化日志基线：上一帧实际提交给界面的设备行快照。
    /// 日志统一由 syncDeviceRowLogs() 在同一帧比较上一帧/本帧产生。
    private var rowLogPrev: [RowLogSnap] = []
    /// 本轮扫描已确认的 USB 设备（serial 本身就是 SN）。
    /// USB 连接与否在扫描开始前就已确定，所以和 WiFi 候选一起在上屏那一帧出现，
    /// 不再等上屏后的第一轮轮询补 —— 否则界面的有线标记会晚 1~2 秒才冒出来。
    private var pendingUSBDevices: [Device] = []

    /// 本轮扫描的最终设备列表：已验证的 WiFi 候选 + 已确认的 USB 设备。
    /// 预填充与收尾都走这里，保证两处算出来的设备栏完全一致。
    private func scanResultDevices() -> [Device] {
        var list: [Device] = []
        for d in discovered where d.verified {
            list.append(Device(serial: "\(d.ip):\(d.port)", state: "device",
                               model: d.model, isUSB: false))
        }
        list.append(contentsOf: pendingUSBDevices)
        return list
    }

    /// 本轮扫描结果的设备台数，按身份（SN）去重 —— 同一台手机同时有 USB 和 WiFi
    /// 两条记录也只算一台，否则「N 台在线」和自动选用都会被多算一次。
    private func scanResultCount() -> Int {
        Set(scanResultDevices().map { deviceKey($0) }).count
    }

    init() {
        ready = Tools.isReady
        loadPrefs()
        loadRecord()
        // 僵尸网段仅本次运行内存有效；旧版本落盘的 zombie_prefixes.json 直接清掉
        if FileManager.default.fileExists(atPath: Paths.zombieFile.path) {
            try? FileManager.default.removeItem(at: Paths.zombieFile)
            debugLog("[僵尸清单] 已清理旧版本遗留的 zombie_prefixes.json（不再落盘）")
        }
        loadCodecPins()
        // 日志第一行向 win 靠齐（2026-12-16 用户定）：
        // win 是 `Scrcpy Desk 0.3.2 启动（arm64）`，mac 写成 `Scrcpy Desk 1.1.1 启动（macOS Apple silicon）`。
        appendNow("Scrcpy Desk \(SystemInfo.appVersion) 启动（macOS \(SystemInfo.archLabel)）")
        if demo {
            applyDemo()
            if demoVpnWarn {
                // 仅演示用（--demo-vpn-warn）：展示 VPN 干扰局域网探测提示弹窗，不跑真实 adb
                vpnLock.lock()
                vpnFrozenFlag = true
                vpnLock.unlock()
                autoPaused = true
                vpnWarnShown = true
                appendNow("🧪 DEMO：VPN 干扰局域网探测提示弹窗")
                NSApp.activate(ignoringOtherApps: true)
            }
            return
        }
        guard ready else {
            hint = "未找到 scrcpy 组件，请先运行 scripts/fetch-scrcpy.sh"
            return
        }
        adbQueue.async { [weak self] in
            guard let self else { return }
            // ⚠️ 自愈期间全员让路（2026-12-14 用户定的 A 方案）：确诊僵死后只做自愈。
            guard !self.healing else { return }
            let v = Tools.scrcpyVersion()
            self.main { self.version = v }
            // 初始化的清记录、清选择、启动 server 等专属步骤统一收在 runDetect(initial: true) 里，
            // 与用户点「重新探测」共用同一套总流程（避免两头维护）。
            self.main {
                self.booted = true
                self.runDetect(initial: true)
            }
        }
        startWatching()
        trimLogIfNeeded()
        // 兜底：万一扫描没正常收尾，20 秒后也要进入"已就绪"，不能一直卡在初始化
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            self?.booted = true
        }
    }

    /// 每 2 秒轻量轮询一次设备列表：既能让界面状态跟得上，也能自动发现刚插上的 USB
    private func startWatching() {
        watchTimer?.invalidate()
        watchTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.pollDevices()
        }
    }

    /// 轮询时判断这条 adb 记录能不能进设备栏（2026-12-21 新规则：正常轮询也能发现新设备）。
    /// 允许的三种情况：
    ///   ① USB 设备
    ///   ② 已经认识的无线地址：地址→SN 映射存在且该 SN 在总参数里，或地址本身就是总参数的 key
    ///   ③ 该 IP 与总参数里某条记录的 lastIP 相同（掉线后又连回同一地址）
    /// 正常轮询发现的新设备由 adoptWirelessBySN / pollScanLAN 先建总参数与地址→SN 映射，再走到这里自然放行；
    /// 读不到真实 SN 的未知地址仍无法建记录，会被这里过滤掉。
    private func isKnownSerial(_ serial: String, usb: Bool) -> Bool {
        if usb { return true }
        if presence[serial] != nil { return true }
        if let sn = serialAlias[serial], presence[sn] != nil { return true }
        if serial.contains(":") {
            let ip = String(serial.split(separator: ":").first ?? "")
            if !ip.isEmpty, presence.values.contains(where: { $0.lastIP == ip }) { return true }
            if let sn = serialAlias[serial], !sn.isEmpty, presence[sn] != nil { return true }
        }
        return false
    }

private static func isNoiseSerial(_ serial: String) -> Bool {
        let s = serial.lowercased()
        return s.hasPrefix("emulator-") || s.hasPrefix("127.0.0.1:")
            || s.hasPrefix("10.0.2.") || s.hasPrefix("localhost")
            || s == "adb" || s.hasPrefix("adb:") || s.hasPrefix("adb.exe")   // adb 自身留下的伪条目
    }

    /// 让新列表沿用当前设备栏的行序（已存在的按原位置，新设备追加到末尾）。
    /// 设备栏行序完全由 `devices` 数组顺序决定，而不同来源的顺序不一样：
    ///   扫描/识别 → 按 IP 扫到的顺序；轮询 → `adb devices` 的顺序。
    /// 不统一就会"上屏第一帧一个顺序，2 秒后互换，之后才稳定"。
    private func keepRowOrder(_ list: [Device]) -> [Device] {
        guard !devices.isEmpty else { return list }
        let oldIndex = Dictionary(devices.enumerated().map { ($0.element.serial, $0.offset) },
                                  uniquingKeysWith: { a, _ in a })
        // 同一 key（SN）归一后再比：ip:port 与 SN 两种写法要认成同一台
        let oldKeyIndex = Dictionary(devices.enumerated().map { (deviceKey($0.element), $0.offset) },
                                     uniquingKeysWith: { a, _ in a })
        func rank(_ d: Device) -> Int {
            if let i = oldIndex[d.serial] { return i }
            if let i = oldKeyIndex[deviceKey(d)] { return i }
            return Int.max
        }
        return list.enumerated()
            .sorted { a, b in
                let ra = rank(a.element), rb = rank(b.element)
                if ra != rb { return ra < rb }
                return a.offset < b.offset
            }
            .map { $0.element }
    }

    private func pruneDeadDevices(_ list: [Device]) -> [Device] {
        // 先丢掉模拟器 / 回环 / QEMU 用户态这类"不是手机"的条目
        let list = list.filter { !Self.isNoiseSerial($0.serial) }
        // 投屏进行中绝不主动 disconnect：探测抖动一次就把传输砍了，正是"看着看着自己断"的来源之一
        // 重新探测期间同理：只是界面清空，不代表要断连接
        if running || redetecting {
            debugLog("[prune跳过] running=\(running) redetecting=\(redetecting) list=\(list.map { $0.serial }.joined(separator: ","))")
            return list
        }
        let port = record?.port ?? 5555
        let dead = list.filter { !$0.isUSB && $0.online }.compactMap { d -> String? in
            let ip = String(d.serial.split(separator: ":").first ?? "")
            guard !ip.isEmpty else { return nil }
            let t0 = Date()
            let ok = LocalNetwork.portOpen(ip, port, timeoutMS: 600)
            debugLog(String(format: "[prune探测] %@:%d → %@ 耗时%.0fms", ip, port, ok ? "通" : "不通", Date().timeIntervalSince(t0) * 1000))
            return ok ? nil : d.serial
        }
        guard !dead.isEmpty else { return list }
        for serial in dead {
            _ = Shell.run(adbBin, ["disconnect", serial], timeout: Timeout.adbShort)
            debugLog("[掉线] \(serial) 端口不通，已断开（提示统一由轮询根据 presence 发）")
            main {
                self.wakeHint = true
                self.wakeHintText = self.unreachableTexts(for: dead).hint
            }
        }
        return Self.adbDevices(adbBin).filter { !Self.isNoiseSerial($0.serial) }
    }

    /// 自愈期间的拦截（2026-12-13 用户定）：返回 true = 被拦下。
    /// ⚠️ **按钮外观不变、不禁用** —— 用户不操作的话界面完全无感地过去；
    /// 万一点了，只在日志说一声，不会撞上正在重启的 server。
    /// 投屏参数（画质 / 码率 / 帧率）不碰 adb，不走这里，照常可用。
    private func blockedByHealing() -> Bool {
        guard healing else { return false }
        noteHealingBlocked()
        return true
    }

    /// 自愈进行中，界面遮罩用它判断要不要吃掉点击
    var isHealingNow: Bool { healing }

    /// 任何一次"被拦下的点击"都走这里：统一文案（2026-12-14 用户定，不带三角）
    func noteHealingBlocked() {
        appendForce("正在恢复 adb 服务，请稍后再尝试点击")
    }

    /// ⚠️ **确诊僵死那一刻起，app 内部所有会跑 adb 的后台动作都必须从这里让路**
    /// （2026-12-14 用户定的 A 方案）。
    ///
    /// 理由：自愈要强杀 server 再起新的，这中间 5037 是空的 / 半死的，
    /// 任何一条漏网的 adb 命令都会：① 读到空列表 → 设备栏全标离线；② 顺手抢着起 server
    /// → 和自愈撞车。而自愈排在这些动作后面的话，前面每一个都要白等满超时，
    /// 界面就一直冻着（实测最坏 17 秒）。
    ///
    /// 用法：每个 `adbQueue.async { ... }` 的**第一行**加 `guard !self.healing else { return }`
    /// （自愈自己的那个除外）。
    var healingNow: Bool { healing }

    // ── 僵死期间记住选择：拍快照 / 作废 / 判定 / 还原 ──

    /// 确诊僵死那一刻拍一张选择快照。
    ///
    /// ⚠️ **只在快照无效时才拍** —— 僵死期间每轮轮询都会再确诊一次，
    /// 如果每次都重拍，就会把用户期间的手动改选覆盖掉。
    private func snapshotPickForStuck() {
        guard !stuckPickValid else { return }
        stuckPickSN = userSelectedSerial
        stuckPickValid = true
        if stuckPickSN.isEmpty {
            debugLog("[选择] 僵死确诊：当时无人被选中，记空快照")
        } else {
            debugLog("[选择] 僵死确诊：记住选择 \(stuckPickSN)")
        }
    }

    /// 用户手动改选 / 取消 → 快照作废，恢复时**不许**拿旧的覆盖回去。
    /// 重置 App / 重新探测也走这里（那两处本来就会清选择）。
    private func invalidateStuckPick(_ why: String) {
        guard stuckPickValid || !stuckPickSN.isEmpty else { return }
        stuckPickValid = false
        stuckPickSN = ""
        stuckPickHoldUntil = Date.distantPast
        debugLog("[选择] 僵死快照作废（\(why)）")
    }

    /// 现在是不是「自愈中 / 恢复宽限内」—— 这段时间**不判掉线**，选择原封不动。
    ///
    /// ⚠️ **只保护真自愈**（2026-12-14 用户定）：
    /// 「别人的 server」僵死**不在保护范围内** —— 那种情况本来就要用户自己开终端清理，
    /// 属于用户干预型操作，做完让他再选一次设备也没关系。
    /// 真自愈则要尽量无打扰：app 自己就能恢复，用户不该被要求重选。
    private var pickHoldNow: Bool {
        if healing { return true }
        return Date() < stuckPickHoldUntil
    }

    /// 服务恢复后调用：还原僵死前的选择，并给一段宽限不判掉线。
    private func releaseStuckPick() {
        guard stuckPickValid else { return }
        let sn = stuckPickSN
        // 只有当前仍然无人被选中时才还原 —— 用户期间自己选了别的，就别覆盖回去
        if !sn.isEmpty && userSelectedSerial.isEmpty {
            if presence[sn] != nil {
                userSelectedSerial = sn
                for k in Array(presence.keys) {
                    presence[k]?.isPicked = (k == sn)
                }
                debugLog("[选择] 服务恢复：还原僵死前的选择 \(sn)")
            } else {
                debugLog("[选择] 服务恢复：僵死前选的 \(sn) 已不在总参数里，不还原")
            }
        }
        stuckPickValid = false
        stuckPickSN = ""
        stuckPickHoldUntil = Date().addingTimeInterval(Self.stuckPickHoldDuration)
        debugLog("[选择] 服务恢复：\(Int(Self.stuckPickHoldDuration)) 秒内不判掉线，等设备重连")
    }

    /// 确诊僵死后的分流（2026-12-13 用户定）：
    /// - 僵死的是**别人的** server / 查不到 → 不动粗（那是越界），出六行长文案
    /// - 僵死的是**自己的** server：
    ///   - 投屏进行中 → **不自愈**（自愈要重启 server，会掐断投屏），出一行提示
    ///   - 否则 → 自动治愈，最多 2 次
    private func handleServerStuck() {
        guard !vpnFrozen else { return }
        let owner = Self.port5037Owner()
        let own = (owner?.path == adbBin)
        debugLog("[健康] 5037 占用者：\(owner?.path ?? "查不到")（\(own ? "我们自己的" : "别人的")）")

        // 投屏中不自愈（用户 2026-12-13 选 A：自愈会掐断投屏，用户会以为是 app 抽风）
        if running {
            // ⚠️ 投屏中**不弹窗**（会盖住画面），所以文案不能说「已弹出处理窗口」。
            notifyStuck(own: own, reason: "投屏中，不自愈", pid: owner?.pid, path: owner?.path,
                        whileProjecting: true)
            return
        }
        // 别人的 server / 查不到 → 不碰，出长文案（文案带上实测到的进程号）
        guard own else {
            notifyStuck(own: false, reason: "别人的 server，不越界", pid: owner?.pid, path: owner?.path)
            let p = owner?.pid, path = owner?.path
            main { self.presentStuckDialogIfNeeded(pid: p, path: path) }
            return
        }
        // 自愈上限 2 次（防止 server 起来又僵死时无限循环重启）
        guard healAttempts < 2 else {
            // 试满 2 次还僵死 → 说明不是「重启一下就好」，给短文案
            serverStuckNotified = false
            logMuteUntil = nil
            notifyStuck(own: true, reason: "自愈已试满 2 次，放弃", pid: owner?.pid, path: owner?.path)
            return
        }

        // ⚠️ **只有真自愈才拍选择快照**（2026-12-14 用户定）：
        // 真自愈要尽量无打扰 —— app 自己就能恢复，不该让用户重选设备。
        // 「别人的 server」和「投屏中」不在此列：前者本来就要用户自己开终端清理
        // （用户干预型操作，做完再选一次没关系），后者投屏已经被掐断、用户必然要重新操作。
        snapshotPickForStuck()

        healAttempts += 1
        healing = true
        // 1 号卡第三行：真自愈进行中 → 橙黄（用户定：恢复中只给真自愈用）
        main { self.adbServerState = .healing }
        // 静默整个恢复过程的常规日志（自愈自己的三句话走 appendForce，不受影响）。
        // 40 秒是「万一流程卡住，静默也能自己到期」的兜底 —— 用时间戳不用开关就是为这个。
        logMuteUntil = Date().addingTimeInterval(40)
        main { self.appendForce("⚠️ 检测到 adb server 异常，开始重启服务并尝试恢复…") }
        let stuckPID = owner?.pid
        // 抓一份"已知无线设备"快照（主线程读，避免后台读 @Published）
        let known: [(addr: String, sn: String)] = presence.compactMap { key, st in
            guard !st.lastIP.isEmpty else { return nil }
            let sn = !st.serial.isEmpty ? st.serial : key
            return ("\(st.lastIP):5555", sn)
        }
        adbQueue.async { [weak self] in
            guard let self else { return }
            self.healServer(pid: stuckPID, known: known)
        }
    }

    /// 出僵死提示（每次僵死只出一次，服务恢复后重置）
    /// - Parameter whileProjecting: true = **投屏进行中**。这一路既不弹窗也不重启服务，
    ///   所以文案必须和实际行为对上（2026-12-16 用户定：文案与行为不一致要修）。
    private func notifyStuck(own: Bool, reason: String, pid: Int32?, path: String?,
                             whileProjecting: Bool = false) {
        guard !vpnFrozen else { return }
        // 1 号卡第三行：确诊僵死且**不动手**（别人的 server / 投屏中 / 试满 2 次 / 自愈失败）→ 红
        main { self.adbServerState = .stuck }
        guard !serverStuckNotified else { return }
        serverStuckNotified = true
        debugLog("[健康] 出提示（\(reason)）")
        if own {
            main { self.appendForce(whileProjecting
                                    ? Self.serverStuckOwnWhileProjecting
                                    : Self.serverStuckOwnGuide) }
        } else {
            // 2026-12-16 用户定：别人的 server 改成弹窗，log 框只留一行；
            // 完整长文案只进 debug.log（排查时还能捞到原文）。
            debugLog("[健康] 完整长文案（已改为弹窗，仅进 debug.log）：\n" + Self.serverStuckGuide(pid: pid, path: path))
            // ⚠️ 投屏中**不弹窗**（presentStuckDialogIfNeeded 里有 guard !running），
            //    这时绝不能说「已弹出处理窗口」—— 投屏结束后下一轮才会弹。
            main { self.appendForce(whileProjecting
                                    ? "❗ adb服务端口无响应，投屏结束后将弹出处理窗口"
                                    : "❗ adb服务端口无响应，已弹出处理窗口") }
        }
    }

    // ── 僵死修复弹窗：别人的 server（2026-12-16 用户定） ──

    /// 确诊「别人的 server」僵死 → 弹窗。每次僵死只弹一次；投屏中不弹。
    private func presentStuckDialogIfNeeded(pid: Int32?, path: String?) {
        guard !vpnFrozen else { return }        // VPN 提示最高优先级：不再弹别人的 server 弹窗
        guard !running else { return }          // 投屏中不弹（会盖住画面）
        guard !stuckRoundDone else { return }   // 本轮已经弹过 / 用户已关
        stuckRoundDone = true
        stuckReleaseGaveUp = false              // 新一轮僵死：允许再次收口
        stuckPID = pid
        stuckPath = path ?? ""
        stuckPhase = .stuck
        stuckCleanedByApp = false
        stuckDetectedAt = Date()
        stuckRecoveredAt = nil
        stuckCountdown = 3
        stuckDialogShown = true
        NSApp.activate(ignoringOtherApps: true)  // app 在后台 / 最小化时也要抢焦点
        debugLog("[弹窗] 别人的 server 僵死 → 弹出修复弹窗（pid=\(pid.map(String.init) ?? "无") path=\(path ?? "拿不到")）")
    }

    /// 用户手动关闭：本轮不再自动弹，只留 1 号卡红色入口常驻可点
    func closeStuckDialog() {
        stuckCountdownTimer?.invalidate()
        stuckCountdownTimer = nil
        stuckDialogShown = false
        debugLog("[弹窗] 用户关闭（本轮不再自动弹，1 号卡入口仍可重开）")
    }

    /// 1 号卡第三行红色入口能不能点（投屏中禁用；已恢复后自然失效）
    var canOpenStuckDialog: Bool { !vpnFrozen && stuckRoundDone && !running && stuckPhase != .recovered }

    /// 是否处于「别人的 server 僵死」期间（不管弹窗开没开、投不投屏）。
    /// 1 号卡用它决定：第三行换文案 + 「重新探测」临时变成「尝试恢复」。
    /// ⚠️ 2026-12-16 用户定：第三行文字太小、不宜加按钮，原来的 `›` 可点入口太难点中，
    ///    改成**箭头指向右上角按钮**，由按钮来重开弹窗。
    var isForeignStuck: Bool { !vpnFrozen && stuckRoundDone && stuckPhase != .recovered }

    /// 1 号卡入口：随时重开
    func reopenStuckDialog() {
        guard !vpnFrozen, canOpenStuckDialog else { return }
        stuckDialogShown = true
        NSApp.activate(ignoringOtherApps: true)
    }

    /// 进程名（路径末段）。拿不到路径 → 「未知程序」（**兜底**，不是固定文案）。
    /// 路径过长被省略号截掉时，至少这一行还是全的。
    var stuckProcessName: String {
        guard !stuckPath.isEmpty else { return "未知程序" }
        return (stuckPath as NSString).lastPathComponent
    }

    /// ① 复制 / ③ 执行的同一条命令（按实测进程号给；查不到进程号退回通用命令）
    var stuckCommand: String {
        guard let pid = stuckPID else { return "pkill -9 -f fork-server" }
        return "kill -9 \(pid)"
    }

    /// ③ 可不可用（没进程号就没得杀 → 标题加「（暂不可用）」、按钮置灰）
    var canAuthorizedClean: Bool { stuckPID != nil }

    /// ① 复制命令：只写剪贴板，不执行任何东西（不越界）
    /// ⚠️ 反馈不在这里做：点完由弹窗把图标换成绿色勾 2 秒（2026-12-16 用户定，冒泡已取消）
    func copyStuckCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(stuckCommand, forType: .string)
        debugLog("[弹窗] 已复制命令：\(stuckCommand)")
    }

    /// ① 打开终端：**优先新窗口**，新标签兜底；始终**不送任何字符进去**（不预填、不执行）。
    ///
    /// ⚠️ 2026-12-16 用户定：原来只 `NSWorkspace.open` —— 终端已在运行时**只是切到前台**，
    /// 不会新开窗口，用户得自己再 ⌘N / ⌘T。
    /// 现在按「新窗口 → 新标签 → 只激活现有窗口」逐级降级：
    ///   1. AppleScript `do script ""` → 新窗口（跑的是**空命令**，等于开一个新 shell，什么都不执行）
    ///   2. 失败（多半是没给「自动化 / 辅助功能」权限）→ System Events 发 ⌘T → 在现有窗口开新标签
    ///   3. 还失败 → 保留第 0 步已经激活的现有窗口，至少用户看得见终端
    /// ⛔ 红线不变：**绝不预填命令、绝不替用户回车**。
    func openTerminalApp() {
        // 第 0 步：先让 Terminal 到前台（只是激活 app，不越界）
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
        let newWindow = """
        tell application "Terminal"
            activate
            do script ""
        end tell
        """
        let newTab = """
        tell application "Terminal" to activate
        tell application "System Events" to tell process "Terminal" to keystroke "t" using command down
        """
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let r1 = Shell.run("/usr/bin/osascript", ["-e", newWindow], timeout: 5)
            if r1.status == 0 {
                self?.debugLog("[弹窗] 已打开终端新窗口（不预填、不执行）")
                return
            }
            self?.debugLog("[弹窗] 开新窗口失败（status=\(r1.status)）：\(r1.output.trimmingCharacters(in: .whitespacesAndNewlines))")
            let r2 = Shell.run("/usr/bin/osascript", ["-e", newTab], timeout: 5)
            if r2.status == 0 {
                self?.debugLog("[弹窗] 已打开终端新标签（不预填、不执行）")
                return
            }
            self?.debugLog("[弹窗] 开新标签也失败（status=\(r2.status)）：\(r2.output.trimmingCharacters(in: .whitespacesAndNewlines))")
            DispatchQueue.main.async {
                self?.append("⚠️ 未能新开终端窗口（可能未授权自动化），已切到现有终端窗口")
            }
        }
    }

    /// ③「帮我清理」：用户**当场授权**后 app 代执行一次。
    /// ⚠️ 不占用「自己的 server 最多 2 次」的额度（healAttempts 不动）；
    /// ⚠️ 失败不循环重试；⚠️ 授权不落盘、不记忆（勾选框是弹窗里的 @State）。
    func startAuthorizedClean() {
        guard !vpnFrozen, stuckPhase == .stuck, let pid = stuckPID else { return }
        stuckPhase = .cleaning
        stuckCleanedByApp = true
        snapshotPickForStuck()                 // 强杀会断设备，先记住选择
        healing = true                         // 复用现有遮罩 + 全员让路
        adbServerState = .healing
        logMuteUntil = Date().addingTimeInterval(40)
        appendForce("⚠️ 已按授权结束占用进程 \(pid)，正在重启 adb 服务")
        let known: [(addr: String, sn: String)] = presence.compactMap { key, st in
            guard !st.lastIP.isEmpty else { return nil }
            let sn = !st.serial.isEmpty ? st.serial : key
            return ("\(st.lastIP):5555", sn)
        }
        adbQueue.async { [weak self] in
            guard let self else { return }
            self.healServer(pid: pid, known: known, authorized: true)
        }
    }

    /// 服务恢复（① 用户自己清掉 / ③ 代执行成功）→ 头部变绿 + 3 秒倒计时自动关闭
    /// - Parameter releasedOnly: true = **端口已释放但服务还没起来**（占用进程被结束了）。
    ///   这在僵死弹窗里就算「僵死已解除」，补做初始化时预热会把服务起起来。
    ///   ⚠️ 2026-12-16 真机踩坑（win 端）：原来只认「服务活着」，用户自己 taskkill 完端口空着，
    ///   永远等不到恢复 → **初始化卡死不动**。两端对齐修。
    private func markStuckRecovered(releasedOnly: Bool = false) {
        let hadRound = stuckRoundDone
        stuckRoundDone = false                 // 下一轮僵死可以再弹
        // ⚠️ **僵死标志必须一起复位**（2026-12-16 用户定，与 win 对齐）：
        // 原来只有「探到 .alive」那条分支复位 serverStuckNotified，端口释放这条**漏了** ——
        // 结果 1 号卡红点常驻（读 serverStuckNotified）、但箭头入口和「尝试恢复」已经没了
        // （读 stuckRoundDone），而且自动重连 / 复活扫描开头都有 `guard !serverStuckNotified`，
        // 设备永远回不来。
        // 这里复位是安全的：调用方只有「探到 alive / 探到端口已释放 / healServer 成功」三种，
        // 都意味着僵死确实解除了；若之后又僵死，下一轮会重新确诊并弹新一轮弹窗。
        if hadRound {
            serverStuckNotified = false
            healAttempts = 0
            adbServerState = .ok
        }
        guard hadRound else { return }         // 本轮没弹过窗（自己的 server 自愈）→ 不出这条
        appendForce(releasedOnly
                    ? "✅ adb 服务端口已恢复"
                    : "✅ adb 服务端口已恢复响应，设备将自动重新连接")
        guard stuckDialogShown else { return }
        stuckPhase = .recovered
        stuckRecoveredAt = Date()
        stuckCountdown = 3
        stuckCountdownTimer?.invalidate()
        stuckCountdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            guard let self else { return }
            if self.stuckCountdown > 1 {
                self.stuckCountdown -= 1
            } else {
                t.invalidate()
                self.stuckCountdownTimer = nil
                self.stuckDialogShown = false
                self.debugLog("[弹窗] 恢复后倒计时结束，自动关闭")
            }
        }
    }

    /// ③ 失败：弹窗留着让用户自己关（② 仍可用）
    private func failAuthorizedClean() {
        stuckPhase = .failed
        logMuteUntil = nil
        appendForce("❗ 结束占用进程后 adb 服务未能恢复，请重启电脑")
        debugLog("[弹窗] ③ 失败，弹窗保留，等用户自己关")
    }

    // ── 固定流程前的一次性健康闸门（2026-12-16 用户定） ──

    /// 别人的 server 占着 5037 且不回应时，初始化注定完不成（预热里的 kill/start 都会白等满超时，
    /// 扫描也读不到设备）—— 所以**先探一次**，不通过就只弹修复弹窗、**不开始预热与扫描**。
    /// 返回 true = 拦下。
    /// ⚠️ 只拦「别人的」：自己的 server 不健康**不拦**，预热里的 kill+start 本来就能治好它。
    private func preflightForeignStuck() -> Bool {
        guard !vpnFrozen else { return false }
        guard Self.probeServerHealth(timeout: 1.0) != .alive else { return false }
        guard let owner = Self.port5037Owner() else { return false }   // 没人占 → 正常冷启动
        guard owner.path != adbBin else { return false }               // 自己的 → 照旧走预热
        debugLog("[闸门] 5037 被别人的进程占着且不回应：\(owner.path ?? "路径拿不到")（pid \(owner.pid)）→ 不开始初始化，直接弹修复弹窗")
        initBlockedByForeign = true
        notifyStuck(own: false, reason: "初始化前闸门：别人的 server 占着 5037 且不回应",
                    pid: owner.pid, path: owner.path)
        main { self.presentStuckDialogIfNeeded(pid: owner.pid, path: owner.path) }
        return true
    }

    /// 闸门拦下过、现在服务恢复了 → 补做初始化（等弹窗 3 秒倒计时关完再开始，免得盖着弹窗跑预热）
    private func resumeInitIfBlocked() {
        guard initBlockedByForeign else { return }
        initBlockedByForeign = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.4) { [weak self] in
            guard let self, !self.vpnFrozen else { return }
            self.debugLog("[闸门] 服务已恢复，补做初始化")
            self.runDetect(initial: true)
        }
    }

    /// 端口已释放、但**不需要补做初始化**时（僵死发生在初始化完成之后，
    /// `initBlockedByForeign` = false），没有任何流程会去起 adb server —— 5037 会一直空着，
    /// 设备栏永远回不来。2026-12-16 用户定：这里补 `start-server`。
    ///
    /// ⚠️ 2026-12-16 真机踩坑（必须回退，与 win 对齐）：第一版「只起一次、失败只写日志」是错的 ——
    ///    start-server 失败时收口已经把僵死标志复位了，结果 1 号卡**绿点骗人**、弹窗也没了、
    ///    设备栏空着，永远没人再管。
    ///    所以现在：重试 3 次；每次先看端口是不是又被**别人**占了（是就不越界，直接回退）；
    ///    全部失败 → `revertStuckAfterRelease` 把状态如实还原成僵死。
    ///
    /// ⚠️ 只起服务，**不杀任何进程**。
    /// ⚠️ 只在「刚收口」那一轮调用一次：收口后两个标志都已置 false，下一轮不会再进这个分支。
    private func ensureServerAfterRelease() {
        adbQueue.async { [weak self] in
            guard let self, !self.vpnFrozen else { return }
            for i in 1...3 {
                Thread.sleep(forTimeInterval: 1)   // 让端口状态稳定一下，别和轮询的 adb 命令抢
                // 端口又被别人的进程占了 → 不越界碰它，直接回退状态
                if let owner = Self.port5037Owner(), owner.path != self.adbBin {
                    self.debugLog("[健康] 端口释放后补起 adb server：5037 又被别人的进程占了（pid \(owner.pid) path=\(owner.path ?? "拿不到")）→ 不越界，状态回退为僵死")
                    self.revertStuckAfterRelease()
                    return
                }
                let r = Shell.run(self.adbBin, ["start-server"], timeout: 12)
                if r.status != 0 {
                    self.debugLog("[健康] 端口释放后补起 adb server 第 \(i) 次失败（status=\(r.status)）：\(r.output.prefix(90))")
                    continue
                }
                self.debugLog("[健康] 端口释放后已补起 adb server（第 \(i) 次成功）")
                return
            }
            self.debugLog("[健康] 端口释放后补起 adb server 三次都失败 → 状态回退为僵死")
            self.revertStuckAfterRelease()
        }
    }

    /// 补起服务失败 → 把收口时复位的僵死标志**如实还原**（与 win 对齐）。
    ///
    /// 收口（`markStuckRecovered`）已经复位了 `serverStuckNotified` / `stuckRoundDone`，
    /// 如果服务最终没起来，界面会停在「绿点 + 无设备 + 弹窗打不开」这种骗人的状态。
    /// 这里还原成僵死态：1 号卡红点回来、箭头入口和「尝试恢复」按钮回来。
    ///
    /// ⚠️ 只还原标志，**不弹窗**。
    /// ⚠️ `stuckReleaseGaveUp` 置真后本轮不再自动收口 —— 否则会「收口 → 补起 → 失败 → 还原」
    ///    每 2 秒循环一圈。服务若被别的 adb 客户端拉起来，探到 alive 照常复位。
    private func revertStuckAfterRelease() {
        main {
            self.serverStuckNotified = true
            self.stuckRoundDone = true
            self.stuckPhase = .stuck
            self.adbServerState = .stuck
            self.stuckReleaseGaveUp = true
            self.debugLog("[健康] 服务没起来：僵死标志已还原（1 号卡恢复红色入口，可点「尝试恢复」重开弹窗）")
        }
    }

    /// 自动治愈自己的 server（在 adbQueue 里跑，不阻塞界面）。
    ///
    /// 流程：强杀自己的 server → 等端口释放 → 起新 server → 等 USB 重新枚举 → 立即重连设备。
    /// **设备栏全程冻结**（本轮轮询已 return），所以用户看不到中间态，界面完全无感。
    private func healServer(pid: Int32?, known: [(addr: String, sn: String)], authorized: Bool = false) {
        guard !vpnFrozen else { return }
        debugLog(authorized
                 ? "[弹窗③] 用户当场授权，代执行一次：强杀占用进程 + 重启服务"
                 : "[自愈] 第 \(healAttempts) 次：强杀自己的 server + 重启")
        // ⚠️ **不能用 `pkill -f "<adb路径>.*server"`**（2026-12-13 实测）：
        // macOS 上这个模式**匹配不到** adb server 进程（实测 pkill 跑完进程还活着），
        // 所以 app 退出时那道 pkill 兜底其实从来没生效过。
        // 改用 lsof 查到的进程号直接 SIGKILL —— 按「进程实际加载的可执行文件」判定，
        // 不依赖 argv 文本，桌面清理脚本验证过有效。
        if let pid {
            kill(pid, SIGKILL)
            debugLog("[自愈] 已 SIGKILL 进程 \(pid)")
        } else {
            debugLog("[自愈] 没拿到进程号，跳过强杀")
        }

        // ⚠️ **必须等 5037 彻底释放**（2026-12-13 实测）：
        // SIGKILL 之后立刻 start-server 会报
        // `protocol fault (couldn't read status): Connection reset by peer`，
        // 端口上的残留连接还没散干净。
        // ⚠️ **总预算 2 秒，看表算时间、不数次数**（2026-12-14 用户定，与 win 对齐）：
        // 原来是「最多 10 次 ×（lsof 超时 2 秒 + 0.2 秒）」，lsof 一变慢最坏就是 22 秒，
        // 远超「等 2 秒」的本意。
        let releaseDeadline = Date().addingTimeInterval(2)
        while Date() < releaseDeadline {
            if !Self.port5037Listening() { break }
            Thread.sleep(forTimeInterval: 0.2)
        }

        if vpnFrozen { return } // VPN 提示冻结态：停止自愈后续动作
        // ⚠️ **超时必须给够**（2026-12-13 实测）：
        // 3 秒会超时 —— 新 server 要清理残留连接、重建设备通道，实测要 5~10 秒。
        // 期间按钮点击被 healing 拦截、设备栏冻结，用户看到的是「正在恢复 adb 服务」。
        let r = Shell.run(adbBin, ["start-server"], timeout: 12)
        if r.status != 0 {
            // ⚠️ **报错不等于服务没起来**（2026-12-14 用户定必须做，与 win 对齐）：
            // 强杀之后、端口还没散干净的那一小段时间里，任何一个 adb 客户端命令
            // 都会「顺手」自己拉起一个新 server —— 自愈的 start-server 和它撞车，
            // 自愈这边报错，但服务其实已经被对方拉起来了。
            // 实测表现：界面出「重启失败，请重启 app」，设备却随后正常重连、投屏也正常。
            //
            // 这一条兜的是 **app 外部**的干扰（用户开着 Android Studio、在终端敲了 adb）——
            // app 内部的漏网动作已经被「确诊即全员让路」挡住了。
            // 代价：只在报错时才多探测一次（1~2 秒），正常路径零开销。
            guard Self.probeServerHealth(timeout: 2.0) == .alive else {
                debugLog("[自愈] start-server 失败（status=\(r.status)）：\(r.output.prefix(90))，复核确认服务确实没起，放弃自愈")
                main {
                    self.healing = false
                    if authorized {
                        // ③ 失败：弹窗留着让用户自己关（② 仍可用），不循环重试
                        self.failAuthorizedClean()
                        return
                    }
                    // ⚠️ 必须重置再提示：之前出过的提示是「正在恢复」，
                    // 现在情况变成「自愈失败」，不能因为发过一次就静默（用户会看不到任何说明）。
                    self.serverStuckNotified = false
                    self.logMuteUntil = nil
                    // ⚠️ 自己的 server 一律短文案（2026-12-13 用户定）—— 重启 app 时
                    // 退出流程会用 lsof + SIGKILL 把它清掉，比让用户开终端跑命令省事得多。
                    self.notifyStuck(own: true, reason: "自愈失败", pid: nil, path: nil)
                }
                return
            }
            debugLog("[自愈] start-server 报错（status=\(r.status)），但复核探测显示服务已活，按成功继续")
        }
        debugLog("[自愈] start-server 成功，等 USB 重新枚举")

        // ⚠️ 等 USB 重新枚举（2026-12-13 用户要求）：server 重启后 USB 设备要时间才回来，
        // 查早了会读到空、设备栏闪一下。这里取保守值 2 秒 —— **未在真机 USB 上实测过**，
        // 无线设备不依赖它（下面会立刻主动重连）。有 USB 实测数据后按实测调整。
        Thread.sleep(forTimeInterval: 2.0)
        if vpnFrozen { return }

        // ⚠️ 关键：**先把设备连回来，再解除 healing**。
        // 否则解除的那几秒里轮询读到空列表，会把两台都标成离线（实测闪 2~7 秒）。
        // 仅 USB 模式：不重连任何无线地址。
        if !usbOnly {
            for k in known {
                _ = Shell.run(adbBin, ["connect", k.addr], timeout: 3)
            }
        }
        for _ in 0..<10 {   // 最多等 5 秒，看到设备回来就立刻继续
            if !Self.adbDevices(adbBin).isEmpty { break }
            Thread.sleep(forTimeInterval: 0.5)
        }

        main {
            self.healing = false
            self.serverStuckNotified = false
            self.adbServerState = .ok
            self.healGraceUntil = Date().addingTimeInterval(2)
            // ③（用户授权代执行）的成功提示由 markStuckRecovered 统一出；
            // 自己的 server 自愈沿用原来那句，一字不动。
            if !authorized { self.appendForce("⚠️ adb server 成功重启，已恢复") }
            self.markStuckRecovered()
            self.resumeInitIfBlocked()
            // ⚠️ **恢复提示一出，静默立刻清零**（2026-12-14 用户定，与 win 对齐）：
            // 恢复后不再静默任何东西 —— 投屏日志、任何 log 都必须直接恢复显示。
            // 恢复后那 2 秒宽限（轮询跳过、设备栏保持上一帧）负责兜住闪屏，不是靠静默。
            self.logMuteUntil = nil
            // ⚠️ **恢复点二**（2026-12-14 用户定）：还原僵死前的选择 + 给一段宽限。
            self.releaseStuckPick()
            // 掉线设备的无线找回交给下一轮轮询的网段扫描分支（2026-12-21 起不再单独自动重连）
        }
    }

    private func pollDevices() {
        guard !vpnFrozen else { return }
        // 扫描 / 识别 / 补满进度 / 重新探测期间一律不轮询：
        // 这段时间设备栏必须保持空（只有探测行），presence 还在整理中，不能让它污染 devices。
        guard ready, !demo, !autoPaused, !redetecting, !scanRunning, !identifying, !progressFilling else { return }
        // 自愈成功后 3 秒内不轮询：等无线连接重建完，避免设备栏闪「全离线」
        if Date() < healGraceUntil { return }
        // ⚠️ 自愈期间整轮让路（2026-12-14 用户定的 A 方案）：确诊僵死后只做自愈。
        // 连任务都不往队列里塞 —— 排在自愈前面的每一个都要白等满超时（实测最坏 17 秒）。
        guard !healing else { return }
        // ⚠️ **防堆积**（2026-12-13 实测踩坑）：定时器每 2 秒塞一个任务，而 adbQueue 是串行的。
        // 服务僵死时一个任务要 6 秒（探测 1 秒 + adb devices 白等 5 秒），队列会越积越长 ——
        // 用户在界面上的任何操作都要排在这堆任务后面，表现就是**彩虹圈、点不动**。
        // 上一轮没跑完就直接放弃本轮：宁可少查一次设备，也不能把队列堵死。
        guard !isPolling else { return }
        isPolling = true
        // 上屏第一帧后的第一轮完整轮询：特殊保护（消费一次后自动清除）
        let isSpecialPoll = specialPollPending
        specialPollPending = false
        if isSpecialPoll { debugLog("[保护轮询] 上屏第一帧后的第一轮轮询走特殊保护（不踢单个在线状态、UI 日志静音、照记待确认）") }
        adbQueue.async { [weak self] in
            guard let self else { return }
            defer { self.isPolling = false }
            guard !self.vpnFrozen else { return }
            // adb server 健康探测**放在最前面**（2026-12-13）：
            // 服务僵死时下面的 adb devices 要白等满 5 秒超时，探测放后面就得多等 5 秒。
            // 放最前面，僵死后 1~3 秒就能确诊并提示（轮询间隔 0~2 秒 + 探测 1 秒）。
            // 平时零感知：一次本地连接、一问一答几个字节。
            switch Self.probeServerHealth(timeout: 1.0) {
            case .alive:
                if self.serverStuckNotified || self.healAttempts > 0 || self.stuckReleaseGaveUp {
                    self.serverStuckNotified = false
                    self.healAttempts = 0
                    self.stuckReleaseGaveUp = false
                    // 1 号卡第三行：服务恢复响应 → 回绿（别人的 server 那种只有走这里才能还原）
                    main {
                        self.adbServerState = .ok
                        self.markStuckRecovered()
                        self.resumeInitIfBlocked()
                    }
                    self.debugLog("[健康] adb server 已恢复响应")
                    // ⚠️ **恢复点一**（2026-12-14 用户定）：还原僵死前的选择 + 给一段宽限。
                    // 「别人的 server」那种情况 app 不动手，只有走这里才能还原。
                    self.releaseStuckPick()
                }
            case .unresponsive:
                self.debugLog("[健康] adb server 僵死（5037 连得上但不回应 host:version）")
                // 自愈进行中别重复触发；本轮也绝不再跑 adb devices（服务都不回应了，
                // 白等 5 秒还会把队列堵住）—— 设备栏保持上一轮的样子。
                guard !self.healing else { return }
                self.handleServerStuck()
                return
            case .notRunning:
                // 服务没起不算僵死（启动时本来就会起；扫描 / 重新探测流程自己会处理）
                // ⚠️ 但「别人的 server 僵死」弹窗期间端口释放 = 占用进程已被结束 → 必须收口。
                //    原来只认 .alive，用户自己 kill 完端口空着，弹窗一直红着、初始化也卡死。
                main {
                    guard !self.healing else { return }   // ③ 正在代执行，收口交给 healServer
                    // gaveUp：补起服务已失败过一次并还原了僵死标志，本轮**不再自动收口**
                    //（否则会「收口 → 补起 → 失败 → 还原」每 2 秒循环一圈）。
                    guard !self.stuckReleaseGaveUp else { return }
                    guard self.stuckRoundDone || self.initBlockedByForeign else { return }
                    self.debugLog("[健康] 5037 已释放（占用进程已结束）→ 僵死解除")
                    let blocked = self.initBlockedByForeign
                    self.markStuckRecovered(releasedOnly: true)
                    self.resumeInitIfBlocked()
                    // ⚠️ 初始化已完成（没被闸门拦下过）时 resumeInitIfBlocked 什么都不做，
                    //    没有任何人会去起 adb server → 5037 一直空着、设备栏永远回不来。
                    //    2026-12-16 用户定：这种情况补一次 start-server（只起服务，不杀进程）。
                    if !blocked { self.ensureServerAfterRelease() }
                }
            }

            // ⚠️ **读取失败必须跳过本轮，不能当成「没有设备」**（2026-12-14 与 win 对齐）：
            // 原来用的 `adbDevices` 失败时返回**空数组**，轮询分不清「真的没有设备」和
            // 「读取失败了」—— 两者都是空数组 → 照常走「设备全离线」→ **选择被清掉**。
            // 真机实测（21:37:09 别人的 server 僵死）：
            //   探测判「服务没起」→ 继续跑 adb devices → 端口已被假服务占住 → 读到空
            //   → 两台判离线 → 手选那台的选择被清空；两秒后确诊僵死，快照只拍到空的。
            // win 那边 `refreshDevices` 有 `err != nil → return`，设备栏保持上一帧、选择不动。
            // 这里改用早就备好的 `adbDevicesFull`（2026-12-13 用户要求先备着，一直没人调用）。
            let res = Self.adbDevicesFull(self.adbBin)
            guard res.ok else {
                self.debugLog("[轮询] adb devices 读取失败（timedOut=\(res.timedOut)），本轮跳过，设备栏保持上一帧")
                return
            }
            let rawListAll = res.devices
            let usbOnlyNow = self.usbOnly
            let rawList = usbOnlyNow ? rawListAll.filter { $0.isUSB } : rawListAll
            self.debugLog("[轮询] adb devices → " + (rawList.isEmpty ? "(空)" :
                rawList.map { "\($0.serial)=\($0.state)" }.joined(separator: ", ")))
            // 疑似僵尸：出现在 adb 里、但不属于本机任何网段
            let myPrefixes = Set(LocalNetwork.lanIPv4s().map { iface -> String in
                iface.ip.split(separator: ".").dropLast().joined(separator: ".")
            })
            for d in rawList where d.serial.contains(":") {
                let ip = String(d.serial.split(separator: ":").first ?? "")
                let pfx = ip.split(separator: ".").dropLast().joined(separator: ".")
                if !myPrefixes.contains(pfx) {
                    self.debugLog("[僵尸残留] adb 里出现非本机网段设备：\(d.serial)=\(d.state)（本机网段：\(myPrefixes.sorted().joined(separator: ","))）")
                }
            }
            // 纯 USB 识别的设备掉线后，用 WiFi 形式重新上线（2026-12-14 用户定的功能进化）。
            // 背景：纯 USB 设备从没走过 WiFi，总参数里没有它的 IP，
            //   ① 自动重连要求「记着 IP」，永远轮不到它；
            //   ② 就算 adb 里出现了它的无线地址，轮询也会当成「不认识的新设备」丢掉。
            // 做法：轮询看到不认识的无线地址时，读一次它的序列号，
            //   序列号对得上总参数里某台**已认识但当前不在场**的设备 → 就是它，认下来。
            // ⛔ 这是「连上设备读到序列号再核对」，不是由 IP 反查身份 —— 完全合法。
            // 负担：只在出现「不认识的无线地址」时读一次，且每个地址只核对一次。
            // 仅 USB 模式：无线认领属于 WiFi 功能，整段跳过。
            if !usbOnlyNow { self.adoptWirelessBySN(rawList) }

            // 2026-12-21 新规则：正常轮询也允许新增 WiFi 设备（网段扫描命中新 SN / adb 列表未知无线地址
            // 读到真 SN 都直接建立总参数并上屏，等效于轻量发现）；读不到真实 SN 的未知地址仍会被过滤。
            let known = rawList.filter { d in
                let key = self.deviceKey(d)
                let ok = self.isKnownSerial(key, usb: d.isUSB) || self.isKnownSerial(d.serial, usb: d.isUSB)
                if !ok { self.debugLog("[轮询] 忽略未认识的新设备 \(d.serial)（读不到真实 SN，下一轮再试）") }
                return ok
            }
            // ⚠️ 在途轮询也要让路：自愈成功那一刻，可能刚好有一个轮询已经发出去了，
            // 它拿到的还是「新 server 刚起、无线还没连回」的空列表；不拦就会把设备全标离线，
            // 界面上表现为「自愈成功后闪一下两台全离线」。出现宽限/自愈中就整轮丢弃。
            if self.healing || Date() < self.healGraceUntil {
                self.debugLog("[轮询] 自愈宽限内，丢弃本轮结果（不写设备栏）")
                return
            }
            let list = self.pruneDeadDevices(known)
            // USB 分支在前（必然上屏 / 三要素乐观双上屏 / 本轮锁定 / 两拍确认），返回本轮 USB 确认过的 IP 集合
            let port = self.record?.port ?? 5555
            let usbConfirmedIPs = self.checkUSBWifi(list, port: port, specialPoll: isSpecialPoll)
            // 网段扫描分支在后（串联）：每轮 2 秒全量扫本机网段，排除 USB 分支已确认的 IP 等；
            // 读到真实 SN：已在设备栏 → 补 WiFi 状态并锁定；不在设备栏 → 当新设备自动上屏（WiFi，锁定）；
            // 读不到真实 SN → 断开、下一轮再试（不设冷却）。
            if !self.usbOnly {
                self.pollScanLAN(port: port, usbConfirmedIPs: usbConfirmedIPs)
            }
            self.main {
                let commitList = self.usbOnly ? list.filter { $0.isUSB } : list
                // ⚠️ **先识别、后上屏**（2026-12-14 用户定）：新设备必须等机型信息拿全了再一起出现，
                //    否则会先闪一个退化的型号代号（ABR-AL00）、识别完再变成真名字（HUAWEI P50）。
                self.identifyOnline(commitList)
                self.releasePendingIdentify(commitList)
                let shown = commitList.filter { !self.pendingIdentify.contains(self.deviceKey($0)) }
                self.devices = self.keepRowOrder(self.withHandshakingPlaceholders(shown))
                self.logRowSnapshot()
                if ProcessInfo.processInfo.arguments.contains("--measure") {
                    let sig = "\(commitList.count)/\(self.mergedDevices.count)"
                    if sig != self.lastMeasureSig {
                        self.lastMeasureSig = sig
                        self.append("👥 设备 \(commitList.count) 台 → 合并后 \(self.mergedDevices.count) 行")
                    }
                }
                self.pruneStaleAdbEntries(commitList)
                self.refreshUSBConfig(commitList)
                self.trackUSBOnBus()
                self.syncTarget()
                self.refreshDiscoveredStates(commitList)
                // 手选那台掉线了就在这里取消选择 —— 掉线判定只认轮询
                self.reconcileUserPick()
                // 设备只支持一种投屏方式时，把 2 号卡开关自动拨到那一档
                self.syncLinkMode()
                self.updateHint()
                // 设备栏上屏变化日志：只在提交设备栏的同一帧按行差异输出
                self.syncDeviceRowLogs(silent: isSpecialPoll)
            }
        }
    }

    /// adb 列表里出现**不认识**的无线地址 → 读一次序列号：
    /// 序列号命中设备栏里的已知设备就补上 WiFi 状态（锁定）；读到的真实 SN 不属于现有设备，
    /// 就当新设备自动上屏（WiFi 状态，锁定）；读不到真实 SN 时本轮不认领、下一轮再试
    /// （2026-12-21 用户定：取消冷却表，每个轮询只试一次，读不到顺延下一轮）。
    ///
    /// ⛔ 只认「连上设备读到序列号再核对」，绝不由 IP 反查身份。
    /// ⛔ 认不出来的地址**不删映射、不断开**（那是别人的设备或别的 app 的连接）。
    ///
    /// 必须在 adbQueue 里调用（要跑 adb 命令）。
    private func adoptWirelessBySN(_ list: [Device]) {
        guard !usbOnly else { return }
        let candidates = list.filter { d in
            guard !d.isUSB, d.online, d.serial.contains(":") else { return false }
            let key = deviceKey(d)
            return !isKnownSerial(key, usb: false) && !isKnownSerial(d.serial, usb: false)
        }
        guard !candidates.isEmpty else { return }

        for d in candidates {
            let addr = d.serial
            let ip = String(addr.split(separator: ":").first ?? "")
            let meta = fetchMeta(serial: addr)
            let got = meta.sn
            guard !got.isEmpty else {
                debugLog("[WiFi认领] \(addr) 读不到序列号，本轮不认领（不断开，下一轮再试）")
                continue
            }
            let existingKey = presenceKeyForSN(got)
            let isNew = existingKey == nil
            if let k = existingKey, k != got, let old = presence[k], presence[got] == nil {
                presence[got] = old
                presence.removeValue(forKey: k)
            }
            upsertClaimedDevice(sn: got, addr: addr, ip: ip, port: record?.port ?? 5555,
                                brand: meta.brand, model: meta.model, android: meta.android,
                                market: meta.market, isTV: meta.isTV)
            if isNew {
                debugLog("[WiFi认领] \(addr) 的 SN \(got) 是新设备 → 自动上屏（WiFi，锁定）")
            } else {
                debugLog("[WiFi认领] \(addr) 的 SN \(got) 命中设备栏 → 补上 WiFi 状态（锁定）")
            }
        }
    }

    /// 按 SN 找总参数（设备栏）里的那条记录：key 通常就是 SN，兼容 key 不是 SN 的旧记录。
    private func presenceKeyForSN(_ sn: String) -> String? {
        guard !sn.isEmpty else { return nil }
        if presence[sn] != nil { return sn }
        return presence.first(where: { $0.value.serial == sn })?.key
    }

    /// upsertClaimedDevice 把一次「扫描/认领读到了真实 SN」写入总参数：缺记录就新建（让新设备也能自动上屏），
    /// 补齐机型/名字/电视标记，随后固化地址→SN 并标 WiFi 在线（markWifiOnline 置 wifiFresh 实现本轮锁定）。
    private func upsertClaimedDevice(sn: String, addr: String, ip: String, port: Int,
                                     brand: String, model: String, android: String,
                                     market: String, isTV: Bool) {
        guard !sn.isEmpty else { return }
        var st = presence[sn] ?? DevicePresence()
        if st.serial.isEmpty { st.serial = sn }
        if !brand.isEmpty || !model.isEmpty || !market.isEmpty {
            let kd = KnownDevice(serial: sn, brand: brand, model: model,
                                 market: market.isEmpty ? nil : market,
                                 android: android, lastIP: ip, lastSeen: Self.stamp(),
                                 isTV: isTV)
            let dn = composeDisplayName(brand: brand, model: model, market: market, fallback: "")
            st.apply(kd, displayName: dn)
        }
        if st.name.isEmpty {
            let dn = composeDisplayName(brand: st.brand, model: st.model, market: st.market, fallback: "")
            if !dn.isEmpty {
                st.name = dn
            } else if !model.isEmpty {
                st.name = model.replacingOccurrences(of: "_", with: "-")
            } else {
                st.name = sn
            }
        }
        if !ip.isEmpty { st.lastIP = ip }
        presence[sn] = st
        pinAlias(sn: sn, addr: addr)
        if !ip.isEmpty { pinAlias(sn: sn, addr: "\(ip):\(port)") }
        lastKnownIsTV[addr] = isTV
        pendingIdentify.remove(sn)
        markWifiOnline(sn: sn, addr: addr)
    }

    /// 轮询里的「网段扫描」分支（2026-12-21 用户定）：
    /// 每轮 2 秒扫一遍本机真实网段的 5555 端口（串联在 USB 分支之后）。
    /// 读到真实 SN：已在设备栏 → 补 WiFi 状态并锁定（不管之前纯 USB/纯无线/离线）；
    /// 不在设备栏 → 当新设备自动上屏（WiFi 状态，锁定）；读不到真实 SN → 断开、下一轮再试（不设冷却）。
    /// 投屏中 / 扫描 / 识别 / 自愈 / 僵死期间不跑；单飞，不阻塞轮询。
    private func pollScanLAN(port: Int, usbConfirmedIPs: Set<String>) {
        guard !vpnFrozen, !usbOnly else { return }
        guard ready, !demo, !running, !busy,
              !redetecting, !scanRunning, !progressFilling, !identifying else { return }
        guard !healing, !serverStuckNotified else { return }
        guard !pollScanInFlight else { return }

        // 排除集合：本轮 USB 三要素确认过的 IP、当前在线 WiFi 的 IP、本机 IP、本次运行记录的僵尸网段
        var skipIPs = usbConfirmedIPs
        for (_, st) in presence where st.isOnline && st.hasWifi && !st.lastIP.isEmpty {
            skipIPs.insert(st.lastIP)
        }
        let prefixes = LocalNetwork.scanPrefixes(recordIP: record?.ip)
            .filter { !zombiePrefixes.contains($0.prefix) }
        let myIPs = Set(LocalNetwork.lanIPv4s().map { $0.ip })
        let hosts = prefixes.flatMap { p in
            (1...254).map { h in (host: "\(p.prefix).\(h)", bind: p.bind) }
        }.filter { h in
            !myIPs.contains(h.host) && !skipIPs.contains(h.host)
        }
        guard !hosts.isEmpty else { return }

        let sig = "n=\(hosts.count),skip=\(skipIPs.count)"
        if sig != lastPollScanSig {
            lastPollScanSig = sig
            debugLog("[轮询扫描] 扫 \(hosts.count) 个地址找 \(port)（排除 \(skipIPs.count) 个本机/在线 WiFi/USB在管地址）")
        }
        pollScanInFlight = true
        let queue = DispatchQueue(label: "scrcpy.pollscan", attributes: .concurrent)
        let group = DispatchGroup()
        let hitLock = NSLock()
        var prefixHits: [String: Int] = [:]
        var stopped = false
        for h in hosts {
            group.enter()
            queue.async { [weak self] in
                defer { group.leave() }
                guard let self else { return }
                hitLock.lock()
                let stopNow = stopped
                hitLock.unlock()
                if stopNow || self.vpnFrozen || self.usbOnly { return }
                guard LocalNetwork.portOpen(h.host, port, timeoutMS: 400, bindTo: h.bind) else { return }
                // 按 /24 统计命中：真实局域网整段被 VPN 劫持时命中 > 阈值 → 立刻弹 VPN 提示并冻结
                let prefix = h.host.split(separator: ".").prefix(3).joined(separator: ".")
                hitLock.lock()
                if stopped || self.usbOnly {
                    hitLock.unlock()
                    return
                }
                prefixHits[prefix, default: 0] += 1
                let hits = prefixHits[prefix] ?? 0
                if hits > 200 {
                    stopped = true
                    hitLock.unlock()
                    self.triggerVpnWarn(prefix: prefix, hits: hits)
                    return
                }
                hitLock.unlock()
                guard !self.vpnFrozen, !self.usbOnly else { return }
                // 有响应立刻处理；要跑 adb，丢回串行 adbQueue
                self.adbQueue.async { self.adoptPollScanAddr(h.host, port: port) }
            }
        }
        group.notify(queue: adbQueue) { [weak self] in
            self?.pollScanInFlight = false
        }
    }

    /// 网段扫描命中某个地址（5555 端口通）→ connect → 读 SN：
    ///   - 读到真实 SN 且已在设备栏 → 补/刷新 WiFi 状态并锁定；
    ///   - 读到真实 SN 但不在设备栏 → 当新设备直接自动上屏（WiFi 状态，锁定）；
    ///   - 读不到真实 SN → 断开，下一轮再试（2026-12-21 用户定：不设冷却）。
    /// 必须在 adbQueue 里调用（要跑 adb 命令）。
    private func adoptPollScanAddr(_ ip: String, port: Int) {
        // 探测是异步的，此刻状态可能已经变了（开始投屏 / 开始探测 / 自愈）→ 全部重查
        guard !vpnFrozen, !usbOnly else { return }
        guard ready, !demo, !running, !busy,
              !redetecting, !scanRunning, !progressFilling, !identifying else { return }
        guard !healing, !serverStuckNotified else { return }
        // 已经在线的无线设备不用再连
        if presence.values.contains(where: { $0.isOnline && $0.hasWifi && $0.lastIP == ip }) { return }

        let addr = "\(ip):\(port)"
        let r = Shell.run(adbBin, ["connect", addr], timeout: Timeout.adbProbe)
        let out = r.output.lowercased()
        guard out.contains("connected to"), !out.contains("failed") else {
            debugLog("[轮询扫描] \(addr) 连接失败，下一轮再试")
            return
        }
        // connect 成功 ≠ 已可读：先等 adb 列表进入 device 再读 SN（最多 0.8 秒）
        _ = waitForAdbOnline(addr, timeout: 0.8)
        let meta = fetchMeta(serial: addr)
        let got = meta.sn
        guard !got.isEmpty else {
            debugLog("[轮询扫描] \(addr) 连上了但读不到 SN → 断开，下一轮再试")
            _ = Shell.run(adbBin, ["disconnect", addr], timeout: Timeout.adbShort)
            return
        }
        let oldKey = presenceKeyForSN(got)
        let oldIP = oldKey.flatMap { presence[$0]?.lastIP } ?? ""
        let isNew = oldKey == nil
        if let k = oldKey, k != got, let old = presence[k], presence[got] == nil {
            presence[got] = old
            presence.removeValue(forKey: k)
        }
        // 命中已知或新设备：写机型/名字 + 地址→SN + 标 WiFi 在线（markWifiOnline 置 wifiFresh）
        upsertClaimedDevice(sn: got, addr: addr, ip: ip, port: port,
                            brand: meta.brand, model: meta.model, android: meta.android,
                            market: meta.market, isTV: meta.isTV)
        // IP 换了的设备：清掉旧地址留下的离线记录与旧映射，别让同一台设备出现两行
        if !oldIP.isEmpty, oldIP != ip {
            for k in [oldIP, "\(oldIP):\(port)"] where k != got {
                if let old = presence[k], old.serial.isEmpty || old.serial == got {
                    presence.removeValue(forKey: k)
                    debugLog("[轮询扫描] 清除 SN \(got) 的旧地址记录 \(k)（IP 已换到 \(ip)）")
                }
            }
            let oldAddr = "\(oldIP):\(port)"
            if serialAlias[oldAddr] == got { serialAlias.removeValue(forKey: oldAddr) }
        }
        if isNew {
            debugLog("[轮询扫描] \(addr) 的 SN \(got) 是新设备 → 自动上屏（WiFi，锁定）")
        } else {
            debugLog("[轮询扫描] \(addr) 的 SN \(got) 命中设备栏 → 补上 WiFi 状态（锁定）")
        }
    }

    /// 对在线设备补一次 getprop（品牌/型号/Android/序列号）
    ///
    /// ⚠️ **不能只看「本会话识别过」**（2026-12-14 真机实测踩到）：
    /// 重新探测会 `presence.removeAll()`，但 `identifiedThisSession` 不清 ——
    /// 于是「扫描识别结束后才插上 USB」的设备，轮询看到它时因为「会话内已识别过」直接跳过，
    /// 没人再读 `getprop`，presence 里它的名字是空的 → 界面退化成型号代号。
    /// 真机日志：21:52 识别出 HUAWEI P50；21:53 重新探测后 21:53:25 轮询新增这台，
    /// 界面显示 `ABR-AL00`（`adb devices -l` 的 model 字段）、没有 SN 行、没有 Android 版本。
    ///
    /// 所以判据要改成「**presence 里这台设备到底有没有名字**」：
    /// 没名字就该补识别，不管本会话有没有识别过。
    private func identifyOnline(_ list: [Device]) {
        for dev in list where dev.online {
            // 已经识别过 **且** presence 里确实有名字 → 不用再问
            if identifiedThisSession.contains(dev.serial), presenceHasName(for: dev) { continue }
            // 已经定案（品牌 / 内部机型 / 市场名某一项连续 2 次读不到，或连 SN 都连续 2 次读不到）→ 不再白跑 getprop
            if metaSettled.contains(dev.serial) || metaSettled.contains(deviceKey(dev)) { continue }
            identifiedThisSession.insert(dev.serial)
            // 只有 ip:port 形式才取 IP；USB 的 serial 是纯 SN，取不出来就留空，
        // 否则会把 SN 当成 IP 去比对 lastIP，永远匹配不上（表现为设备名显示 ABR-AL00 而不是 HUAWEI P50）
        let ip = dev.serial.contains(":")
            ? String(dev.serial.split(separator: ":").first ?? "")
            : ""
            let tf = Date()
            let meta = fetchMeta(serial: dev.serial)
            let fetchMs = Date().timeIntervalSince(tf) * 1000
            guard !meta.brand.isEmpty || !meta.model.isEmpty || !meta.sn.isEmpty else {
                // ⚠️ **只进隐式日志，绝不写界面日志区**（2026-12-14 用户定）：
                // 读不到任何东西时下一轮还会再试，2 秒一轮写进显式日志就是刷屏。
                // 连 SN 都读不到也算一次失败：连续 2 次就定案，不再每 2 秒白跑（用户定：SN 也加 2 次上限）。
                let n = (snMissStreak[dev.serial] ?? 0) + 1
                snMissStreak[dev.serial] = n
                if n >= 2 {
                    // 身份与地址两种 key 都记一份：轮询里无线设备是按地址进来的
                    metaSettled.insert(dev.serial)
                    metaSettled.insert(deviceKey(dev))
                    debugLog(String(format: "[识别] %@ 连续 2 次什么都读不到（连 SN 都没有），不再补识别（getprop %.0fms）",
                                    displayAddr(dev.serial), fetchMs))
                } else {
                    debugLog(String(format: "[识别] %@ 型号读取失败，下一轮再试（连续 %d/2，getprop %.0fms）",
                                    displayAddr(dev.serial), n, fetchMs))
                }
                continue
            }
            // 读到东西了：SN 那一路的连续失败计数清零（必须是「连续」才算）
            snMissStreak[dev.serial] = 0
            // 数一数哪一项连续读不到（用户定的上限是 2 次）。读到了就把那一项清零 —— 必须「连续」才算。
            // 有 SN 就按 SN 记；SN 读不到时没有身份可用，按这台设备当前的 serial 记。
            // ⚠️ 不能只在「读到 SN」时才数：SN 读不到、但品牌和市场名也读不到（只有机型代号）的情况
            //    同样会每 2 秒重试一次，必须一起封顶。
            let streakKey = meta.sn.isEmpty ? dev.serial : meta.sn
            var s = metaMissStreak[streakKey] ?? (brand: 0, model: 0, market: 0)
            s.brand = meta.brand.isEmpty ? s.brand + 1 : 0
            s.model = meta.model.isEmpty ? s.model + 1 : 0
            s.market = meta.market.isEmpty ? s.market + 1 : 0
            metaMissStreak[streakKey] = s
            if s.brand >= 2 || s.model >= 2 || s.market >= 2 {
                metaSettled.insert(streakKey)
                metaSettled.insert(dev.serial)
                debugLog("[识别] \(streakKey) 连续 2 次读不到（品牌 \(s.brand) / 内部机型 \(s.model) / 市场名 \(s.market)），不再补识别")
            }
            let sn = meta.sn.isEmpty ? dev.serial : meta.sn
            main { self.rememberMeta(meta, serial: sn, ip: ip) }
            guard !identifiedSerials.contains(sn) else { continue }   // USB 与无线是同一台，只报一次
            identifiedSerials.insert(sn)
            // 「已识别 xxx」不再单独输出：信息会在「列表加入已识别设备」那一行体现，
            // 连续两行同样内容对用户是重复噪音。
            debugLog("[识别] \(sn) → \(meta.brand) \(meta.model) / \(meta.market) / Android \(meta.android)（getprop \(Int(fetchMs))ms）")
        }
    }

    /// presence 里这台设备是否**真的识别过**（brand / market 任一非空）。
    ///
    /// ⚠️ **不能认 `name` 字段**（2026-12-14 踩到，第一版就是错在这里）：
    /// `seedPresence` 在轮询里会给没识别的设备先塞一个名字 —— 它拿不到品牌和市场名，
    /// 就退化成 `adb devices -l` 的 model 字段，也就是 `ABR-AL00` 这种型号代号。
    /// 那个名字**正是我们要修的退化结果**，认它等于「拿 bug 当判据」，永远判定为「已识别」。
    ///
    /// `brand` / `market` 只有 `rememberMeta`（读 getprop）才会写，`seedPresence` 不碰它们 ——
    /// 所以「brand 或 market 非空」才等于真的识别过。
    ///
    /// ⚠️ 只查「身份 key」那条记录，不做地址反查 —— 设备身份只认 SN。
    private func presenceHasName(for dev: Device) -> Bool {
        let key = deviceKey(dev)
        guard let st = presence[key] ?? presence[dev.serial] else { return false }
        return !st.brand.isEmpty || !st.market.isEmpty
    }

    private var lastPruneAt = Date.distantPast

    /// 清掉 adb 里的僵尸条目：离线的 TCP 设备，且不是我们记录/已知的那台
    /// （典型来源：虚拟机 NAT 网段被扫到、或手动连过的失效地址）
    private func pruneStaleAdbEntries(_ list: [Device]) {
        guard !running else { return }              // 投屏期间绝不 disconnect 任何东西
        guard Date().timeIntervalSince(lastPruneAt) > 20 else { return }
        let keepIPs = Set([record?.ip, activeSerial?.split(separator: ":").first.map(String.init)]
                            .compactMap { $0 })
        let stale = list.filter { dev in
            guard !dev.online, !dev.isUSB, dev.serial.contains(":") else { return false }
            // 只有 ip:port 形式才取 IP；USB 的 serial 是纯 SN，取不出来就留空，
        // 否则会把 SN 当成 IP 去比对 lastIP，永远匹配不上（表现为设备名显示 ABR-AL00 而不是 HUAWEI P50）
        let ip = dev.serial.contains(":")
            ? String(dev.serial.split(separator: ":").first ?? "")
            : ""
            // 主机部分不是 IPv4 的一律是垃圾（例如把 USB 串号当地址连出来的 "SN:5555"）
            let looksLikeIPv4 = ip.split(separator: ".").count == 4
                && ip.split(separator: ".").allSatisfy { Int($0).map { (0...255).contains($0) } ?? false }
            if !looksLikeIPv4 { return true }
            return !keepIPs.contains(ip)
        }
        guard !stale.isEmpty else { return }
        lastPruneAt = Date()
        for dev in stale {
            _ = Shell.run(adbBin, ["disconnect", dev.serial], timeout: 5)
        }
        // 清理属于后台维护，只进 debug.log，不占设备栏显式日志（总原则 14.2）
        if stale.count == 1 {
            debugLog("🧹 已断开失效的 adb 连接：\(displayAddr(stale[0].serial))")
        } else {
            debugLog("🧹 已断开 \(stale.count) 条失效的 adb 连接")
        }
        // 总原则 1：这里在轮询周期内，禁止再 refresh() 走 performRefresh 直接覆盖 devices
        // （会绕过 presence + 占位 / 两拍保护）。断开的僵尸条目下一轮轮询自然反映即可。
    }

    /// 设备后来连上了：把探测列表里对应的行同步成「已识别」，别让界面自相矛盾
    private func refreshDiscoveredStates(_ list: [Device]) {
        guard !discovered.isEmpty else { return }
        for (idx, row) in discovered.enumerated() where row.state != "device" {
            guard list.contains(where: { $0.serial == row.addr && $0.online }) else { continue }
            var fixed = row
            fixed.state = "device"
            let rowKey = presence.keys.first { $0 == row.serial || presence[$0]?.serial == row.serial } ?? row.serial
            if let st = presence[rowKey], !st.serial.isEmpty {
                fixed.serial = st.serial
                fixed.brand = st.brand
                fixed.model = st.model
                fixed.android = st.android
            }
            discovered[idx] = fixed
            append("🧩 探测行已同步：\(displayAddr(row.addr)) → 已识别")
        }

        // 已经有设备在线时，把那些「连不上 / 端口未开 / 待验证」的死行清掉，
        // 否则界面上会出现「已连上 192.168.1.12」同时列着「192.168.1.34 端口不通」的矛盾
        let online = Set(list.filter { $0.online }.map { $0.serial })
        guard !online.isEmpty else { return }
        let before = discovered.count
        discovered.removeAll { $0.state != "device" && !online.contains($0.addr) }
        if discovered.count != before {
            append("🧹 清掉 \(before - discovered.count) 条已失效的探测记录")
        }
    }



    /// 读手机的 sys.usb.config（不走扫描，直接 adb shell）；10 秒节流
    private func refreshUSBConfig(_ list: [Device]) {
        guard let usb = list.first(where: { $0.isUSB && $0.online }) else {
            if !usbConfig.isEmpty { main { self.usbConfig = "" } }
            return
        }
        guard Date().timeIntervalSince(lastUSBConfigAt) > 10 else { return }
        lastUSBConfigAt = Date()
        let serial = usb.serial
        adbQueue.async { [weak self] in
            guard let self else { return }
            // ⚠️ 自愈期间全员让路（2026-12-14 用户定的 A 方案）：确诊僵死后只做自愈。
            guard !self.healing else { return }
            let r = Shell.run(self.adbBin, ["-s", serial, "shell", "getprop", "sys.usb.config"], timeout: 6)
            let value = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
            let bad = r.status != 0
                || value.lowercased().contains("error:")
                || value.lowercased().contains("not found")
            if bad {
                // 报错原样进 debug.log，但不当成配置值写进 usbConfig（保留上一次有效值）。
                // 典型场景：刚发完 adb tcpip，手机 adbd 正在重启时这一拍 getprop 撞上。
                self.debugLog("[USB配置] \(serial) sys.usb.config 读取失败（status=\(r.status)）：「\(value)」")
                return
            }
            self.debugLog("[USB配置] \(serial) sys.usb.config=「\(value)」")
            self.main {
                // 只写隐式日志；界面上不再显示 sys.usb.config（调试向信息，用户看不懂）
                self.usbConfig = value
            }
        }
    }

    /// 盯住系统 USB 总线：用来区分"线掉了"和"adbd/adb server 掉了"
    private func trackUSBOnBus() {
        guard !autoPaused else { return }
        // 只认"当前真的通过 USB 连着"的设备 SN。
        // 之前用 known.values.first 兜底，字典无序 → 会把电视的 SN 当成手机，
        // 两者谁先谁后一换就误报"物理移除/接入"。
        guard let usbSN = Self.adbDevices(adbBin).first(where: { $0.isUSB && $0.online })?.serial,
              !usbSN.isEmpty else { return }
        // SN 变了（换设备）就重建基线，避免拿旧基线比对造成假变化
        if usbSN != lastUSBProbedSN {
            lastUSBProbedSN = usbSN
            lastUSBOnBus = nil
        }
        let sn = usbSN
        let onBus = USBProbe.isOnBus(serial: sn)
        defer { lastUSBOnBus = onBus }
        guard let last = lastUSBOnBus, last != onBus else { return }
        // ⛔ **只进隐式日志，不写界面日志区**（2026-12-15 用户定）：
        // USB 在不在线，设备栏和 2 号卡已经够明细了；后台细节不必让用户全知道。
        // 两端一致：win 侧没有这套总线查询（代价太大），所以两边都不出这条显式提示。
        // 代码保留执行 —— 隐式日志里还能查到，技术排查照样用得上。
        if onBus {
            debugLog("[USB总线] \(sn) 接入")
        } else {
            debugLog("[USB总线] \(sn) 移除")
        }
    }

    /// 投屏意外中断后的诊断：若线还在总线上、只是 adb 侧丢了传输，只提示，不重启 server。
    /// （启动 / 退出都已 kill-server，双保险；这里再 kill 反而会踢掉别的连接，是隐患。）
    private func recoverIfUSBPresentButADBLost() {
        guard !autoPaused else { return }
        guard let sn = Self.adbDevices(adbBin).first(where: { $0.isUSB })?.serial,
              !sn.isEmpty, USBProbe.isOnBus(serial: sn) else { return }
        let hasUSBDevice = Self.adbDevices(adbBin).contains { $0.isUSB && $0.online }
        guard !hasUSBDevice else { return }
        // ⛔ 同上：只进隐式日志，不写界面日志区（2026-12-15 用户定，两端一致）。
        debugLog("[USB诊断] \(sn) 线还在总线上，但 adb 里看不到这台 USB 设备")
        main { self.refresh() }
    }

    // MARK: 演示模式

    private func applyDemo() {
        version = "5.0.1"
        ready = true
        if demoCount >= 3 {
            // 3 台在线设备的演示——先播放"探测过程"，2.5 秒后设备才出现
            devices = []
            booted = false
            scanRunning = true
            scanScanned = 0
            scanTotal = 0
            scanPhase = "正在扫描，发现 0 台设备"
            hint = "正在探测…"
            append("🧪 DEMO 模式：模拟局域网探测（3 台）")
            append("开始探测 192.168.1.0/24 的 IP…")
            // 分阶段打印，制造"探测中"的过程感
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self else { return }
                self.scanPhase = "扫描 192.168.1.1 ~ 254…"
                self.scanScanned = 80; self.scanTotal = 254
                self.append("🌐 网段：192.168.1.0/24（以太网 192.168.1.26）")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in
                guard let self else { return }
                self.scanScanned = 180
                self.append("发现 3 个候选，开始识别机型…")
                self.scanPhase = "正在识别 3 台设备"
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                guard let self else { return }
                self.demoFinish(self.demoCount)
            }
            return
        }

        devices = [
            Device(serial: "192.168.1.34:5555", state: "device", model: "ABR_AL00", isUSB: false),
            Device(serial: "192.168.1.51:5555", state: "device", model: "23013RK75C", isUSB: false)
        ]
        record = DeviceRecord(ip: "192.168.1.34", port: 5555, model: "ABR-AL00")
        applyDemoScanFinished()
        append("🧪 DEMO 模式：2 台在线设备 + 1 台未授权，所有写入已禁用")
        if ProcessInfo.processInfo.arguments.contains("--measure") {
            // 灌满日志，让日志区出现滚动，便于验证自绘滚动条会跟着动
            for i in 0..<60 { append("调试日志行 \(i) · 用于验证滚动条跟随滚动而变化位置") }
        }
    }

    /// demo 探测流程结束：灌入 N 台设备，走正常"探测完成"收尾
    private func demoFinish(_ n: Int) {
        struct F { let sn, brand, model, android, ip, market: String }
        let pool = [
            F(sn: "FPP0221914004477", brand: "HUAWEI", model: "ABR-AL00", android: "12", ip: "192.168.1.34", market: "HUAWEI P50"),
            F(sn: "8f3a2b1c", brand: "Xiaomi", model: "23013RK75C", android: "14", ip: "192.168.1.51", market: "Xiaomi 13"),
            F(sn: "8048701117040", brand: "SHARP", model: "LCD-xxDEM6A", android: "7.0.0", ip: "192.168.1.62", market: "SHARP LCD-xxDEM6A"),
            F(sn: "ZY22abcxyz", brand: "motorola", model: "XT2243-2", android: "13", ip: "192.168.1.73", market: "moto X40"),
            F(sn: "R58NABCDEFG", brand: "samsung", model: "SM-S918B", android: "14", ip: "192.168.1.84", market: "Galaxy S23 Ultra"),
        ]
        let cnt = min(n, pool.count)
        devices = (0..<cnt).map { i in
            let f = pool[i]
            return Device(serial: "\(f.ip):5555", state: "device", model: f.model, isUSB: false)
        }
        record = DeviceRecord(ip: pool[0].ip, port: 5555,
                              model: pool[0].model)
        discovered = []
        for i in 0..<cnt {
            let f = pool[i]
            discovered.append(DiscoveredDevice(ip: f.ip, port: 5555, serial: f.sn,
                                               brand: f.brand, model: f.model, android: f.android, state: "device"))
        }
        scanRunning = false
        scanScanned = 254
        scanTotal = 254
        booted = true
        targetSerial = ""
        userSelectedSerial = ""
        scanPhase = "发现 \(cnt) 台，请在列表里选用"
        hint = "\(cnt) 台在线，请点击「选用」"
        for i in 0..<cnt { append("✅ 已识别 \(pool[i].market)") }
        updateHint()
    }


    private func applyDemoScanFinished() {
        scanRunning = false
        scanScanned = scanTotal
        discovered = [
            DiscoveredDevice(ip: "192.168.1.34", port: 5555, serial: "FPP0221914004477",
                             brand: "HUAWEI", model: "ABR-AL00", android: "12", state: "device"),
            DiscoveredDevice(ip: "192.168.1.51", port: 5555, serial: "8f3a2b1c",
                             brand: "Xiaomi", model: "23013RK75C", android: "14", state: "device"),
            DiscoveredDevice(ip: "192.168.1.62", port: 5555, serial: "", brand: "", model: "",
                             android: "", state: "unauthorized")
        ]
        targetSerial = ""
        userSelectedSerial = ""
        scanPhase = "发现 2 台，请在列表里选用"
        hint = "发现多台设备，请点击「选用」"
        busy = false
    }

    // MARK: 线程辅助

    private func main(_ block: @escaping () -> Void) {
        if Thread.isMainThread { block() } else { DispatchQueue.main.async(execute: block) }
    }

    // MARK: 刷新

    func refresh() {
        guard !demo, ready, !vpnFrozen else { return }
        // ⚠️ 自愈期间全员让路（2026-12-14 用户定的 A 方案）：确诊僵死后只做自愈。
        guard !healing else { return }
        adbQueue.async { [weak self] in self?.performRefresh() }
    }

    /// 初始化与「重新探测」的唯一总流程入口（2026-12-17 用户定：不许两头各写一套）。
    ///
    /// 顺序：公共守卫 → （仅初始化）清记录 → 作废旧自动重连 → 公共健康闸门 →
    /// `runDetectFlow(initial:)`（公共状态重置 + 初始化预热/重新探测准备 + 共同收尾）。
    /// 差异只能通过 `initial` 分支表达；任何修复都要同时检查初始化与重新探测两条触发路径。
    func runDetect(initial: Bool = false) {
        // 初始化时 app 还没起来，不可能处于自愈中；只拦用户点的「重新探测」
        if !initial, blockedByHealing() { return }

        guard !demo, ready, !vpnFrozen else { return }
        // 投屏期间不做重新探测：本方法会先清空 devices / presence，
        // 而后续 startScan 又被 !running 拦下 —— 会卡在"探测中却没扫描"的死状态。
        // UI 已经把它置灰，这里再兜一道，防止将来新增入口时忘了。
        guard !running else {
            append("⚠️ 投屏中不能重新探测，先点「停止投屏」")
            debugLog("[重新探测] 投屏中，忽略本次请求")
            return
        }
        if initial {
            // 初始化专属：清上次记录/选择/记录文件（重新探测保留记录用于对齐当前在线无线地址）。
            // 记录文件只应该在"多设备选择"时起作用，单设备时一概不看。
            record = nil
            userSelectedSerial = ""
            targetSerial = ""
            wiredFallback = false
            try? FileManager.default.removeItem(at: Paths.deviceFile)
        }
        // ⚠️ 固定流程之前的**一次性健康闸门**（2026-12-16 用户定）。
        // 放后台跑，别卡界面；不通过就只弹修复弹窗、不开始预热与扫描。
        // ⚠️ 不走 adbQueue：队列里即使有一条正在执行的 connect 超时，也不能把重新探测堵在后面；
        //    闸门只做本地 socket 探测 + lsof，不碰 adb CLI。
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            guard !self.vpnFrozen else { return }
            guard !self.healing else { return }
            guard !self.preflightForeignStuck() else {   // 拦下：等恢复后再补做初始化
                return
            }
            if self.vpnFrozen { return }
            self.main {
                self.runDetectFlow(initial: initial)
            }
        }
    }

    /// `runDetect` 的异步后续（与入口同属一条总流程）。必须主线程进 —— 预热 UI 状态要同步一次性设好。
    private func runDetectFlow(initial isInitial: Bool) {
        guard !vpnFrozen else { return }
        // 仅 USB 模式：跳过全部局域网扫描，只刷新 USB 设备
        if usbOnly {
            warmingUp = false
            scanRunning = false
            redetecting = false
            progressFilling = false
            identifying = false
            showFinishingText = false
            scanPhase = ""
            autoPaused = false
            append("🔌 仅 USB 模式：跳过局域网扫描，刷新 USB 设备…")
            if demo { updateHint(); return }
            adbQueue.async { [weak self] in
                guard let self else { return }
                guard !self.healing, !self.vpnFrozen else { return }
                let stale = Self.adbDevices(self.adbBin).filter { !$0.isUSB }.map(\.serial)
                for addr in stale {
                    _ = Shell.run(self.adbBin, ["disconnect", addr], timeout: Timeout.adbShort)
                }
                self.performRefresh()
            }
            updateHint()
            return
        }
        // 预热 UI 状态**同步一次性设好**（在进异步之前）：3.5 秒内界面纹丝不动，绝不改任何 @Published。
        redetecting = true
        devices = []
        discovered = []
        // 清空之前先留个底（与 startScan / Windows 端 scanLAN 同构）：
        // 识别失败的地址要靠它恢复成离线行，否则电视这类设备会反复消失 / 出现。
        prevPresence = presence
        prevAlias = serialAlias
        presence.removeAll()
        serialAlias.removeAll()
        // 「最后选的那台」也跟着清：标记已经随总参数一起没了，
        // 留着它只会和标记对不上（投屏目标只认它，标记却是空的）。
        // ⚠️ 重新探测 = 一切重来，僵死快照一并作废（2026-12-14 用户定）
        invalidateStuckPick("重新探测")
        userSelectedSerial = ""
        targetSerial = ""
        // 行序记忆表一并清空：重新探测 = 一切重来，按新一轮上屏顺序重新排
        rowOrder.removeAll()
        rowOrderNext = 0
        rowLogPrev = []               // 探测阶段视作设备栏 0 行：基线归零
        pollScanInFlight = false
        lastPollScanSig = ""
        metaMissStreak.removeAll()    // 补识别的「连续读不到」计数归零：重新探测 = 给设备一次重新来过的机会
        snMissStreak.removeAll()      // 连 SN 都读不到的连续失败计数也归零，同上
        pendingIdentify.removeAll()   // 待识别的新设备也归零：重新探测 = 一切重来
        metaSettled.removeAll()       // 已定案（不再补识别）的设备也归零，同上
        pendingUSBDevices = []
        pendingUnreachable = []
        pendingVerified = []
        scanUSBWifiSkipIPs.removeAll()
        pendingUSBWifiRetry = []
        specialPollPending = false
        if isInitial {
            warmingUp = true
            scanPhase = "正在预热，请稍后"
            debugLog("[操作] 启动初始化（预热 3s + 扫描识别）")
        } else {
            warmingUp = false
            scanPhase = "正在扫描，发现 0 台设备"
            append("🔄 重新探测（设备 + 局域网 + USB）…")
            debugLog("[操作] 点了「重新探测」")
        }

        // 阶段一（仅初始化）：预热 —— kill + start server + TCP 扫网段排僵尸，固定 3.5 秒。
        // 全程只动后台，不碰任何界面状态（设备栏就是死的"正在预热"）。
        let warmT0 = Date()
        adbQueue.async { [weak self] in
            guard let self else { return }
            // ⚠️ 自愈期间全员让路（2026-12-14 用户定的 A 方案）：确诊僵死后只做自愈。
            guard !self.healing, !self.vpnFrozen else { return }
            var prefilled: [String]?
            if isInitial {
                // ⚠️ **顺序是铁律**：kill → 强杀残留 → 等 5037 释放 → **最后才 start-server**。
                // 必须以起服务收尾 —— 少了这一步，前面清理得再干净，启动后也没有服务可用。
                // （Windows 端 2026-12-14 踩过「先起服务再强杀」的坑：查残留时查到的正是
                //   自己刚起的那个，强杀把它杀了 → 启动结束时一个服务都没有 →
                //   读设备列表白等满超时、connect 全失败 → 首扫 0 设备。）
                self.resetServerAtStartup()
                self.main { self.append("🚀 启动初始化，正在启动 adb server …") }
                // TCP 扫所有网段（跳过本次运行已记录的僵尸 /24）
                let prefixes = LocalNetwork.scanPrefixes(recordIP: self.record?.ip)
                let myIPs = Set(LocalNetwork.lanIPv4s().map { $0.ip })
                let active = prefixes.filter { !self.zombiePrefixes.contains($0.prefix) }
                let hosts = active
                    .flatMap { p in (1...254).map { h in (host: "\(p.prefix).\(h)", bind: p.bind) } }
                    .filter { !myIPs.contains($0.host) }
                let raw = hosts.isEmpty ? [] : self.probeAll(hosts, port: self.record?.port ?? 5555, timeout: 600) { _ in }
                prefilled = self.classifyZombies(raw)
                if self.vpnFrozen { return }
                self.debugLog(String(format: "[预热] kill+start+TCP 用时 %.2fs，命中 %d，去僵尸后 %d",
                                     Date().timeIntervalSince(warmT0), raw.count, prefilled?.count ?? 0))
            }

            // 阶段二：预热补足到 3.5 秒（异步等待，不阻塞线程），然后一次性切到扫描阶段。
            // mac 预热固定 3 秒（win 保持 3.5，属平台差异）
            let remain = isInitial ? max(0, 3.0 - Date().timeIntervalSince(warmT0)) : 0
            DispatchQueue.global().asyncAfter(deadline: .now() + remain) {
                if self.vpnFrozen { return }
                self.adbQueue.async {
                    // ⚠️ 自愈期间全员让路（2026-12-14 用户定的 A 方案）：确诊僵死后只做自愈。
                    guard !self.healing, !self.vpnFrozen else { return }
                    let stale = Self.adbDevices(self.adbBin).filter { !$0.isUSB }.map { $0.serial }
                    if !stale.isEmpty {
                        self.debugLog("[重新探测] 断开 \(stale.count) 条旧连接")
                        for addr in stale {
                            _ = Shell.run(self.adbBin, ["disconnect", addr], timeout: Timeout.adbShort)
                        }
                    }
                    self.performRefresh()
                    self.main {
                        guard !self.vpnFrozen else { return }
                        // 预热→扫描切换**一次性完成**：清预热标志 + 设扫描文案，同一帧，无中间态
                        self.warmingUp = false
                        self.scanPhase = "正在扫描，发现 0 台设备"
                        self.startScan(reason: "🔍 正在扫描局域网和 USB 设备…", prefilledHits: prefilled)
                    }
                }
            }
        }
    }

    private func performRefresh() {
        guard !vpnFrozen else { return }
        if !running {
            // 重新探测：server 已在跑，直接起一下就行，不占用界面阶段
            _ = Shell.run(adbBin, ["start-server"], timeout: Timeout.adbShort)
        }
        var raw = Self.adbDevices(adbBin)
        if usbOnly { raw = raw.filter { $0.isUSB } }
        let list = pruneDeadDevices(raw)
        identifyOnline(list)
        main {
            // 重新探测期间不把设备填回去，等扫描结束一次性列出
            if !self.redetecting {
                // ⚠️ 必须沿用当前行序：这里以前直接赋值，设备栏会在点「选用」后闪换两行
                self.devices = self.keepRowOrder(list)
            }
            self.loadRecord()
            // 已经连着但记录里是别的地址（旧 IP）→ 对齐到在线那台
            // 注意：用户明确选了 USB（activeSerial 是 SN，无冒号）时**不要覆盖**，
            // 否则 record 被强行改成无线地址，会把局域网分组的"当前选定"绿字搞乱
            let onlineWireless = list.filter { !$0.isUSB && $0.online }
            let userChoseUSB = !(self.activeSerial?.contains(":") ?? true)   // activeSerial 无冒号 = USB
            if !userChoseUSB, onlineWireless.count == 1, let w = onlineWireless.first {
                let ip = String(w.serial.split(separator: ":").first ?? "")
                if !ip.isEmpty, self.record?.ip != ip {
                    let rec = DeviceRecord(ip: ip, port: 5555,
                                           model: w.model.isEmpty ? (self.record?.model ?? "") : w.model)
                    self.record = rec
                    self.saveRecord(rec)
                    self.append("📝 记录已对齐到当前在线设备：\(ip)")
                }
            }
            self.syncTarget()
            if !onlineWireless.isEmpty { self.wakeHint = false; self.wakeHintText = "" }
            self.reconcileUserPick()
            self.updateHint()
            if !self.redetecting { self.syncDeviceRowLogs() }
        }
        main { self.booted = true; self.updateHint() }
    }

    private static func adbDevices(_ adb: String) -> [Device] {
        let r = Shell.run(adb, ["devices", "-l"], timeout: Timeout.adbDevices)
        // ⚠️ 失败/超时**不要解析**：超时返回的是「命令超时（5 秒）：…」这句中文提示，
        // 按空格切开超过 2 段，会被 parseDevices 当成一台设备（serial = 「命令超时（5」）。
        // 后面的 IP 校验能挡住它不造成实际损害，但脏数据确实进过列表，从根上掐掉。
        guard r.status == 0 else { return [] }
        return parseDevices(r.output)
    }

    /// 带「这次询问成功了吗」的版本（2026-12-13 用户要求先备着，以后可能用到）。
    /// 现有的 adbDevices 保持原样，十二处调用一行不动 —— 这个版本目前没人调用。
    struct AdbDevicesResult {
        let devices: [Device]
        let ok: Bool          // 退出码 0
        let timedOut: Bool    // 退出码 124（Shell.run 的超时标记）
    }

    private static func adbDevicesFull(_ adb: String) -> AdbDevicesResult {
        let r = Shell.run(adb, ["devices", "-l"], timeout: Timeout.adbDevices)
        guard r.status == 0 else {
            return AdbDevicesResult(devices: [], ok: false, timedOut: r.status == 124)
        }
        return AdbDevicesResult(devices: parseDevices(r.output), ok: true, timedOut: false)
    }

    // MARK: - adb server 健康探测（2026-12-13）

    /// adb server 的三种状态。
    /// - alive：连上 5037 并正确回答了「你是什么版本」
    /// - unresponsive：**连上了但不回应** —— 这才是僵死（进程还在、端口还占着、但不处理请求）
    /// - notRunning：5037 没人听（服务没起，不是僵死）
    enum ServerHealth {
        case alive
        case unresponsive
        case notRunning
    }

    /// 轻量探测：直接连本地 5037 发一句 `host:version`，超时自己定（默认 1 秒）。
    ///
    /// **为什么不经过 adb 可执行文件**：`adb devices` 要服务把每台设备挨个问一遍，
    /// 某台设备卡住就会超时 5 秒 —— 而这 5 秒分不清「服务僵死」和「服务在等一台卡住的设备」。
    /// `host:version` 不涉及任何设备，服务自己就能答，所以：
    /// - 1 秒内答上来 → 服务活着（确诊）
    /// - 1 秒不回答   → 服务僵死（确诊）
    /// 证据是**双向完整**的，两个方向都能下结论。
    /// 开销：一次本地连接、一问一答几个字节，可以忽略。
    static func probeServerHealth(timeout: TimeInterval = 1.0) -> ServerHealth {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return .notRunning }
        defer { close(fd) }

        // ⚠️ **必须用非阻塞 + poll**（2026-12-13 实测踩坑）：
        // 第一版用 SO_RCVTIMEO 设 1 秒接收超时，在 macOS 上**没有生效** ——
        // 连上一个不响应的服务后 recv 永久阻塞，把整个后台队列卡死，轮询从此不再跑
        // （debug.log 停在僵死那一刻，之后一行都没有）。
        // 改成非阻塞 socket，所有等待都交给 poll，超时完全可控。
        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(5037).bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let ms = Int32(timeout * 1000)

        let rc = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { p in
                connect(fd, p, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if rc != 0 {
            // 非阻塞 connect：连不上是"还没连上"，要 poll 等它出结果
            guard errno == EINPROGRESS else { return .notRunning }
            var wfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            guard poll(&wfd, 1, ms) > 0 else { return .notRunning }
            var soErr: Int32 = 0
            var soLen = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &soErr, &soLen)
            guard soErr == 0 else { return .notRunning }
        }

        // adb 协议（实测确认）：
        // · 请求：长度是 **4 个字符的十六进制 ASCII**（如 "000c"），不是二进制 4 字节 —— 容易写错
        // · 回应：直接是 "OKAY" 或 "FAIL" 四个字节，**没有长度前缀**
        //   （完整回应形如 "OKAY00040029"，后面那段是版本号长度 + 版本号，我们不需要）
        let payload = Array("host:version".utf8)
        var req = Data(String(format: "%04x", payload.count).utf8)
        req.append(contentsOf: payload)

        let sent = req.withUnsafeBytes { raw -> Int in
            guard let base = raw.baseAddress else { return -1 }
            return send(fd, base, raw.count, 0)
        }
        guard sent == req.count else { return .unresponsive }

        // 这里就是僵死判定点：等可读，超时就说明它不回应。
        var rfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        guard poll(&rfd, 1, ms) > 0 else { return .unresponsive }

        var resp = [UInt8](repeating: 0, count: 4)
        let got = recv(fd, &resp, 4, 0)
        guard got == 4 else { return .unresponsive }

        let text = String(bytes: resp, encoding: .utf8) ?? ""
        return text == "OKAY" ? .alive : .unresponsive
    }

    /// 查 5037 占用者加载的是哪个可执行文件 —— 用来判断僵死的是不是**我们自己**的 server。
    ///
    /// 两步（都只在确诊僵死之后才跑，平时零开销）：
    /// 1. `lsof -nP -iTCP:5037 -sTCP:LISTEN -t` 拿占用者的进程号
    /// 2. `lsof -p <pid> -a -d txt -Fn` 拿它加载的可执行文件路径
    ///
    /// ⚠️ 不用 `ps` / `pgrep`：这台机器的 `/bin/ps` 是 setuid root，沙箱里执行会报
    /// `Operation not permitted`（桌面清理脚本踩过），`lsof` 没这个问题。
    ///
    /// 返回 nil = 查不到（lsof 失败 / 拿不到路径）。调用方按「别人的」处理 —— 出长文案，
    /// 因为长文案里的命令是通用的，什么情况都能解决。
    /// 5037 还有没有进程在监听（只查端口，不查路径 —— 自愈等待循环里要连着调，
    /// 每次都查路径太浪费）
    static func port5037Listening() -> Bool {
        let r = Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP:5037", "-sTCP:LISTEN", "-t"], timeout: 2)
        return r.status == 0 && !r.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 5037 的占用者：进程号 + 它加载的可执行文件路径。
    ///
    /// ⚠️ **path 可能是 nil**（lsof 第二步失败 / 拿不到 txt 路径）—— 但进程号已经查到了。
    /// 长文案要靠进程号给命令（2026-12-14 用户定），所以不能因为拿不到路径就把进程号一起丢掉。
    static func port5037Owner() -> (pid: Int32, path: String?)? {
        let r1 = Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP:5037", "-sTCP:LISTEN", "-t"], timeout: 2)
        guard r1.status == 0, let firstLine = r1.output.split(separator: "\n").first else { return nil }
        let pidStr = String(firstLine).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pidStr.isEmpty, pidStr.allSatisfy(\.isNumber), let pid = Int32(pidStr) else { return nil }

        let r2 = Shell.run("/usr/sbin/lsof", ["-p", pidStr, "-a", "-d", "txt", "-Fn"], timeout: 2)
        guard r2.status == 0 else { return (pid, nil) }
        // -F 的输出每行一个字段，n 开头的是路径；可能有多条（共享库），取第一条
        for line in r2.output.split(separator: "\n") where line.hasPrefix("n") {
            let path = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
            if !path.isEmpty { return (pid, path) }
        }
        return (pid, nil)
    }

    /// 僵死的是**我们自己**的 adb server 时给用户看的一句话（2026-12-13 用户拟）。
    /// 这种情况下用户重启 app 就能恢复（退出时 kill-server + 按进程号强杀自己那份）。
    /// 自己的 server 出问题（自愈失败 / 投屏中不自愈 / 试满上限）—— 一律这句短文案。
    /// ⚠️ **自己的 server 绝不出长文案**（2026-12-13 用户定）：长文案是给「别人的 server」
    /// 准备的，那种情况 app 无权动手、才需要用户开终端。
    static let serverStuckOwnGuide = "❗ adb 服务重启失败，请重启本 app 以恢复正常"

    /// 投屏进行中 + 自己的 server 僵死：**没有尝试过重启**（投屏中不自愈），
    /// 所以不能说「重启失败」。投屏结束后下一轮才会尝试自愈。
    /// ⚠️ 2026-12-16 用户定：文案必须和实际行为对上。
    static let serverStuckOwnWhileProjecting = "❗ adb服务端口无响应，投屏结束后将尝试重启服务"

    ///
    /// ⚠️ **命令必须按实测到的进程号给**（2026-12-14 用户定，与 win 对齐）：
    /// 原来给的是 `pkill -9 -f fork-server` —— 只杀命令行里带 fork-server 的进程。
    /// 占用者只要不是 adb server，这条命令就白给，用户照做完全无效、端口一直被占，
    /// app 每轮都判僵死并跳过 → 表现为「界面在、设备栏永远不更新」（win 真机实测踩到）。
    /// app 其实**已经查到了**进程号和完整路径，文案里却没带上，白白浪费。
    static func serverStuckGuide(pid: Int32?, path: String?) -> String {
        if let pid {
            let who = (path?.isEmpty == false) ? path! : "未知程序"
            return """
            ❗ adb 服务卡死了，无法连接设备，需清理后台。
            5037 端口被「\(who)」占用（进程号 \(pid)）。
            请用终端执行如下代码：  kill -9 \(pid)
            方法：按 ⌘ + 空格，输入「终端」，双击那个终端app图标，打开终端
            然后粘贴代码：按 ⌘ + V，再按回车执行。
            ⚠️ 代价：所有连着的安卓设备都会断开，别的正在用 adb 的程序也会断线。
            执行完所有设备自然恢复正常。
            """
        }
        // 查不到占用者（lsof 失败 / 没有 LISTENING 那一条）→ 没进程号可给，只能给通用命令。
        // ⚠️ 不含 `*` 通配符 —— zsh 遇到匹配不到文件的通配符会直接报 no matches found 并拒绝执行。
        return """
        ❗ adb 服务卡死了，无法连接设备，需清理后台。
        没查到是哪个程序占着 5037 端口。
        请用终端执行如下代码：  pkill -9 -f fork-server
        方法：按 ⌘ + 空格，输入「终端」，双击那个终端app图标，打开终端
        然后粘贴代码：按 ⌘ + V，再按回车执行。
        ⚠️ 代价：所有连着的安卓设备都会断开，别的正在用 adb 的程序也会断线。
        执行完所有设备自然恢复正常。
        """
    }

    private static func parseDevices(_ text: String) -> [Device] {
        var out: [Device] = []
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("List of devices") || line.hasPrefix("*") { continue }
            let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard parts.count >= 2 else { continue }
            let serial = parts[0]
            if serial.hasPrefix("emulator-") { continue }
            var model = ""
            var usb = false
            for field in parts.dropFirst(2) {
                if field.hasPrefix("model:") { model = String(field.dropFirst(6)) }
                if field.hasPrefix("usb:") { usb = true }
            }
            out.append(Device(serial: serial, state: parts[1], model: model, isUSB: usb))
        }
        return out
    }

    /// 同一台设备（按 SN 归并）可能同时有 USB 与无线两条连接，界面上只显示一行
    struct MergedDevice: Identifiable {
        let key: String
        let wireless: Device?
        let usb: Device?
        let other: Device?
        var isTV = false          // 电视/显示器等非手机大屏设备（仅用于名字后加图标）
        var id: String { key }
        var primary: Device { wireless ?? usb ?? other! }
        var hasBoth: Bool { wireless != nil && usb != nil }
    }

    /// 设备的唯一身份 = SN。
    /// 只认「连接设备时读到 SN 后固化的 serialAlias 映射」，**绝不通过 IP 反查 SN**。
    /// （IP 只用于投屏连接，不参与任何身份判断。）
    private func deviceKey(_ d: Device) -> String {
        // ① USB 设备的 serial 本身就是 SN
        if !d.isUSB, !d.serial.contains(":") { return d.serial }
        // ② 已固化过映射：连接读到 SN 时写入的
        if let sn = serialAlias[d.serial], !sn.isEmpty { return sn }
        // ③ 还没读到 SN —— 暂时用地址本身（识别阶段会读到 SN 并固化，之后不再用地址）
        return d.serial
    }

    /// 给「握手中 / 两拍确认待定」的设备补占位记录，让设备栏行、1 号卡、选用按钮都按「在场」处理。
    ///
    /// 握手期间或单轮抖动时 adb 列表里可能整条不见了，但总参数判定是
    /// 「暂保持在线」。如果只把判定做对、设备列表里却没有它，
    /// 界面照样会闪「设备离线 / 暂无设备」—— **判定和渲染必须一致**。
    /// USB 补 authorizing 占位；WiFi 补一条在线占位（仅用于这两拍内保持设备栏不变）。
    private func withHandshakingPlaceholders(_ list: [Device]) -> [Device] {
        var out = list
        for (key, st) in presence where st.isOnline {
            if pendingIdentify.contains(key) { continue }   // 待识别的先不补占位
            let sn = !st.serial.isEmpty ? st.serial : key
            if st.hasUSB, !sn.isEmpty, !sn.contains(":"),
               !out.contains(where: { $0.isUSB && ($0.serial == sn || deviceKey($0) == key) }) {
                out.append(Device(serial: sn, state: "authorizing", model: st.model, isUSB: true))
            }
            if st.hasWifi {
                let addr = !st.lastIP.isEmpty ? "\(st.lastIP):5555" : (key.contains(":") ? key : "")
                if !addr.isEmpty {
                    if let idx = out.firstIndex(where: { !$0.isUSB && deviceKey($0) == key }) {
                        // 已有无线条目但本轮是 offline/暂缺：临时提升为在线占位，保持同一个 id 不重复
                        if !out[idx].online {
                            out[idx] = Device(serial: out[idx].serial, state: "device",
                                              model: st.model, isUSB: false)
                        }
                    } else {
                        let placeholder = Device(serial: addr, state: "device",
                                                 model: st.model, isUSB: false)
                        if deviceKey(placeholder) == key {
                            out.append(placeholder)
                        }
                    }
                }
            }
        }
        return out
    }

    /// 放行「待识别」的新设备：识别完（或识别失败）就和设备行**同一帧**一起上屏。
    /// 这一轮不在线（还在握手）的先不放，等它真正在线、被识别过再说。
    private func releasePendingIdentify(_ list: [Device]) {
        guard !pendingIdentify.isEmpty else { return }
        let onlineKeys = Set(list.filter { $0.online }.map { deviceKey($0) })
        for key in Array(pendingIdentify) where onlineKeys.contains(key) {
            pendingIdentify.remove(key)
            guard let st = presence[key] else { continue }
            let n = nameFor(serial: key, fallback: st.name)
            debugLog("[上屏] \(key) 识别完成，放行上屏：\(n)（品牌「\(st.brand)」市场名「\(st.market)」）")
        }
    }

    /// 设备栏信息快照（调试用，2026-12-14 用户要求加）：
    /// 行的内容变了才打一行，每行写清「身份 / 显示名 / adb 状态 / 名字来源」，
    /// 用来确认「上屏那一刻信息就是全的」，没有先出半成品再变。
    private func logRowSnapshot() {
        let rows = mergedDevices
        let sig = rows.map { m -> String in
            let d = m.primary
            let st = presence[m.key]
            let identified = !(st?.brand.isEmpty ?? true) || !(st?.market.isEmpty ?? true)
            return "\(m.key)|\(displayName(for: d))|\(d.state)|\(identified ? "已识别" : "退化名字")"
        }.joined(separator: " ;; ")
        guard sig != lastRowSignature else { return }
        lastRowSignature = sig
        debugLog("[设备栏] \(rows.count) 行：\(sig.isEmpty ? "(空)" : sig)")
    }

    // MARK: - 设备栏上屏变化日志（总原则 14.2）

    /// 设备栏「上一帧实际画出来的一行」的日志判据快照。
    private struct RowLogSnap {
        let key: String
        let title: String
        let isTV: Bool
        let online: Bool
        let usb: Bool
        let wifi: Bool
        let ip: String
    }

    private func looksLikeIPv4(_ s: String) -> Bool {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        for p in parts {
            guard !p.isEmpty, p.count <= 3, p.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let n = Int(p), n >= 0, n <= 255 else { return false }
        }
        return true
    }

    /// 取该行上屏无线地址对应的 IP（仅 IPv4，不带端口）；取不到再回落总参数 LastIP。
    private func rowIPForLog(_ row: MergedDevice) -> String {
        guard let w = row.wireless else { return "" }
        if let host = w.serial.split(separator: ":", maxSplits: 1).first.map(String.init),
           looksLikeIPv4(host) {
            return host
        }
        if let ip = presence[row.key]?.lastIP, looksLikeIPv4(ip) { return ip }
        if let st = presence.values.first(where: { !$0.serial.isEmpty && $0.serial == row.key }),
           looksLikeIPv4(st.lastIP) { return st.lastIP }
        return ""
    }

    private func rowWiFiConnLine(_ base: String, _ ip: String) -> String {
        ip.isEmpty ? base : base + "：IP " + ip
    }

    private func newRowLogLine(_ c: RowLogSnap) -> String {
        let icon = c.isTV ? "🖥" : "📱"
        let kind = c.isTV ? "电视/盒子" : "手机/平板"
        var line = "\(icon) 列表加入已识别设备（\(kind)）：\(c.title)"
        guard c.online else { return line + "，当前离线" }
        let conn: String
        if c.usb && c.wifi {
            conn = "USB+Wi-Fi"
        } else if c.usb {
            conn = "USB"
        } else if c.wifi {
            conn = "Wi-Fi"
        } else {
            return line + "，当前离线"
        }
        line += "，连接方式：\(conn)"
        if c.wifi && !c.ip.isEmpty { line += "，IP地址：\(c.ip)" }
        return line
    }

    /// 在 UI 提交设备栏的同一帧比较「上一帧设备栏 vs 本帧设备栏」，差异直接 append 显式日志。
    /// 只认上屏行差异，与后台 presence / pending / 握手 / 探测过程完全切断。
    /// 必须在主线程调用（appendForce 同步写入 @Published log，与 @Published devices 同帧）。
    private func syncDeviceRowLogs(silent: Bool = false) {
        // 扫描 / 补满 / 识别 / 重新探测 / 预热阶段：设备栏视作 0 行，只重置基线不产日志
        if scanRunning || redetecting || identifying || progressFilling || warmingUp {
            rowLogPrev = []
            return
        }
        let rows = mergedDevices
        var curr: [RowLogSnap] = []
        var seen = Set<String>()
        for r in rows {
            guard !r.key.isEmpty, !seen.contains(r.key) else { continue }
            seen.insert(r.key)
            let d = r.primary
            let usb = r.usb != nil
            let wifi = r.wireless != nil
            let online = usb || wifi
            let ip = (online && wifi) ? rowIPForLog(r) : ""
            curr.append(RowLogSnap(key: r.key,
                                   title: displayName(for: d),
                                   isTV: r.isTV,
                                   online: online,
                                   usb: online && usb,
                                   wifi: online && wifi,
                                   ip: ip))
        }
        var prevByKey: [String: RowLogSnap] = [:]
        for p in rowLogPrev { prevByKey[p.key] = p }

        var lines: [String] = []
        for c in curr {
            guard let p = prevByKey[c.key] else {
                lines.append(newRowLogLine(c))
                continue
            }
            let name = c.title.isEmpty ? p.title : c.title
            if !p.online && !c.online { continue }
            if p.online && !c.online {
                lines.append("检测到 \(name) 已离线")
                continue
            }
            if !p.online && c.online {
                if c.usb && c.wifi {
                    var base = "检测到 \(name) 已上线：USB + Wi-Fi"
                    if !c.ip.isEmpty { base += "（IP \(c.ip)）" }
                    lines.append(base)
                } else if c.usb {
                    lines.append("检测到 \(name) 的 USB 已连接")
                } else if c.wifi {
                    lines.append(rowWiFiConnLine("检测到 \(name) 的 Wi-Fi 已连接", c.ip))
                }
                continue
            }
            // 前后都在线：按链路集合变化归并成一条（同一帧只出一行）
            let addedUSB = c.usb && !p.usb
            let removedUSB = p.usb && !c.usb
            let addedWifi = c.wifi && !p.wifi
            let removedWifi = p.wifi && !c.wifi
            if addedUSB && !addedWifi && !removedUSB && !removedWifi {
                lines.append("检测到 \(name) 的 USB 已连接")
            } else if addedWifi && !addedUSB && !removedUSB && !removedWifi {
                lines.append(rowWiFiConnLine("检测到 \(name) 的 Wi-Fi 已连接", c.ip))
            } else if removedUSB && !removedWifi && !addedUSB && !addedWifi {
                lines.append("检测到 \(name) 的 USB 已断开")
            } else if removedWifi && !removedUSB && !addedUSB && !addedWifi {
                lines.append("检测到 \(name) 的 Wi-Fi 已断开")
            } else if removedUSB && addedWifi && !removedWifi && !addedUSB {
                lines.append(rowWiFiConnLine("检测到 \(name) 的 USB 已断开，Wi-Fi 已连接", c.ip))
            } else if removedWifi && addedUSB && !removedUSB && !addedWifi {
                lines.append("检测到 \(name) 的 Wi-Fi 已断开，USB 已连接")
            }
        }
        // 正常阶段设备栏只增不减；兜底处理极端情况下整行消失（按上一帧顺序补发离线）
        for p in rowLogPrev where !seen.contains(p.key) {
            if p.online { lines.append("检测到 \(p.title) 已离线") }
        }
        rowLogPrev = curr
        if silent {
            debugLog("[保护轮询] 本轮 UI 日志静音（差异 \(lines.count) 行不输出、不补发）")
            return
        }
        for l in lines { appendForce(l) }
    }

    /// 把 USB / 无线按设备号合并，顺序按首次出现
    var mergedDevices: [MergedDevice] {
        var order: [String] = []
        var groups: [String: [Device]] = [:]
        for d in devices {
            let k = deviceKey(d)
            if groups[k] == nil { order.append(k) }
            groups[k, default: []].append(d)
        }
        // 第一次归并：按设备号（SN）分组
        var rows: [MergedDevice] = order.map { k in
            let g = groups[k] ?? []
            // 电视标记：k 已经是按 SN 归一后的 key，直接用（设备身份一律认 SN，不用 IP）
            let tv = presence[k]?.isTV ?? false
            return MergedDevice(
                key: k,
                wireless: g.first { !$0.isUSB && $0.online },
                // 握手中的 USB 设备按「USB 在线」显示，不让它掉进 other 变成离线红字
                usb: g.first { $0.isUSB && ($0.online || $0.handshaking) },
                other: g.first { !$0.online && !$0.handshaking },
                isTV: tv
            )
        }

        // 补上「已离线但仍在总参数里」的设备行：设备栏只增不减，掉线不能消失，只是状态变离线。
        // ⛔ 但扫描 / 识别期间绝不显示（固定流程：设备栏只在上屏那一刻出现），
        //    否则会出现"还在扫描，设备栏已经有离线设备"的错位。
        guard !redetecting, !identifying, !progressFilling else { return rows }
        // 查重要按 SN，不能只看 key —— 同一台设备可能同时存在
        // "SN 作为 key 的在线行" 和 "ip:port 作为 key 的旧离线行"，按 key 比会重复显示。
        var onlineSNs = Set<String>()
        for r in rows {
            if let d = r.wireless ?? r.usb ?? r.other {
                let sn = deviceKey(d)
                if !sn.isEmpty { onlineSNs.insert(sn) }
            }
        }
        // 离线行之间也要按 SN 去重：同一台设备可能同时留下"SN 作 key"和"ip:port 作 key"
        // 两条离线记录，只跟在线行比会重复显示两行离线。
        // 先处理 key == serial 的（信息最全），再处理其余，保证留下的是完整那条。
        var seenSN = onlineSNs
        // 已有行里出现过的"地址"（ip:port 形式）：用来兜住"同一台设备一行是 ip:port、
        // 一行是 SN"却因 serialAlias 缺失关联不上的情况，避免重复两行。
        var coveredAddr = Set<String>()
        for r in rows {
            if let d = r.wireless ?? r.usb ?? r.other { coveredAddr.insert(d.serial) }
        }
        func appendOfflineRow(_ key: String, _ st: DevicePresence) {
            if onlineSNs.contains(key) { return }
            // 待识别的新设备先不上屏：等机型信息拿全了再一起出现（否则会闪半成品名字）
            if pendingIdentify.contains(key) { return }
            if !st.serial.isEmpty, seenSN.contains(st.serial) { return }
            if !st.lastIP.isEmpty, coveredAddr.contains("\(st.lastIP):5555") { return }
            guard !st.serial.isEmpty || !st.name.isEmpty || !st.model.isEmpty else { return }
            if !st.serial.isEmpty { seenSN.insert(st.serial) }
            // 用一条 offline 的占位记录撑起这一行（serial 优先用 SN，其次上次 IP）
            let serial = !st.serial.isEmpty ? st.serial
                       : (!st.lastIP.isEmpty ? "\(st.lastIP):5555" : key)
            coveredAddr.insert(serial)
            // ⚠️ **总参数说它还在线时，必须按在线行显示**（2026-12-14 复测踩到）：
            // 握手期间 adb 里整条不见了，但判定是「握手中，不判掉线」——
            // 判定没错，可这里只看 adb 列表，设备不在列表里就补一条离线行，
            // 界面照样闪红色「设备离线」。判定和渲染必须一致。
            if st.isOnline {
                let placeholder = Device(serial: serial, state: "authorizing",
                                         model: st.model, isUSB: st.hasUSB)
                rows.append(MergedDevice(key: key,
                                         wireless: st.hasUSB ? nil : placeholder,
                                         usb: st.hasUSB ? placeholder : nil,
                                         other: nil, isTV: st.isTV))
                return
            }
            let placeholder = Device(serial: serial, state: "offline",
                                     model: st.model, isUSB: false)
            rows.append(MergedDevice(key: key, wireless: nil, usb: nil,
                                     other: placeholder, isTV: st.isTV))
        }
        // presence 是 Dictionary，遍历顺序由哈希决定（增删后可能重排）→ 离线行的顺序不由我们决定，
        // 界面上看就是设备行会「自己换位置」。先把 key 排好序再遍历，保证同一批设备的顺序永远一致
        // （与 Windows 端 `sort.Strings(presenceKeys)` 同构）。
        let presenceKeys = presence.keys.sorted()
        for key in presenceKeys where key == presence[key]?.serial {
            if let st = presence[key] { appendOfflineRow(key, st) }
        }
        for key in presenceKeys where key != presence[key]?.serial {
            if let st = presence[key] { appendOfflineRow(key, st) }
        }

        // 第二次归并（补漏）：刚连上无线、机型缓存里还没有它的 SN 时，上面会分成两行。
        // 这时 adb 报的 model 字符串两端是一致的（同一个 ABR_AL00），用它兜一次：
        // 仅当同 model 只有一个候选时才合并，避免两台同型号被错误并成一台。
        func modelKey(_ d: Device) -> String {
            d.model.lowercased().replacingOccurrences(of: "_", with: "-")
        }
        var merged: [MergedDevice] = []
        var consumed = Set<Int>()
        for i in rows.indices {
            if consumed.contains(i) { continue }
            var row = rows[i]
            consumed.insert(i)
            if row.wireless == nil || row.usb == nil {
                let anchor = row.wireless ?? row.usb ?? row.other
                let mk = anchor.map(modelKey) ?? ""
                if !mk.isEmpty {
                    // 找同 model、且方向互补、且唯一的那一组的行
                    let candidates = rows.indices.filter { j in
                        guard j != i, !consumed.contains(j) else { return false }
                        let r = rows[j]
                        guard let other = r.wireless ?? r.usb ?? r.other else { return false }
                        guard modelKey(other) == mk else { return false }
                        // 互补：一边有无线另一边有 USB
                        return (row.wireless != nil && row.usb == nil && r.usb != nil && r.wireless == nil)
                            || (row.usb != nil && row.wireless == nil && r.wireless != nil && r.usb == nil)
                    }
                    if candidates.count == 1 {
                        let j = candidates[0]
                        let r = rows[j]
                        row = MergedDevice(key: row.key,
                                           wireless: row.wireless ?? r.wireless,
                                           usb: row.usb ?? r.usb,
                                           other: row.other ?? r.other,
                                           isTV: row.isTV || r.isTV)
                        consumed.insert(j)
                    }
                }
            }
            merged.append(row)
        }
        return stabilizeRowOrder(merged)
    }

    /// 行序记忆表：身份（SN）→ 这台设备**第一次出现在设备栏**时拿到的序号。
    ///
    /// 2026-12-14 用户定：设备一旦上屏就固定位置 —— 掉线、恢复都不许换位，
    /// 界面上只是右侧状态变「离线」。原来掉线的设备会被补到末尾，恢复后也回不去原位
    /// （行序恢复函数按"当前列表里的旧位置"排，而它掉线期间已经不在列表里了）。
    ///
    /// - 记忆表里没有的（真正的新设备，例如新插的纯 USB）→ 追加到最后。
    /// - **重新探测 / 重置 App 时清空**（一切重来，按新一轮上屏顺序重新排）。
    /// - 不落盘：重启 App 自然按当次扫描顺序排。
    private var rowOrder: [String: Int] = [:]
    private var rowOrderNext = 0

    /// 行的身份：只认 SN。**不做任何"由地址反查 SN"的推断** ——
    /// 只是把总参数里这条记录自己记着的 serial 读出来，
    /// 好让「先用地址当身份、后学到真 SN」的同一台设备共用同一个序号。
    private func rowIdentity(_ r: MergedDevice) -> String {
        guard let d = r.wireless ?? r.usb ?? r.other else { return r.key }
        let k = deviceKey(d)
        if let st = presence[k], !st.serial.isEmpty { return st.serial }
        return k
    }

    /// 给每一行分配（或读取）记忆序号，并按它稳定排序。
    /// 只在设备栏真的上屏之后才会被调用（扫描 / 识别期间 mergedDevices 会提前返回）。
    private func stabilizeRowOrder(_ rows: [MergedDevice]) -> [MergedDevice] {
        for r in rows {
            let id = rowIdentity(r)
            if rowOrder[id] == nil {
                rowOrder[id] = rowOrderNext
                rowOrderNext += 1
                debugLog("[行序] \(id) 首次上屏，序号 \(rowOrder[id] ?? -1)")
            }
        }
        return rows.enumerated()
            .sorted { a, b in
                let ra = rowOrder[rowIdentity(a.element)] ?? Int.max
                let rb = rowOrder[rowIdentity(b.element)] ?? Int.max
                if ra != rb { return ra < rb }
                return a.offset < b.offset
            }
            .map { $0.element }
    }

    var usbDevice: Device? { devices.first { $0.isUSB && $0.online } }
    /// **在场**的 USB 设备（含握手中）：界面上当正常显示，不闪「设备离线」。
    /// ⛔ 只用于显示与提示；投屏、自动探测仍然只认 `usbDevice`（真可用才算）。
    var usbPresent: Device? { devices.first { $0.isUSB && ($0.online || $0.handshaking) } }
    var wirelessDevices: [Device] { devices.filter { !$0.isUSB && $0.online } }
    var wirelessDevice: Device? { wirelessDevices.first }
    var offlineDevice: Device? { devices.first { !$0.online && !$0.handshaking } }



    /// 局域网分组要展示的行：**在线的无线设备** + 扫描发现的结果（按 addr 去重）
    /// —— 在线 WiFi 设备即使没扫描过也必须显示，所以这里从 devices 派生
    var lanRows: [DiscoveredDevice] {
        var out: [DiscoveredDevice] = []
        var seen = Set<String>()
        // ① 先放进线的无线设备（转成 DiscoveredDevice 展示格式）
        for d in wirelessDevices {
            let ip = String(d.serial.split(separator: ":").first ?? "")
            let port = Int(d.serial.split(separator: ":").last ?? "5555") ?? 5555
            let st = presence[deviceKey(d)]
            out.append(DiscoveredDevice(
                ip: ip, port: port,
                serial: st?.serial ?? "",
                brand: st?.brand ?? "",
                model: st?.model ?? "",
                market: st?.market ?? "",
                android: st?.android ?? "",
                state: "device"
            ))
            seen.insert(d.serial)
        }
        // ② 再补上扫描发现、但还没在线的（保持扫描时的顺序与状态）
        for row in discovered where !seen.contains(row.addr) {
            out.append(row)
            seen.insert(row.addr)
        }
        return out
    }

    /// 可投屏的设备：无线设备 + 「纯 USB 设备」（即这台 USB 没有对应的无线在线的）
    /// —— USB 兜底只针对"同一台设备"，不同设备的纯 USB 也应可被选择
    var selectableDevices: [Device] {
        // 无线设备全算
        var list = wirelessDevices
        // 纯 USB：这台 USB 的 SN 没有出现在任何无线设备的 SN 里，才算"独立的纯 USB"
        for usb in devices where usb.isUSB && (usb.online || usb.handshaking) {
            let usbSN = deviceKey(usb)
            let hasWireless = wirelessDevices.contains { deviceKey($0) == usbSN }
            if !hasWireless {
                list.append(usb)
            }
        }
        return list
    }

    /// 当前生效的设备 —— 投屏目标**只认用户最后选的那台**：
    ///   ① 用户手选的那台（userSelectedSerial）且仍在线 → 就是它，**绝不换人**
    ///   ② 没有手选、且只有一台在线 → 自动选它（同时清掉其他设备残留的已选标记）
    ///   ③ 其余一律 nil（界面显示「请选择」，启动投屏置灰）
    ///
    /// ⛔ 没有任何「找不到就退回第一台 / 退回 USB」的兜底 —— 选 A 投 B 就是这么来的。
    ///    手选那台不在了，就老老实实回到无人被选中的状态。
    var activeSerial: String? {
        // ① 只认「用户最后选的那台」：标记（isPicked）与 userSelectedSerial 必须同时成立。
        //    双在线时同一台机器有两条链路，**按 2 号卡开关选**（2026-12-15 用户定）：
        //    开关拨在无线就返回无线那条、拨在 USB 就返回 USB 那条；该链路不在才退到另一条。
        var pickedRow: MergedDevice?
        var onlineRows: [MergedDevice] = []
        // 关键：按**合并后的设备行**统计，而不是原始 adb 记录。
        // 双在线（USB+WiFi 同一台机器）在 devices 里是两条，按条数算会误判成"多台"，
        // 导致唯一一台机器也不自动选中。
        for row in mergedDevices {
            // 握手中的设备也算「在场」：否则 1 号卡会在握手那几秒闪成「暂无设备」
            guard let d = row.wireless ?? row.usb ?? row.other, d.online || d.handshaking else { continue }
            let k = deviceKey(d)
            guard (presence[k]?.isOnline ?? d.online) else { continue }
            onlineRows.append(row)
            guard !userSelectedSerial.isEmpty, k == userSelectedSerial,
                  presence[k]?.isPicked == true else { continue }
            if pickedRow == nil { pickedRow = row }
        }
        if let r = pickedRow { return serial(for: r) }
        // ② 只有一台在线 → 就是它（一台 offline + 一台在线，应当自动选在线那台）
        //    ⚠️ 自动选中**不写「已选」标记**（isPicked）：标记只属于用户手点。
        //    只有一个在线设备时界面上本来就不出现选择控件；万一之后第二台上线，
        //    自动选中留下的标记会变成「有胶囊却投不了」的孤儿标记。
        if onlineRows.count == 1 {
            let only = onlineRows[0]
            // 顺手清掉其他设备残留的已选标记（掉线那台的标记不会自己消失，
            // 不清就可能同时出现两个「已选」）。
            // ⚠️ **僵死期间 + 恢复宽限内不清**（2026-12-14 用户定）：僵死时设备「离线」是假的，
            // 这条分支会把僵死前选的那台的标记抹掉 —— 与 reconcileUserPick 是同一个坑。
            if pickHoldNow {
                debugLog("[选择] 僵死/宽限内，不清残留标记")
                return serial(for: only)
            }
            for key in Array(presence.keys) where presence[key]?.isPicked == true {
                presence[key]?.isPicked = false
                debugLog("[选择] 只剩一台在线，清掉 \(key) 残留的已选标记")
            }
            return serial(for: only)
        }
        // ③ 多台且没人被标记
        return nil
    }

    /// 当前在线设备数量（上屏口径，1 号卡第四行的底数）。
    /// **以上屏为准**：设备栏这一行画出了 USB 或 WiFi 图标就算在线
    /// （握手中也按在线显示，与设备栏「握手中不闪离线」一致）；**离线行没有图标，不算**。
    /// 按**合并后的设备行**数 —— 双在线（USB+WiFi 同一台机器）算 1 台。
    var onlineDeviceCount: Int {
        var n = 0
        for row in mergedDevices where row.usb != nil || row.wireless != nil { n += 1 }
        return n
    }

    /// 1 号卡第四行真正显示的数字（2026-12-15 用户定）：
    ///   · **识别阶段**（初始化与重新探测**等同对待**）→ 显示扫描的 N；
    ///   · **上屏阶段** → 用上屏口径的在线设备数量。
    ///
    /// N 取 `scanShownCount`（界面上真正显示的那个计数）而不是 `scanDeviceCount`（真实值）——
    /// 这样它和扫描文案「正在扫描，发现 N 台设备」在屏幕上永远一致，不会一个跳一个不跳。
    var statusDeviceCount: Int {
        if warmingUp || scanRunning || redetecting || progressFilling || identifying {
            return scanShownCount
        }
        return onlineDeviceCount
    }

    /// UI 专用：这一行（合并后的设备）是否处于"已选定"状态。
    /// 与 win 版一致 —— USB/WiFi 任一链路命中 presence.isPicked 就算选中，
    /// 不依赖 activeSerial 返回的是哪条链路（那是投屏目标，规则不同）。
    func isPicked(_ m: MergedDevice) -> Bool {
        func hit(_ d: Device?) -> Bool {
            guard let d, d.online || d.handshaking else { return false }
            return presence[deviceKey(d)]?.isPicked == true
        }
        return hit(m.usb) || hit(m.wireless) || hit(m.other)
    }

    /// 多台在线但用户还没选
    var isUndecided: Bool { selectableDevices.count > 1 && activeSerial == nil }

    // MARK: - 2 号卡「投屏方式」开关（2026-12-15 用户定的改版）

    /// 这一行按开关挑一条链路返回序列号；开关那条不在就退到另一条。
    private func serial(for row: MergedDevice) -> String {
        let usb = row.usb.flatMap { ($0.online || $0.handshaking) ? $0.serial : nil }
        let wifi = row.wireless.flatMap { ($0.online || $0.handshaking) ? $0.serial : nil }
        if linkMode == .usb { return usb ?? wifi ?? row.primary.serial }
        return wifi ?? usb ?? row.primary.serial
    }

    /// 当前生效的那一行（用户手选的那台，或唯一在线的那台）。
    var selectedRow: MergedDevice? {
        var picked: MergedDevice?
        var online: [MergedDevice] = []
        for row in mergedDevices {
            guard let d = row.wireless ?? row.usb ?? row.other, d.online || d.handshaking else { continue }
            let k = deviceKey(d)
            guard (presence[k]?.isOnline ?? d.online) else { continue }
            online.append(row)
            if picked == nil, !userSelectedSerial.isEmpty, k == userSelectedSerial,
               presence[k]?.isPicked == true {
                picked = row
            }
        }
        return picked ?? (online.count == 1 ? online[0] : nil)
    }

    /// 当前选中设备支持哪几种投屏方式 —— **严格按设备栏上屏画出的图标**（2026-12-15 用户定）。
    /// 图标怎么画的（`mergedRow` 里 `if m.usb != nil` / `if m.wireless != nil`），这里就怎么算，
    /// 判定与肉眼所见永远是同一份数据。
    var selectedLinkSupport: LinkSupport {
        if usbOnly {
            guard let row = selectedRow, row.usb != nil else { return .none }
            return .usbOnly
        }
        guard let row = selectedRow else { return .none }
        let usb = row.usb != nil
        let wifi = row.wireless != nil
        switch (usb, wifi) {
        case (true, true): return .both
        case (true, false): return .usbOnly
        case (false, true): return .wifiOnly
        default: return .none
        }
    }

    /// 预填充阶段：肉眼看到的设备栏**不是最终态**，2 号卡一律不判定（2026-12-15 用户定）。
    /// 覆盖：启动预热 / 扫描 / 重新探测 / 进度补满 / 识别阶段 / 自愈与恢复宽限 / 待识别设备。
    private var linkEvalBlocked: Bool {
        if warmingUp { return true }
        if scanRunning || redetecting || progressFilling || identifying { return true }
        if healing || Date() < healGraceUntil { return true }
        if !pendingIdentify.isEmpty { return true }
        return false
    }

    /// 2 号卡开关：以**肉眼所见的设备栏**为唯一依据（2026-12-15 用户定）。
    ///
    /// 规则：
    ///   · 设备栏这一行画出了哪些图标（USB / WiFi）= 这台设备的支持情况；
    ///   · 开关当前值被支持 → **绝对不动**；
    ///   · 当前值不被支持 → 拨到它支持的那一档。
    /// ⛔ 预填充阶段整轮不判定（见 `linkEvalBlocked`）——
    ///    那时设备栏还在搭台，不算「肉眼看见的真变化」。
    /// ⛔ 没有任何真实在线链路的行（纯握手占位 / 离线行）也不判定。
    func syncLinkMode() {
        if usbOnly {
            linkMode = .usb
            return
        }
        guard !linkEvalBlocked else { return }
        guard let row = selectedRow else { return }
        // 全是握手中占位或离线行 → 预填充，不判定
        let usbOnline = row.usb?.online ?? false
        let wifiOnline = row.wireless?.online ?? false
        guard usbOnline || wifiOnline else { return }

        // 支持情况 = 设备栏这一行画出来的图标
        let usbShown = row.usb != nil
        let wifiShown = row.wireless != nil
        guard usbShown || wifiShown else { return }

        // 当前值被支持 → 绝对不动
        if linkMode == .usb, usbShown { return }
        if linkMode == .wifi, wifiShown { return }

        // 当前值不被支持 → 拨到它支持的那一档
        if usbShown, !wifiShown {
            linkMode = .usb
            debugLog("[投屏方式] 设备栏 \(row.key) 只画出 USB → 开关拨到 USB")
        } else if wifiShown, !usbShown {
            linkMode = .wifi
            debugLog("[投屏方式] 设备栏 \(row.key) 只画出 WiFi → 开关拨到无线")
        }
        // 两个图标都在 → 当前值必然被支持，上面已经 return
    }

    /// 用户点 2 号卡开关。
    /// 设备只支持一种方式 → 不动开关，冒一条顶部提示；否则正常切换。
    func toggleLinkMode() {
        if usbOnly {
            linkMode = .usb
            showLinkTip("当前为仅 USB 模式，重启 App 可恢复 WiFi")
            return
        }
        switch selectedLinkSupport {
        case .usbOnly:
            linkMode = .usb
            showLinkTip("该设备仅支持 USB 投屏")
        case .wifiOnly:
            linkMode = .wifi
            showLinkTip("该设备仅支持 WiFi 投屏")
        case .none, .both:
            linkMode = (linkMode == .wifi) ? .usb : .wifi
            debugLog("[投屏方式] 用户拨到 \(linkMode.label)")
        }
    }

    /// 顶部下沉的提示，1 秒后自动消失（用户定：先 1 秒，看使用感受再调）。
    func showLinkTip(_ text: String) {
        linkTipWork?.cancel()
        linkTip = text
        let work = DispatchWorkItem { [weak self] in self?.linkTip = nil }
        linkTipWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    /// 用户手动选用某台 adb 设备
    func choose(_ serial: String) {
        guard !blockedByHealing() else { return }

        debugLog("[操作] 点「选用」→ \(serial)")
        let dev = devices.first { $0.serial == serial }
        // USB 设备 serial 是 SN（无冒号），无线设备 serial 是 ip:port
        let isUSB = dev?.isUSB ?? false
        let snKey = deviceKey(dev ?? Device(serial: serial, state: "device", model: "", isUSB: false))
        // 「最后选的那台」一律记身份（SN），投屏目标只认它
        // ⚠️ 用户手动改选 → 僵死快照作废，恢复时**不许**拿旧的覆盖回去（2026-12-14 用户定）
        invalidateStuckPick("用户手动改选")
        userSelectedSerial = snKey
        targetSerial = serial
        // 选 USB 时没有 IP（USB 不走网络），ip 置空；选无线时才填 IP
        let ip = isUSB ? "" : String(serial.split(separator: ":").first ?? "")
        let model = dev?.model ?? record?.model ?? ""
        let rec = DeviceRecord(ip: ip, port: 5555, model: model)
        record = rec
        saveRecord(rec)
        // 选中状态立刻写进总参数，文案随即从总参数推导，不用等下一轮轮询。
        // ⚠️ 顺带把其他设备的标记全部清掉 —— 任何时刻只允许一台是「已选」。
        for k in Array(presence.keys) {
            presence[k]?.isPicked = (k == snKey)
        }
        // 不在这里直接写 hint —— 交给 updateHint() 统一按总参数推导，
        // 否则会出现"已选用 xxx"→"2 台在线，请选一台"→"已选定"的闪现。
        // 日志里用设备名（market 优先，代号兜底），别让用户看到 IP / 序列号
        let shown = nameFor(serial: snKey, fallback: dev.map { displayName(for: $0) } ?? serial)
        append("👆 手动选用 \(shown)")
        if !demo {
            // ⛔ 这里**不再触发 refresh()**：那次刷新会把设备栏整体覆盖、且没有沿用当前行序，
            //    表现就是「点选用瞬间两行闪换」。轮询本来就在跑，2 秒内自然会更新。
            // 用户手动选用 → 立刻按设备栏上屏状态比对一次（不等下一轮轮询，避免闪一下）
            syncLinkMode()
            updateHint()
        }
    }

    /// 用户主动取消选择（点「已选」胶囊）→ 回到**无人被选中**的状态。
    /// 标记与「最后选的那台」一起清掉，1 号卡 / 启动投屏按钮随之回到「请选择」。
    func unchoose() {
        guard !blockedByHealing() else { return }

        let key = userSelectedSerial
        // ⚠️ 用户手动取消 → 僵死快照作废，恢复时**不许**把选择还原回去（2026-12-14 用户定）
        invalidateStuckPick("用户手动取消")
        for k in Array(presence.keys) {
            presence[k]?.isPicked = false
        }
        userSelectedSerial = ""
        targetSerial = ""
        debugLog("[操作] 点「已选」取消选择 → \(key.isEmpty ? "(无)" : key)")
        append("↩️ 已取消选择，请重新选用一台设备")
        updateHint()
    }

    /// 对账：用户手选的那台如果已经掉线 → 清掉它的「已选」标记和「最后选的」记录，
    /// 整体回到无人被选中的状态。**绝不允许标记或投屏目标落到别的设备上。**
    ///
    /// 只在主线程调用（会改 @Published）。掉线判定一律交给轮询，
    /// 这里不主动去问 adb —— 主动问会和轮询打架。
    private func reconcileUserPick() {
        guard !userSelectedSerial.isEmpty else { return }
        // 扫描 / 识别 / 重新探测期间总参数正在重建，这时的"查不到"不算掉线
        guard !scanRunning, !redetecting, !identifying, !progressFilling else { return }
        // ⚠️ **僵死期间 + 恢复宽限内不判掉线**（2026-12-14 用户定，与 win 对齐）：
        // 僵死时 server 不回应，设备「离线」是假的 —— app 看不见它，不是设备真走了。
        // 确诊时已经拍了快照，恢复后会自动还原；这里再清掉就是白折腾用户重选。
        if pickHoldNow {
            debugLog("[选择] 僵死/宽限内，保留选择 \(userSelectedSerial)")
            return
        }
        let key = userSelectedSerial
        // 记录还在且仍在线 → 没事（presence 是唯一真相源）
        if let st = presence[key], st.isOnline { return }
        // 总参数里查不到 / 已标离线：再确认一次设备栏里确实没有它在线，
        // 防止总参数正在重建时误判成掉线、白白取消用户的选择
        if devices.contains(where: { deviceKey($0) == key && $0.online }) { return }
        for k in Array(presence.keys) {
            presence[k]?.isPicked = false
        }
        userSelectedSerial = ""
        targetSerial = ""
        let n = nameFor(serial: key, fallback: key)
        debugLog("[选择] 手选设备 \(key) 已掉线 → 清空已选标记与「最后选的」")
        append("📴 \(n) 已掉线，已自动取消选择")
    }



    /// 投屏目标：优选手选/上次那台，其次第一台无线
    /// 1 号卡片展示用：当前选定（即将投屏）的在线设备
    var selectedDevice: Device? {
        // 1 号卡是「显示用」：握手中的设备也照常显示，别闪「暂无设备」。
        // ⛔ 投屏仍然只认 targetDevice（必须真在线），握手那几秒点投屏会失败。
        if let s = activeSerial,
           let d = devices.first(where: { $0.serial == s && ($0.online || $0.handshaking) }) {
            return d
        }
        return nil
    }

    var targetDevice: Device? {
        // ⛔ 没有兜底：找不到用户选的那台就是找不到，绝不退回「任意一台插着线的 USB」。
        //    那条兜底正是「选 A 投 B」的来源之一。
        guard let s = activeSerial else { return nil }
        return devices.first { $0.serial == s && $0.online }
    }

    private func syncTarget() {
        if let s = activeSerial { targetSerial = s }
    }

    private func updateHint() {
        defer {
            if ProcessInfo.processInfo.arguments.contains("--measure"), hint != lastLoggedHint {
                lastLoggedHint = hint
                append("💬 提示：\(hint)｜探测行：\(scanPhase)")
            }
        }
        if !scanRunning {
            // 探测区文案跟随「当前选定」的设备（activeSerial），与设备分组一致
            if let cur = activeSerial {
                scanPhase = "已连上 \(displayAddr(cur))"
            } else if scanPhase.hasPrefix("已连上") {
                scanPhase = "暂无设备"
            }
        }
        if running { hint = "投屏运行中，关闭投屏窗口即可结束"; return }
        if !booted { hint = "软件正在初始化"; return }
        // 探测进行中：设备列表还没填好，别走"未检测到设备"分支闪一下
        if redetecting || scanRunning {
            hint = "正在探测设备…"
            return
        }
        if autoPaused {
            hint = "已重置，点「开始探测」或重启 App 重新开始"
            return
        }
        // 仅 USB 模式：不提示"正在准备切无线"等 WiFi 文案
        if usbOnly {
            let usbOnline = devices.filter { $0.isUSB && $0.online }.count
            let usbTotal = devices.filter { $0.isUSB }.count
            let picked = activeSerial != nil
            if usbOnline > 1 && !picked {
                hint = "\(usbOnline) 台 USB 设备在线，请点击「选用」"
            } else if usbOnline > 0 {
                hint = "已就绪 · 可投屏"
            } else if usbTotal > 0 || !devices.isEmpty {
                hint = "设备离线，请重新插线或点「重新探测」"
            } else {
                hint = "仅 USB 模式：请连接数据线"
            }
            busy = false
            return
        }
        if !wirelessDevices.isEmpty { wakeHint = false }     // 已经连上了，"可能息屏"就不成立了
        if wakeHint, wirelessDevices.isEmpty {
            hint = wakeHintText.isEmpty ? "设备可能息屏或休眠了，唤醒后重试" : wakeHintText
            return
        }
        if wiredFallback, !wirelessDevices.isEmpty { wiredFallback = false; wiredReason = "" }
        if wirelessDevices.count > 1 {
            // 多台时：已选定就说"已选定"，没选才让用户去选（以前不管选没选都喊"请选一台"）
            if activeSerial != nil {
                hint = "已选定 · 可投屏"
            } else {
                hint = "\(wirelessDevices.count) 台在线，请点击「选用」"
            }
        } else if wirelessDevice != nil, usbPresent != nil {
            hint = "无线已连通，可以拔线了"
        } else if wirelessDevice != nil {
            hint = "已就绪 · 可投屏"      // 已连接不再单独说，避免和卡片上的「无线已连接」重复
        } else if usbPresent != nil {
            hint = "检测到 USB 设备，正在准备切无线"
        } else if offlineDevice != nil {
            hint = "设备离线，点「连接」重连"
        } else {
            hint = "未检测到设备，插线或点「重新探测」"   // 与 Windows 版一致：说清下一步做什么
        }
        busy = false
    }

    // MARK: USB 探测

    /// 每个轮询周期对 USB 总线只做**一次**轻量复核，不在轮内 sleep / 重试。
    ///
    /// 历史上在单轮内复核 3 次（共等 0.6s）既拖慢单轮，又容易和下一轮面对面撞上；
    /// 现在把「持续不在」的判断交给连续两个轮询周期的两拍确认。
    private func onUsbBusOnce(_ sn: String) -> Bool {
        guard !sn.isEmpty, !sn.contains(":") else { return false }
        return USBProbe.isOnBus(serial: sn)
    }

    /// 轮询的同一次观察：更新总参数（presence）并执行 USB 分支（2026-12-21 用户定的新总逻辑）。
    ///
    /// 顺序（串联）：
    ///   ① USB 分支：adb 里在线的 USB 设备，拿到 SN 就**必然上屏**（没有这行就新增、已有就点亮 USB 状态），
    ///      新上屏状态本轮锁定；并顺手查 WiFi 三要素——满足就同帧乐观上屏 WiFi（锁定），
    ///      每台 USB 每次插线只尝试一次 tcpip + connect（失败不重试，4 秒后由两拍确认收掉）。
    ///   ② presence 状态机：任何**本轮新上屏**的 USB / WiFi 状态本轮锁定不做待确认，
    ///      下一轮才开始两拍确认（短暂失联第 1 轮只挂待确认保持在线，连续两轮才真掉）。
    ///   ③ 返回本轮 USB 三要素确认过的 IP 集合，供后面的网段扫描分支排除（不重复 connect）。
    ///
    /// 扫描 / 识别 / 重新探测期间不跑变化检测（那时设备状态还没确定）。
    /// ⚠️ 投屏期间照常更新在线状态，但跳过 WiFi 三要素 / tcpip 探测（tcpip 会掐断有线投屏）。
    private func checkUSBWifi(_ list: [Device], port: Int, specialPoll: Bool = false) -> Set<String> {
        guard !busy, !redetecting, !scanRunning, !identifying, !progressFilling else { return [] }
        let usbOnly = self.usbOnly
        let oldPresence = presence
        var usbConfirmedIPs = Set<String>()
        var usbWifiAttempts: [(sn: String, usbSerial: String, ip: String, port: Int)] = []

        // 单条链路的“本轮没看到”处理：
        //   keep=true → 在线，清 pending / fresh
        //   fresh     → 本轮新上屏的链路，锁定不做待确认（消费掉 fresh）
        //   specialPoll → 保护轮询，照记待确认但不踢
        //   lockNewState → 本轮新增状态锁定（旧「总原则 2」，去掉 identityReady 门槛）
        //   否则两拍确认：第 1 拍挂待确认并保持，第 2 拍才确认断开
        func resolveLink(now keep: Bool, had: Bool, isUSB: Bool, lockNewState: Bool,
                         pending: inout Bool, fresh: inout Bool,
                         key: String, reason: String) -> Bool {
            let name = isUSB ? "USB" : "WiFi"
            if keep {
                pending = false
                fresh = false
                return true
            }
            if fresh {
                fresh = false
                pending = false
                debugLog("[\(name)状态] \(key) 本轮新上屏 → 锁定，不做待确认（\(reason)）")
                return true
            }
            guard had else {
                pending = false
                return false
            }
            if specialPoll {
                pending = true
                debugLog("[保护轮询] \(key) \(name) 本轮不满足在线条件（\(reason)，待确认照记，不踢）")
                return true
            }
            if lockNewState {
                pending = false
                debugLog("[\(name)状态] \(key) 本轮新增状态锁定 → \(name) 暂不下线")
                return true
            }
            if pending {
                pending = false
                debugLog("[\(name)状态] \(key) \(name) 连续两轮不满足在线条件（\(reason)）→ 确认断开")
                return false
            }
            pending = true
            debugLog("[\(name)状态] \(key) \(name) 本轮不满足在线条件（\(reason)，第 1/2 轮）→ 暂保持 \(name) 状态")
            return true
        }

        // ① USB 分支（在前，串联在网段扫描之前）：
        //    adb 里在线的 USB 设备 = 开着 USB 调试；拿到 SN（getprop 读不到就用 adb 序列号兜底）就必然上屏。
        for d in list where d.isUSB && d.online {
            var sn = deviceKey(d)
            let existing = presence[sn]
            if existing == nil || (existing?.serial ?? "").isEmpty {
                // 新 USB：当场读一次机型/SN（已有记录交给 identifyOnline 补识别，避免同一轮读两遍）
                let meta = fetchMeta(serial: d.serial)
                if !meta.sn.isEmpty { sn = meta.sn }
                if !meta.sn.isEmpty, meta.sn != d.serial { pinAlias(sn: meta.sn, addr: d.serial) }
                if !meta.brand.isEmpty || !meta.model.isEmpty || !meta.market.isEmpty {
                    rememberMeta(meta, serial: d.serial, ip: "")
                }
                if !meta.sn.isEmpty || !meta.brand.isEmpty || !meta.model.isEmpty || !meta.market.isEmpty {
                    identifiedThisSession.insert(d.serial)
                    if !identifiedSerials.contains(sn) {
                        identifiedSerials.insert(sn)
                        debugLog("[识别] \(sn) → \(meta.brand) \(meta.model) / \(meta.market) / Android \(meta.android)")
                    }
                }
            }
            let key = sn
            var st = presence[key] ?? DevicePresence()
            if st.serial.isEmpty { st.serial = key }
            if st.name.isEmpty {
                st.name = displayName(for: d)
                if st.name.isEmpty {
                    let dn = composeDisplayName(brand: st.brand, model: st.model, market: st.market, fallback: key)
                    if !dn.isEmpty { st.name = dn }
                }
            }
            // 新插线 / 重新上线 → 本轮锁定，USB 状态点亮；每次插线允许尝试一次 WiFi 探测
            let wasUsbOnline = (oldPresence[key]?.hasUSB ?? false) && (oldPresence[key]?.isOnline ?? false)
            if !wasUsbOnline {
                st.usbFresh = true
                st.wifiProbeTried = false
            }
            st.hasUSB = true
            st.isOnline = true
            st.usbDropPending = false
            st.offlinePending = false
            if st.hasWifi && !st.lastIP.isEmpty { usbConfirmedIPs.insert(st.lastIP) }
            pendingIdentify.remove(key)

            // WiFi 三要素（WiFi 已连 + wlan0 有 IP + 与电脑同网段）：满足就同帧乐观上屏 WiFi。
            // 投屏中跳过（tcpip 会掐断有线投屏）；仅 USB 模式关闭所有 WiFi 相关探测。
            if !usbOnly, !running, !st.hasWifi, !st.wifiProbeTried {
                if !wifiConnected(serial: d.serial) {
                    debugLog("[USB检测] \(d.serial) 未连接 WiFi，放过")
                } else {
                    let ip = fetchWlanIP(serial: d.serial)
                    debugLog("[USB检测] \(d.serial) 已连 WiFi，wlan0 IP → 「\(ip.isEmpty ? "(空)" : ip)」")
                    if !ip.isEmpty {
                        let pfx = ip.split(separator: ".").dropLast().joined(separator: ".")
                        let inSubnet = LocalNetwork.lanIPv4s().contains { iface in
                            iface.ip.split(separator: ".").dropLast().joined(separator: ".") == pfx
                        }
                        if inSubnet {
                            // 探测前补识别（tcpip 会重启 adbd，之后就读不到了）
                            if st.brand.isEmpty && st.market.isEmpty {
                                let meta = fetchMeta(serial: d.serial)
                                if !(meta.brand.isEmpty && meta.model.isEmpty && meta.market.isEmpty) {
                                    rememberMeta(meta, serial: d.serial, ip: ip)
                                    identifiedThisSession.insert(d.serial)
                                    let probeName = composeDisplayName(brand: meta.brand, model: meta.model,
                                                                       market: meta.market, fallback: "")
                                    if !probeName.isEmpty { st.name = probeName }
                                    if !meta.sn.isEmpty { st.serial = meta.sn }
                                    debugLog("[USB检测] \(d.serial) 探测前补识别 → \(probeName.isEmpty ? key : probeName)")
                                }
                            }
                            // 乐观上屏前先把 IP 记进设备参数并固化地址→SN 映射，避免下一轮裂出第二行
                            let addr = "\(ip):\(port)"
                            pinAlias(sn: key, addr: addr)
                            lastKnownIsTV[addr] = st.isTV
                            st.lastIP = ip
                            st.hasWifi = true
                            st.isOnline = true
                            st.wifiDropPending = false
                            st.wifiFresh = true          // 乐观上屏：本轮锁定
                            st.wifiProbeTried = true     // 本次插线只尝试一次 tcpip + connect
                            st.hasUSB = true
                            st.usbDropPending = false
                            usbConfirmedIPs.insert(ip)
                            usbWifiAttempts.append((sn: key, usbSerial: d.serial, ip: ip, port: port))
                            debugLog("[USB检测] \(d.serial) 三要素满足 → \(addr)，USB+WiFi 同帧乐观上屏（锁定），尝试一次 tcpip+connect")
                        } else {
                            debugLog("[USB检测] \(d.serial) 的 \(ip) 不同网段，跳过")
                        }
                    }
                }
            }
            presence[key] = st
        }

        // ② 刷新"总状态"（唯一依据，不分纯 USB / 双在线）。
        //    先把这一轮的 USB / 无线分别收集起来，再整体更新，才能正确判断翻转。
        var usbKeys = Set<String>()        // adb 列表里可见的 USB serial（online / 握手都算）
        var usbOnlineKeys = Set<String>()  // 其中 state=device 的 USB（adb 在线即证明 USB 总线必在）
        var wifiKeys = Set<String>()
        var wifiIPs: [String: String] = [:]
        for d in list where d.online || d.handshaking {
            if usbOnly && !d.isUSB { continue }
            let key = deviceKey(d)
            if d.isUSB {
                usbKeys.insert(key)
                if d.online { usbOnlineKeys.insert(key) }
            } else {
                wifiKeys.insert(key)
                let ip = String(d.serial.split(separator: ":").first ?? "")
                if !ip.isEmpty { wifiIPs[key] = ip }
            }
        }
        var seenKeys = Set<String>()
        for key in usbKeys.union(wifiKeys) {
            seenKeys.insert(key)
            // 新出现的设备：非 USB 的照旧先挂「待识别」；USB 已经在上面的分支里上屏了
            if oldPresence[key] == nil && presence[key] == nil { pendingIdentify.insert(key) }
            var st = presence[key] ?? DevicePresence()
            let hadUSB = oldPresence[key]?.hasUSB ?? false
            let hadWifi = oldPresence[key]?.hasWifi ?? false
            let usbRaw = usbKeys.contains(key)
            let wifiRaw = wifiKeys.contains(key)
            let sn = !st.serial.isEmpty ? st.serial : key
            // 总原则 2（2026-12-21：去掉 identityReady 门槛，只要本轮新增/恢复链路就锁定）
            let newLinkAppeared = (usbRaw && !hadUSB) || (wifiRaw && !hadWifi)

            var usbKeep = false
            var usbMissReason = "adb 未列出该 USB"
            if usbRaw {
                if usbOnlineKeys.contains(key) {
                    usbKeep = true
                } else {
                    usbKeep = onUsbBusOnce(sn)
                    if !usbKeep { usbMissReason = "adb 握手可见但 USB 总线不在" }
                }
            }
            let usbNow = resolveLink(now: usbKeep, had: hadUSB || st.hasUSB, isUSB: true,
                                     lockNewState: newLinkAppeared, pending: &st.usbDropPending,
                                     fresh: &st.usbFresh, key: key, reason: usbMissReason)
            let wifiNow = resolveLink(now: wifiRaw, had: hadWifi || st.hasWifi, isUSB: false,
                                      lockNewState: newLinkAppeared, pending: &st.wifiDropPending,
                                      fresh: &st.wifiFresh, key: key, reason: "本轮 adb 未列出该无线地址")
            if hadUSB && !usbNow { st.wifiProbeTried = false }
            if hadWifi && !wifiNow { debugLog("[WiFi状态] \(key) 无线掉线（保持纯 USB，不再自动探测）") }

            st.hasUSB = usbNow
            st.hasWifi = wifiNow
            st.isOnline = usbNow || wifiNow
            st.offlinePending = false
            if let d = list.first(where: { deviceKey($0) == key }), st.name.isEmpty {
                st.name = displayName(for: d)
            }
            if let ip = wifiIPs[key] { st.lastIP = ip }
            presence[key] = st
        }

        // 这一轮没出现过的设备：不删行。mac 的额外复查（再查 adb + connect 一次）已按用户决定删除，
        // 直接走两拍确认：第 1 拍只挂待确认保持在线，第 2 拍仍不在才确认掉线；新上屏的状态同样先锁定。
        let suspects = presence.keys.filter { !seenKeys.contains($0) }
        if !suspects.isEmpty {
            // ip → SN 对照：把"没学到 SN 的旧 ip 记录"并到"已知 SN 的记录"上
            var ipToSN: [String: String] = [:]
            for (_, st) in presence where !st.serial.isEmpty && !st.lastIP.isEmpty {
                ipToSN[st.lastIP] = st.serial
            }
            for key in suspects {
                guard var st = presence[key] else { continue }
                // 同一台设备的「旧 ip:port key」：它的 SN 已经以新 key 身份在场了 → 重复记录，直接删
                if !st.serial.isEmpty, seenKeys.contains(st.serial) {
                    presence.removeValue(forKey: key)
                    debugLog("[总参数] \(key) 是 \(st.serial) 的旧地址记录，已合并删除")
                    continue
                }
                // 这条没学到 SN，但同 IP 已有已知 SN 的记录 → 同一台设备，删掉这条
                if st.serial.isEmpty {
                    var ip = st.lastIP
                    if ip.isEmpty, key.contains(":") {
                        ip = String(key.split(separator: ":").first ?? "")
                    }
                    if !ip.isEmpty, let sn = ipToSN[ip], sn != key {
                        presence.removeValue(forKey: key)
                        debugLog("[总参数] \(key) 与 \(sn) 同 IP，旧地址记录已合并删除")
                        continue
                    }
                }
                guard st.isOnline || st.hasUSB || st.hasWifi || st.offlinePending else { continue }
                let hadUSB = oldPresence[key]?.hasUSB ?? false
                let usbNow = resolveLink(now: false, had: st.hasUSB, isUSB: true, lockNewState: false,
                                         pending: &st.usbDropPending, fresh: &st.usbFresh,
                                         key: key, reason: "本轮 adb 里完全没这台设备")
                let wifiNow = resolveLink(now: false, had: st.hasWifi, isUSB: false, lockNewState: false,
                                          pending: &st.wifiDropPending, fresh: &st.wifiFresh,
                                          key: key, reason: "本轮 adb 里完全没这台设备")
                if hadUSB && !usbNow { st.wifiProbeTried = false }
                st.hasUSB = usbNow
                st.hasWifi = wifiNow
                st.isOnline = usbNow || wifiNow
                if st.isOnline {
                    st.offlinePending = true
                } else {
                    st.offlinePending = false
                    st.wifiProbeTried = false
                    pendingIdentify.remove(key)   // 真掉线了就别再等识别，让离线行正常显示
                    debugLog("[总参数] \(key) 确认掉线（保留行）")
                }
                presence[key] = st
            }
        }

        // 行数变化（合并后的设备栏行数）记进隐式日志，用来定位误合并/拆行
        let rowNow = Set(presence.keys).count
        if rowNow != lastRowCount {
            debugLog("[总参数] 设备栏行数 \(lastRowCount) → \(rowNow)（presence 条目：\(presence.keys.sorted().joined(separator: ","))）")
            lastRowCount = rowNow
        }

        // ⚠️ 投屏期间：在线状态与两拍确认照常完成，但跳过 ③ 的 tcpip/connect（会掐断有线投屏）
        if running {
            debugLog("[USB状态] 投屏中：仅更新在线状态，跳过 USB→WiFi 探测")
            return usbConfirmedIPs
        }
        // 仅 USB 模式：跳过全部 USB→WiFi 探测/连接
        if usbOnly {
            return usbConfirmedIPs
        }

        // ③ 把本轮需要尝试的 USB→WiFi 连接排到本轮之后执行（不阻塞上屏；每台每次插线只一次）
        for t in usbWifiAttempts {
            debugLog("[USB检测] 排队尝试 tcpip+connect：\(t.usbSerial) → \(t.ip):\(t.port)")
            adbQueue.async { [weak self] in
                self?.performUSBWifiAttempt(sn: t.sn, usbSerial: t.usbSerial, ip: t.ip, port: t.port)
            }
        }
        return usbConfirmedIPs
    }

    /// USB 三要素满足后的那一次 tcpip + 等端口就绪（≤2.5 秒）+ connect（2026-12-21 用户定）：
    /// 每台 USB 每次插线只试一次，失败不重试、不搞退避；WiFi 已乐观上屏，连不上就交给两拍确认收掉。
    /// 必须在 adbQueue 上执行（由 checkUSBWifi 排队进来）。
    private func performUSBWifiAttempt(sn: String, usbSerial: String, ip: String, port: Int) {
        guard ready, !demo, !running, !busy,
              !redetecting, !scanRunning, !progressFilling, !identifying else { return }
        guard !healing, !serverStuckNotified, !vpnFrozen, !usbOnly else { return }
        guard let st = presence[sn], st.hasUSB, st.hasWifi else { return }
        let addr = "\(ip):\(port)"
        var opened = LocalNetwork.portOpen(ip, port, timeoutMS: 300)
        if vpnFrozen || usbOnly { return }
        if !opened {
            let tr = Shell.run(adbBin, ["-s", usbSerial, "tcpip", "\(port)"], timeout: Timeout.adbShort)
            debugLog("[USB检测] \(usbSerial) 已发 tcpip \(port)（status=\(tr.status)）")
            let deadline = Date().addingTimeInterval(2.5)
            while Date() < deadline {
                if vpnFrozen || usbOnly { return }
                if LocalNetwork.portOpen(ip, port, timeoutMS: 300) { opened = true; break }
                Thread.sleep(forTimeInterval: 0.15)
            }
        }
        if vpnFrozen || usbOnly { return }
        let cr = Shell.run(adbBin, ["connect", addr], timeout: Timeout.adbShort)
        let out = cr.output.lowercased()
        let ok = out.contains("connected to") && waitForAdbOnline(addr, timeout: 1.0)
        if ok {
            pinAlias(sn: sn, addr: addr)
            debugLog("[USB检测] \(usbSerial) 端口\(opened ? "已通" : "未通")，connect \(addr) 成功")
        } else {
            debugLog("[USB检测] \(usbSerial) 端口\(opened ? "已通" : "未通")，connect \(addr) 失败 → WiFi 保持乐观上屏，由两拍确认收口（本次插线不再重试）")
        }
    }

    /// 只固化「地址 → SN」映射，不动总参数。**可以在任意线程调用** ——
    /// 映射必须当场生效：轮询马上会看到这条无线地址，晚一步就会裂出一行空记录。
    ///
    /// ⛔ 映射只在「连接设备并读到序列号」时写入，绝不由 IP 反查序列号。
    private func pinAlias(sn: String, addr: String) {
        guard !sn.isEmpty, !addr.isEmpty else { return }
        if serialAlias[addr] != sn {
            serialAlias[addr] = sn
            debugLog("[身份] 固化地址→SN：\(addr) → \(sn)")
        }
    }

    /// 判断这台设备是否"真的连上了 WiFi"。
    /// 只看 wlan0 有没有地址不靠馊：纯流量手机 wlan0 可能残留运营商大内网地址（10.x），
    /// 会被误判成"开着 WiFi"。这里用 cmd wifi status，必须出现 "Wifi is connected to" 才算。
    private func wifiConnected(serial: String) -> Bool {
        let r = Shell.run(adbBin, ["-s", serial, "shell", "cmd wifi status"], timeout: Timeout.adbProbe)
        let out = r.output
        guard out.contains("Wifi is enabled"), out.contains("Wifi is connected to") else { return false }
        return true
    }

    /// 只读 wlan0 的 IPv4。
    /// ⛔ 不再用 `ip route` 兜底：手机没连 WiFi 时它会返回蜂窝网的 src 地址（运营商内网 10.x），
    ///    被当成 Wi-Fi IP 拿去比网段，就会冒出「手机 10.x 与 Mac 不在同一网段」这种假日志。
    private func fetchWlanIP(serial: String) -> String {
        let r = Shell.run(adbBin, ["-s", serial, "shell", "ip -f inet addr show wlan0"], timeout: Timeout.adbDevices)
        for line in r.output.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("inet ") else { continue }
            let addr = t.dropFirst(5).split(separator: " ").first.map(String.init) ?? ""
            return addr.split(separator: "/").first.map(String.init) ?? ""
        }
        return ""
    }

    /// 一次 shell 拿全：品牌 / 型号 / 安卓版本 / 序列号
    private func fetchMeta(serial: String) -> (brand: String, model: String, android: String,
                                               sn: String, market: String, isTV: Bool) {
        // 验证用：假 USB 设备不去真跑 adb，直接返回预设档案
        if fakeUSB, let f = fakeUSBDevices.first(where: { $0.sn == serial }) {
            return (f.brand, f.model, f.android, f.sn, f.market, false)
        }
        // 市场名：各品牌属性名不同，按「谁最可能是正经市场名」排序逐条试，取第一个非空
        // 小米/澎湃 OS 官方推荐 ro.product.marketname；华为系在 ro.config.marketing_name；
        // vivo / OPPO / 一加各有自己的键（参考 fastfetch 的实现）
        let cmd = "getprop ro.product.brand; getprop ro.product.model; getprop ro.build.version.release; "
                + "getprop ro.serialno; "
                + "getprop ro.product.marketname; "
                + "getprop ro.config.marketing_name; "
                + "getprop ro.vivo.market.name; "
                + "getprop ro.oppo.market.name; "
                + "getprop ro.vendor.oplus.market.enname; "
                + "getprop ro.product.oppo_model; "
                + "getprop ro.vendor.product.display; "
                + "getprop ro.vendor.product.marketname; "
                + "getprop ro.product.vendor.model; "
                + "getprop ro.hdmi.device_type; "
                + "getprop ro.build.characteristics"
        let r = Shell.run(adbBin, ["-s", serial, "shell", cmd], timeout: Timeout.adbProbe)
        // ⚠️ 先判退出码：超时时 Shell.run 返回的是「命令超时（3 秒）：<adb 路径> -s <地址> shell …」
        // 这一整句中文提示。它不含 "error:"，会被当成第一行 → 直接变成品牌名，
        // 于是设备名显示成那句话、SN 读不到（key 退化成地址）。脏数据就是这么进来的。
        guard r.status == 0 else { return ("", "", "", "", "", false) }
        // adb 连不上时会把 "error: closed" 这类错误写进 stdout，
        // 直接被当成 brand/model 会显示出「error: closed」这种鬼东西。整段判掉。
        let raw = r.output
        if raw.lowercased().contains("error:") || raw.lowercased().contains("not found") {
            return ("", "", "", "", "", false)
        }
        let lines = raw.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        func at(_ i: Int) -> String { i < lines.count ? lines[i] : "" }
        let marketKeys = ["ro.product.marketname", "ro.config.marketing_name",
                          "ro.vivo.market.name", "ro.oppo.market.name",
                          "ro.vendor.oplus.market.enname", "ro.product.oppo_model",
                          "ro.vendor.product.display", "ro.vendor.product.marketname",
                          "ro.product.vendor.model"]
        var market = ""
        for (i, key) in marketKeys.enumerated() {
            let v = at(4 + i)
            let bad = ["unknown", "null", "0", "android"]
            if !v.isEmpty && !bad.contains(v.lowercased()) {
                market = v
                // 开发者信息，只进隐式日志，不上界面
                debugLog("[市场名] 取自 \(key)：\(v)")
                break
            }
        }
        // 电视判定（快判据）：HDMI 设备类型 = 0（Sink），或 characteristics 含 tv
        // 注意：marketKeys 有 9 个，占下标 4..12；device_type 是 13、characteristics 是 14
        let hdmiType = at(13).trimmingCharacters(in: .whitespaces)
        let chars = at(14).lowercased()
        let isTV = hdmiType == "0" || chars.contains("tv")
        return (at(0), at(1), at(2), at(3).isEmpty ? "" : at(3), market, isTV)
    }

    private func fetchProp(serial: String, key: String) -> String {
        Shell.run(adbBin, ["-s", serial, "shell", "getprop", key], timeout: Timeout.adbDevices)
            .output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 无线链路连上后：把总参数里这台设备标成「有无线 + 在线」，
    /// 并把同一地址的重复记录（地址 key）合并进序列号那条再删掉。
    ///
    /// ⚠️ 只按「地址 key 与这台设备的地址完全相同」精确匹配，
    /// ⛔ 不做任何「由 IP 反查 SN」的推断。
    private func markWifiOnline(sn: String, addr: String) {
        guard !sn.isEmpty else { return }
        if !addr.isEmpty { serialAlias[addr] = sn }
        var st = presence[sn] ?? DevicePresence()
        let wasOnlineWifi = st.hasWifi && st.isOnline
        st.hasWifi = true
        st.isOnline = true
        st.wifiDropPending = false
        st.usbDropPending = false   // 总原则 2：本轮新增/恢复无线状态 → USB 不带着旧 pending 掉线
        st.offlinePending = false
        if !wasOnlineWifi { st.wifiFresh = true }   // 本轮新上屏的 WiFi 状态锁定（下轮才开始两拍）
        if st.serial.isEmpty { st.serial = sn }
        if !addr.isEmpty, let ip = addr.split(separator: ":").first.map(String.init), !ip.isEmpty {
            st.lastIP = ip
        }
        // 合并删除重复的地址记录（它的信息补进序列号那条）
        if !addr.isEmpty, addr != sn, let old = presence[addr] {
            if st.brand.isEmpty { st.brand = old.brand }
            if st.model.isEmpty { st.model = old.model }
            if st.market.isEmpty { st.market = old.market }
            if st.android.isEmpty { st.android = old.android }
            if st.name.isEmpty { st.name = old.name }
            if st.lastIP.isEmpty { st.lastIP = old.lastIP }
            if old.isTV { st.isTV = true }
            presence.removeValue(forKey: addr)
            debugLog("[总参数] \(addr) 与 \(sn) 是同一台设备，已合并删除")
        }
        presence[sn] = st
        debugLog("[总参数] \(sn) 无线已连上（\(addr)），标记为在线")
    }

    // MARK: 连接

    private func tryAdbConnect(_ addr: String) -> Bool {
        connectAdbVerified(addr, timeout: Timeout.adbConnect, tag: "[连接]")
    }

    /// adb connect 并核对列表真的进入 online；点对点修复「already connected 但列表仍 offline」：
    /// adb 里残留同一地址的 offline 条目时，connect 只回 already connected to ...、列表仍是 offline，
    /// 这时必须先 disconnect 清掉失效条目再重连一次，不能当成失败进退避（2/5/10/20 秒会反复 tcpip）。
    /// 过程细节只进 debug.log，界面日志由调用方统一打一条结果（2026-12-17 用户定）。
    private func connectAdbVerified(_ addr: String, timeout: TimeInterval, tag: String,
                                    stillValid: (() -> Bool)? = nil) -> Bool {
        func valid() -> Bool { stillValid?() ?? true }
        func waitOnline(_ budget: TimeInterval) -> Bool {
            let deadline = Date().addingTimeInterval(budget)
            while true {
                if !valid() { return false }
                if Self.adbDevices(adbBin).contains(where: { $0.serial == addr && $0.online }) {
                    return true
                }
                if Date() >= deadline { return false }
                Thread.sleep(forTimeInterval: 0.15)
            }
        }
        let r = Shell.run(adbBin, ["connect", addr], timeout: timeout)
        guard valid() else { return false }
        let out = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
        // ⚠️ 超时那句是 Shell.run 自己拼的「命令超时（N 秒）：<adb 完整路径> connect <地址>」，
        //    带整条命令和路径，属于脏代码，**不进界面日志**（2026-12-16 用户定）；原文只留 debug.log。
        debugLog("\(tag) adb connect \(addr) → \(out)（status=\(r.status)）")
        if waitOnline(1.2) { return true }
        if out.lowercased().contains("already connected") {
            debugLog("\(tag) \(addr) 返回 already connected 但列表仍非 online → 先 disconnect 清掉失效条目再重连")
            _ = Shell.run(adbBin, ["disconnect", addr], timeout: Timeout.adbShort)
            guard valid() else { return false }
            let r2 = Shell.run(adbBin, ["connect", addr], timeout: timeout)
            guard valid() else { return false }
            let out2 = r2.output.trimmingCharacters(in: .whitespacesAndNewlines)
            debugLog("\(tag) 清掉失效条目后重连 \(addr) → \(out2)（status=\(r2.status)）")
            if waitOnline(1.2) { return true }
        }
        return false
    }

    /// 选中某台探测到的设备作为当前设备
    func select(_ d: DiscoveredDevice) {
        guard d.verified else {
            append("\(displayAddr(d.addr)) 当前不可用（\(d.state)）")
            return
        }
        let rec = DeviceRecord(ip: d.ip, port: d.port, model: d.model)
        record = rec
        saveRecord(rec)
        targetSerial = d.addr
        // 「最后选的那台」一律记身份（SN），别记地址 —— 投屏目标只认身份
        // ⚠️ 用户手动改选 → 僵死快照作废，恢复时**不许**拿旧的覆盖回去（2026-12-14 用户定）
        invalidateStuckPick("用户手动改选")
        let sn = d.serial.isEmpty ? d.addr : d.serial
        userSelectedSerial = sn
        for k in Array(presence.keys) {
            presence[k]?.isPicked = (k == sn)
        }
        hint = "已选定 \(d.title)（\(displayAddr(d.addr))）"
        append("✅ 已选定 \(d.title) · \(displayAddr(d.addr))")
        if demo {
            scanPhase = "已选定 \(displayAddr(d.addr))"
            return
        }
        refresh()
    }

    /// 自测用：伪造「扫到端口但连不上」的状态，验证息屏提示
    func simulateAsleep() {
        devices = []
        let ip = record?.ip ?? "192.168.1.12"
        discovered = [DiscoveredDevice(ip: ip, port: record?.port ?? 5555, serial: "", brand: "",
                                       model: "", android: "", state: "端口未开")]
        finalizeScan(force: true)
    }

    /// 自测用：一次跑完「息屏态 → 恢复连接」，把前后状态打出来
    func simulateAsleepThenRecover() {
        simulateAsleep()
        let beforeHint = hint
        let beforeRow = discovered.first.map { "\($0.state)" } ?? "-"
        let ip = record?.ip ?? "192.168.1.12"
        if !discovered.contains(where: { $0.addr == "192.168.1.34:5555" }) {
            discovered.append(DiscoveredDevice(ip: "192.168.1.34", port: 5555, serial: "", brand: "",
                                               model: "", android: "", state: "端口未开"))
        }
        let dev = Device(serial: "\(ip):5555", state: "device", model: "ABR_AL00", isUSB: false)
        devices = [dev]
        refreshDiscoveredStates(devices)
        updateHint()
        let afterRow = discovered.first.map { "\($0.state)" } ?? "-"
        append("🧪 自测 提示：\(beforeHint) → \(hint)")
        append("🧪 自测 探测行：\(beforeRow) → \(afterRow)｜探测行文案：\(scanPhase)")
        append("🧪 自测 探测列表剩余：\(discovered.map { "\($0.addr)[\($0.state)]" }.joined(separator: ", "))")
    }

    /// 自测用：伪造设备重新上线，验证提示与探测行是否同步
    func simulateRecover() {
        let dev = Device(serial: "192.168.1.12:5555", state: "device", model: "ABR_AL00", isUSB: false)
        devices = [dev]
        refreshDiscoveredStates(devices)
        updateHint()
    }

    /// 一键恢复成刚安装的状态：IP 记录 / 机型缓存 / 画质设置 / 日志 全部清空
    func resetAll() {
        guard !blockedByHealing(), !vpnFrozen else { return }

        debugLog("[操作] 点了「重置 App」")
        if demo {
            record = nil
            discovered = []
            append("🧪 DEMO：重置不执行")
            return
        }
        // ① 断开一切连接：停投屏、断开所有无线的 adb 连接
        if running { stopScrcpy() }
        let wirelessSerials = devices.filter { !$0.isUSB }.map(\.serial)
        var toDisconnect = wirelessSerials
        if let rec = record, !toDisconnect.contains("\(rec.ip):\(rec.port)") {
            toDisconnect.append("\(rec.ip):\(rec.port)")
        }
        if !toDisconnect.isEmpty {
            adbQueue.async { [weak self] in
                guard let self else { return }
                // ⚠️ 自愈期间全员让路（2026-12-14 用户定的 A 方案）：确诊僵死后只做自愈。
                guard !self.healing else { return }
                for serial in toDisconnect {
                    _ = Shell.run(self.adbBin, ["disconnect", serial], timeout: Timeout.adbShort)
                }
            }
        }

        // ② 持久化与内存全部归零
        try? FileManager.default.removeItem(at: Paths.deviceFile)
        try? FileManager.default.removeItem(at: Paths.settingsFile)
        try? FileManager.default.removeItem(at: logURL)
        Paths.nukeSupportDir()
        // 「只能用兜底编码」的落盘记录随重置一起清（文件已随目录删除，这里清内存里的那份）
        codecPins.removeAll()
        failedCodecs.removeAll()
        codecOverride = nil
        // 窗口位置 / 大小**不**归零（2026-12-12 用户要求，与 Windows 端一致）：
        // - 不删 Saved Application State：窗口位置记忆就在那里，删了下次启动会跑回默认位置；
        // - 不清 UserDefaults：里面只有 didSetInitialWindow，清掉后下次启动会重新 center()，
        //   表现就是"重置完界面没变多少，窗口却跳了一下"。
        // 尺寸仍恢复默认（下面发通知），与 Windows 端「恢复初始尺寸、左上角不动」的行为一致。
        NotificationCenter.default.post(name: .scrcpyDeskResetWindow, object: nil)

        record = nil
        prefs = Prefs()
        discovered = []
        scanPhase = "正在扫描，发现 0 台设备"
        // ⚠️ 重置 App = 一切重来，僵死快照一并作废（2026-12-14 用户定）
        invalidateStuckPick("重置 App")
        targetSerial = ""
        userSelectedSerial = ""
        devices = []
        presence.removeAll()     // 总状态同步清空
        rowLogPrev = []          // 设备栏变化日志基线归零：重置清屏不算离线
        rowOrder.removeAll()     // 行序记忆也归零（重置 = 从零开始）
        rowOrderNext = 0
        prevPresence = [:]       // 上一轮的底也归零（重置 = 从零开始，不能再恢复出旧行）
        prevAlias = [:]
        lastKnownIsTV.removeAll()   // 设备类型记忆也归零（提示文案退回不预设类型）
        pollScanInFlight = false
        lastPollScanSig = ""
        metaMissStreak.removeAll()  // 补识别计数也归零（重置 = 从零开始）
        snMissStreak.removeAll()    // 连 SN 都读不到的计数也归零（重置 = 从零开始）
        pendingIdentify.removeAll() // 待识别的新设备也归零（重置 = 从零开始）
        metaSettled.removeAll()     // 已定案的设备也归零（重置 = 从零开始）
        pendingUnreachable = []
        pendingVerified = []
        zombiePrefixes.removeAll()   // 僵尸网段只在内存里，重置 App = 一并清空
        scanUSBWifiSkipIPs.removeAll()
        pendingUSBWifiRetry = []
        specialPollPending = false
        wiredFallback = false
        wiredReason = ""
        wakeHint = false
        wakeHintText = ""
        log.removeAll()
        for serial in toDisconnect { append("已断开 \(displayAddr(serial))") }

        // ③ 停止一切自动行为，直到用户手动恢复
        autoPaused = true
        append("🧹 已重置：连接已断开，IP 记录 / 机型缓存 / 画质设置 / 日志已清空")
        append("⏸ 自动探测已暂停：点「开始探测」或重启 App 才会重新开始")
        updateHint()
        // prefs 赋值时 didSet 会把默认设置又写回磁盘 —— 这里再删一次，
        // 保证重置后真的只剩一份日志，跟第一次安装一样
        try? FileManager.default.removeItem(at: Paths.settingsFile)
    }

    // MARK: 快捷操作（发给手机，不影响投屏视频流）

    /// 当前可用于发命令的设备地址（优先无线、其次 USB、最后上次记录）
    private var commandSerial: String? {
        if let s = activeSerial, devices.contains(where: { $0.serial == s && $0.online }) { return s }
        if let d = usbDevice { return d.serial }
        if !usbOnly, let r = record { return "\(r.ip):\(r.port)" }
        return nil
    }

    /// 发送一个 Android 按键（input keyevent）。投屏期间安全，不触碰 adb 连接。
    func sendKey(_ code: Int, name: String) {
        guard !blockedByHealing() else { return }

        guard let serial = commandSerial else {
            append("⚠️ 快捷键无可用设备（\(name)）")
            return
        }
        adbQueue.async { [weak self] in
            guard let self else { return }
            // ⚠️ 自愈期间全员让路（2026-12-14 用户定的 A 方案）：确诊僵死后只做自愈。
            guard !self.healing else { return }
            _ = Shell.run(self.adbBin, ["-s", serial, "shell", "input", "keyevent", "\(code)"],
                          timeout: Timeout.adbShort)
            self.main { self.append("⌨️ \(name)") }
        }
    }

    /// 旋转屏幕（切换竖屏/横屏）
    func toggleRotation() {
        guard !blockedByHealing() else { return }

        guard let serial = commandSerial else {
            append("⚠️ 旋转无可用设备"); return
        }
        // 1=竖屏 0=横屏（自然方向）；用 auto-rotate 会更符合直觉
        adbQueue.async { [weak self] in
            guard let self else { return }
            // ⚠️ 自愈期间全员让路（2026-12-14 用户定的 A 方案）：确诊僵死后只做自愈。
            guard !self.healing else { return }
            let cur = Shell.run(self.adbBin, ["-s", serial, "shell", "settings", "get", "system", "accelerometer_rotation"],
                                timeout: Timeout.adbShort).output.trimmingCharacters(in: .whitespacesAndNewlines)
            if cur == "1" {
                // 关闭自动旋转，强制切到横屏
                _ = Shell.run(self.adbBin, ["-s", serial, "shell", "settings", "put", "system", "accelerometer_rotation", "0"],
                              timeout: Timeout.adbShort)
                _ = Shell.run(self.adbBin, ["-s", serial, "shell", "settings", "put", "system", "user_rotation", "1"],
                              timeout: Timeout.adbShort)
                self.main { self.append("🔄 已切横屏（自动旋转关）") }
            } else {
                let rot = Shell.run(self.adbBin, ["-s", serial, "shell", "settings", "get", "system", "user_rotation"],
                                    timeout: Timeout.adbShort).output.trimmingCharacters(in: .whitespacesAndNewlines)
                let next = (rot == "1") ? "0" : "1"
                _ = Shell.run(self.adbBin, ["-s", serial, "shell", "settings", "put", "system", "user_rotation", next],
                              timeout: Timeout.adbShort)
                self.main { self.append(next == "1" ? "🔄 已切横屏" : "🔄 已切竖屏") }
            }
        }
    }

    // MARK: 局域网探测

    /// 真实局域网被僵尸网络影响 → 弹 VPN 提示并冻结全部流程（仅本次运行，不可恢复）。
    /// 任一阶段（预热 / 重新探测 / 轮询网段扫描）判定真实 /24 命中 > 200 时调用。
    private func triggerVpnWarn(prefix: String, hits: Int) {
        vpnLock.lock()
        if vpnFrozenFlag || usbOnlyFlag {
            vpnLock.unlock()
            return
        }
        vpnFrozenFlag = true
        zombiePrefixes.insert(prefix)
        vpnLock.unlock()
        debugLog("[VPN] 真实局域网 \(prefix).0/24 命中 \(hits)/254（疑似 VPN 影响局域网探测）→ 弹窗并冻结全部流程")
        main {
            self.autoPaused = true // 冻结自动轮询 / 扫描入口
            self.stuckDialogShown = false
            self.stuckCountdownTimer?.invalidate()
            self.stuckCountdownTimer = nil
            self.vpnWarnShown = true
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// 点「关闭程序」：替用户走正常关闭流程（与 Cmd+Q 同一条路：NSApp.terminate → applicationWillTerminate → 清理退出）。
    func ackVpnWarn() {
        guard vpnFrozen, !vpnWarnClosing else { return }
        vpnWarnClosing = true
        debugLog("[VPN] 用户点「关闭程序」→ 替用户正常关闭 App")
        NSApp.terminate(nil)
    }

    /// 点「使用USB」：解除 VPN 冻结，本次运行切换为仅 USB 模式（不落盘，重启 App 恢复）。
    /// 立即踢出所有 WiFi 设备与无线状态、停掉所有 WiFi 相关功能；只允许 USB 设备留在设备栏。
    func useUSBOnly() {
        guard vpnFrozen, !vpnWarnClosing else { return }
        vpnLock.lock()
        vpnFrozenFlag = false
        vpnWarnClosing = false
        usbOnlyFlag = true
        vpnLock.unlock()

        autoPaused = false
        usbOnlyShown = true
        vpnWarnShown = false
        linkMode = .usb
        linkTip = nil
        // 复位扫描进度/探测状态（弹窗可能打断在预热或轮询扫描中）
        warmingUp = false
        scanRunning = false
        redetecting = false
        progressFilling = false
        identifying = false
        showFinishingText = false
        scanPhase = ""
        busy = false
        scanEpoch += 1
        shownTickerOn = false
        displayTickerOn = false
        specialPollPending = false
        pendingIdentify.removeAll()
        pendingUSBDevices = []
        pendingVerified = []
        pendingUSBWifiRetry = []
        scanUSBWifiSkipIPs.removeAll()
        pendingUnreachable = []
        discovered = []
        pollScanInFlight = false
        lastPollScanSig = ""
        zombiePrefixes.removeAll()
        wiredFallback = false
        wiredReason = ""
        wakeHint = false
        wakeHintText = ""

        // 踢出所有非 USB 的无线设备；设备列表只保留 USB
        let wifiSerials = devices.filter { !$0.isUSB }.map(\.serial)
        let keptUSB = devices.filter { $0.isUSB }
        var removedRows = 0
        for key in Array(presence.keys) {
            guard var st = presence[key] else { continue }
            if !st.hasUSB {
                presence.removeValue(forKey: key)
                removedRows += 1
                continue
            }
            st.hasWifi = false
            st.wifiDropPending = false
            st.wifiFresh = false
            st.wifiProbeTried = false
            st.lastIP = ""
            presence[key] = st
        }
        for k in Array(serialAlias.keys) where k.contains(":") {
            serialAlias.removeValue(forKey: k)
        }
        devices = keptUSB
        // 当前选中/已选不在保留的 USB 设备上 → 一并清空
        let keptSerials = Set(keptUSB.map(\.serial))
        let keptKeys = Set(keptUSB.map { deviceKey($0) })
        if !userSelectedSerial.isEmpty && !keptKeys.contains(userSelectedSerial) {
            userSelectedSerial = ""
            targetSerial = ""
            for k in Array(presence.keys) {
                presence[k]?.isPicked = false
            }
        }
        if !targetSerial.isEmpty && !keptSerials.contains(targetSerial) {
            targetSerial = ""
        }

        if !demo && !wifiSerials.isEmpty {
            adbQueue.async { [weak self] in
                guard let self else { return }
                guard !self.healing else { return }
                for addr in wifiSerials {
                    _ = Shell.run(self.adbBin, ["disconnect", addr], timeout: Timeout.adbShort)
                    self.debugLog("[VPN] 已断开无线连接 \(addr)")
                }
            }
        }
        append("🔌 已切换为仅 USB 模式：本次运行关闭所有 WiFi 相关的功能，请用数据线连接手机")
        debugLog("[VPN] 用户点「使用USB」→ 进入本次运行仅 USB 模式（不落盘、重启恢复；踢出 WiFi 行 \(removedRows) 个，断开无线连接 \(wifiSerials.count) 个）")
        updateHint()
        if !demo { refresh() }
    }

    /// 僵尸网段判定：一个 /24 里命中 > 200 一定是异常网络（VPN 隧道 / 防火墙全端口回 SYN-ACK），整段丢弃。
    /// 返回去掉僵尸后的命中列表（真网段）。
    /// ⚠️ 判定结果只记在内存（本次运行有效），绝不落盘 —— 否则 VPN 期间误判的真实网段
    /// 在关掉 VPN / 重启 App 后仍会被永久跳过（2026-12-24 用户定）。
    /// ⚠️ 真实局域网命中同时触发 VPN 提示弹窗并冻结全部流程（2026-12-24 用户定）。
    @discardableResult
    private func classifyZombies(_ found: [String]) -> [String] {
        var liveHits = found
        let grouped = Dictionary(grouping: found) { ip -> String in
            ip.split(separator: ".").prefix(3).joined(separator: ".")
        }
        for (prefix, ips) in grouped where ips.count > 200 {
            debugLog("[僵尸网段] \(prefix).0/24 命中 \(ips.count)/254，疑似 VPN 影响真实局域网")
            liveHits.removeAll { $0.hasPrefix(prefix + ".") }
            triggerVpnWarn(prefix: prefix, hits: ips.count)
        }
        return liveHits
    }

    // MARK: 显示计数（把真实台数按看得见的节奏放出来）

    /// 显示计数开始追真实计数（已经在追就不重复启动）。必须在主线程调用。
    private func kickShownTicker(epoch: Int) {
        guard !shownTickerOn, scanShownCount < scanDeviceCount else { return }
        shownTickerOn = true
        scheduleShownStep(epoch: epoch)
    }

    /// 等到「距上一次数字变化 ≥ minShownHold」再加 —— 数字必须真的停在屏幕上，不能一帧就跳走。
    /// 约束是**相邻两拍之间**不短于半秒，而不是每拍都必须先等半秒：
    /// 开场是 0 且已经停了够久时，第一台设备确认后可以立刻显示 1。
    private func scheduleShownStep(epoch: Int) {
        let since = shownLastChangeAt.map { Date().timeIntervalSince($0) } ?? minShownHold
        let delay = max(0, minShownHold - since)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            // 被新一轮扫描顶掉：本轮残留的定时器直接作废，**不能**动新一轮的开关
            guard self.scanEpoch == epoch else { return }
            // 投屏中：界面节奏整体让位，停掉这一拍
            guard !self.running else { self.shownTickerOn = false; return }
            guard self.shownTickerOn else { return }
            self.stepShown(epoch: epoch)
        }
    }

    private func stepShown(epoch: Int) {
        guard scanShownCount < scanDeviceCount else { shownTickerOn = false; return }
        scanShownCount += 1
        shownLastChangeAt = Date()
        if !shownTextLocked { scanPhase = "正在扫描，发现 \(scanShownCount) 台设备" }
        debugLog("[N] 显示计数 → \(scanShownCount)（真实 \(scanDeviceCount)）")
        if scanShownCount < scanDeviceCount { scheduleShownStep(epoch: epoch) } else { shownTickerOn = false }
    }

    /// 串行编排的第一步：等显示计数追上真实值。
    /// 绝不加速、绝不跳 —— 没追平就顺延；追平后**不再额外等最后一拍的半秒**，
    /// 直接进 1.25 秒停留期（最后一个数字会在停留期里显示满 1.25 秒）。
    private func waitShownCaughtUp(epoch: Int, _ then: @escaping () -> Void) {
        let began = Date()
        var logged = false
        func check() {
            guard scanEpoch == epoch else { return }      // 被新一轮扫描顶掉，本轮作废
            if scanShownCount >= scanDeviceCount {
                debugLog(String(format: "[N] 数字已追平（本段等待 %.2fs）", Date().timeIntervalSince(began)))
                then()
                return
            }
            if !shownTickerOn { kickShownTicker(epoch: epoch) }
            if !logged, Date().timeIntervalSince(began) >= minShownHold {
                logged = true
                debugLog("[N] 数字还没追平，固有流程顺延（显示 \(scanShownCount) / 真实 \(scanDeviceCount)）")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { check() }
        }
        check()
    }

    /// connect 后轮询 adb 设备状态，等它真正进入 `device`（online）再读 SN。
    /// adb connect 输出 “connected to” 只代表连接请求被接受，不代表设备已就绪。
    private func waitForAdbOnline(_ addr: String, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            if Self.adbDevices(adbBin).contains(where: { $0.serial == addr && $0.online }) {
                return true
            }
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.15)
        }
    }

    /// 扫描期连一台设备并把参数读齐。读不到 SN 最多**再试 1 次**（共 2 次尝试）——
    /// 识别阶段已经不再兜底，扫描期是唯一机会，首次 connect 偶发失败不能直接算连不上。
    /// 2026-12-19 用户定：重试 3→2 次，每次 adb connect 超时 3→2 秒（只动这里，其它超时不变）。
    private func connectAndFetchMeta(addr: String)
        -> (brand: String, model: String, android: String, sn: String, market: String, isTV: Bool) {
        var meta = (brand: "", model: "", android: "", sn: "", market: "", isTV: false)
        let connectTimeout: TimeInterval = 2
        let t0 = Date()
        for attempt in 1...2 {
            let tc = Date()
            let cr = Shell.run(adbBin, ["connect", addr], timeout: connectTimeout)
            let connectMs = Date().timeIntervalSince(tc) * 1000
            let connected = cr.output.lowercased().contains("connected to")
            if attempt > 1 {
                debugLog("[扫描重试] \(addr) 第 \(attempt - 1) 次 connect=\(connected)")
            }
            // ⚠️ 2026-12-17 修：15:09 启动实测出现过「connect=connected to」后立刻 fetchMeta
            //    读不到 SN（设备还没稳定进入 device 状态）。先等 adb 真正 online 再读参数，
            //    避免初始化扫描漏掉 WiFi、只剩 USB 上屏。
            var waitMs = 0.0
            var metaMs = 0.0
            if connected {
                let tw = Date()
                let online = waitForAdbOnline(addr, timeout: 1.2)
                waitMs = Date().timeIntervalSince(tw) * 1000
                if online {
                    let tm = Date()
                    meta = fetchMeta(serial: addr)
                    metaMs = Date().timeIntervalSince(tm) * 1000
                    if !meta.sn.isEmpty {
                        let totalMs = Date().timeIntervalSince(t0) * 1000
                        debugLog(String(format: "[扫描确认] %@ 第 %d 次成功：connect %.0fms、等online %.0fms、getprop %.0fms，合计 %.0fms（SN=%@ model=%@ market=%@ android=%@ isTV=%@）",
                                        addr, attempt, connectMs, waitMs, metaMs, totalMs,
                                        meta.sn, meta.model, meta.market, meta.android, meta.isTV ? "true" : "false"))
                        return meta
                    }
                    debugLog(String(format: "[扫描] %@ 已在线但读不到 SN（第 %d/2 次尝试，connect %.0fms、等online %.0fms、getprop %.0fms）",
                                    addr, attempt, connectMs, waitMs, metaMs))
                } else {
                    debugLog(String(format: "[扫描] %@ 未进入 device 状态（第 %d/2 次尝试，connect %.0fms、等online %.0fms）",
                                    addr, attempt, connectMs, waitMs))
                }
            } else {
                debugLog(String(format: "[扫描] %@ 未进入 device 状态（第 %d/2 次尝试，connect %.0fms，connected=false）",
                                addr, attempt, connectMs))
            }
            let td = Date()
            _ = Shell.run(adbBin, ["disconnect", addr], timeout: Timeout.adbShort)
            debugLog(String(format: "[扫描清理] %@ disconnect %.0fms", addr, Date().timeIntervalSince(td) * 1000))
            if attempt < 2 { Thread.sleep(forTimeInterval: 0.3) }
        }
        return meta
    }

    func startScan(reason: String? = nil, prefilledHits: [String]? = nil) {
        guard !vpnFrozen, !usbOnly else { return }
        if demo {
            append("🧪 DEMO：扫描用预置的两台模拟设备代替")
            scanRunning = true
            scanScanned = 0
            scanTotal = 254
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                self.applyDemoScanFinished()
            }
            return
        }
        guard !vpnFrozen, !usbOnly else { return }
        autoPaused = false                                     // 用户手动扫描 → 恢复自动探测
        guard ready, !scanRunning, !running else { return }   // 投屏期间不扫描
        scanEpoch += 1                                        // 新一轮扫描：上一轮残留的定时器全部作废
        let epoch = scanEpoch
        let prefixes = LocalNetwork.scanPrefixes(recordIP: record?.ip)
        guard !prefixes.isEmpty else {
            hint = "只找到虚拟网卡，请连上 Wi-Fi"
            debugLog("[扫描] 没有可扫描的真实局域网网卡（虚拟网卡已全部忽略）")
            booted = true
            return
        }
        let port = record?.port ?? 5555
        let myIPs = Set(LocalNetwork.lanIPv4s().map { $0.ip })
        let hosts = prefixes
            .flatMap { p in (1...254).map { host in (host: "\(p.prefix).\(host)", bind: p.bind) } }
            .filter { !myIPs.contains($0.host) }

        debugLog("[扫描开始] 网段数=\(prefixes.count) 总IP数=\(hosts.count) 网段=\(prefixes.map { $0.label }.joined(separator: " | "))")
        scanRunning = true
        progressLocked = false
        redetecting = true          // 任何扫描期间：不 prune、不显示缓存设备（与「重新探测」一致）
        devices = []                // 先清空，扫完再列
        rowLogPrev = []             // 探测阶段视作设备栏 0 行：基线归零
        // 清空之前先留个底：这一轮「扫到端口但读不到 SN」的地址不能因此从设备栏消失，
        // 否则电视这类 adb 时好时坏的设备会反复消失 / 出现（与 Windows 端 scanLAN 同构）。
        // 只在 presence 非空时留 —— runDetect 已经清空并留过一份，
        // 这时再赋一次会把那份底覆盖成空表。
        if !presence.isEmpty {
            prevPresence = presence
            prevAlias = serialAlias
        }
        presence.removeAll()        // 总状态同步清空
        // 「最后选的那台」跟着清：标记已经随总参数一起没了，留着只会对不上
        // ⚠️ 重置 App = 一切重来，僵死快照一并作废（2026-12-14 用户定）
        invalidateStuckPick("重置 App")
        userSelectedSerial = ""
        targetSerial = ""
        // 行序记忆表一并清空：扫描 = 一切重来，按新一轮上屏顺序重新排
        rowOrder.removeAll()
        rowOrderNext = 0
        pollScanInFlight = false
        lastPollScanSig = ""
        metaMissStreak.removeAll()    // 补识别的「连续读不到」计数归零：新一轮扫描 = 重新来过
        snMissStreak.removeAll()      // 连 SN 都读不到的连续失败计数也归零，同上
        pendingIdentify.removeAll()   // 待识别的新设备也归零：新一轮扫描 = 一切重来
        metaSettled.removeAll()       // 已定案（不再补识别）的设备也归零，同上
        pendingUSBDevices = []
        pendingUnreachable = []
        pendingVerified = []
        scanUSBWifiSkipIPs.removeAll()
        pendingUSBWifiRetry = []
        specialPollPending = false
        scanStartAt = Date()
        rawScanned = 0
        display75At = nil
        scanScanned = 0
        startDisplayTicker()
        scanTotal = hosts.count
        discovered = []
        // 文案统一成「正在扫描，发现 N 台设备…」，N 跟着真实计数走
        var usbSNs = Set(Self.adbDevices(adbBin).filter { $0.isUSB && $0.online }.map { $0.serial })
        if fakeUSB { usbSNs.formUnion(fakeUSBDevices.map { $0.sn }) }
        // N 从**第一帧**起就是 USB 台数：USB 在扫描开始前就已全部确定，不存在"提前剧透"。
        // （以前开场显示 0、等 TCP 扫完再一次性改成 USB 数，阶段切换时 N 会一次跳好几台。）
        scanDeviceCount = usbSNs.count
        debugLog("[N] 扫描开场 N=\(usbSNs.count)（USB 台数，第一帧就是它，之后只 +1）")
        // 显示计数：开场只显示 1（真实值 ≥1 时），之后每 0.5 秒 +1 追上真实值。
        // 这样「开场就是 2 台 USB」时肉眼看到的是 1 → 2，而不是一上来就 2。
        scanShownCount = scanDeviceCount >= 1 ? 1 : 0
        shownLastChangeAt = Date()      // 开场这个数也算一次变化，第一拍要等满半秒
        shownTextLocked = false
        shownTickerOn = false
        // 全程只用一个句式：「正在扫描，发现 N 台设备」。N 就是显示计数，
        // 从 1 起步一拍一拍追上真实计数，不做任何文字上的分段。
        scanPhase = "正在扫描，发现 \(scanShownCount) 台设备"
        kickShownTicker(epoch: epoch)
        busy = true
        append(reason ?? "开始探测局域网 \(port) 端口")
        debugLog("[扫描] 网段：\(prefixes.map { $0.label }.joined(separator: "、"))")
        if LocalNetwork.allowVirtualNIC {
            debugLog("[扫描] 测试模式：已放行虚拟网卡（正式使用请去掉 --allow-virtual-nic）")
        }
        let skipped = LocalNetwork.skippedVirtualInterfaces()
        if !skipped.isEmpty {
            debugLog("[扫描] 已忽略虚拟网卡：\(skipped.joined(separator: "、"))")
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            guard !self.vpnFrozen, !self.usbOnly else { return }

            var preList = Self.adbDevices(self.adbBin)
            if self.fakeUSB {
                // 验证用：追加两台假 USB（只影响本轮扫描的统计与设备栏，不碰真实 adb）
                preList += self.fakeUSBDevices.map {
                    Device(serial: $0.sn, state: "device", model: $0.model, isUSB: true)
                }
            }
            self.debugLog("[扫描前] adb devices 里有 \(preList.count) 条："
                + preList.map { $0.serial }.joined(separator: ", "))
            let scanT0 = Date()

            // USB：连接与否在扫描开始前就已确定，信息当场读齐（与 win 端 lived 一致）。
            //    以前只把 USB 台数当「发现 N 台」的计数用，上屏那一帧的设备栏和总参数
            //    都不含 USB，界面的有线标记要等上屏后第一轮轮询才补上。
            var usbDevs: [Device] = []
            // 本轮 USB 设备的**读到的 SN**（读不到才退回 adb 序列号），供后面无线侧判重用。
            var usbReadSNs = Set<String>()
            // USB 设备及其已读到的参数：USB 元数据读完后马上做一次 WiFi 三要素预检
            var usbMetaDevs: [(dev: Device, sn: String, brand: String, model: String,
                               market: String, android: String, isTV: Bool)] = []
            for d in preList where d.isUSB && d.online {
                let meta = self.fetchMeta(serial: d.serial)
                let sn = meta.sn.isEmpty ? d.serial : meta.sn
                if !sn.isEmpty { usbReadSNs.insert(sn) }
                self.lastKnownIsTV[d.serial] = meta.isTV
                if !sn.isEmpty {
                    // 显示名一律走 rememberMeta：它带「market 已含品牌就不重复拼」的去重逻辑。
                    // 手写 [brand, market] 拼接会得到「HUAWEI HUAWEI P50」这种重复品牌名，
                    // 而设备行标题优先读 presence.name，纯 USB 场景没有后续识别来纠正它。
                    self.rememberMeta(meta, serial: d.serial, ip: "")
                    var st = self.presence[sn] ?? DevicePresence()
                    st.hasUSB = true
                    st.isOnline = true
                    self.presence[sn] = st
                }
                let usbDev = Device(serial: d.serial, state: "device", model: meta.model, isUSB: true)
                usbDevs.append(usbDev)
                usbMetaDevs.append((d, sn, meta.brand, meta.model, meta.market, meta.android, meta.isTV))
                // 收尾的 identifyOnline 不必再读一遍（它在主线程上跑）
                self.identifiedThisSession.insert(d.serial)
                self.debugLog("[识别] USB \(d.serial) → \(meta.brand) \(meta.model)（hasUSB=true）")
            }
            self.main { self.pendingUSBDevices = usbDevs }

            // USB WiFi 预检（2026-12-19 用户定）：对每台插着 USB 的设备做一次
            // 「WiFi 已开且已连 + wlan0 有 IP + 与电脑同网段」三要素检查。
            // 满足 → 记住 IP（后续串行 WiFi 确认跳过该 IP），先乐观标记 WiFi 在线，
            // 并在扫描期尝试 connect 一次（失败不重试，不灰心，假识别阶段再试一次，
            // 无论成败只要三要素满足照样乐观上屏，由保护轮询兑底）。
            var usbWifiCands: [USBWifiCandidate] = []
            if !usbMetaDevs.isEmpty {
                let lanPrefixes = Set(LocalNetwork.lanIPv4s().map {
                    $0.ip.split(separator: ".").dropLast().joined(separator: ".")
                })
                for u in usbMetaDevs {
                    guard self.wifiConnected(serial: u.dev.serial) else {
                        self.debugLog("[扫描USB-WiFi] \(u.dev.serial) 未连接 WiFi，跳过")
                        continue
                    }
                    let ip = self.fetchWlanIP(serial: u.dev.serial)
                    guard !ip.isEmpty else {
                        self.debugLog("[扫描USB-WiFi] \(u.dev.serial) 已连 WiFi 但 wlan0 没 IP，跳过")
                        continue
                    }
                    let prefix = ip.split(separator: ".").dropLast().joined(separator: ".")
                    guard lanPrefixes.contains(prefix) else {
                        self.debugLog("[扫描USB-WiFi] \(u.dev.serial) 的 \(ip) 与本机不同网段，跳过")
                        continue
                    }
                    let addr = "\(ip):\(port)"
                    let t0 = Date()
                    self.scanUSBWifiSkipIPs.insert(ip)
                    self.pinAlias(sn: u.sn, addr: addr)
                    self.lastKnownIsTV[addr] = u.isTV
                    var st = self.presence[u.sn] ?? DevicePresence()
                    st.hasWifi = true
                    st.isOnline = true
                    st.lastIP = ip
                    if st.serial.isEmpty { st.serial = u.sn }
                    self.presence[u.sn] = st
                    // 端口未开就先 tcpip 再等端口就绪（上限 2.5s），然后只 connect 一次
                    var opened = LocalNetwork.portOpen(ip, port, timeoutMS: 300)
                    var didTcpip = false
                    if !opened {
                        didTcpip = true
                        _ = Shell.run(self.adbBin, ["-s", u.dev.serial, "tcpip", "\(port)"],
                                      timeout: Timeout.adbShort)
                        let deadline = Date().addingTimeInterval(2.5)
                        while Date() < deadline {
                            if LocalNetwork.portOpen(ip, port, timeoutMS: 300) { opened = true; break }
                            Thread.sleep(forTimeInterval: 0.15)
                        }
                    }
                    let cr = Shell.run(self.adbBin, ["connect", addr], timeout: Timeout.adbShort)
                    let connectedOut = cr.output.lowercased().contains("connected to")
                    let conn = connectedOut && self.waitForAdbOnline(addr, timeout: 1.0)
                    let costMs = Date().timeIntervalSince(t0) * 1000
                    self.debugLog(String(format: "[扫描USB-WiFi] %@ 三要素满足 → %@（端口%@%@），扫描期 connect %@（%.0fms）",
                                         u.dev.serial, addr, opened ? "已通" : "未通",
                                         didTcpip ? "，已发 tcpip" : "", conn ? "成功" : "失败", costMs))
                    usbWifiCands.append(USBWifiCandidate(
                        sn: u.sn, usbSerial: u.dev.serial, ip: ip, port: port,
                        brand: u.brand, model: u.model, market: u.market,
                        android: u.android, isTV: u.isTV, connected: conn))
                }
                self.pendingUSBWifiRetry = usbWifiCands.filter { !$0.connected }
            }

            // ① 纯 TCP 扫一遍（不做任何 adb，N 保持 USB 数不变）
            // 超时 600ms：兼顾锁屏/省电时首包慢的设备（实测锁屏时可达 465ms），
            // 并发下整体耗时仍 ≈ 一个超时周期，不影响固定流程节奏。
            let found: [String]
            if let pre = prefilledHits {
                // 初始化：直接复用预热阶段扫好的结果，不再重扫（避免排两次僵尸）
                found = pre
                self.main { self.rawScanned = hosts.count }
                self.debugLog("[扫描] 复用预热结果：\(pre.count) 个命中（不重扫）")
            } else {
                found = self.probeAll(hosts, port: port, timeout: 600) { done in
                    self.main { self.rawScanned = done }
                }
                self.debugLog(String(format: "[扫描结束] 总耗时 %.2fs 命中 %d 个：%@", Date().timeIntervalSince(scanT0), found.count, found.joined(separator: ", ")))
            }

            // ② 僵尸网段判定（幂等：僵尸 /24 已在预热排过并记在内存，扫网段时已跳过，
            //    这里再判一次什么也判不到，但保留可兜住"新装 VPN 产生新僵尸段"的意外情况）
            let liveHits = self.classifyZombies(found)
            if self.vpnFrozen || self.usbOnly { return }
            self.debugLog("[僵尸判定后] liveHits=\(liveHits.count) 个：\(liveHits.joined(separator: ", "))")

            // ③ 只对真网段做 adb 确认，边确认边涨 N（N = USB 数 + 已确认的新设备数，只增不减）
            // N 的起点在扫描开场就已设成 USB 台数，这里不再重设（同一个值重设没有意义）。
            var counted = 0
            // 判重集合用**读到的 SN**（与 Windows 端一致）：无线侧比对的也是读到的 SN，
            // 两侧口径必须相同。个别设备的 adb USB 序列号与 getprop 报的 SN 不一致，
            // 拿 adb 序列号去比就会把同一台机器多算一台。
            var snSeen = usbReadSNs
            var unreachable: [String] = []
            // 本轮**已确认**的无线设备：识别阶段直接沿用，不再对连不上的地址兜底重试。
            var verified: [DiscoveredDevice] = []
            // USB 预检命中的 WiFi：只要拿到 IP + 三要素，connect 成功与否都乐观加入上屏列表
            for c in usbWifiCands {
                verified.append(DiscoveredDevice(ip: c.ip, port: c.port, serial: c.sn,
                                                 brand: c.brand, model: c.model,
                                                 market: c.market, android: c.android,
                                                 state: "device"))
                let connText = c.connected ? "成功" : "失败，先乐观上屏"
                self.debugLog("[N] USB 设备 \(c.usbSerial) 的 WiFi \(c.ip):\(c.port) 预检命中（connect \(connText)）→ 直接加入上屏列表")
            }
            for ip in liveHits {
                if self.vpnFrozen || self.usbOnly { return }
                if self.scanUSBWifiSkipIPs.contains(ip) {
                    self.debugLog("[扫描] \(ip) 已由 USB 预检处理，跳过串行 WiFi 确认")
                    continue
                }
                let addr = "\(ip):\(port)"
                let meta = self.connectAndFetchMeta(addr: addr)
                let sn = meta.sn
                // N 只数「真正连上并读到 SN」的设备：端口开着但 adb 连不上（设备息屏/休眠）
                // **不算一台**。否则文案说「发现 4 台」、设备栏只有 3 行，普通人只会觉得 App 出错。
                // 这类地址记进 unreachable，收尾时给一句按设备类型说的提示；探测行不显示它们。
                guard !sn.isEmpty else {
                    unreachable.append(addr)
                    if Self.adbDevices(self.adbBin).first(where: { $0.serial == addr })?.state == "unauthorized" {
                        self.append("\(displayAddr(addr)) 未授权：需要在手机上点「允许 USB 调试」")
                    }
                    self.debugLog("[N] \(addr) 端口通但连不上/读不到 SN，不计入")
                    continue
                }
                if snSeen.contains(sn) {
                    // 同一台设备（USB 已有，或本轮已确认过）：N 不动。
                    // 但「地址 → SN」映射**必须照写** —— 少了这句，这台设备的无线地址
                    // 之后查不到 SN，会退化成 ip:port 作 key，同一台机器在设备栏里出现两行。
                    self.serialAlias[addr] = sn
                    self.lastKnownIsTV[addr] = meta.isTV
                    var st = self.presence[sn] ?? DevicePresence()
                    st.hasWifi = true
                    st.isOnline = true
                    self.presence[sn] = st
                    // ⚠️ **必须也进 verified**（2026-12-13 修）：N 不计它，但上屏那一帧的
                    // 数据源 scanResultDevices() 只认 verified + pendingUSBDevices。
                    // 不加的话，USB 已插线的设备上屏时只有 USB 一条，WiFi 要等 2 秒后
                    // 下一轮轮询才被带进来 —— 用户看到的就是「WiFi 慢半拍才出现」，
                    // 违反「设备栏与卡片同一帧出现」的铁律。
                    verified.append(DiscoveredDevice(ip: ip, port: port, serial: sn,
                                                     brand: meta.brand, model: meta.model,
                                                     market: meta.market, android: meta.android,
                                                     state: "device"))
                    self.debugLog("[N] \(addr) 的 SN \(sn) 已见过（USB 或已确认的无线），不计入 N；但已加入上屏列表")
                    continue
                }
                counted += 1
                snSeen.insert(sn)
                verified.append(DiscoveredDevice(ip: ip, port: port, serial: sn,
                                                 brand: meta.brand, model: meta.model,
                                                 market: meta.market, android: meta.android,
                                                 state: "device"))
                // 固化「地址 → SN」映射（唯一合法的从地址得到 SN 的途径）。
                // 少了这句，后续 deviceKey(ip:port) 查不到 SN，会退化成 ip:port 作 key，
                // 导致同一台设备出现两行（在线 ip:port 行 + 离线 SN 行）。
                self.serialAlias[addr] = sn
                self.lastKnownIsTV[addr] = meta.isTV
                // 拿到的参数一个都不丢：直接进总参数
                let kd = KnownDevice(serial: sn, brand: meta.brand, model: meta.model,
                                     market: meta.market.isEmpty ? nil : meta.market,
                                     android: meta.android, lastIP: ip,
                                     lastSeen: Self.stamp(), isTV: meta.isTV)
                var st = self.presence[sn] ?? DevicePresence()
                st.apply(kd, displayName: composeDisplayName(
                    brand: meta.brand, model: meta.model, market: meta.market, fallback: ""))
                st.hasWifi = true
                st.isOnline = true
                self.presence[sn] = st
                let n = usbSNs.count + counted
                self.debugLog("[N] 确认新设备 \(addr) SN=\(sn) → N=\(n)")
                self.main {
                    self.scanDeviceCount = n
                    // 只更新真实计数；显示计数由它自己一拍一拍追，文案不直接跳
                    self.kickShownTicker(epoch: epoch)
                }
            }
            // 识别失败的地址按上一轮记录恢复成离线行（与 Windows 端同构）：
            // 不恢复的话，这一轮既不进 presence 也不进 verified，
            // 之后轮询的 C 规则会把它当「未认识的新设备」丢掉 → 设备栏这一行直接消失。
            if self.vpnFrozen || self.usbOnly { return }
            self.restoreUnreachablePresence(unreachable)
            self.main { self.pendingUnreachable = unreachable }
            // 固定流程（界面节奏，与识别是否提前完成无关）：
            //   ① 扫描进度条补满到 100%（2 秒打底，真实更久就按真实）
            //   ② 显示计数按半秒一拍追平真实值（追不平就顺延，绝不加速）
            //   ③ 进度条停在 100% 满 1.25 秒（文案「正在结束扫描」）—— 与 ② **串行**
            //   ④ 「正在识别 N 台设备」按固定停留下限走一遍（假识别）
            //   ⑤ 设备栏 + 1号卡/2号卡 同一帧更新
            self.main {
                guard !self.vpnFrozen, !self.usbOnly else { return }
                guard self.scanEpoch == epoch else { return }   // 被新一轮顶掉，本轮收尾作废
                self.scanRunning = false
                // 识别其实早在扫描阶段就完成了（N/型号/market 都已拿到），
                // 这里只是把已备好的结果交给"假识别阶段"。
                self.beginIdentifyPhase(verified)
                self.finishProgressSmoothly { [weak self] in
                    guard let self, self.scanEpoch == epoch else { return }
                    self.waitShownCaughtUp(epoch: epoch) { [weak self] in
                        guard let self, self.scanEpoch == epoch else { return }
                        self.runSettleThenIdentify(epoch: epoch)
                    }
                }
            }
        }
    }

    /// 把「扫到端口、但这一轮读不到 SN」的地址，按上一轮的总参数恢复成**离线记录**
    /// （与 Windows 端 `restoreUnreachablePresence` 同构）。
    ///
    /// 为什么需要：`startScan` / `runDetect` 开头会清空 presence / serialAlias（重新探测 = 从零开始）。
    /// 设备 adb 时好时坏时（电视/盒子很常见：connect 成功但 getprop 返回空），识别阶段会把它
    /// 判成 unreachable → 这一轮既不进 presence、也不进 verified。之后轮询的 C 规则
    /// （`isKnownSerial`）会把它当「未认识的新设备」丢掉 → 设备栏里这一行直接消失，
    /// 下次重新探测又可能识别成功再出现 —— 就是用户看到的「反复消失并加入的横跳」。
    ///
    /// 端口还开着说明设备还在网上，只是这一下没读到参数；
    /// 按「设备栏只增不减，掉线只是状态变离线」的原则，保留离线行。
    /// 上一轮根本没有记录的地址不动（那是真·新设备，不该凭端口就进设备栏）。
    ///
    /// ⛔ 只走两条合法路径，**不许用 lastIP 遍历反查 SN**（见 UI_FLOW「地址 → SN 的映射」）：
    ///   ① prevAlias[addr] → SN → prevPresence[SN]（上一轮已固化的地址→SN 映射）
    ///   ② prevPresence[addr]（这台设备的 presence key 本身就是地址，即一直没学到 SN）
    private func restoreUnreachablePresence(_ unreachable: [String]) {
        defer {
            prevPresence = [:]
            prevAlias = [:]
        }
        guard !unreachable.isEmpty, !prevPresence.isEmpty else { return }
        for addr in unreachable {
            var key = addr
            var st = prevPresence[addr]
            if let sn = prevAlias[addr], !sn.isEmpty, let p = prevPresence[sn] {
                key = sn
                st = p
            }
            guard var rec = st else { continue }   // 上一轮不认识它：不凭端口就往设备栏里塞
            if presence[key] != nil { continue }   // 这一轮已经重新识别出来了，别覆盖
            rec.isOnline = false
            rec.hasUSB = false
            rec.hasWifi = false
            rec.usbFresh = false
            rec.wifiFresh = false
            rec.wifiProbeTried = false
            presence[key] = rec
            // 地址→SN 映射一并恢复：否则下一轮轮询 deviceKey(addr) 退化成地址本身，
            // 会给同一台设备再造一条 ip:port 的 presence 记录 → 设备栏出现两行。
            serialAlias[addr] = key
            debugLog("[总参数] \(addr) 本轮读不到 SN，保留上一轮的离线行 \(key)")
        }
    }

    /// 显示进度钟：每 1/60 秒让 scanScanned 平滑追赶 rawScanned（不突跳），
    /// 并记录显示值到达 75% 的时刻。
    private func startDisplayTicker() {
        guard !displayTickerOn else { return }
        displayTickerOn = true
        // 进度条固定 2 秒走完 0→100%（不跟真实扫描进度），尾部略减速（ease-out）
        let totalD = Double(max(scanTotal, 1))
        let duration: Double = 2.0
        let startAt = Date()
        func tick() {
            guard displayTickerOn, !running else { displayTickerOn = false; return }
            let t = min(1.0, Date().timeIntervalSince(startAt) / duration)
            // easeOutQuad：前段快、尾段慢
            let eased = 1 - pow(1 - t, 2)
            let prev = scanScanned
        scanScanned = min(Int(totalD), max(1, Int(totalD * eased)))
        if prev < Int(totalD) && scanScanned >= Int(totalD) {
        }
            // 按"进度条视觉宽度"判断（不是按时间），进度条一到 75% 立刻切文案，零延迟
            if display75At == nil, scanScanned >= Int(totalD * 0.75) {
                display75At = Date()
                showFinishingText = true
            }
            if t >= 1.0 {
                scanScanned = Int(totalD)
                displayTickerOn = false
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 60.0) { tick() }
        }
        tick()
    }

    /// 扫描真结束时调用：按"显示值 0→75% 实际耗时"的平均速度，把剩余 25% 走完。


    private func finishProgressSmoothly(_ completion: @escaping () -> Void) {
        displayTickerOn = false        // 停掉追赶钟，改由这里接管
        progressLocked = true
        progressFilling = true         // 保证 UI 在补满前一直显示进度条
        // 这里**不**设 showFinishingText：文案只认进度条的视觉位置（75%），
        // 后台多快扫完与界面节奏无关。补满循环里会按视觉位置补上。
        let total = max(scanTotal, 1)

        if scanScanned >= total {
            // 进度条已满。100% 的停留不在这里做 —— 它必须排在「数字追平」之后，
            // 由调用方串行编排（runSettleThenIdentify），否则会出现进度条没了、数字还在跳的空窗。
            completion()
            return
        }

        // 保持"整条进度条 2 秒"的节奏：扫描结束时若还没走完，剩余部分用
        // (2.0 - 已用时间) 自然补完，并且是减速曲线（越接近 100% 越慢）
        let elapsed = Date().timeIntervalSince(scanStartAt ?? Date())
        let remainTime = max(0.15, 2.0 - elapsed)
        let steps = max(6, Int(remainTime / (1.0 / 60.0)))
        var tick = 0
        let startVal = scanScanned
        let delta = total - startVal

        func step() {
            guard !running else { return }
            tick += 1
            if tick >= steps {
                scanScanned = total
                completion()          // 同上：补满即交棒，停留由调用方串行做
                return
            }
            let f = Double(tick) / Double(steps)
            let eased = 1 - pow(1 - f, 2)          // 减速：尾部慢
            scanScanned = startVal + Int(Double(delta) * eased)
            // 视觉到 75% 就切「正在结束扫描」——与后台快慢无关，只认进度条位置
            if !showFinishingText, scanScanned >= Int(Double(total) * 0.75) {
                display75At = Date()
                showFinishingText = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 60.0) { step() }
        }
        step()
    }

    /// 串行第二步：进度条停在 100% 满 1.25 秒（文案「正在结束扫描」）。
    /// 这一段里数字已经追平、不再变化，进度条也还在 —— 全程没有空窗。
    private func runSettleThenIdentify(epoch: Int) {
        showFinishingText = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) { [weak self] in
            guard let self, self.scanEpoch == epoch else { return }
            self.progressFilling = false
            self.showFinishingText = false
            self.runFakeIdentifyThenShow(epoch: epoch)
        }
    }



    /// 扫描收尾（进度条补满之后）。
    /// 识别阶段的输入只有扫描期**已确认**的无线设备：连不上的地址不进探测行，
    /// 识别阶段也不再对它们兜底重试（扫描期已经连过 3 次，够了）。
    private func beginIdentifyPhase(_ verified: [DiscoveredDevice]) {
        pendingVerified = verified
        discovered = verified
        if verified.isEmpty { return }
        append("已确认 \(verified.count) 台无线设备，开始识别机型…")
    }

    /// 把已经识别好的设备立刻填进设备栏，并把 active 的选择也一并做掉。
    /// 假识别阶段调用：停留结束那一帧直接是最终状态，收尾时不再重复填充。
    private func prefillDeviceBar() {
        let list = scanResultDevices()
        guard !list.isEmpty else { return }
        // 分层：预填充只建「总参数」（数据层），**不动 devices/merged**（显示层）。
        // 否则设备栏一有内容，探测行就被收掉，假识别这一段会露出空白。
        //
        // ⚠️ 这里**不做** pruneDeadDevices：它会逐台做 600ms TCP 探测并 adb disconnect，
        // 既卡主线程，又可能在设备刚识别完时误杀（表现为设备闪一下就消失）。
        // 设备刚验证通过，直接信任。
        scanDeviceCount = scanResultCount()
        seedPresence(list)

        // active 选择（规则与 refreshDevices 一致）：presence 标记的 → 只有一台在线时才自动选。
        // 台数按身份（SN）去重：同一台手机同时有 USB 和 WiFi 两条记录也只算一台。
        var onlineKeys = Set<String>()
        var pickedSerial: String?
        var firstOnline: String?
        for d in list where d.online {
            let k = deviceKey(d)
            onlineKeys.insert(k)
            if firstOnline == nil { firstOnline = d.serial }
            // 与 activeSerial 同一规则：只认「用户最后选的那台」
            if !userSelectedSerial.isEmpty, k == userSelectedSerial,
               presence[k]?.isPicked == true, pickedSerial == nil {
                pickedSerial = d.serial
            }
        }
        if let p = pickedSerial {
            targetSerial = p
        } else if onlineKeys.count == 1 {
            targetSerial = firstOnline ?? ""
        } else {
            targetSerial = ""
        }
    }

    /// 假识别阶段：信息其实已全部就绪，这里只用固定时长制造可感知的节奏，
    /// 然后一次性把设备栏和 1号卡/2号卡同步刷出来。
    private func runFakeIdentifyThenShow(epoch: Int) {
        guard scanEpoch == epoch else { return }
        // 纯 USB（一个确认的无线设备都没有）也要走固定流程：不能直接跳到收尾，
        // 否则就没有「正在识别」这一段，USB 会在没有预填充的情况下上屏。
        if pendingVerified.isEmpty && pendingUSBDevices.isEmpty {
            finalizeScan(force: true)
            return
        }
        // 进入「正在识别 N 台设备」（假进度，固定停留 ≥1 秒）
        identifying = true
        shownTextLocked = true
        scanPhase = "正在识别 \(scanDeviceCount) 台设备"
        fakeIdentifyBody()
    }

    /// 假识别阶段的实际工作：把扫描期已确认的设备登记好、预填充设备栏，
    /// 按 ≥1.5 秒补足停留后收尾。**不再对扫描期判定连不上的地址做任何重试**。
    private func fakeIdentifyBody() {
        let start = Date()
        let devs = pendingVerified
        adbQueue.async { [weak self] in
            guard let self else { return }
            // ⚠️ 自愈期间全员让路（2026-12-14 用户定的 A 方案）：确诊僵死后只做自愈。
            guard !self.healing else { return }
            // USB 预检候选：扫描期 connect 失败的在假识别阶段再试一次（仅一次，不重试）
            let retries = self.pendingUSBWifiRetry
            self.pendingUSBWifiRetry = []
            var failedRetryAddrs = Set<String>()
            for c in retries {
                let addr = "\(c.ip):\(c.port)"
                let t0 = Date()
                let cr = Shell.run(self.adbBin, ["connect", addr], timeout: 1.5)
                let out = cr.output.lowercased().contains("connected to")
                let ok = out && self.waitForAdbOnline(addr, timeout: 0.6)
                let costMs = Date().timeIntervalSince(t0) * 1000
                if ok {
                    self.pinAlias(sn: c.sn, addr: addr)
                    self.debugLog(String(format: "[扫描USB-WiFi] %@ 假识别阶段第 2 次 connect 成功（%.0fms）", addr, costMs))
                } else {
                    failedRetryAddrs.insert(addr)
                    self.debugLog(String(format: "[扫描USB-WiFi] %@ 假识别阶段第 2 次 connect 失败（%.0fms）→ 无线仍乐观上屏，交给保护轮询", addr, costMs))
                }
            }
            for dev in devs {
                self.main {
                    self.upsert(dev)
                    // 【预填充】假识别阶段就把设备栏填好，停留结束那一帧直接是最终状态，
                    // 不再出现"识别完先闪一下无设备"。
                    self.prefillDeviceBar()
                }
                // 乐观上屏但两次 connect 都没连上的无线地址：跳过 features 补查，
                // 否则白等满 3s 超时会拖慢上屏第一帧
                if failedRetryAddrs.contains(dev.addr) {
                    self.debugLog("[电视判定] \(dev.addr) WiFi 尚未连上，跳过 features 补查（保持乐观上屏）")
                } else {
                    self.detectTVIfNeeded(serial: dev.addr)
                }
            }
            // 纯 USB 时循环一次都不进，这里补一次预填充，保证上屏那一帧就是最终状态
            if devs.isEmpty { self.main { self.prefillDeviceBar() } }
            let elapsed = Date().timeIntervalSince(start)
            // 兜底：识别代码（含电视判定）全部串行跑完之后才会走到这里，
            // 再按 ≥1.5 秒补足停留，然后才进 UI。
            self.debugLog(String(format: "[识别完成] 识别代码已全部执行完毕，耗时 %.2fs，补足到 1.5s 后进 UI", elapsed))
            let wait = max(0, 1.5 - elapsed)
            self.main {
                DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                    self.finalizeScan(force: true)
                }
            }
        }
    }

    /// 并发探测一整段地址，返回 5555 有响应的 IP（阻塞调用，需在后台队列使用）
    /// 纯 TCP 探测：只返回"端口可达"的 IP，**不做任何 adb connect / 识别**。
    /// 识别（含僵尸网段拦截）由调用方在扫描全部结束后统一处理 ——
    /// 否则边扫边 connect 会往 adb 里塞进成百上千条僵尸连接。
    /// 纯 TCP 探测：只返回"端口可达"的 IP，**不做任何 adb connect / 识别**。
    /// 僵尸判定、adb 确认、N 统计都由调用方在扫描全部结束后处理。
    private func probeAll(_ hosts: [(host: String, bind: String)], port: Int, timeout: Int32,
                          onProgress: @escaping (Int) -> Void) -> [String] {
        let lock = NSLock()
        var done = 0
        var hits: [String] = []
        // 【仅调试】SLOW_SCAN_SECONDS=秒：期望整段扫描大约花这么多秒，
        // 每个地址的延迟由程序自己算（目标秒数 ÷ 地址数）。
        // 只影响扫描耗时，不碰任何固定流程 / 进度条 / 文案逻辑。
        // 参数 --slow-scan=N 优先（不用另造 slow.app）；环境变量 SLOW_SCAN_SECONDS 保留作兜底
        let slowArg = ProcessInfo.processInfo.arguments
            .first { $0.hasPrefix("--slow-scan=") }?
            .replacingOccurrences(of: "--slow-scan=", with: "")
        let slowTargetSec = TimeInterval(slowArg ?? ProcessInfo.processInfo.environment["SLOW_SCAN_SECONDS"] ?? "") ?? 0
        let slowPerHost = (slowTargetSec > 0 && !hosts.isEmpty)
            ? slowTargetSec / Double(hosts.count) : 0
        if slowPerHost > 0 {
            debugLog(String(format: "[调试] 慢扫描：目标 %.1fs / %d 个地址 → 每个 %.1fms",
                            slowTargetSec, hosts.count, slowPerHost * 1000))
        }
        // 全部一起并发（不分批）：所有地址一次性丢进 concurrent 队列，靠 GCD 线程池跑。
        let queue = DispatchQueue(label: "scrcpy.probe", attributes: .concurrent)
        let group = DispatchGroup()
        for host in hosts {
            if slowPerHost > 0 {
                Thread.sleep(forTimeInterval: slowPerHost)
            }
            group.enter()
            queue.async {
                let t0 = Date()
                let ok = LocalNetwork.portOpen(host.host, port, timeoutMS: timeout, bindTo: host.bind)
                let cost = Date().timeIntervalSince(t0)
                if ok {
                    self.debugLog(String(format: "[扫描命中] %@:%d bind=%@ 耗时%.0fms（仅 TCP 可达，未验证）",
                                         host.host, port, host.bind.isEmpty ? "-" : host.bind, cost * 1000))
                }
                lock.lock()
                done += 1
                let progress = done
                if ok { hits.append(host.host) }
                lock.unlock()
                if progress % 4 == 0 || ok {
                    onProgress(progress)
                }
                group.leave()
            }
        }
        group.wait()
        lock.lock()
        let result = hits.sorted()
        lock.unlock()
        return result
    }

    /// 逐个识别（连 adb + 读 getprop），识别一台就刷新一行
    /// 快判据（hdmi.device_type / characteristics）没认出电视时，补查一次 features。
    /// 命中 leanback / live_tv / television 任意一条就判定为电视（机顶盒、车载屏等同理）。
    private func detectTVIfNeeded(serial: String) {
        // 已经有结论就不查（快判据 hdmi/characteristics 已命中）。
        let key = serialAlias[serial] ?? serial
        if presence[key]?.isTV == true || presence[serial]?.isTV == true {
            debugLog("[电视判定] \(serial) 快判据命中 → TV（无需 features，0ms）")
            return
        }
        let t0 = Date()
        let out = Shell.run(adbBin, ["-s", serial, "shell",
            "pm list features | grep -E 'leanback|live_tv|television'"],
            timeout: Timeout.adbProbe).output.lowercased()
        let costMs = Date().timeIntervalSince(t0) * 1000
        debugLog(String(format: "[电视判定] %@ features 补查耗时 %.0fms → %@", serial, costMs,
                        out.isEmpty ? "(无命中)" : out.replacingOccurrences(of: "\n", with: " ")))
        guard !out.isEmpty else { return }
        // 写回总参数
        let tvKey = serialAlias[serial] ?? serial
        if var st = presence[tvKey] {
            st.isTV = true
            presence[tvKey] = st
        }
        if var st = presence[serial] {
            st.isTV = true
            presence[serial] = st
        }
        lastKnownIsTV[serial] = true
        debugLog("[电视判定] \(serial) 判定为电视（features）")
    }

    private func upsert(_ dev: DiscoveredDevice) {
        if let i = discovered.firstIndex(where: { $0.id == dev.id }) {
            discovered[i] = dev
        } else {
            discovered.append(dev)
        }
    }

    /// 「扫到端口但连不上」的提示文案，按**能确定的设备类型**说话：
    /// 认得出是手机 → 说锁屏；认得出是电视/盒子 → 说休眠；都认不出 → 不预设类型。
    /// 类型只来自本次运行里识别过的记录（设备信息不落盘），所以"认不出"是常态，
    /// 这时宁可说通用话，也不要对着电视盒子喊"解锁手机"。
    private func unreachableTexts(for addrs: [String]) -> (hint: String, phase: String, tip: String) {
        var sawTV = false, sawPhone = false
        for a in addrs {
            let isTV: Bool
            if let v = lastKnownIsTV[a] { isTV = v }
            else if let sn = serialAlias[a], let st = presence[sn] { isTV = st.isTV }
            else { continue }
            if isTV { sawTV = true } else { sawPhone = true }
        }
        if sawTV && !sawPhone {
            return ("扫到端口但连不上，设备可能休眠",
                    "找到设备但连不上（可能休眠）",
                    "💡 提示：端口能扫到但连不上，设备大概休眠了 —— 唤醒后再试")
        }
        if sawPhone && !sawTV {
            return ("扫到端口但连不上，手机可能锁屏",
                    "找到设备但连不上（可能锁屏）",
                    "💡 提示：端口能扫到但连不上，手机大概锁屏了 —— 解锁后再试")
        }
        return ("扫到端口但连不上，设备可能息屏或休眠",
                "找到设备但连不上（可能休眠）",
                "💡 提示：端口能扫到但连不上，设备可能息屏或休眠了 —— 唤醒后再试")
    }

    /// 扫描收尾：只有 1 台就自动选定；多台则交给用户，默认高亮“上次那台”
    private func finalizeScan(force: Bool = false) {
        booted = true
        let ready = discovered.filter { $0.verified }

        var pendingLog: String? = nil
        // 关键：设备列表、1号卡/2号卡文案、探测态解除，全部放进**同一次主线程更新**里。
        // 分开写会出现「卡片文案已经变了、设备栏还是空的」这种错位。
        func applyAndFinish() {
            if redetecting {
                // 总参数 / active 已在假识别阶段（prefillDeviceBar）建好；
                // 这里才填设备栏（显示层），保证探测行与设备栏不会同时消失/出现。
                main {
                    let list = self.scanResultDevices()
                    if !list.isEmpty {
                        let pruned = self.pruneDeadDevices(list)
                        // ⚠️ 行序对齐 `adb devices` 的顺序：设备栏的行序完全由 `devices` 数组顺序决定，
                        // 而扫描/识别出来的顺序是"按 IP 扫到的顺序"。上屏第一帧用扫描序，
                        // 2 秒后轮询用 adb 序 → 用户会看到"两行突然互换，之后稳定"。
                        // 这里先按 adb 序重排一次，保证第一帧就和后续轮询一致。
                        let tAdb = Date()
                        let adbOrder = Self.adbDevices(self.adbBin).map { $0.serial }
                        self.debugLog(String(format: "[收尾] adb devices 重排耗时 %.0fms", Date().timeIntervalSince(tAdb) * 1000))
                        var ordered: [Device] = []
                        for s in adbOrder {
                            if let d = pruned.first(where: { $0.serial == s }) { ordered.append(d) }
                        }
                        for d in pruned where !ordered.contains(where: { $0.serial == d.serial }) {
                            ordered.append(d)
                        }
                        self.devices = ordered
                        self.identifyOnline(pruned)
                        self.scanDeviceCount = self.scanResultCount()
                    }
                    // 上屏第一帧后：下一轮完整轮询（2 秒）走特殊保护（不踢单个在线状态、UI 日志静音、照记待确认）
                    self.specialPollPending = true
                    if let h = pendingHint { self.hint = h }
                    self.redetecting = false
                    self.identifying = false
                    self.busy = false
                    // 探测阶段已结束、设备栏同一帧提交：按 0→N 行差异输出「列表加入」
                    self.syncDeviceRowLogs()
                    if let l = pendingLog { self.appendForce(l) }
                }
            } else {
                main {
                    if let h = pendingHint { self.hint = h }
                    self.identifying = false
                    self.busy = false
                    self.syncDeviceRowLogs()
                    if let l = pendingLog { self.appendForce(l) }
                }
            }
        }

        var pendingHint: String? = nil
        // 设备栏的最终内容 = 已验证的 WiFi 候选 + 已确认的 USB 设备。
        // 只有两者都空才是"一台都没有"，不能只看 WiFi（否则纯 USB 设备会被判成没发现）。
        let all = scanResultDevices()
        if all.isEmpty {
            if pendingUnreachable.isEmpty {
                // 真的一台都没有：也必须走收尾，否则 redetecting/identifying/busy
                // 永远是 true，界面卡在"探测中"再也不动。
                pendingHint = "未检测到设备，插线或点「重新探测」"
                scanPhase = "没发现设备"
                pendingLog = "😐 暂未探测到设备"
                applyAndFinish()
                return
            }
            // 扫到了端口、但一台都连不上：不算"没发现设备"，给一句按类型说的提示
            wakeHint = true
            let t = unreachableTexts(for: pendingUnreachable)
            wakeHintText = t.hint
            pendingHint = t.hint
            scanPhase = t.phase
            debugLog("[扫描] \(t.tip)")
            applyAndFinish()
            return
        }
        // 有 USB 兜底、但无线候选一个都连不上：照样给提示，只是不再判成"没发现设备"
        if ready.isEmpty, !pendingUnreachable.isEmpty {
            let t = unreachableTexts(for: pendingUnreachable)
            wakeHint = true
            wakeHintText = t.hint
            debugLog("[扫描] \(t.tip)")
        }
        if ready.count == 1 && !force {
            select(ready[0])
            scanPhase = "已连上 \(displayAddr(ready[0].addr))"
            applyAndFinish()
            return
        }
        // 台数按身份（SN）去重：同一台手机的 USB 与 WiFi 两条记录只算一台
        let distinct = scanResultCount()
        if distinct > 1 {
            userSelectedSerial = ""
            targetSerial = ""
            pendingHint = "\(distinct) 台在线，请点击「选用」"
        }
        applyAndFinish()
    }

    // MARK: 已知设备缓存

    private func rememberMeta(_ meta: (brand: String, model: String, android: String,
                                       sn: String, market: String, isTV: Bool),
                              serial: String, ip: String) {
        let key = meta.sn.isEmpty ? serial : meta.sn
        guard !key.isEmpty else { return }
        // 读不到任何有效信息（adb 报错时就是这样）就别写缓存，
        // 否则会留下一堆空字段的脏记录，界面显示成 SN 或 error 字样
        if meta.brand.isEmpty && meta.model.isEmpty && meta.market.isEmpty {
            return
        }
        let kd = KnownDevice(serial: key, brand: meta.brand, model: meta.model,
                             market: meta.market.isEmpty ? nil : meta.market,
                             android: meta.android, lastIP: ip, lastSeen: Self.stamp(),
                             isTV: meta.isTV)
        // 识别到的参数直接进总参数，一个都不丢。
        // 只用 SN 作为 key（设备身份一律认 SN），不再额外写一份 ip:port key ——
        // 否则同一台设备会有两条记录，界面上重复显示。
        let displayName = composeDisplayName(brand: meta.brand, model: meta.model,
                                             market: meta.market, fallback: "")
        // 固化「地址 → SN」映射：这是唯一允许的"从地址得到 SN"的途径（连接设备读到的）
        if !serial.isEmpty, !meta.sn.isEmpty {
            serialAlias[serial] = meta.sn
        }
        // ⚠️ 2026-12-14 修：**按 IP 也要固化一次**。
        //    很多调用点传进来的 serial 已经是 SN 了（identifyOnline），
        //    只写 serialAlias[serial] 等于「SN 映射自己」，无线地址永远查不到 SN ——
        //    同一台设备就会裂成两条记录（序列号那条离线、地址那条是空记录），
        //    界面上名字退化成型号代号（ABR-AL00）。
        if !ip.isEmpty, !meta.sn.isEmpty {
            let addr = "\(ip):\(record?.port ?? 5555)"
            if serialAlias[addr] != meta.sn {
                serialAlias[addr] = meta.sn
                debugLog("[身份] 固化地址→SN：\(addr) → \(meta.sn)")
            }
        }
        var st = presence[key] ?? DevicePresence()
        let hadInfo = !(st.brand.isEmpty && st.model.isEmpty && st.market.isEmpty)
        st.apply(kd, displayName: displayName)
        st.isOnline = true
        // 后续轮次补到品牌/型号 → 即刻上屏并锁定该设备现有链路状态（2026-12-21 用户定）
        if !hadInfo && (!meta.brand.isEmpty || !meta.model.isEmpty || !meta.market.isEmpty) {
            if st.hasUSB { st.usbFresh = true }
            if st.hasWifi { st.wifiFresh = true }
        }
        presence[key] = st
        debugLog("[rememberMeta] key=\(key) displayName=\(displayName)")
    }

    /// 查总参数里的机型信息（按 serial / SN / IP 三种方式匹配）
    /// 界面用：直接给一行副标题（型号 · SN · Android），查不到就返回空串
    func subtitle(for dev: Device) -> String {
        guard let k = knownInfo(for: dev.serial) else { return "" }
        var parts: [String] = []
        if !k.model.isEmpty { parts.append(k.model) }
        if !k.serial.isEmpty { parts.append("SN \(k.serial)") }
        if !k.android.isEmpty { parts.append("Android \(k.android)") }
        return parts.joined(separator: " · ")
    }

    func knownInfo(for serial: String) -> KnownDevice? {
        let d = Device(serial: serial, state: "device", model: "", isUSB: !serial.contains(":"))
        let key = deviceKey(d)
        guard let st = presence[key]
                ?? presence[serial]
                ?? presence.values.first(where: { !$0.serial.isEmpty && $0.serial == key })
        else {
            debugLog("[knownInfo] 查不到 serial=\(serial) key=\(key) presence keys=\(presence.keys.sorted().joined(separator: ","))")
            return nil
        }
        guard !st.serial.isEmpty || !st.model.isEmpty || !st.market.isEmpty else { return nil }
        // serial 可能为空（presence 的 key 是 ip:port 时）→ 用 key 或传入的 serial 兜底，
        // 否则界面那条"型号 · SN · Android"会因为 !serial.isEmpty 不成立而整行消失
        let serialOut = !st.serial.isEmpty ? st.serial : (!key.isEmpty ? key : serial)
        return KnownDevice(serial: serialOut, brand: st.brand, model: st.model,
                           market: st.market.isEmpty ? nil : st.market,
                           android: st.android, lastIP: st.lastIP,
                           lastSeen: "", isTV: st.isTV)
    }

    /// 设备行的显示名：优先用缓存里的「品牌 + 型号」（adb 的 model 字段只有型号）
    /// 按 SN 取显示名（提示用）：优先用 known 里最新的 market/brand+model，
    /// 都取不到才退回缓存里的旧名字。避免"识别 market 之前就固化成 ABR-AL00"。
    private func nameFor(serial: String, fallback: String) -> String {
        if let st = presence[serial] ?? presence.values.first(where: { $0.serial == serial }) {
            let n = composeDisplayName(brand: st.brand, model: st.model, market: st.market, fallback: "")
            if !n.isEmpty { return n }
        }
        return fallback.isEmpty ? "有一台设备" : fallback
    }

    func displayName(for dev: Device) -> String {
        // 总参数 presence 里已经有的名字最权威（扫描阶段拿到的 market 就在这儿）
        if let st = presence[deviceKey(dev)], !st.name.isEmpty {
            return st.name
        }
        // 名字一律按**身份**从总参数里取（key = deviceKey），
        // ⛔ 不拿 IP 去比对 lastIP —— 那是"用地址反查身份"，会让设备名退化成型号代号。
        func compose(_ k: KnownDevice) -> String {
            composeDisplayName(brand: k.brand, model: k.model,
                               market: k.market ?? "", fallback: dev.serial)
        }
        // 总参数里查（按 SN 归一的 key）
        let key = deviceKey(dev)
        if let st = presence[key] ?? presence.values.first(where: { !$0.serial.isEmpty && $0.serial == key }),
           !st.serial.isEmpty || !st.model.isEmpty || !st.market.isEmpty {
            let k = KnownDevice(serial: st.serial, brand: st.brand, model: st.model,
                                market: st.market.isEmpty ? nil : st.market,
                                android: st.android, lastIP: st.lastIP, lastSeen: "", isTV: st.isTV)
            return compose(k)
        }
        return dev.model.isEmpty ? dev.serial
                                    : dev.model.replacingOccurrences(of: "_", with: "-")
    }

    /// 用缓存补全没连上的设备的展示信息
    func displayTitle(for dev: DiscoveredDevice) -> String {
        if !dev.title.hasPrefix("未知") && !dev.title.hasPrefix("序列号") { return dev.title }
        func compose(_ k: KnownDevice) -> String {
            composeDisplayName(brand: k.brand, model: k.model, market: k.market ?? "", fallback: "")
        }
        if let st = presence.values.first(where: { !$0.serial.isEmpty && $0.serial == dev.serial }) {
            let k = KnownDevice(serial: st.serial, brand: st.brand, model: st.model,
                                market: st.market.isEmpty ? nil : st.market,
                                android: st.android, lastIP: st.lastIP, lastSeen: "", isTV: st.isTV)
            return compose(k)
        }
        return dev.title
    }

    // MARK: 启动投屏

    func startScrcpy(isRetry: Bool = false) {
        guard !blockedByHealing(), !vpnFrozen else { return }

        if demo { append("🧪 DEMO：投屏不执行（模拟设备）"); return }
        guard ready else { hint = "组件缺失，无法启动"; return }
        guard !running else { return }

        // ⛔ 投屏目标只有一种来源：用户最后选的那台（activeSerial）。
        //    没有就直说「没选定」，绝不临时换一台投。
        guard let t = targetDevice else {
            if userSelectedSerial.isEmpty {
                hint = "还没有选定设备，请先点「选用」"
                append("⚠️ 还没选定设备，请先在设备栏点「选用」")
            } else {
                hint = "选定的设备当前不可用，无法投屏"
                append("⚠️ 选定的设备当前不可用，无法投屏（不会改投其他设备）")
            }
            debugLog("[投屏] 启动被拒：targetDevice 为空（userSelected=\(userSelectedSerial)）")
            return
        }
        if usbOnly, !t.isUSB {
            hint = "仅 USB 模式，请使用数据线连接手机"
            append("⚠️ 当前为仅 USB 模式，不能使用无线投屏")
            return
        }

        var args: [String] = []
        args += ["-s", t.serial]

        // —— 本轮编码档怎么定（2026-12-16 用户定）——
        // ① 该设备落盘过「仅支持 VP8」→ 直接 VP8，不再白等一次失败；
        // ② 兜底链给过一次性覆盖 → 用它；
        // ③ 否则按用户偏好（界面只有 H.264 / H.265 两档）。
        let sn = deviceKey(t)
        runSN = sn
        if !isRetry {
            // 新的投屏链：失败记录与覆盖全部归零
            failedCodecs.removeAll()
            codecOverride = nil
        }
        listedCodecs.removeAll()
        lastErrorWasCodec = false
        runFromRecord = false
        runToken += 1
        runStartedAt = Date()
        var codec = prefs.codec
        if let pinned = codecPins[sn], !sn.isEmpty {
            codec = pinned
            runFromRecord = true
            append("该设备仅支持\(Self.codecLabel(pinned))编码，已自动切换，可能造成CPU占用较高")
        } else if let ov = codecOverride {
            codec = ov
        }
        runCodec = codec

        // 窗口标题用设备市场名（HUAWEI P50），scrcpy 默认给的是型号代号（ABR-AL00）
        let title = nameFor(serial: deviceKey(t), fallback: displayName(for: t))
        if !title.isEmpty { args += ["--window-title", title] }

        if prefs.maxSize != "0" { args += ["-m", prefs.maxSize] }
        args += ["-b", prefs.bitrate]
        if prefs.fps != "0" { args += ["--max-fps", prefs.fps] }
        if runCodec != "h264" { args += ["--video-codec", runCodec] }
        // 编码降级重试时附带（scrcpy v4.1 新增）：忽略设备上报的编码器约束。
        // 有些设备上报的约束不准，会让投屏「首次就失败」—— 降级重试时多这一层兜底。
        // ⛔ 只在降级重试时加，不影响正常投屏路径。
        if !failedCodecs.isEmpty { args += ["--ignore-video-encoder-constraints"] }
        if prefs.noAudio { args += ["--no-audio"] }
        if prefs.fullscreen { args += ["-f"] }
        // 2026-12-16 用户定：后台参数从 `--stay-awake` 换成 `--keep-active`（scrcpy v4.0 新增），
        // **UI 选项名「保持唤醒」不变**，只换传给 scrcpy 的参数。
        // 区别：--stay-awake 改设备全局设置、且只在插线时有效；
        //      --keep-active 定期发用户活动信号，**不改任何设置、插不插线都有效** —— 更干净、0 损失。
        if prefs.stayAwake { args += ["--keep-active"] }
        if prefs.turnScreenOff { args += ["-S"] }

        stopRequested = false
        mirroringOverUSB = targetDevice?.isUSB ?? false
        lastRunSerial = targetDevice?.serial ?? ""
        // 只记录"用户关心"的参数，不打印原始命令行
        var paramParts: [String] = []
        if prefs.maxSize == "0" { paramParts.append("📐 原生分辨率") }
        else { paramParts.append("📐 \(prefs.maxSize)") }
        paramParts.append("📊 \(prefs.bitrate)")
        paramParts.append("🎞 " + Self.codecLabel(runCodec))
        paramParts.append(prefs.fps == "0" ? "⚡ 不限帧率" : "⚡ \(prefs.fps)FPS")
        if prefs.noAudio { paramParts.append("🔇 静音") }
        if prefs.fullscreen { paramParts.append("🖥 全屏") }
        if prefs.stayAwake { paramParts.append("☕ 保持唤醒") }
        if prefs.turnScreenOff { paramParts.append("🌙 启动即熄屏") }
        let via = mirroringOverUSB ? "USB" : "无线"
        debugLog("[操作] 点「启动投屏」")
        append("🚀 开始投屏（\(via) \(displayAddr(targetDevice?.serial ?? ""))）")
        append("   " + paramParts.joined(separator: " · "))
        let proc = StreamingProcess()
        proc.onLine = { [weak self] line in
            guard let self else { return }
            let target = self.targetDevice
            // ⚠️ presence 的 key 是 SN，无线目标的 serial 是 ip:port —— 必须走 deviceKey（内部查 serialAlias）
            //    否则无线投屏查不到名字，会退化成 scrcpy 原文「[HUAWEI] HUAWEI ABR-AL00」（2026-12-16 修）
            let knownSt = target.flatMap { m in self.presence[self.deviceKey(m)] ?? self.presence.values.first(where: { $0.serial == m.serial }) }
            let pn: String = {
                guard let st = knownSt else { return "" }
                return composeDisplayName(brand: st.brand, model: st.model,
                                          market: st.market, fallback: "")
            }()
            // 先记下"这条错误是不是编码器问题"，收尾时用它区分「不支持编码」和「真掉线」
            if Self.isCodecFailure(line) {
                DispatchQueue.main.async { self.lastErrorWasCodec = true }
            }
            // scrcpy 失败时会打「List of video encoders」，逐行形如：
            //     --video-codec=h264 --video-encoder=OMX.hisi.video.encoder.avc
            // 解析出设备**自报**支持哪些编码，换档时直接照着挑，不用瞎试。
            // ⚠️ 实测这批行和错误行同一秒就到（实时），不是退出时才 flush。
            if let r = line.range(of: "--video-codec=") {
                let name = String(line[r.upperBound...].prefix(while: { !$0.isWhitespace }))
                if !name.isEmpty {
                    DispatchQueue.main.async { self.listedCodecs.insert(name) }
                }
            }
            // scrcpy 原文一律只进技术日志，绝不上界面（2026-12-14 用户定）
            self.debugLog("[scrcpy] \(line)")
            if let friendly = Self.friendlyScrcpyLine(line, preferredName: pn) {
                if line.range(of: "[server] INFO: Device: ") != nil {
                    // ⏳ 「✅ 投屏已启动」延后 1 秒再打（2026-12-16 用户定）：
                    // 实测编码器错误就在 Device 行后几百毫秒到，立刻打勾会先报「启动成功」
                    // 再报「不支持」，误导用户。真投成功才出这一行，失败则永远不出。
                    let token = self.runToken
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                        guard let self, self.runToken == token, self.running,
                              !self.lastErrorWasCodec else { return }
                        self.append(friendly)
                    }
                } else {
                    DispatchQueue.main.async { self.append(friendly) }
                }
            }
        }
        proc.onExit = { [weak self] code in
            DispatchQueue.main.async { self?.finishRun(code: code) }
        }
        scrcpyProc = proc
        proc.start(Tools.scrcpy, args)
        running = true
        hint = "投屏启动中…"
        // ⚠️ 2026-12-17 分析 + 实测：scrcpy 5.0.1（SDL3）不会在父 app 仍处于 active 时
        //    把自己窗口抢到前台（3.3.3 的 SDL2 会），所以窗口会停在 ScrcpyDesk 后面；
        //    跟日志框 append 无关（纯窗口父进程不更新任何日志也一样挡在后面）。
        //    实测对比两种做法：
        //      A. 外部 NSRunningApplication.activate 强行提窗 → 有“被强制拉前”的体感（不稳妥）；
        //      B. 父 app 主动让出激活（NSApp.deactivate）→ 约 0.13s 后 scrcpy 自己接管前台，
        //         无中间焦点乱跳，也不需要我们碰别的进程。
        //    采用 B：只在发起投屏时让出一次焦点，不持续操作窗口。
        DispatchQueue.main.async { NSApp.deactivate() }
    }

    /// 从 scrcpy 输出里只提取对用户有用的一条信息，其余一律丢弃。
    /// （scrcpy 的日志绝大多数是程序员向的，不该出现在用户界面）
    ///
    /// ⛔ 2026-12-14 用户定：**连带 ERROR 的原文也不许上界面**。
    ///    以前这里有条兜底会把 `"adb push" returned with value 1`、`Server connection failed`
    ///    这类原文加个 ❌ 搬上界面，用户看到的却是天书。
    ///    投屏失败时用户只需要知道「投屏意外中断，请检查设备连接状况」（收尾时统一给），
    ///    具体原因一律进 debug.log。
    static func friendlyScrcpyLine(_ raw: String, preferredName: String = "") -> String? {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.isEmpty { return nil }
        // 投屏服务已起来 → 设备名 + Android 版本（唯一一条会上界面的信息）
        if line.range(of: "[server] INFO: Device: ") != nil {
            // scrcpy 给的是 "[品牌] 品牌 型号 (Android x)"，型号往往是代号（ABR-AL00）。
            // 已知市场名时用市场名，只有兜底情况才保留 scrcpy 原文。
            if !preferredName.isEmpty {
                // 从原文里抠出 Android 版本
                var android = ""
                if let a = line.range(of: "(Android ") {
                    let rest = line[a.upperBound...]
                    if let close = rest.firstIndex(of: ")") {
                        android = String(rest[..<close])
                    }
                }
                return android.isEmpty ? "✅ 投屏已启动：\(preferredName)"
                                       : "✅ 投屏已启动：\(preferredName)（Android \(android)）"
            }
            if let r = line.range(of: "[server] INFO: Device: ") {
                return "✅ 投屏已启动：\(line[r.upperBound...])"
            }
        }
        // 其余一律不显示：
        // - 编码器不支持 → 统一由 retryWithCodec / finishRun 说明
        // - 画面尺寸 / 解码器连带报错 / 任何 ERROR → 对用户没有意义，全部丢弃
        return nil
    }


    /// 退出 app 前的彻底清理：停投屏 → 关 adb server（释放所有设备连接，不留后台进程）。
    /// 即使正在投屏也照样停掉——反正 app 要关了。
    ///
    /// 与 `resetServerAtStartup` 的区别只在最后一步：**退出只关不起**（退出就是要让它消失）。
    func shutdownAndKillServer() {
        stopScrcpy()
        // 给 scrcpy 一点时间退出，再关 server
        Thread.sleep(forTimeInterval: 0.3)
        killServerAndResidue(tag: "退出")
    }

    /// **启动初始化专用**：把 adb server 重置成一个干净的新服务。
    ///
    /// 顺序：kill-server → 强杀残留 → 等 5037 释放 → **最后才 start-server**。
    /// 每一步都写 `[清理]` 日志 —— 这条路以前一行日志都没有，出问题只能靠时间反推。
    private func resetServerAtStartup() {
        killServerAndResidue(tag: "清理")
        // ⚠️ 必须以起服务收尾 —— 少了这一步，前面清理得再干净，启动后也没有服务可用。
        let t = Date()
        let r = Shell.run(adbBin, ["start-server"], timeout: Timeout.adbStartup)
        debugLog(String(format: "[清理] start-server 用时 %.2fs（status=%d）",
                       Date().timeIntervalSince(t), r.status))
    }

    /// kill-server + 强杀残留 + 等 5037 释放（**不起服务**）。启动与退出共用。
    ///
    /// ⚠️ 强杀必须用 lsof 查到的进程号直接 SIGKILL，**不能用 `pkill -f "<adb路径>.*server"`** ——
    /// macOS 上那个模式匹配不到 server 进程（2026-12-13 实测：pkill 跑完进程还活着），
    /// 启动路径上这道兜底从来没生效过（退出路径早已改掉，启动路径这次一起改）。
    /// 判定按「进程实际加载的可执行文件」而不是 argv，避免误伤 Android Studio 等其它工具。
    private func killServerAndResidue(tag: String) {
        let t0 = Date()
        let r = Shell.run(adbBin, ["kill-server"], timeout: Timeout.adbStartup)
        debugLog(String(format: "[%@] kill-server 用时 %.2fs（status=%d）",
                       tag, Date().timeIntervalSince(t0), r.status))

        // 兜底：kill-server 偶尔杀不掉僵死的 server（实测会出现 5037 被占、之后所有 connect
        // 报 "No route to host"）。只杀我们自己这个 adb 的 server（路径相同才杀）。
        let t1 = Date()
        if let owner = Self.port5037Owner(), owner.path == adbBin {
            kill(owner.pid, SIGKILL)
            debugLog(String(format: "[%@] 强杀残留 %.2fs → 已 SIGKILL 进程 %d",
                           tag, Date().timeIntervalSince(t1), owner.pid))
        } else {
            debugLog(String(format: "[%@] 查残留 %.2fs → 无残留（或不是我们的进程，不越界）",
                           tag, Date().timeIntervalSince(t1)))
        }

        // 等 5037 释放。⚠️ **总预算看表算，不数次数** ——
        // 数次数的话，单次 lsof 的 2 秒超时叠 10 次就是 20 多秒，远超「等 2 秒」的本意。
        let t2 = Date()
        let deadline = Date().addingTimeInterval(2)
        var released = false
        while Date() < deadline {
            if !Self.port5037Listening() { released = true; break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        if !released && Self.port5037Listening() {
            debugLog(String(format: "[%@] 等 5037 释放 %.2fs → 超时仍在占用（可能不是我们的进程，不越界）",
                           tag, Date().timeIntervalSince(t2)))
        } else {
            debugLog(String(format: "[%@] 等 5037 释放 %.2fs → 已释放",
                           tag, Date().timeIntervalSince(t2)))
        }
    }

    func stopScrcpy() {
        guard !blockedByHealing() else { return }

        debugLog("[操作] 点「停止投屏」")
        // 日志里重复刷「已请求停止投屏」就是因为以前这里不判状态，点几次记几次
        guard running else {
            if scrcpyProc != nil { scrcpyProc = nil }
            return
        }
        guard let proc = scrcpyProc, proc.isRunning else {
            finishRun(code: 0)          // 进程其实已经没了，直接收尾
            return
        }
        stopRequested = true
        proc.stop()
        append("⏳ 正在停止投屏…")

        // 兜底：3 秒还没退出就强杀，保证按钮一定能恢复
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.running, let p = self.scrcpyProc, p.isRunning else { return }
            p.forceKill()
            self.append("⚠️ 投屏进程无响应，已强制结束")
            self.finishRun(code: -1)
        }
    }

    /// 统一的收尾：不管进程是正常退出、被停掉还是被强杀，都走这里
    private func finishRun(code: Int32) {
        scrcpyProc = nil
        guard running else { return }
        running = false
        mirroringOverUSB = false
        busy = false

        // exit 2 = scrcpy 发现设备断开；0 = 正常关闭，130 = Ctrl+C
        let unexpected = !stopRequested && code != 0
        let wasStopped = stopRequested
        stopRequested = false

        let codecFailed = lastErrorWasCodec
        lastErrorWasCodec = false

        // ① 编码器创建失败：不是掉线，换一档重试（2026-12-16 用户定的新逻辑）
        if unexpected, !wasStopped, codecFailed {
            failedCodecs.insert(runCodec)
            // 走了落盘记录的设备只认 VP8，不再往下降（保留记录，等用户重置 App）
            let candidates: [String] = runFromRecord ? [] : Self.appCodecs.filter { c in
                !failedCodecs.contains(c) && (listedCodecs.isEmpty || listedCodecs.contains(c))
            }
            if let next = candidates.first {
                debugLog("[编码] \(Self.codecLabel(runCodec)) 不被支持 → 3 秒后改用 \(Self.codecLabel(next))"
                         + "（已失败=\(failedCodecs.sorted()) 清单=\(listedCodecs.sorted())）")
                retryWithCodec(failed: runCodec, next: next, seconds: 3)
                return
            }
            debugLog("[编码] 已试完 \(failedCodecs.sorted()) 仍失败，清单=\(listedCodecs.sorted()) → 无法投屏")
            append("⚠️ 这台设备不支持本 app 提供的任何编码方式，无法投屏")
            failedCodecs.removeAll()
            codecOverride = nil
            updateHint()
            return
        }

        // ② 真的投成功过（跑满 3 秒且全程无编码器错误）→ 最终落在**兜底编码**才落盘。
        //    ⛔ H.265→H.264 的常态兜底**不记**（几乎所有设备都支持 H.264，记了没意义还污染数据）；
        //    全不支持也不记（记了也没用）。
        if !codecFailed, Date().timeIntervalSince(runStartedAt) >= 3,
           runCodec != "h264", runCodec != "h265",
           !runSN.isEmpty, codecPins[runSN] == nil {
            codecPins[runSN] = runCodec
            saveCodecPins()
            debugLog("[编码] 记住 \(runSN) 只能用 \(Self.codecLabel(runCodec))（下次直接用，不再试错）")
        }
        failedCodecs.removeAll()
        codecOverride = nil

        append(unexpected ? "⚠️ 投屏意外中断，请检查设备连接状况"
                          : "⏹ 投屏已结束")

        if unexpected {
            adbQueue.async { [weak self] in
                Thread.sleep(forTimeInterval: 1.0)
                // ⚠️ 自愈期间全员让路（2026-12-14 用户定的 A 方案）：确诊僵死后只做自愈。
                guard let self, !self.healing else { return }
                self.recoverIfUSBPresentButADBLost()
            }
        }
        if unexpected, lastRunSerial.contains(":") {
            hint = "投屏中断，请重新点「启动投屏」"
        } else {
            updateHint()
        }
    }



    // MARK: 日志

    /// 隐式调试日志：只写文件（~/Library/Logs/ScrcpyDesk/debug.log），**绝不进界面**。
    /// 开发排查用，平时可少写；界面日志请用 append()。
    func debugLog(_ line: String) {
        // 2026-12-19：时间戳精确到毫秒（排查参数确认/扫描各步耗时用）
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        let ts = f.string(from: Date())
        let text = "[\(ts)] \(line)\n"
        guard let data = text.data(using: .utf8) else { return }
        let url = Paths.debugLog
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(data)
            try? h.close()
        } else {
            try? data.write(to: url)
        }
    }

    func append(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // 自愈静默期：常规日志一律不写界面（仍进 debug.log，排查不受影响）
        if let until = logMuteUntil {
            if Date() < until {
                debugLog("[静默] " + trimmed)
                return
            }
            logMuteUntil = nil
        }
        if Thread.isMainThread { appendNow(trimmed) } else { DispatchQueue.main.async { self.appendNow(trimmed) } }
    }

    /// 不受静默影响的日志 —— 只给自愈自己的两句话、以及「点击被拦截」的回应用。
    func appendForce(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if Thread.isMainThread { appendNow(trimmed) } else { DispatchQueue.main.async { self.appendNow(trimmed) } }
    }

    private func appendNow(_ trimmed: String) {
        log.append(trimmed)
        if log.count > 400 { log.removeFirst(log.count - 400) }
        persist(line: trimmed)
    }

    private var logURL: URL { Paths.support.appendingPathComponent(demo ? "demo.log" : "last.log") }

    /// 日志超过 512KB 就只保留末尾 128KB，避免长期使用后无限膨胀（又不丢最近的现场）
    private func trimLogIfNeeded() {
        let url = logURL
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int, size > 512 * 1024,
              let data = try? Data(contentsOf: url) else { return }
        let tail = data.suffix(128 * 1024)
        // 从第一个换行处开始，避免把一行切两半
        if let nl = tail.firstIndex(of: 0x0A) {
            let start = tail.index(after: nl)
            try? Data(tail[start...]).write(to: url)
        } else {
            try? Data(tail).write(to: url)
        }
    }

    private func persist(line: String) {
        let url = logURL
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        guard let data = "[\(f.string(from: Date()))] \(line)\n".data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            h.seekToEndOfFile()
            h.write(data)
        } else {
            try? data.write(to: url)
        }
    }

    // MARK: 持久化

    private static func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: Date())
    }

    // 设备信息一律不落盘（见 UI_FLOW.md「不落盘任何设备信息」）。
    // record 只作为内存里的临时状态存在，重启后从零开始。
    private func loadRecord() { /* 不读磁盘 */ }

    /// 加载「只能用兜底编码的设备」清单（文件不存在就空）
    private func loadCodecPins() {
        guard let data = try? Data(contentsOf: Paths.codecPinFile),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return }
        codecPins = dict
        debugLog("[编码兜底] 已加载 \(dict.count) 台只能用兜底编码的设备")
    }

    private func saveCodecPins() {
        guard !demo else { return }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(codecPins) {
            try? data.write(to: Paths.codecPinFile)
        }
        debugLog("[编码兜底] 已保存 \(codecPins.count) 台："
                 + codecPins.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ","))
    }

    private func saveRecord(_ rec: DeviceRecord) { /* 不写磁盘 */ }

    /// 界面上可选的码率；旧版本存过 100M 之类的值要收敛回来，否则分段控件对不上
    static let bitrateOptions = ["20M", "16M", "12M", "8M", "4M"]

    private func loadPrefs() {
        guard let data = try? Data(contentsOf: Paths.settingsFile),
              var p = try? JSONDecoder().decode(Prefs.self, from: data) else { return }
        if !Self.bitrateOptions.contains(p.bitrate) { p.bitrate = "20M" }
        // 界面只给 H.264 / H.265 两档（2026-12-16 用户定）。旧版本存过 vp8 / vp9 的要收敛回来，
        // 否则分段控件选不中任何一档。VP8 只做后台兜底，不进偏好。
        if p.codec != "h264" && p.codec != "h265" { p.codec = "h264" }
        prefs = p
    }

    private func savePrefs() {
        guard !demo else { return }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(prefs) { try? data.write(to: Paths.settingsFile) }
    }
}
