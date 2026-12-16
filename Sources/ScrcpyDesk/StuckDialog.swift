import SwiftUI

/// 别人的 adb server 僵死 · 修复弹窗（2026-12-16 用户定，设计稿 v0.10）。
///
/// ⛔ 三条红线（任何实现都不许突破）：
///   1. 绝不无感自发执行 —— 弹窗本身就是「征求授权」，不是「通知结果」。
///   2. 授权只对本次生效 —— 勾选框是这里的 `@State`，不落盘、不记忆、不提供「以后都自动」。
///   3. 先摆事实，再让用户勾 —— 进程名 + 进程号 + 完整路径 + 即将执行的完整命令都在勾选框上方。
///
/// 版式：占满窗口但四周留白（32 / 34pt），留白处是模糊掉的父窗口 —— 表明这是 app 内部弹窗。
/// 层级：画在自愈遮罩**之上**（`.overlay` 顺序在它后面），所以自愈期间也能点到这里。
struct StuckOverlay: View {
    @ObservedObject var model: AppModel
    /// 勾选框：只存在于弹窗生命周期内，关掉即失效
    @State private var agreed = false
    /// 「复制命令」点完：图标换成绿色勾，2 秒后恢复（2026-12-16 用户定，取代冒泡）
    @State private var copied = false
    /// 连续点击时用来作废上一次定时器的令牌
    @State private var copyToken = 0
    /// 占用者路径 hover 提示：200ms 后弹出完整路径（2026-12-16 用户定）
    @State private var showPathTip = false
    @State private var pathTipWork: DispatchWorkItem?

    private var recovered: Bool { model.stuckPhase == .recovered }
    private var cleaning: Bool { model.stuckPhase == .cleaning }
    private var failed: Bool { model.stuckPhase == .failed }
    /// 僵死中 / 失败后，①② 还能点；③ 执行中、已恢复 → 全禁用
    private var actionsDisabled: Bool { recovered || cleaning }

    var body: some View {
        ZStack {
            // 模糊层：盖满整个父窗口，四周一圈留白里看到的就是它
            Rectangle()
                .fill(Color(red: 0.886, green: 0.898, blue: 0.941).opacity(0.22))
                .background(.ultraThinMaterial)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 12) {
                header
                factBar
                subLine
                columns
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                // 2026-12-16 用户定：面板底色改成**完全不透明**。
                // ⚠️ 原来 0.94 透明度 —— 面板自己的投影（y 向下偏移）是画在面板**底下**的，
                //    6% 的透明会把那圈暗影透进面板内部，而内部的白胶囊 / 小胶囊 / 按钮是纯白，
                //    一对比就变成「浅色元素下面压着一圈黑晕」，越靠下越黑（投影是向下偏的）。
                //    改成不透明后，投影只留在面板外圈，内部不再有暗底。
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(red: 0.984, green: 0.984, blue: 0.996))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.14), lineWidth: 0.5)
            )
            // 2026-12-16 用户定：投影晕染太重、晕得太远 → 半径与偏移都收短。
            // （原来 radius 24 / y 18 / 28% —— 整张弹窗外圈一大圈灰晕，胶囊和卡片的边缘都被糊住。）
            // 21:48 再收一档：向下偏移 6 → 3px（用户要「距离 3px」），半径 10 → 8，浓度 20% → 16%。
            .shadow(color: Color.black.opacity(0.16), radius: 8, x: 0, y: 3)
            .padding(.horizontal, 34)     // 四周留白：父窗口模糊可见
            .padding(.vertical, 32)
        }
        .onAppear { agreed = false }       // 每次**新弹窗**都要重新勾（点完不清）
    }

    // MARK: 头部

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(recovered ? Theme.ok : Theme.bad)
                .frame(width: 8, height: 8)      // v0.11：圆点跟着标题一起变小
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 3) {
                // 标题用**通用**说法（2026-12-16 用户定）：初始化阶段根本没有连设备，
                // 写「设备连不上」不成立 —— 两端统一用这一句。
                // v0.11：字号减 3 号（17 → 14）；v0.11 失败时换成失败标题。
                Text(titleText)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ink)
            }
            Spacer(minLength: 12)
            // 2026-12-16 用户定：关闭按钮上方的时间文案（检测于 / 已恢复于）全部去掉，位置让给按钮。
            Button("关闭") { model.closeStuckDialog() }
                .buttonStyle(StuckGhostButton())
        }
    }

    /// 标题文案（v0.11 / v0.12）。
    private var titleText: String {
        if recovered { return "adb 服务已恢复，本窗口将在 \(model.stuckCountdown) 秒后自动关闭" }
        if failed { return "清理失败，请尝试重启电脑以恢复正常" }
        return "检测到adb服务端口无响应，程序无法正常运行"
    }

    // 2026-12-16 用户定：原来的 timeLabel（「检测于 HH:mm」/「已恢复于 HH:mm」）整条去掉 ——
    // 关闭按钮上方不留任何文案，位置让给按钮。stuckDetectedAt / stuckRecoveredAt 仍留着，
    // 只进 debug.log，不进界面。

    // MARK: 副标题（2026-12-16 用户定：与「占用者胶囊」**上下换位** —— 胶囊在上、这行在下；
    //        整行加粗；第一个句号之前改成「共3种方法，任选其中1种。」）

    private var subLine: some View {
        Text(recovered
             ? "设备会自动连回来，不用重开本 app。"
             : "共3种方法，任选其中1种。从左到右，本 app 介入得越来越深 —— 最右边是唯一会替你动手的一档。")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(ink2)
    }

    // MARK: 事实条（横跨三列）

    private var factBar: some View {
        HStack(spacing: 10) {
            Text("占用者")
                .font(.system(size: 11.5))
                .foregroundStyle(ink3)
            Text(model.stuckPath.isEmpty ? "未知程序（拿不到路径）" : model.stuckPath)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(ink)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                // hover 停 200ms 弹出**完整路径**（2026-12-16 用户定）：
                // 事实条宽度固定，路径再长就会被中间截断，hover 补全。
                // ⚠️ 用 popover 而不是 overlay：overlay 会被后面的兄弟视图盖住（冒泡那次踩过）。
                .onHover { inside in
                    pathTipWork?.cancel()
                    if inside {
                        let work = DispatchWorkItem { showPathTip = true }
                        pathTipWork = work
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
                    } else {
                        showPathTip = false
                    }
                }
                .popover(isPresented: $showPathTip, arrowEdge: .top) {
                    Text(model.stuckPath.isEmpty ? "未知程序（拿不到路径）" : model.stuckPath)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 560, alignment: .leading)
                        .padding(10)
                }
            Text(model.stuckPID.map { "进程号 \($0)" } ?? "无进程号")
                .font(.system(size: 11, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color(red: 0.953, green: 0.957, blue: 0.973)))
                .foregroundStyle(ink2)
            // v0.12：恢复后**不隐藏**，换成绿色胶囊「已恢复端口响应」
            // （颜色与 ① 的「你执行 · app 不碰进程」标签一致：底 = ok 12%、字 = #1d8a57）。
            // 僵死态文案改了一个字：「不回应」→「不响应」。
            Text(recovered ? "已恢复端口响应" : "不响应任何请求")
                .font(.system(size: 11))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill((recovered ? Theme.ok : Theme.bad).opacity(0.12)))
                .foregroundStyle(recovered
                                 ? Color(red: 0x1d / 255.0, green: 0x8a / 255.0, blue: 0x57 / 255.0)
                                 : Color(red: 0.725, green: 0.231, blue: 0.251))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(line, lineWidth: 0.5))
        )
    }

    // MARK: 三列

    private var columns: some View {
        HStack(alignment: .top, spacing: 12) {
            selfCleanCard
            restartCard
            healCard
        }
        .frame(maxHeight: .infinity)
    }

    // ① 自己清理
    private var selfCleanCard: some View {
        cardShell(badge: "1", badgeColor: Theme.ok, title: "自己清理",
                  sub: "你动手，app 不碰任何进程",
                  tag: ("你执行 · app 不碰进程", Theme.ok)) {
            VStack(alignment: .leading, spacing: 8) {
                Text("在终端里执行这一行")
                    .font(.system(size: 11.5))
                    .foregroundStyle(ink3)

                // 终端示意框（不带提示符前缀 —— 用户可能自己选中复制）
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 5) {
                        Circle().fill(Color(red: 0.827, green: 0.839, blue: 0.871)).frame(width: 8, height: 8)
                        Circle().fill(Color(red: 0.827, green: 0.839, blue: 0.871)).frame(width: 8, height: 8)
                        Circle().fill(Color(red: 0.827, green: 0.839, blue: 0.871)).frame(width: 8, height: 8)
                        Text("终端")
                            .font(.system(size: 11))
                            .foregroundStyle(ink3)
                            .padding(.leading, 4)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(red: 0.961, green: 0.965, blue: 0.976))

                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.stuckCommand)
                            .font(.system(size: 15, design: .monospaced))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Text("回车后没有任何输出 = 已经结束掉了")
                            .font(.system(size: 11.5))
                            .foregroundStyle(ink3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                }
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(red: 0.973, green: 0.976, blue: 0.984))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(line, lineWidth: 0.5))
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    step("①", "点下方「复制命令」")
                    step("②", "点「打开终端」")
                    step("③", "粘贴（⌘V）后按回车")
                }

                Spacer(minLength: 0)

                costBlock("只影响占用 5037 的", "这一个进程", "，别的什么都不动。", good: true)

                HStack(spacing: 8) {
                    Button {
                        model.copyStuckCommand()
                        // 图标立刻换成绿色勾，2 秒后恢复成原来的图标（2026-12-16 用户定）
                        copied = true
                        copyToken += 1
                        let token = copyToken
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            // 连点时只有最后一次的定时器生效，别把后一次的勾提前打回
                            if copyToken == token { copied = false }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text("复制命令")
                            // ⚠️ 图标与勾的**占位必须完全一致**（2026-12-16 用户实测）：
                            //    勾比 SF Symbol 窄，切换那一瞬间整行文字会被带着左右抖一下。
                            //    两个都塞进同一个 16×16 的框里，宽度高度都不变，文字纹丝不动。
                            Group {
                                if copied {
                                    // 勾用**文字**（不是 SF Symbol），绿色取 ① 标签那套 Theme.ok
                                    Text("✓")
                                        .foregroundStyle(Theme.ok)
                                } else {
                                    Image(systemName: "doc.on.doc")
                                }
                            }
                            .frame(width: 16, height: 16)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StuckButton())
                    .disabled(actionsDisabled)

                    Button { model.openTerminalApp() } label: {
                        HStack(spacing: 6) {
                            Text("打开终端")
                            Image(systemName: "terminal")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StuckButton())
                    .disabled(actionsDisabled)
                }
                cardNote("app 只是帮你把命令摆好、把终端打开 —— 按不按回车由你决定。")
            }
        }
    }

    // ② 重启电脑
    private var restartCard: some View {
        cardShell(badge: "2", badgeColor: Theme.warn, title: "重启电脑",
                  sub: "不用学命令，但会关掉所有程序",
                  tag: ("先存盘，再重启", Theme.warn)) {
            VStack(alignment: .leading, spacing: 8) {
                Text("⚠️ 先把所有没保存的工作存好")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ink)

                VStack(alignment: .leading, spacing: 3) {
                    bullet("重启会关掉所有程序，没保存的内容会丢")
                    bullet("重启后重新打开本 app，设备会自动连回来")
                }

                Text("怎么重启")
                    .font(.system(size: 11.5))
                    .foregroundStyle(ink3)
                Text("左上角  → 「重启…」")
                    .font(.system(size: 11.5))
                    .foregroundStyle(ink2)

                Spacer(minLength: 0)

                costBlock("本 app ", "不会", "替你重启，也不会倒计时自动重启 —— 这一下只能你自己按。", good: false)

                // 不提供重启按钮：同高虚线占位，把「app 绝不代按」摆在明面上
                Text("本 app 不提供重启按钮")
                    .font(.system(size: 12))
                    .foregroundStyle(ink3)
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(ink3.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    )
                // 2026-12-16 用户定：换成用户视角的两行文案（原来那句是开发者视角 + 口语化），
                // 长度自然折成两行 —— 与 ③ 的说明行等高，三张卡底部的圆角矩形底边才能对齐。
                cardNote("重启会关闭所有正在运行的程序，未保存的文档、表格和编辑中的内容都会丢失，请先保存。")
            }
        }
    }

    // ③ 帮我清理（终极杀招）
    private var healCard: some View {
        let usable = model.canAuthorizedClean
        return cardShell(badge: "3", badgeColor: Theme.bad,
                         title: "帮我清理",
                         titleExtra: usable ? "" : "（暂不可用）",
                         sub: "app 替你动手，只此一次",
                         tag: ("app 替你执行 · 需当场授权", Theme.bad),
                         sensitive: true) {
            VStack(alignment: .leading, spacing: 8) {
                Text("本软件原则上不干预其他进程 —— 这是临时例外。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(ink3)

                Text("将结束这个进程")
                    .font(.system(size: 11.5))
                    .foregroundStyle(ink3)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(model.stuckProcessName)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("·")
                            .foregroundStyle(ink3)
                        Text(model.stuckPID.map { "进程号 \($0)" } ?? "无进程号")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(ink2)
                    }
                    if !model.stuckPath.isEmpty {
                        Text(model.stuckPath)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(ink3)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Divider().overlay(line).padding(.vertical, 6)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("即将执行")
                            .font(.system(size: 11))
                            .foregroundStyle(ink3)
                        Text(usable ? model.stuckCommand : "（没有进程号可结束）")
                            .font(.system(size: 14, design: .monospaced))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(red: 0.969, green: 0.973, blue: 0.984))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(line, lineWidth: 0.5))
                )

                Spacer(minLength: 0)

                costBlock("所有连着的安卓设备都会", "断开", "；别的正在用 adb 的程序（Android Studio 等）也会断线。", good: false)

                if usable {
                    Toggle(isOn: $agreed) {
                        Text("我已了解代价，同意结束上述进程")
                            .font(.system(size: 13))
                            .foregroundStyle(ink)
                    }
                    .toggleStyle(.checkbox)
                    .disabled(actionsDisabled)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.white)
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Theme.bad.opacity(0.28), lineWidth: 0.5))
                    )
                }

                Button {
                    // ⚠️ 点完**不要清勾选**（用户 2026-12-16 定）：保持勾选态，
                    // 只在下次弹窗（.onAppear 重新置 false）/ 下次开 app 时才重置。
                    // 勾选只是「这次授权已给」的可见状态，清掉会让人以为没点过。
                    model.startAuthorizedClean()
                } label: {
                    Text(cleanButtonTitle)
                        .frame(maxWidth: .infinity)
                }
                // v0.11：结果态换专用样式 —— 成功 = 绿底 #4FAB8C，失败 = 红底不变；
                // ⚠️ 结果态禁用但**不变灰**（终态必须一眼看得出绿 / 红）。
                //    执行期间（cleaning）仍走原来的 danger 样式，照常变灰。
                .buttonStyle(StuckCleanButton(mode: cleanMode))
                .disabled(!usable || !agreed || actionsDisabled || failed)

                cardNote(healNote)
            }
        }
        .opacity(usable ? 1 : 0.55)
    }

    /// ③ 的结果态（v0.11）。none = 还没执行完。
    private enum ResultState { case none, success, failure }
    private var resultState: ResultState {
        if recovered && model.stuckCleanedByApp { return .success }
        if failed { return .failure }
        return .none
    }

    /// ③ 按钮当前的样子（v0.11）。
    private var cleanMode: StuckCleanButton.Mode {
        switch resultState {
        case .success: return .success
        case .failure: return .failure
        case .none: return .normal
        }
    }

    private var cleanButtonTitle: String {
        if !model.canAuthorizedClean { return "无法代执行" }
        if cleaning { return "正在清理…" }
        switch resultState {
        case .success: return "清理成功"
        case .failure: return "清理失败"
        case .none: return "帮我清理"
        }
    }

    private var healNote: String {
        if !model.canAuthorizedClean { return "没查到进程号时这一档不可用 —— 只剩左边两条路。" }
        if failed { return "结束占用进程后 adb 服务未能恢复。这一档不会自动重试。" }
        if recovered { return model.stuckCleanedByApp ? "清理已完成，本窗口将在 3 秒后自动关闭。" : "服务已恢复，这一档没有执行过。" }
        if cleaning { return "正在结束占用进程并重启 adb 服务…" }
        return "勾选后按钮才可点。只对这一次有效，不保存、不记忆。"
    }

    // MARK: 底部
    //
    // 2026-12-16 用户定：底部那两行说明**整条删除**，位置腾出来（不留空占位）。
    // 原来的 footer 视图已随之删掉。

    // MARK: 零件

    /// 三张卡底部的说明行。
    /// **统一预留两行高度**（2026-12-16 用户定）：三张卡底部的圆角矩形
    /// （① 按钮行 / ② 虚线占位块 / ③ 按钮）要底边对齐，而它们下面都跟着这一行说明 ——
    /// 说明行高度不一致，矩形底边就错开。`reservesSpace` 让一行文案也占两行的高度。
    private func cardNote(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(ink3)
            .lineLimit(2, reservesSpace: true)
    }

    private func cardShell<Content: View>(badge: String, badgeColor: Color, title: String,
                                          titleExtra: String = "", sub: String,
                                          tag: (String, Color), sensitive: Bool = false,
                                          @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Text(badge)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(badgeColor))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 2) {
                        Text(title)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(ink)
                        if !titleExtra.isEmpty {
                            Text(titleExtra)
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(ink3)
                        }
                    }
                    Text(sub)
                        .font(.system(size: 11.5))
                        .foregroundStyle(ink2)
                    Text(tag.0)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(tag.1)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(tag.1.opacity(0.12)))
                        .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(sensitive ? Theme.bad.opacity(0.30) : line, lineWidth: 0.5))
        )
    }

    private func step(_ n: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(n).font(.system(size: 12)).foregroundStyle(ink3).frame(width: 15, alignment: .leading)
            Text(text).font(.system(size: 12.5)).foregroundStyle(ink2)
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("·").font(.system(size: 12)).foregroundStyle(ink3).frame(width: 15, alignment: .leading)
            Text(text).font(.system(size: 12.5)).foregroundStyle(ink2)
        }
    }

    private func costBlock(_ pre: String, _ strong: String, _ post: String, good: Bool) -> some View {
        let c = good ? Theme.ok : Theme.bad
        return (Text(pre).foregroundStyle(good ? Color(red: 0.114, green: 0.420, blue: 0.282)
                                               : Color(red: 0.561, green: 0.196, blue: 0.216))
                + Text(strong).fontWeight(.semibold)
                    .foregroundStyle(good ? Color(red: 0.114, green: 0.541, blue: 0.341)
                                          : Color(red: 0.725, green: 0.231, blue: 0.251))
                + Text(post).foregroundStyle(good ? Color(red: 0.114, green: 0.420, blue: 0.282)
                                                   : Color(red: 0.561, green: 0.196, blue: 0.216)))
            .font(.system(size: 12))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 10)
            .padding(.vertical, 7)
            .padding(.trailing, 10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(c.opacity(0.07))
            )
            .overlay(alignment: .leading) {
                Rectangle().fill(c).frame(width: 2.5)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // 设计稿配色（与 CSS 变量一致）
    private var ink: Color { Color(red: 0.114, green: 0.118, blue: 0.141) }
    private var ink2: Color { Color(red: 0.357, green: 0.373, blue: 0.427) }
    private var ink3: Color { Color(red: 0.549, green: 0.565, blue: 0.627) }
    private var line: Color { Color(red: 0.078, green: 0.086, blue: 0.157).opacity(0.09) }
}

// MARK: - 按钮样式
//
// ⚠️ ButtonStyle 的 Configuration 里**没有** isEnabled，所以禁用态要靠一个读
// `@Environment(\.isEnabled)` 的小视图来画。

private struct StuckButtonBody: View {
    @Environment(\.isEnabled) private var isEnabled
    let configuration: ButtonStyleConfiguration

    var body: some View {
        configuration.label
            .font(.system(size: 12.5))
            .foregroundStyle(Color(red: 0.114, green: 0.118, blue: 0.141))
            .frame(height: 32)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(configuration.isPressed ? Color(red: 0.906, green: 0.914, blue: 0.941)
                                                  : Color(red: 0.945, green: 0.949, blue: 0.965))
            )
            .opacity(isEnabled ? 1 : 0.42)
    }
}

struct StuckButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StuckButtonBody(configuration: configuration)
    }
}

private struct StuckDangerButtonBody: View {
    @Environment(\.isEnabled) private var isEnabled
    let configuration: ButtonStyleConfiguration

    var body: some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(.white)
            .frame(height: 32)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(red: 1.0, green: 0.31, blue: 0.40).opacity(configuration.isPressed ? 0.85 : 1))
            )
            .opacity(isEnabled ? 1 : 0.42)
    }
}

struct StuckDangerButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StuckDangerButtonBody(configuration: configuration)
    }
}

private struct StuckGhostButtonBody: View {
    let configuration: ButtonStyleConfiguration
    /// hover 态（2026-12-16 用户定：保留原有 hover 底色；描边**恒定 1px**，hover 不加粗）
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(.system(size: 12))
            .foregroundStyle(Color(red: 0.114, green: 0.118, blue: 0.141))
            .frame(height: 26)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(configuration.isPressed || hovering
                          ? Color(red: 0.906, green: 0.914, blue: 0.941)
                          : Color(red: 0.945, green: 0.949, blue: 0.965))
            )
            // 50% 灰描边，恒定 1px。
            // ⚠️ 用 overlay + strokeBorder 而不是 .border —— 后者会把按钮撑大一圈、文字跟着抖。
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.gray.opacity(0.5), lineWidth: 1)
            )
            .onHover { hovering = $0 }
    }
}

/// ③「帮我清理」按钮的三种样子（v0.11）。
///
/// - normal：还没执行完 —— 禁用时**照常变灰**（执行期间 cleaning 就是这样）
/// - success：清理成功 —— **绿底 #4FAB8C**（绝对色值，用户 2026-12-16 定；
///            ⛔ 不用系统绿 / systemGreen），禁用但**不变灰**
/// - failure：清理失败 —— **红底不变**，禁用但**不变灰**
///
/// ⚠️ 结果态必须一眼看得出绿 / 红，所以不能被 disabled 的 opacity 变灰。
struct StuckCleanButton: ButtonStyle {
    enum Mode { case normal, success, failure }
    var mode: Mode = .normal

    func makeBody(configuration: Configuration) -> some View {
        StuckCleanButtonBody(configuration: configuration, mode: mode)
    }
}

private struct StuckCleanButtonBody: View {
    @Environment(\.isEnabled) private var isEnabled
    let configuration: ButtonStyleConfiguration
    let mode: StuckCleanButton.Mode

    private var fill: Color {
        switch mode {
        case .success: return Color(red: 79 / 255.0, green: 171 / 255.0, blue: 140 / 255.0)  // #4FAB8C
        case .failure, .normal: return Color(red: 1.0, green: 0.31, blue: 0.40)
        }
    }
    /// 只有 normal 才随禁用变灰；结果态保持满不透明度。
    private var dim: Double { (mode == .normal && !isEnabled) ? 0.42 : 1 }

    var body: some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(.white)
            .frame(height: 32)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(fill.opacity(configuration.isPressed ? 0.85 : 1))
            )
            .opacity(dim)
    }
}

struct StuckGhostButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StuckGhostButtonBody(configuration: configuration)
    }
}
