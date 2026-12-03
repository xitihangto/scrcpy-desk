import SwiftUI

// MARK: - 通用小组件（webUI 风格）

enum Theme {
    static let accent = Color(red: 0.32, green: 0.40, blue: 0.96)
    static let ok = Color(red: 0.16, green: 0.72, blue: 0.42)
    static let warn = Color(red: 0.95, green: 0.62, blue: 0.15)
    static let bad = Color(red: 0.90, green: 0.29, blue: 0.31)
    static let cardBG = Color(nsColor: .controlBackgroundColor)
    static let stroke = Color.primary.opacity(0.09)
}

struct Card<Content: View>: View {
    let title: String
    var trailing: AnyView? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Spacer()
                if let trailing { trailing }
            }
            content
        }
        .padding(14)
        .background(Theme.cardBG)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        )
    }
}

struct Chip: View {
    let text: String
    var tint: Color = .secondary

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14))
            .foregroundStyle(tint)
            .clipShape(Capsule())
    }
}

struct StatusDot: View {
    let color: Color
    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .overlay(Circle().strokeBorder(color.opacity(0.3), lineWidth: 3))
    }
}

struct PillButtonStyle: ButtonStyle {
    enum Kind { case primary, normal, danger }
    var kind: Kind = .normal

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(background(pressed: configuration.isPressed))
            .foregroundStyle(foreground)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(border, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.82 : 1)
    }

    private func background(pressed: Bool) -> Color {
        switch kind {
        case .primary: return Theme.accent.opacity(pressed ? 0.75 : 0.95)
        case .normal:  return Color.primary.opacity(pressed ? 0.10 : 0.05)
        case .danger:  return Theme.bad.opacity(pressed ? 0.16 : 0.10)
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary: return .white
        case .normal:  return .primary
        case .danger:  return Theme.bad
        }
    }

    private var border: Color {
        switch kind {
        case .primary: return .clear
        case .normal:  return Theme.stroke
        case .danger:  return Theme.bad.opacity(0.25)
        }
    }
}

struct BigLaunchButtonStyle: ButtonStyle {
    var enabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .bold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                LinearGradient(colors: [Theme.accent, Theme.accent.opacity(0.82)],
                               startPoint: .top, endPoint: .bottom)
            )
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .shadow(color: Theme.accent.opacity(enabled ? 0.28 : 0), radius: 10, y: 3)
            .opacity(configuration.isPressed ? 0.85 : (enabled ? 1 : 0.45))
    }
}

// MARK: - 主界面

struct ContentView: View {
    @ObservedObject var model: AppModel

    private let sizes = ["原生", "1920", "1600", "1280", "1024"]
    private let sizeValues = ["0", "1920", "1600", "1280", "1024"]
    private let rates = ["100M", "16M", "12M", "8M", "4M"]
    private let fpss = ["不限", "60", "30"]
    private let fpsValues = ["0", "60", "30"]

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(spacing: 12) {
                    deviceCard
                    wirelessCard
                    optionsCard
                    launchButton
                    logCard
                }
                .padding(14)
            }
            hintBar
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: 顶栏

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Theme.accent.opacity(0.15))
                    .frame(width: 30, height: 30)
                Image(systemName: "rectangle.on.rectangle.angled")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Scrcpy Desk")
                    .font(.system(size: 14, weight: .bold))
                Text("手机无线投屏控制台")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Chip(text: "scrcpy \(model.version)", tint: Theme.accent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .overlay(Rectangle().fill(Theme.stroke).frame(height: 1), alignment: .bottom)
    }

    private func addr(_ rec: DeviceRecord) -> String { "\(rec.ip):\(rec.port)" }

    // MARK: 设备

    private var deviceCard: some View {
        Card(title: "设备") {
            HStack(spacing: 8) {
                StatusDot(color: model.devices.isEmpty ? Theme.bad : Theme.ok)
                Text(model.devices.isEmpty ? "未检测到设备" : "已连接")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    model.refresh()
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(PillButtonStyle())
                .disabled(model.busy)
            }

            if model.devices.isEmpty {
                Text("把手机用数据线连到 Mac，并在手机上点「允许 USB 调试」。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.devices) { d in
                    HStack(spacing: 6) {
                        Text(d.label)
                            .font(.system(size: 12, weight: .medium))
                        Text(d.serial)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Spacer()
                        if d.isUSB { Chip(text: "USB", tint: Theme.warn) }
                        Chip(text: d.online ? "在线" : d.state, tint: d.online ? Theme.ok : Theme.bad)
                    }
                }
            }
        }
    }

    // MARK: 无线

    private var wirelessCard: some View {
        Card(title: "无线连接") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let rec = model.record {
                    Text(verbatim: addr(rec))
                        .font(.system(size: 17, weight: .bold, design: .monospaced))
                        .textSelection(.enabled)
                    Chip(text: rec.source == "usb" ? "USB 探测" : "已记录", tint: Theme.accent)
                } else {
                    Text("尚未记录 IP")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if model.wirelessDevice != nil {
                    Chip(text: "在线", tint: Theme.ok)
                }
            }

            if let rec = model.record {
                Text("更新于 \(rec.updated)" + (rec.model.isEmpty ? "" : " · \(rec.model)"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Button {
                    model.detectAndRecordIP()
                } label: {
                    Label("探测 IP 并切无线", systemImage: "antenna.radiowaves.left.and.right")
                }
                .buttonStyle(PillButtonStyle(kind: .primary))
                .disabled(model.busy)

                Button {
                    model.connectWireless()
                } label: {
                    Label("连接无线", systemImage: "wifi")
                }
                .buttonStyle(PillButtonStyle())
                .disabled(model.busy || model.record == nil)

                Spacer()

                Button {
                    model.disconnectWireless()
                } label: {
                    Text("断开")
                }
                .buttonStyle(PillButtonStyle())
                .disabled(model.record == nil)

                Button {
                    model.forgetRecord()
                } label: {
                    Text("清除")
                }
                .buttonStyle(PillButtonStyle(kind: .danger))
                .disabled(model.record == nil)
            }
        }
    }

    // MARK: 参数

    private var optionsCard: some View {
        Card(title: "画质与参数") {
            row("分辨率") {
                Picker("", selection: $model.prefs.maxSize) {
                    ForEach(Array(zip(sizeValues, sizes)), id: \.0) { value, label in
                        Text(label).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            row("码率上限") {
                Picker("", selection: $model.prefs.bitrate) {
                    ForEach(rates, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            row("编码") {
                Picker("", selection: $model.prefs.codec) {
                    Text("H.264").tag("h264")
                    Text("H.265").tag("h265")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 150)
                Picker("", selection: $model.prefs.fps) {
                    ForEach(Array(zip(fpsValues, fpss)), id: \.0) { value, label in
                        Text(label).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)
            }
            HStack(spacing: 14) {
                Toggle("静音", isOn: $model.prefs.noAudio)
                Toggle("全屏", isOn: $model.prefs.fullscreen)
            }
            .toggleStyle(.checkbox)
            .font(.system(size: 12))

            HStack(spacing: 14) {
                Toggle("保持唤醒", isOn: $model.prefs.stayAwake)
                Toggle("启动即熄屏", isOn: $model.prefs.turnScreenOff)
            }
            .toggleStyle(.checkbox)
            .font(.system(size: 12))
        }
    }

    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .leading)
            content()
        }
    }

    // MARK: 启动按钮

    private var launchButton: some View {
        VStack(spacing: 6) {
            Button {
                if model.running { model.stopScrcpy() } else { model.startScrcpy() }
            } label: {
                Label(model.running ? "停止投屏" : "启动投屏",
                      systemImage: model.running ? "stop.fill" : "play.fill")
            }
            .buttonStyle(BigLaunchButtonStyle(enabled: !model.devices.isEmpty || model.running))
            .disabled(model.devices.isEmpty && !model.running)

            Text(launchSubtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
    }

    private var launchSubtitle: String {
        if model.running { return "投屏窗口独立显示，关闭它即结束" }
        if let w = model.wirelessDevice { return "将通过无线 \(w.serial) 投屏" }
        if let u = model.usbDevice { return "将通过 USB \(u.serial) 投屏" }
        return "需要先连接设备"
    }

    // MARK: 日志

    private var logCard: some View {
        Card(title: "运行日志") {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(model.log.enumerated()), id: \.offset) { idx, line in
                            Text(line)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(idx)
                        }
                    }
                    .padding(6)
                }
                .frame(height: 110)
                .background(Color.primary.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .onChange(of: model.log.count) { count in
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(max(0, count - 1), anchor: .bottom)
                    }
                }
            }
        }
    }

    // MARK: 底部提示

    private var hintBar: some View {
        HStack(spacing: 7) {
            Image(systemName: hintIcon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hintColor)
            Text(model.hint)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer()
            if model.busy {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial)
        .overlay(Rectangle().fill(Theme.stroke).frame(height: 1), alignment: .top)
    }

    private var hintIcon: String {
        if model.busy { return "hourglass" }
        if model.wirelessDevice != nil { return "wifi" }
        if model.usbDevice != nil { return "cable.connector" }
        return "info.circle"
    }

    private var hintColor: Color {
        if model.running { return Theme.accent }
        if model.wirelessDevice != nil { return Theme.ok }
        if model.usbDevice != nil { return Theme.warn }
        return .secondary
    }
}
