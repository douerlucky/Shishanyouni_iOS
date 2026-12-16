import SwiftUI
import UIKit

/// 入校车辆预约（第三方厂商 H5）的打开方式选择。
/// 该系统只认微信/支付宝网页授权得到的 openId，App 内 WebView 拿不到，只能跳出去打开。
/// - 支付宝：`alipays://` 可以直接在支付宝内置浏览器打开指定链接。
/// - 微信：没有公开的“从外部 App 打开指定网页”协议（`weixin://dl/business` 只能开小程序，
///   OpenSDK 也需要注册 AppID 且不支持打开任意网页），只能复制链接后拉起微信，由用户粘贴打开。
struct VehicleReserveSheet: View
{
    /// 厂商的授权入口：先走 openId 授权，再自动回到 apply_7 预约页面。
    /// 直接打开 apply_7/#/ 会因为没有 openId 提示“页面已失效”。
    static let entryURLString = "http://tcsf.hzau.edu.cn/IDKJ-APPLY/qrCode/openId"

    @Environment(\.dismiss) private var dismiss
    @State private var alertMessage: String?

    var body: some View
    {
        VStack(spacing: 20)
        {
            VStack(spacing: 6)
            {
                Text("入校车辆预约")
                    .font(.headline)
                Text("预约系统需要通过支付宝或微信确认身份，请选择打开方式")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 40)
            {
                AppChoiceButton(title: "支付宝", style: .alipay)
                {
                    openInAlipay()
                }
                AppChoiceButton(title: "微信", style: .wechat)
                {
                    openInWeChat()
                }
            }

            Text("微信不支持直接打开网页：会先复制链接，进入微信后在任意聊天（如“文件传输助手”）粘贴发送再点开。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(300)])
        .presentationDragIndicator(.visible)
        .alert(
            "提示",
            isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )
        )
        {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    /// 支付宝内置浏览器（appId 20000067）可以打开任意网页链接。
    static var alipayURL: URL?
    {
        // url 参数需要完整编码（包括 : 和 /），否则支付宝会截断。
        guard let encoded = entryURLString.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        else { return nil }
        return URL(string: "alipays://platformapi/startapp?appId=20000067&url=\(encoded)")
    }

    private func openInAlipay()
    {
        guard let url = Self.alipayURL else { return }
        // open(_:) 不需要 LSApplicationQueriesSchemes 白名单；未安装时 success 为 false。
        UIApplication.shared.open(url) { success in
            if success
            {
                dismiss()
            }
            else
            {
                UIPasteboard.general.string = Self.entryURLString
                alertMessage = "未检测到支付宝，链接已复制，可在微信中粘贴打开。"
            }
        }
    }

    private func openInWeChat()
    {
        UIPasteboard.general.string = Self.entryURLString
        guard let url = URL(string: "weixin://") else { return }
        UIApplication.shared.open(url) { success in
            if success
            {
                dismiss()
            }
            else
            {
                alertMessage = "未检测到微信，链接已复制，可在支付宝中粘贴打开。"
            }
        }
    }
}

/// 支付宝/微信的选择按钮。优先使用 Assets 中的 AlipayLogo / WeChatLogo 矢量图标；
/// 否则用品牌色 + 系统符号绘制一个近似图标。
private struct AppChoiceButton: View
{
    enum Style
    {
        case alipay
        case wechat

        var assetName: String { self == .alipay ? "AlipayLogo" : "WeChatLogo" }
        var color: Color
        {
            self == .alipay
                ? Color(red: 0.09, green: 0.47, blue: 1.0)
                : Color(red: 0.03, green: 0.76, blue: 0.38)
        }
    }

    let title: String
    let style: Style
    let action: () -> Void

    var body: some View
    {
        Button(action: action)
        {
            VStack(spacing: 8)
            {
                icon
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("在\(title)中打开")
    }

    @ViewBuilder
    private var icon: some View
    {
        if UIImage(named: style.assetName) != nil
        {
            // 官方图标是单色矢量（圆角方块内镂空），以模板方式按品牌色着色。
            Image(style.assetName)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .foregroundStyle(style.color)
        }
        else
        {
            ZStack
            {
                style.color
                switch style
                {
                case .alipay:
                    Text("支")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)
                case .wechat:
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
    }
}

#Preview
{
    Color.clear.sheet(isPresented: .constant(true)) { VehicleReserveSheet() }
}
