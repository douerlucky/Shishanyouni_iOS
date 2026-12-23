import SwiftUI

struct ClassroomView: View
{
    @EnvironmentObject var user: User
    @Environment(\.colorStyle) private var colorStyle

    @StateObject private var viewModel = ClassroomViewModel()
    @StateObject private var favoritesStore = FavoriteClassroomStore()
    private let classroomService = ClassroomAPI()

    var body: some View
    {
        ZStack(alignment: .bottom)
        {
            ZStack
            {
                Color(uiColor: .systemGroupedBackground)
                    .ignoresSafeArea()

                ClassroomMatrixView(
                    rooms: viewModel.rooms,
                    building: viewModel.query.selectedBuilding,
                    wing: viewModel.query.selectedWing,
                    floor: viewModel.query.selectedFloor,
                    favoritesStore: favoritesStore,
                    currentSiteName: viewModel.query.siteName
                )
                .blur(radius: viewModel.isLoading ? 3 : 0)

                if viewModel.isLoading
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

            BottomClassroomButtonView(viewModel: viewModel)
        }
        .navigationTitle("空教室查询")
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.large)
        .alert(item: $viewModel.alert) { alert in
            if let retry = alert.retry
            {
                return Alert(
                    title: Text(alert.title),
                    message: Text(alert.message),
                    primaryButton: .default(Text("重试"), action: retry),
                    secondaryButton: .cancel(Text("好哒"))
                )
            }
            return Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .cancel(Text("好哒"))
            )
        }
        // 日期变化（箭头 / 日期选择器）只走这一条查询路径；每次查询自带 generation（LF-7）。
        .onChange(of: viewModel.query.selectedDate) { viewModel.search() }
        .onAppear { viewModel.search() }
        // 日期变化 或 关注列表增减 时，同步刷新关注教室数据。
        .task(id: viewModel.query.dateString + "_\(favoritesStore.favorites.count)")
        {
            await favoritesStore.fetchSlots(dateStr: viewModel.query.dateString, service: classroomService)
        }
    }
}
