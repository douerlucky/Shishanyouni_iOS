import SwiftUI

/// 新功能页的一条说明。
struct WhatsNewItem: Identifiable
{
    let title: String
    let message: String
    let icon: String
    let color: Color

    var id: String { title }
}

/// 一个版本的新功能内容；与 CHANGELOG 同步维护。
struct WhatsNewRelease: Identifiable
{
    let version: String
    let subtitle: String
    let items: [WhatsNewItem]

    var id: String { version }
}

/// 按营销版本（AppVersion.version）维护的新功能内容表（AC-12）。
/// 没有对应版本的条目时就不弹新功能页，避免补丁版重弹上一版说明。
enum WhatsNewCatalog
{
    static let releases: [WhatsNewRelease] = [
        WhatsNewRelease(
            version: "1.8.1",
            subtitle: "课表升级更稳，学期与开学日期更好管理",
            items: [
                WhatsNewItem(
                    title: "旧课表学期归属修复",
                    message: "修复了部分旧版课表升级后，因 8 月底开学而把手动课程分到前一学期的问题。",
                    icon: "wrench.and.screwdriver.fill",
                    color: .orange
                ),
                WhatsNewItem(
                    title: "手动课程可改所属学期",
                    message: "手动添加或编辑课程时可选择学期；在「所有课程」右滑手动课程，也能把课程和上课提醒一起移到当前学期。",
                    icon: "calendar.badge.plus",
                    color: .blue
                ),
                WhatsNewItem(
                    title: "学期切换更简单",
                    message: "在「课表设置」中选择当前学期，课表和「所有课程」顶部菜单只切换浏览内容；手选学期重启后不再被重置。",
                    icon: "arrow.triangle.swap",
                    color: .teal
                ),
                WhatsNewItem(
                    title: "新学期提前开放",
                    message: "每年 1 月 15 日和 8 月 15 日提前开放新学期。导入新学期课表并确认开学日期后，即可提前查看开学倒计时。",
                    icon: "hourglass",
                    color: .indigo
                ),
                WhatsNewItem(
                    title: "开学日期自动更新",
                    message: "重新导入课表时，学校返回的开学日期如有变化会自动更新并提示；「导入课表」和「开学日期」的位置也更方便按学期管理。",
                    icon: "calendar.badge.clock",
                    color: .green
                ),
                WhatsNewItem(
                    title: "考试改期不再重复",
                    message: "重新导入时，能匹配到原场次的考试会更新时间并保留置顶状态。",
                    icon: "checkmark.circle.fill",
                    color: .mint
                ),
                WhatsNewItem(
                    title: "首页与日程布局优化",
                    message: "减少「日程与校历」顶部留白，优化首页、学业和「我的」的标题滚动效果，统一课表课程格与空白格的透明度。",
                    icon: "rectangle.3.group.fill",
                    color: .purple
                ),
            ]
        ),
        WhatsNewRelease(
            version: "1.8",
            subtitle: "全新「学业」上线，课表支持多学期",
            items: [
                WhatsNewItem(
                    title: "考试和成绩集中管理",
                    message: "考试安排和成绩按学期保存在本机，可随时离线查看。",
                    icon: "graduationcap.fill",
                    color: .indigo
                ),
                WhatsNewItem(
                    title: "一键导入所有学期",
                    message: "点「学业」右上角的「＋」，选择「从学校导入」，一次导入历年考试和成绩。",
                    icon: "arrow.down.circle.fill",
                    color: .blue
                ),
                WhatsNewItem(
                    title: "考后快速查看成绩",
                    message: "导入成绩后，点考试卡片上的分数或绩点，就能跳转到对应课程的成绩。",
                    icon: "arrow.right.circle.fill",
                    color: .teal
                ),
                WhatsNewItem(
                    title: "多学期课表独立保存",
                    message: "一次导入多个学期的课表，各学期独立保存，互不覆盖。",
                    icon: "calendar",
                    color: .green
                ),
                WhatsNewItem(
                    title: "快速切换学期和周次",
                    message: "在课表顶部切换学期，点底部的周次就能快速跳周。",
                    icon: "hand.tap.fill",
                    color: .purple
                ),
                WhatsNewItem(
                    title: "按学期查看所有课程",
                    message: "在「所有课程」里切换学期，还能查看没有固定上课时间的实践课。",
                    icon: "book.closed.fill",
                    color: .cyan
                ),
            ]
        ),
    ]

    static var latest: WhatsNewRelease { releases[0] }

    /// 仅按当前营销版本精确匹配：补丁版没有新内容时不弹窗。
    static func release(for version: String?) -> WhatsNewRelease?
    {
        guard let version else { return nil }
        return releases.first { $0.version == version }
    }

    /// 「查看新功能」永远有内容可看：优先当前版本，否则回退到最新一版。
    static func releaseForDisplay(version: String?) -> WhatsNewRelease
    {
        release(for: version) ?? latest
    }
}

struct WhatsNewView: View
{
    @Environment(\.colorStyle) private var colorStyle
    let release: WhatsNewRelease
    let onDismiss: () -> Void

    init(release: WhatsNewRelease = WhatsNewCatalog.latest, onDismiss: @escaping () -> Void)
    {
        self.release = release
        self.onDismiss = onDismiss
    }

    var body: some View
    {
        ScrollView(showsIndicators: false)
        {
            VStack(spacing: 24)
            {
                VStack(spacing: 10)
                {
                    Image(systemName: "party.popper.fill")
                        .font(.system(size: 42, weight: .bold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.pink, .orange, .blue],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    Text("狮山有你 \(release.version)")
                        .font(.system(size: 28, weight: .black, design: .rounded))

                    Text(release.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 8)

                VStack(spacing: 14)
                {
                    ForEach(release.items)
                    { item in
                        WhatsNewFeatureRow(
                            title: item.title,
                            message: item.message,
                            icon: item.icon,
                            color: item.color
                        )
                    }
                }

                AcceptButton("开始使用", action: onDismiss)
                    .padding(.top, 8)
            }
            .padding(24)
        }
        .background(
            ZStack
            {
                Color(uiColor: .systemBackground)

                Circle()
                    .fill(colorStyle.resolve(.blue).opacity(0.16))
                    .frame(width: 220, height: 220)
                    .blur(radius: 40)
                    .offset(x: -150, y: -220)

                Circle()
                    .fill((colorStyle.courseColor(for: 0) ?? .pink).opacity(0.14))
                    .frame(width: 260, height: 260)
                    .blur(radius: 44)
                    .offset(x: 160, y: 230)
            }
                .ignoresSafeArea()
        )
    }
}

private struct WhatsNewFeatureRow: View
{
    @Environment(\.colorStyle) private var colorStyle
    let title: String
    let message: String
    let icon: String
    let color: Color

    var body: some View
    {
        HStack(spacing: 14)
        {
            let tint = colorStyle.resolve(color)
            Image(systemName: icon)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 48, height: 48)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(alignment: .leading, spacing: 4)
            {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)

                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .optionalLiquidGlass(
            in: RoundedRectangle(cornerRadius: 22, style: .continuous),
            fallback: Color(uiColor: .secondarySystemBackground)
        )
    }
}

#Preview
{
    WhatsNewView {}
}
