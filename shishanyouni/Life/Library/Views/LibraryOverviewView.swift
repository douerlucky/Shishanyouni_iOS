import SwiftUI

struct LibraryOverviewView: View
{
    @EnvironmentObject var user: User
    @Environment(\.colorStyle) private var colorStyle
    @State private var stats: LibrarySeatStats?
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var loadID = UUID()
    @State private var navigateToReserve = false

    var body: some View
    {
        ScrollView
        {
            VStack(spacing: 20)
            {
                statsCard

                reservationRulesCard

                Button(action: { navigateToReserve = true })
                {
                    Label("开始预约座位", systemImage: "chair.lounge.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                }
                .nativeGlassButtonStyle(prominent: true, fillsWidth: true, backgroundTint: colorStyle.resolve(.green))
                .tint(colorStyle.resolve(.green))
                .controlSize(.large)
                .padding(.horizontal)
            }
            .padding(.vertical)
        }
        .refreshable { await loadStats() }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("图书馆座位预约")
        .navigationBarTitleDisplayMode(.large)
        .toolbar(.hidden, for: .tabBar)
        .navigationDestination(isPresented: $navigateToReserve)
        {
            LibraryFlowView()
                .environmentObject(user)
        }
        .task { await loadStats() }
    }

    private var statsCard: some View
    {
        VStack(spacing: 16)
        {
            HStack
            {
                Image(systemName: "building.columns.fill")
                    .font(.title2)
                    .foregroundColor(AdaptiveColors.green1)
                Text("实时座位状态")
                    .font(.title3)
                    .fontWeight(.bold)
                Spacer()
                if isLoading
                {
                    ProgressView()
                        .scaleEffect(0.8)
                }
                else
                {
                    Button(action: { Task { await loadStats() } })
                    {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.secondary)
                    }
                    .nativeGlassButtonStyle()
                    .accessibilityLabel("刷新座位状态")
                }
            }

            if let s = stats
            {
                HStack(spacing: 12)
                {
                    StatItem(
                        value: "\(s.available)",
                        label: "当前可用",
                        color: AdaptiveColors.libraryStatGreen
                    )
                    StatItem(
                        value: "\(s.inUse)",
                        label: "已使用",
                        color: AdaptiveColors.statBlue
                    )
                    StatItem(
                        value: "\(s.notSignedIn)",
                        label: "未签到",
                        color: AdaptiveColors.statOrange
                    )
                }
            }
            else if !isLoading
            {
                VStack(spacing: 10)
                {
                    Text(loadError ?? "加载失败，请稍后重试")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    Button("重新加载") { Task { await loadStats() } }
                        .nativeGlassButtonStyle()
                }
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .padding(.horizontal)
    }

    private var reservationRulesCard: some View
    {
        VStack(alignment: .leading, spacing: 12)
        {
            HStack
            {
                Image(systemName: "info.circle.fill")
                    .foregroundColor(colorStyle.resolve(.blue))
                Text("预约规则")
                    .font(.headline)
            }

            VStack(alignment: .leading, spacing: 8)
            {
                RuleRow(icon: "clock", text: "当日预约：06:00 - 23:00")
                RuleRow(icon: "clock.badge", text: "次日预约：22:00 - 23:00")
                RuleRow(icon: "repeat", text: "每天最多预约 3 次")
                RuleRow(icon: "timer", text: "每次 30 分钟 - 15 小时")
                RuleRow(icon: "xmark.circle", text: "取消预约：生效前 15 分钟")
                RuleRow(icon: "person.badge.shield.checkmark", text: "签到：预约时间后 30 分钟内")
                RuleRow(icon: "figure.walk.departure", text: "暂离：30 分钟（用餐时段 90 分钟）")
                RuleRow(icon: "exclamationmark.triangle", text: "违约 7 次 → 黑名单 7 天")
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .padding(.horizontal)
    }

    private func loadStats() async
    {
        let request = UUID()
        loadID = request
        isLoading = true
        loadError = nil
        do
        {
            let result = try await LibraryAPI.shared.fetchStats()
            guard loadID == request else { return }
            stats = result
        }
        catch
        {
            guard loadID == request else { return }
            stats = nil
            loadError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        if loadID == request { isLoading = false }
    }
}
