import SwiftUI
import AppKit

/// VPN 干扰局域网探测提示（2026-12-24 用户定，与 win 对齐）。
///
/// 最高优先级弹窗：真实局域网 /24 被判定为僵尸网段 → 弹窗并冻结全部流程，不自行恢复。
/// 点击「知道了」→ `model.ackVpnWarn()` 走正常退出流程（NSApp.terminate → applicationWillTerminate 清理），
/// 不留后台进程。用户关掉 VPN 后重新打开 App 即可恢复正常。
struct VpnWarnOverlay: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ZStack {
            // 模糊背景：盖满整个窗口，吃掉所有点击，防止点到后面的界面
            Rectangle()
                .fill(Color(red: 24 / 255, green: 28 / 255, blue: 42 / 255).opacity(0.24))
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { }

            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Color(red: 235 / 255, green: 153 / 255, blue: 51 / 255).opacity(0.14))
                            .frame(width: 40, height: 40)
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(Color(red: 217 / 255, green: 119 / 255, blue: 6 / 255))
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text("局域网探测可能受 VPN 影响")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color(red: 0.114, green: 0.118, blue: 0.141))
                        Text("检测到您可能开启了VPN并影响到了局域网探测功能，app将自行关闭，请关闭VPN后重试。")
                            .font(.system(size: 13))
                            .foregroundStyle(Color(red: 0.29, green: 0.31, blue: 0.36))
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                HStack {
                    Spacer(minLength: 0)
                    Button("知道了") { model.ackVpnWarn() }
                        .buttonStyle(VpnWarnButtonStyle())
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 24)
            .padding(.bottom, 20)
            .frame(width: 420, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(red: 0.984, green: 0.984, blue: 0.996))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.14), lineWidth: 0.5)
            )
            .shadow(color: Color.black.opacity(0.28), radius: 24, x: 0, y: 12)
        }
    }
}

private struct VpnWarnButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.accent.opacity(configuration.isPressed ? 0.85 : 1))
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
