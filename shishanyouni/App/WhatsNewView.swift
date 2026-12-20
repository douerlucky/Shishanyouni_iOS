import SwiftUI

struct WhatsNewView: View
{
    @Environment(\.colorStyle) private var colorStyle
    @AppStorage(PreferenceKey.showCampusPassFeatures) private var showCampusPassFeatures = true
    let onDismiss: () -> Void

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

                    Text(AppVersion.version.map { "狮山有你 \($0)" } ?? "狮山有你更新啦")
                        .font(.system(size: 28, weight: .black, design: .rounded))

                    Text("全新「学业」上线，课表支持多学期")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 8)

                VStack(spacing: 14)
                {
                    WhatsNewFeatureRow(
                        title: "考试和成绩集中管理",
                        message: "考试安排和成绩按学期保存在本机，可随时离线查看。",
                        icon: "graduationcap.fill",
                        color: .indigo
                    )
                    WhatsNewFeatureRow(
                        title: "一键导入所有学期",
                        message: "点「学业」右上角的「＋」，选择「从学校导入」，一次导入历年考试和成绩。",
                        icon: "arrow.down.circle.fill",
                        color: .blue
                    )
                    WhatsNewFeatureRow(
                        title: "考后快速查看成绩",
                        message: "导入成绩后，点考试卡片上的分数或绩点，就能跳转到对应课程的成绩。",
                        icon: "arrow.right.circle.fill",
                        color: .teal
                    )
                    if showCampusPassFeatures {
                        WhatsNewFeatureRow(
                            title: "手动添加考试和成绩",
                            message: "开通校园通行证后，可以手动记录四六级等考试的时间、地点和分数。",
                            icon: "square.and.pencil",
                            color: .orange
                        )
                    }
                    WhatsNewFeatureRow(
                        title: "多学期课表独立保存",
                        message: "一次导入多个学期的课表，各学期独立保存，互不覆盖。",
                        icon: "calendar",
                        color: .green
                    )
                    WhatsNewFeatureRow(
                        title: "快速切换学期和周次",
                        message: "在课表顶部切换学期，点底部的周次就能快速跳周。",
                        icon: "hand.tap.fill",
                        color: .purple
                    )
                    WhatsNewFeatureRow(
                        title: "按学期查看所有课程",
                        message: "在「所有课程」里切换学期，还能查看没有固定上课时间的实践课。",
                        icon: "book.closed.fill",
                        color: .cyan
                    )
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
