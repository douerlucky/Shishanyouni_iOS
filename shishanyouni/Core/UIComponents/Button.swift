import SwiftUI

enum QueryControlMetrics
{
    static let height: CGFloat = 42
}

/// 只选择 Apple 自带样式；不重画底板、不改按压行为，也不给整个按钮叠加 opacity。
private struct NativeGlassButtonStyle: PrimitiveButtonStyle
{
    let prominent: Bool
    let shape: ButtonBorderShape
    let fillsWidth: Bool
    let backgroundTint: Color?
    @AppStorage(PreferenceKey.enableLiquidGlassEffect) private var glassEnabled = PreferenceDefaults.liquidGlassEnabled
    @Environment(\.colorStyle) private var colorStyle

    private var resolvedTint: Color?
    {
        // 普通玻璃按钮没有指定底色时，保留系统材质，避免文字与深色底板同色。
        guard let backgroundTint else { return nil }
        return backgroundTint == appActionBlue ? colorStyle.resolve(backgroundTint) : backgroundTint
    }

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View
    {
        if #available(iOS 26.0, *), glassEnabled
        {
            glassButton(configuration)
                .buttonBorderShape(shape)
                .buttonSizing(fillsWidth ? .flexible : .fitted)
                .environment(\.isInsideLiquidGlassSurface, true)
        }
        else
        {
            borderedButton(configuration)
                .buttonBorderShape(shape)
        }
    }

    @available(iOS 26.0, *)
    @ViewBuilder
    private func glassButton(_ configuration: Configuration) -> some View
    {
        if prominent
        {
            Button(configuration)
                .buttonStyle(.glassProminent)
                .tint(resolvedTint ?? colorStyle.accentColor ?? appActionBlue)
        }
        else if #available(iOS 26.1, *)
        {
            Button(configuration)
                .buttonStyle(.glass(.regular.tint(resolvedTint)))
        }
        else if let resolvedTint
        {
            Button(configuration)
                .buttonStyle(.glass)
                .tint(resolvedTint)
        }
        else
        {
            Button(configuration).buttonStyle(.glass)
        }
    }

    @ViewBuilder
    private func borderedButton(_ configuration: Configuration) -> some View
    {
        if prominent
        {
            Button(configuration)
                .buttonStyle(.borderedProminent)
                .tint(resolvedTint ?? colorStyle.accentColor ?? appActionBlue)
        }
        else if let resolvedTint
        {
            Button(configuration)
                .buttonStyle(.bordered)
                .tint(resolvedTint)
        }
        else
        {
            Button(configuration).buttonStyle(.bordered)
        }
    }
}

extension View
{
    /// 页面内独立操作使用原生玻璃按钮；系统工具栏、菜单、Alert 不需要再套一层。
    func nativeGlassButtonStyle(
        prominent: Bool = false,
        shape: ButtonBorderShape = .capsule,
        fillsWidth: Bool = false,
        backgroundTint: Color? = nil
    ) -> some View
    {
        buttonStyle(NativeGlassButtonStyle(
            prominent: prominent,
            shape: shape,
            fillsWidth: fillsWidth,
            backgroundTint: backgroundTint
        ))
    }
}

/// 全宽操作的尺寸必须放进 label，不能仅把背景铺在 Button 外面。
struct LiquidGlassCapsuleButton: View
{
    let title: String
    let tint: Color
    var role: ButtonRole? = nil
    let action: () -> Void
    @Environment(\.colorStyle) private var colorStyle

    private var resolvedTint: Color
    {
        tint == appActionBlue ? colorStyle.resolve(tint) : tint
    }

    var body: some View
    {
        Button(role: role, action: action)
        {
            Text(title)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .appTextOpacity()
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .nativeGlassButtonStyle(prominent: true, fillsWidth: true, backgroundTint: resolvedTint)
        .tint(resolvedTint)
        .controlSize(.large)
    }
}

struct CancelButton: View
{
    let title: String
    let action: () -> Void

    init(_ title: String = "取消", action: @escaping () -> Void)
    {
        self.title = title
        self.action = action
    }

    var body: some View
    {
        LiquidGlassCapsuleButton(title: title, tint: .red, role: .cancel, action: action)
    }
}

struct AcceptButton: View
{
    let title: String
    let action: () -> Void

    init(_ title: String = "确定", action: @escaping () -> Void)
    {
        self.title = title
        self.action = action
    }

    var body: some View
    {
        LiquidGlassCapsuleButton(title: title, tint: appActionBlue, action: action)
    }
}

/// 查询栏只显示圆形搜索图标；传入的标题仅供 VoiceOver 使用。
struct SearchButton: View
{
    let accessibilityTitle: String
    let action: () -> Void

    init(_ accessibilityTitle: String = "搜索", action: @escaping () -> Void)
    {
        self.accessibilityTitle = accessibilityTitle
        self.action = action
    }

    var body: some View
    {
        NextButton(systemImage: "magnifyingglass", size: QueryControlMetrics.height, label: accessibilityTitle, action: action)
    }
}

/// 用于前一天/后一天、前一周/后一周等操作的原生圆形按钮。
struct NextButton: View
{
    let systemImage: String
    let tint: Color
    let action: () -> Void
    let size: CGFloat
    let prominent: Bool
    /// VoiceOver 文案；新增调用必须传入（CQ-7）。旧调用点保持兼容，可先默认 nil。
    let label: String?
    @Environment(\.colorStyle) private var colorStyle

    private var resolvedTint: Color
    {
        tint == appActionBlue ? colorStyle.resolve(tint) : tint
    }

    init(
        systemImage: String,
        tint: Color = appActionBlue,
        size: CGFloat = 34,
        prominent: Bool = true,
        label: String? = nil,
        action: @escaping () -> Void
    )
    {
        self.systemImage = systemImage
        self.tint = tint
        self.size = size
        self.prominent = prominent
        self.label = label
        self.action = action
    }

    var body: some View
    {
        if let label
        {
            buttonBody.accessibilityLabel(label)
        }
        else
        {
            buttonBody
        }
    }

    private var buttonBody: some View
    {
        Button(action: action)
        {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(prominent ? .white : resolvedTint)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // 让细箭头周围的留白也响应点击。
                .contentShape(Rectangle())
        }
        .nativeGlassButtonStyle(
            prominent: prominent,
            shape: .circle,
            fillsWidth: true,
            backgroundTint: prominent ? resolvedTint : nil
        )
        .tint(resolvedTint)
        .controlSize(.mini)
        .frame(width: size, height: size)
    }
}
