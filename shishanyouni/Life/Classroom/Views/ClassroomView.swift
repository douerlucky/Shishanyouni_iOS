import SwiftUI

struct ClassroomView: View
{
    @EnvironmentObject var user: User
    @Environment(\.colorStyle) private var colorStyle

    @State private var rooms: [RoomStatus] = []
    @State private var isLoading = false

    @State private var showAlert = false
    @State private var alertMessage = ""
    @State private var alertTitle = ""
    @State private var errorRetryAction: (() -> Void)?

    @State private var query = ClassroomQuery.withSavedLocation()

    let classroomService = ClassroomAPI()

    /// 关注教室全局 Store
    @StateObject private var favoritesStore = FavoriteClassroomStore()

    var body: some View
    {
        ZStack(alignment: .bottom)
        {
            ZStack
            {
                Color(uiColor: .systemGroupedBackground)
                    .ignoresSafeArea()

                ClassroomMatrixView(
                    rooms: rooms,
                    building: query.selectedBuilding,
                    wing: query.selectedWing,
                    floor: query.selectedFloor,
                    favoritesStore: favoritesStore,
                    currentSiteName: query.siteName
                )
                .blur(radius: isLoading ? 3 : 0)

                if isLoading
                {
                    VStack(spacing: 15)
                    {
                        ProgressView()
                            .scaleEffect(1.5)
                            .tint(colorStyle.resolve(appActionBlue))
                        Text("正在查询...")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .frame(width: 180, height: 120)
                    .background(Color(uiColor: .secondarySystemGroupedBackground))
                    .cornerRadius(16)
                    .shadow(radius: 10)
                }
            }

            BottomClassroomButtonView(
                isLoading: $isLoading,
                rooms: $rooms,
                showAlert: $showAlert,
                alertTitle: $alertTitle,
                alertMessage: $alertMessage,
                errorRetryAction: $errorRetryAction,
                query: $query,
                classroomService: classroomService
            )
        }
        .navigationTitle("空教室查询")
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.large)
        .alert(alertTitle, isPresented: $showAlert)
        {
            Button("重试") { errorRetryAction?() }
            Button("好哒", role: .cancel) { }
        } message: {
            Text(alertMessage)
        }
        // 日期变化 或 关注列表增减 时，同步刷新关注教室数据
        // 用 dateString + favorites.count 组合作为 task id，任意一个变化都会重新触发
        .task(id: query.dateString + "_\(favoritesStore.favorites.count)")
        {
            await favoritesStore.fetchSlots(dateStr: query.dateString, service: classroomService)
        }
    }
}
