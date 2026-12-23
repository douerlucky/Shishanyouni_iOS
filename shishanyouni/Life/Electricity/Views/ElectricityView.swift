import SwiftUI

struct ElectricityView: View
{
    @EnvironmentObject var user: User
    @Environment(\.colorStyle) private var colorStyle
    @StateObject private var viewModel = ElectricityViewModel()

    private var accountTaskID: String
    {
        "\(user.account.school_id)|\(user.account.encryptedPasswordSchool)|\(user.account.requiresPasswordReentry)"
    }

    var body: some View
    {
        ZStack
        {
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea()

            VStack
            {
                if viewModel.savedRoomId.isEmpty
                {
                    emptyStateView
                }
                else
                {
                    contentView
                }
            }

            VStack
            {
                Spacer()
                ElectricityBindingButton(
                    prepareBinding: { viewModel.prepareBinding() },
                    savedRoomId: viewModel.savedRoomId,
                    savedRoomName: viewModel.savedRoomName
                )
            }

            if viewModel.isLoading
            {
                ProgressView("正在同步...")
                    .padding()
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(.systemBackground)))
                    .shadow(radius: 10)
                    .padding(.bottom, 50)
            }
        }
        .navigationTitle("电费查询")
        .toolbar(.hidden, for: .tabBar)
        .task(id: accountTaskID)
        {
            viewModel.activate(
                account: user.account.school_id,
                password: user.account.encryptedPasswordSchool,
                requiresPasswordReentry: user.account.requiresPasswordReentry
            )
        }
        .sheet(isPresented: $viewModel.showBindingSheet, onDismiss: { viewModel.bindingDidDismiss() })
        {
            ElectricityBindingSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showMFASheet)
        {
            MFACodeInputSheet(
                maskedPhone: viewModel.mfaMaskedPhone,
                code: $viewModel.mfaCode,
                onSendCode: $viewModel.mfaSendCodeAction,
                onCancel: { viewModel.resolveMFACode(nil) },
                onConfirm: { viewModel.resolveMFACode(viewModel.mfaCode.trimmingCharacters(in: .whitespacesAndNewlines)) }
            )
        }
        .alert(item: $viewModel.alert) { alert in
            ElectricityAlertView.make(alert)
        }
    }

    // MARK: - 主内容视图

    private var contentView: some View
    {
        ScrollView
        {
            VStack(spacing: 16)
            {
                if let record = viewModel.records.first
                {
                    if !viewModel.savedRoomName.isEmpty
                    {
                        HStack(spacing: 6)
                        {
                            Image(systemName: "house.fill")
                            Text("已绑定：\(viewModel.savedRoomName)")
                            Spacer()
                        }
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 4)
                    }
                    balanceCard(record)
                    meterCard(record)
                    infoRow(title: "最后抄表时间", value: record.lastUpdate, icon: "clock", color: colorStyle.resolve(.green))
                        .background(Color(.secondarySystemGroupedBackground))
                        .cornerRadius(15)
                }
                else if !viewModel.isLoading
                {
                    emptyRecordsView
                }

                Text("低余额提醒需要开启通知权限并记住密码，后台约每 2 小时检查一次。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
            }
            .padding()
        }
        .refreshable { await viewModel.refreshAndWait() }
    }

    private func balanceCard(_ record: ElectricityRecord) -> some View
    {
        VStack(alignment: .leading, spacing: 12)
        {
            HStack
            {
                VStack(alignment: .leading, spacing: 4)
                {
                    Text("当前余额 (元)")
                        .font(.subheadline)
                        .opacity(0.8)
                    Text(record.balance)
                        .font(.system(size: 48, weight: .bold, design: .rounded))
                }
                Spacer()
                Image(systemName: "bolt.fill")
                    .font(.system(size: 40))
                    .foregroundColor(colorStyle.accentColor == nil ? .yellow : .white)
            }

            Divider().background(Color.white.opacity(0.3))

            HStack
            {
                Label(record.accountAddress, systemImage: "mappin.and.ellipse")
                Spacer()
                if let roomTypeName = record.roomTypeName, !roomTypeName.isEmpty
                {
                    Text(roomTypeName)
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.2)))
                }
            }
        }
        .padding(24)
        .background(colorStyle.resolve(.blue))
        .foregroundColor(.white)
        .cornerRadius(25)
        .shadow(color: colorStyle.resolve(.blue).opacity(0.3), radius: 10, x: 0, y: 5)
    }

    private func meterCard(_ record: ElectricityRecord) -> some View
    {
        VStack(alignment: .leading, spacing: 12)
        {
            HStack
            {
                VStack(alignment: .leading, spacing: 4)
                {
                    Text("电表读数 (度)")
                        .font(.subheadline)
                        .opacity(0.8)
                    if let reading = record.baseMeterList?.first?.lastReading
                    {
                        Text("\(reading, specifier: "%.2f")")
                            .font(.system(size: 48, weight: .bold, design: .rounded))
                    }
                    else
                    {
                        Text("—")
                            .font(.system(size: 48, weight: .bold, design: .rounded))
                    }
                }
                Spacer()
                Image(systemName: "gauge.medium")
                    .font(.system(size: 40))
                    .foregroundColor(.white)
            }
        }
        .padding(24)
        .background(colorStyle.resolve(.green))
        .foregroundColor(.white)
        .cornerRadius(25)
        .shadow(color: colorStyle.resolve(.green).opacity(0.3), radius: 10, x: 0, y: 5)
    }

    // MARK: - 空结果 / 未绑定

    private var emptyRecordsView: some View
    {
        VStack(spacing: 16)
        {
            Image(systemName: "bolt.slash.circle")
                .font(.system(size: 56))
                .foregroundColor(.secondary)
            Text("暂未查到该房间电费")
                .font(.headline)
            if !viewModel.savedRoomName.isEmpty
            {
                Text("当前绑定：\(viewModel.savedRoomName)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            Button("重试") { viewModel.refresh() }
                .nativeGlassButtonStyle(prominent: true)
        }
        .padding(.top, 60)
    }

    private var emptyStateView: some View
    {
        VStack(spacing: 20)
        {
            Spacer()
            Image(systemName: "bolt.circle.fill")
                .font(.system(size: 80))
                .foregroundColor(colorStyle.resolve(.blue).opacity(0.6))

            VStack(spacing: 8)
            {
                Text("尚未绑定房间")
                    .font(.title2.bold())
                Text("绑定后可随时查看宿舍剩余电费")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            Spacer()
        }
    }

    private func infoRow(title: String, value: String, icon: String, color: Color) -> some View
    {
        HStack(spacing: 15)
        {
            Image(systemName: icon)
                .foregroundColor(color)
                .frame(width: 30)
            VStack(alignment: .leading)
            {
                Text(title).font(.caption).foregroundColor(.secondary)
                Text(value).font(.body)
            }
            Spacer()
        }
        .padding()
    }
}

// MARK: - 错误提示

enum ElectricityAlertView
{
    static func make(_ alert: ElectricityAlert) -> Alert
    {
        if let retry = alert.retry
        {
            return Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                primaryButton: .default(Text("重试"), action: retry),
                secondaryButton: .cancel(Text("好"))
            )
        }
        return Alert(
            title: Text(alert.title),
            message: Text(alert.message),
            dismissButton: .cancel(Text("好"))
        )
    }
}

// MARK: - 绑定房间 sheet

private struct ElectricityBindingSheet: View
{
    @ObservedObject var viewModel: ElectricityViewModel
    @Environment(\.colorStyle) private var colorStyle

    var body: some View
    {
        NavigationStack
        {
            VStack(spacing: 0)
            {
                Text("请选择宿舍房间号")
                    .font(.subheadline).foregroundColor(.secondary).padding(.top)

                if viewModel.buildings.isEmpty
                {
                    if viewModel.isBindingLoading
                    {
                        ProgressView("正在加载楼栋…")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    else
                    {
                        VStack(spacing: 12)
                        {
                            Text("暂未获取到楼栋列表")
                                .foregroundColor(.secondary)
                            Button("重试") { viewModel.prepareBinding() }
                                .nativeGlassButtonStyle(prominent: true)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                else
                {
                    wheelPickers
                    selectionPreview
                    Spacer()
                }
            }
            .navigationTitle("绑定房间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar
            {
                ToolbarItem(placement: .cancellationAction)
                {
                    Button("取消") { viewModel.showBindingSheet = false }
                }
                ToolbarItem(placement: .confirmationAction)
                {
                    Button("完成") { viewModel.confirmBinding() }
                        .disabled(viewModel.selectedRoomId.isEmpty || viewModel.isBindingLoading)
                }
            }
            .overlay
            {
                if viewModel.isBindingLoading, !viewModel.buildings.isEmpty
                {
                    ProgressView()
                        .padding()
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(.systemBackground)))
                        .shadow(radius: 8)
                }
            }
            .alert(item: $viewModel.bindingAlert) { alert in
                ElectricityAlertView.make(alert)
            }
        }
    }

    private var wheelPickers: some View
    {
        HStack(spacing: 0)
        {
            Picker("楼栋", selection: Binding(
                get: { viewModel.selectedBuildingId },
                set: { viewModel.selectBuilding($0) }
            ))
            {
                ForEach(viewModel.buildings) { Text($0.label).tag($0.value) }
            }
            .pickerStyle(.wheel)

            Picker("楼层", selection: Binding(
                get: { viewModel.selectedFloorId },
                set: { viewModel.selectFloor($0) }
            ))
            {
                if viewModel.floors.isEmpty { Text("-").tag("") }
                ForEach(viewModel.floors) { Text($0.label).tag($0.value) }
            }
            .pickerStyle(.wheel)

            Picker("房间", selection: Binding(
                get: { viewModel.selectedRoomId },
                set: { viewModel.selectRoom($0) }
            ))
            {
                if viewModel.rooms.isEmpty { Text("-").tag("") }
                ForEach(viewModel.rooms) { Text($0.label).tag($0.value) }
            }
            .pickerStyle(.wheel)
        }
        .frame(height: 250)
    }

    private var selectionPreview: some View
    {
        VStack(alignment: .leading, spacing: 12)
        {
            Text("当前选择").font(.caption).foregroundColor(.secondary)
            HStack
            {
                Image(systemName: "location.fill").foregroundColor(colorStyle.resolve(.blue))
                Text(viewModel.currentSelectionPath)
                    .font(.headline)
                Spacer()
            }
            .padding().background(Color(.secondarySystemGroupedBackground)).cornerRadius(12)
        }
        .padding()
    }
}

#Preview
{
    ElectricityView()
        .environmentObject(User())
}
