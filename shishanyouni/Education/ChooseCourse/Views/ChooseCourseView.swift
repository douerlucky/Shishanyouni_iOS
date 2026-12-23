import SwiftUI
import UIKit

/// 选课页：只负责渲染 `ChooseCourseModel` 的状态并把用户意图转给它。
/// 目录加载、分页、教学班准备、选课/退选、unknown 回查、登录与 MFA 等状态机
/// 都收拢在 `ChooseCourseModel`（@MainActor @Observable）中。
struct ChooseCourseView: View
{
    @EnvironmentObject var user: User
    @EnvironmentObject var iapStore: IAPStore
    @Environment(\.scenePhase) private var scenePhase

    @State private var model = ChooseCourseModel()

    var body: some View
    {
        Group
        {
            if iapStore.hasActiveSubscription
            {
                courseSelectionContent
            }
            else
            {
                // 首页入口之外的跳转也必须经过这里，避免直接导航绕过校园通行证。
                SubscriptionView()
            }
        }
    }

    /// 订阅有效时才创建课程目录和教务请求流程，未开通时不会偷偷读取选课数据。
    private var courseSelectionContent: some View
    {
        @Bindable var model = model
        return ZStack
        {
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea()

            List
            {
                Text("本功能还在测试阶段，不能代替教务系统进行选课。请以教务系统显示的信息为准；因没选上、错选或漏选造成的一切后果，开发者不承担责任。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 2, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                CourseCatalogView(
                    category: $model.catalogCategory,
                    semester: model.semester,
                    overview: model.catalogOverview,
                    appliedSearchText: model.appliedCatalogSearch,
                    courses: model.catalogCourses,
                    isLoading: model.isLoadingCatalog,
                    isLoadingMore: model.isLoadingMoreCatalog,
                    hasMore: model.catalogHasMore,
                    errorMessage: model.catalogError,
                    loadMoreError: model.catalogLoadMoreError,
                    expandedCourseKey: model.expandedCourseKey,
                    expandedTeachingClasses: model.expandedTeachingClasses,
                    expandingCourseKey: model.expandingCourseKey,
                    expandedCourseError: model.expandedCourseError,
                    onRetry: { Task { await model.reloadCatalog() } },
                    onReachEnd: { model.loadMoreCatalog() },
                    onToggleExpansion: { model.toggleCourseExpansion($0) },
                    onRetryExpansion: { model.retryCourseExpansion($0) },
                    onSelectTeachingClass: { model.beginSelection($0) },
                    selectedCourseFor: { model.selectedCourse(for: $0) },
                    otherSelectedCourseFor: { model.otherSelectedCourse(for: $0) },
                    onRequestDrop: { model.requestDropConfirmation($0) }
                )
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable { await model.reloadCatalog() }
            .disabled(model.isMutatingCourse || model.isPreparingSelection)

            if let overlayMessage = model.loadingOverlayMessage
            {
                CourseCenteredLoadingOverlay(message: overlayMessage)
            }
        }
        .navigationTitle("选课")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $model.catalogSearchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "搜索课程名称或课程号"
        )
        .onSubmit(of: .search)
        {
            model.submitCatalogSearch()
        }
        .onChange(of: model.catalogSearchText)
        { _, newValue in
            // 系统搜索框点清除后立即恢复该分类的完整目录，不保留已经提交的旧关键词。
            if newValue.isEmpty, !model.appliedCatalogSearch.isEmpty
            {
                model.clearCatalogSearch()
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .toolbar
        {
            ToolbarItemGroup(placement: .topBarTrailing)
            {
                NavigationLink
                {
                    CourseAvailabilityOverviewView(
                        courses: model.selectedCourses,
                        semester: model.semester,
                        supplementarySchedules: model.unmatchedSelectedCourseSchedules
                    )
                }
                label:
                {
                    Image(systemName: "calendar.badge.clock")
                }
                .disabled(model.selectedCourses.isEmpty || model.isLoadingSelectedCourses)
                .accessibilityLabel("空闲度概览")

                Button
                {
                    // 已选页自己的 .task 会用当前 catalogCookie 刷新；这里不再另起一次读取，
                    // 避免“按钮 + .task”双触发（AC-7）。
                    model.showSelectedCourses = true
                } label: {
                    Image(systemName: "rectangle.stack.fill")
                }
                .disabled(model.isMutatingCourse || model.isPreparingSelection)
                .accessibilityLabel("已选科目")
            }
        }
        .task
        {
            await model.onAppear(
                schoolID: user.account.school_id,
                encryptedPasswordSchool: user.account.encryptedPasswordSchool
            )
        }
        .onChange(of: user.account.school_id)
        { _, newValue in
            _ = model.accountDidChange(
                schoolID: newValue,
                encryptedPasswordSchool: user.account.encryptedPasswordSchool
            )
        }
        .onChange(of: model.catalogCategory)
        { _, _ in
            model.categoryDidChange()
        }
        .onChange(of: user.account.encryptedPasswordSchool)
        { _, newValue in
            model.encryptedPasswordDidChange(newValue)
        }
        .onChange(of: scenePhase)
        { _, newPhase in
            // 回到前台时只重拉展示元数据（截止时间、轮次），不动目录与展开态。
            guard newPhase == .active else { return }
            Task { await model.refreshOverviewAfterForeground() }
        }
        .navigationDestination(isPresented: $model.showSelectedCourses)
        {
            SelectedCourseListScreen(
                courses: model.selectedCourses,
                unmatchedSchedules: model.unmatchedSelectedCourseSchedules,
                semester: model.semester,
                overview: model.selectedCourseOverview,
                isLoading: model.isLoadingSelectedCourses,
                isMutating: model.isMutatingCourse,
                errorMessage: model.selectedCoursesError,
                onRetry: { Task { await model.loadSelectedCourses(cookie: model.catalogCookie) } },
                onRefresh: { await model.loadSelectedCourses(cookie: model.catalogCookie) },
                onDrop: { model.requestDropConfirmation($0) }
            )
        }
        .sheet(item: $model.parentSelectionState, onDismiss: model.submitPendingSelectionAfterParentSheet)
        { state in
            ParentCoursePickerSheet(
                course: state.course,
                parentClasses: state.parentClasses,
                onSelect: { model.didSelectParentClass($0) }
            )
        }
        .sheet(item: $model.childSelectionState, onDismiss: model.submitPendingSelectionAfterChildSheet)
        { state in
            ChildCoursePickerSheet(
                course: state.course,
                childClasses: state.childClasses,
                onSelect: { model.didSelectChildClass($0) }
            )
        }
        .sheet(isPresented: $model.showMFASheet)
        {
            MFACodeInputSheet(
                maskedPhone: model.mfaMaskedPhone,
                code: $model.mfaCode,
                onSendCode: $model.mfaSendCodeAction,
                onCancel: { model.resolveMFACode(nil) },
                onConfirm: { model.resolveMFACode(model.mfaCode) }
            )
        }
        .alert(item: $model.activeAlert, content: alertContent)
    }

    private func alertContent(_ alert: CourseActionAlert) -> Alert
    {
        switch alert
        {
        case let .confirmation(item):
            switch item.action
            {
            case let .drop(course):
                return Alert(
                    title: Text("确认退选一次"),
                    message: Text("将向教务系统提交一次退选请求：\n\n\(course.courseName)\n\(course.displayTeachingClassName ?? "")\n\n退选会立即影响课表，且不会自动重复提交。"),
                    primaryButton: .cancel(Text("取消")),
                    secondaryButton: .destructive(Text("确认退选"), action: {
                        ChooseCourseDebug.info("用户在确认框确认退选")
                        Task { await model.submitDrop(course) }
                    })
                )
            }
        case let .feedback(item):
            if let followUp = item.followUp
            {
                // unknown 回查后仍未确认：让用户直接再核验一次（只读，不重发写请求）。
                return Alert(
                    title: Text(item.title),
                    message: Text(item.message),
                    primaryButton: .default(Text("重新核验"), action: {
                        Task { await model.performFeedbackFollowUp(followUp) }
                    }),
                    secondaryButton: .cancel(Text("知道了"))
                )
            }
            return Alert(
                title: Text(item.title),
                message: Text(item.message),
                dismissButton: .default(Text("知道了"))
            )
        }
    }
}
