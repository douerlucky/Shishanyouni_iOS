import SwiftUI

struct AcademicView: View
{
    @EnvironmentObject private var user: User
    @EnvironmentObject private var iapStore: IAPStore
    @AppStorage(PreferenceKey.showCampusPassFeatures) private var showCampusPassFeatures = true
    @AppStorage(PreferenceKey.academicPage) private var page = AcademicQueryKind.exam
    @AppStorage(PreferenceKey.academicPeriod) private var period: AcademicPeriod?
    @State private var focusedID: UUID?
    @State private var showImport = false
    @State private var searchText = ""
    @State private var deletion: AcademicItem?
    @State private var actionError: String?
    @State private var manualRequest: ManualAcademicForm.Request?
    @State private var showSubscription = false
    @State private var showRecoveryConfirmation = false
    @State private var recoveryMessage: String?

    private var keyword: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var periods: [AcademicPeriod] { AcademicPeriod.options(in: user.account.studyPeriod) }

    var body: some View
    {
        let academic = user.visibleAcademic
        let scope = AcademicScope(period: period)
        let sections = academic.sections(for: page, year: period?.year, term: period?.term, search: keyword)
        // 统计与长图只受学期筛选影响，不跟随列表搜索词。
        let scopeSections = scope.sections(in: academic, kind: page)
        ScrollViewReader
        { proxy in
            ScrollView
            {
                VStack(spacing: 12) {
                    Picker("学业", selection: Binding(get: { page }, set: { page = $0; focusedID = nil }))
                    {
                        ForEach(AcademicQueryKind.allCases, id: \.self) { Text($0.title) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)

                    if let lastImport = academic.lastQuery(kind: page, year: period?.year, term: period?.term) {
                        Text("最近导入 \(lastImport.formatted(.dateTime.year().month().day().hour().minute()))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let warning = user.academicLoadWarning {
                        Label(warning, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .padding(.horizontal)
                    }

                    results(sections)
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .id(keyword)
            .id(period)
            .task(id: focusedID)
            {
                guard let focusedID else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                proxy.scrollTo(focusedID.uuidString, anchor: .center)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("学业")
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $searchText, prompt: page == .exam ? "搜索考试、课程号或考场" : "搜索课程、考试或教师")
        .onChange(of: keyword) { if !keyword.isEmpty { focusedID = nil } }
        .toolbar(.hidden, for: .tabBar)
        .toolbar
        {
            ToolbarItem(placement: .topBarTrailing) { periodMenu }
            ToolbarItemGroup(placement: .topBarTrailing)
            {
                AcademicToolbar(
                    kind: page, sections: scopeSections, scope: scope,
                    showSubscription: $showSubscription
                )

                Menu("添加\(page.title)", systemImage: "plus")
                {
                    Button("从学校导入", systemImage: "building.columns") { showImport = true }
                    if showCampusPassFeatures
                    {
                        let icon = iapStore.hasActiveSubscription ? "square.and.pencil" : "lock.fill"
                        Button("手动添加", systemImage: icon) {
                            openManual()
                        }
                    }
                }
                .accessibilityLabel("添加\(page.title)")
            }
        }
        .navigationDestination(isPresented: $showSubscription) { SubscriptionView() }
        .onChange(of: user.account.studyPeriod, initial: true) { _, study in
            if let period, !study.contains(year: period.year, term: period.term) { self.period = nil }
        }
        .sheet(item: $manualRequest)
        { request in
            ManualAcademicForm(request: request)
            { id, savedPeriod in
                searchText = ""
                if period != nil { period = savedPeriod }
                page = request.kind
                focusedID = id
            }
        }
        .sheet(isPresented: $showImport) {
            OneTimeImportSheet(account: user.account.school_id)
        }
        .alert("删除这条\(page.title)？", isPresented: Binding(
            get: { deletion != nil }, set: { if !$0 { deletion = nil } }
        ), presenting: deletion) { item in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                do {
                    try user.deleteAcademicItem(item, username: user.account.school_id)
                    if focusedID == item.record.id { focusedID = nil }
                } catch { actionError = error.localizedDescription }
            }
        } message: { item in
            Text(deletionMessage(item))
        }
        .alert("操作失败", isPresented: Binding(
            get: { actionError != nil }, set: { if !$0 { actionError = nil } }
        )) { Button("好的", role: .cancel) {} } message: { Text(actionError ?? "") }
        .onChange(of: user.account.school_id) {
            searchText = ""
            showImport = false
            manualRequest = nil
            deletion = nil
            focusedID = nil
            recoveryMessage = nil
            showRecoveryConfirmation = false
        }
        .confirmationDialog("尝试从旧版缓存找回？", isPresented: $showRecoveryConfirmation, titleVisibility: .visible) {
            Button("备份损坏数据并找回") { recoveryMessage = user.recoverAcademic() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会先备份当前无法读取的原始数据，再移除损坏档案并重新读取旧版缓存。若没有可用的旧版缓存，本地学业档案会被重置，需要重新从学校导入。")
        }
        .alert("找回结果", isPresented: Binding(
            get: { recoveryMessage != nil }, set: { if !$0 { recoveryMessage = nil } }
        )) {
            Button("好的", role: .cancel) {}
        } message: {
            Text(recoveryMessage ?? "")
        }
    }

    private var periodMenu: some View
    {
        Menu(period?.title ?? "全部学期")
        {
            Picker("学期", selection: Binding(get: { period }, set: { period = $0; focusedID = nil }))
            {
                Text("全部学期").tag(AcademicPeriod?.none)
                let current = AcademicPeriod.current()
                ForEach(periods, id: \.self) { item in
                    Text(item == current ? "本学期" : item.title).tag(Optional(item))
                }
            }
            .pickerStyle(.inline)
        }
        .menuIndicator(.visible)
        .accessibilityLabel("筛选学期")
        .accessibilityValue(period?.title ?? "全部学期")
    }

    @ViewBuilder
    private func results(_ sections: [AcademicSection]) -> some View
    {
        if user.academicLoadError != nil {
            academicLoadFailure
        } else if sections.isEmpty {
            if keyword.isEmpty { emptyState }
            else { ContentUnavailableView.search(text: keyword) }
        } else if page == .exam {
            examResults(sections)
        } else {
            GradeResults(sections: sections, grouped: period == nil, actionError: $actionError,
                         focusedID: focusedID, searching: !keyword.isEmpty) { record in
                recordActions(.grade(record))
            }
        }
    }

    private func examResults(_ sections: [AcademicSection]) -> some View
    {
        // 顶部只引用原场次，学期计数、搜索和导出仍使用完整且不重复的分组。
        let pinned = sections.flatMap { $0.examRows(pinnedOnly: true) }
        return VStack(alignment: .leading, spacing: 12) {
            if keyword.isEmpty, !pinned.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("已置顶", systemImage: "pin.fill").font(.headline)
                    ForEach(pinned) { row in
                        examCard(row).id("pinned-\(row.id)")
                    }
                }
                .padding(.horizontal, 16)
            }
            AcademicSections(sections: sections, kind: .exam, grouped: period == nil,
                             focusedID: focusedID, expandAll: !keyword.isEmpty) { section in
                LazyVStack(spacing: 10) {
                    ForEach(section.examRows()) { row in
                        examCard(row).id(row.record.kind == .other ? row.record.id.uuidString : row.id)
                    }
                }
            }
        }
    }

    private func examCard(_ row: AcademicSection.ExamRow) -> some View
    {
        ExamCard(exam: row.exam, start: row.start, grade: row.record.grade) {
            searchText = ""
            focusedID = row.record.id
            page = .grade
        }
        .academicCard(padding: 13)
        .contextMenu { recordActions(.exam(row.record, row.exam)) }
    }

    @ViewBuilder
    private func recordActions(_ item: AcademicItem) -> some View
    {
        let record = item.record
        Button(item.isPinned ? "取消置顶" : "置顶", systemImage: item.isPinned ? "pin.slash" : "pin") {
            do {
                try user.setPinned(!item.isPinned, for: item, username: user.account.school_id)
            } catch { actionError = error.localizedDescription }
        }
        if record.kind == .course {
            Section("学校记录不可编辑") {
                Button("删除本地记录", systemImage: "trash", role: .destructive) { deletion = item }
            }
        } else {
            if showCampusPassFeatures {
                Button("编辑", systemImage: iapStore.hasActiveSubscription ? "pencil" : "lock.fill") {
                    openManual(record)
                }
            }
            Button("删除", systemImage: "trash", role: .destructive) { deletion = item }
        }
    }

    private func deletionMessage(_ item: AcademicItem) -> String
    {
        let message: String
        switch item {
        case .exam(_, let exam):
            message = "只删除「\(exam.kcmc)」\(exam.examDate) 的\(exam.type)，保留其他场次和成绩。"
        case .grade(let record):
            message = "只删除「\(record.name)」的成绩和组成，保留考试安排。"
        }
        return message + (item.record.kind == .course ? "学校数据不受影响，可重新导入。" : "删除后无法恢复。")
    }

    private var emptyState: some View
    {
        ContentUnavailableView
        {
            Label(page == .exam ? "暂无考试安排" : "暂无成绩", systemImage: page == .exam ? "calendar" : "graduationcap")
        } actions: {
            Button("从学校导入") { showImport = true }
                .buttonStyle(.borderedProminent)
        }
    }

    /// 读失败不能被当成「暂无成绩」。保留重试入口，并提供备份损坏数据后的旧版缓存找回。
    private var academicLoadFailure: some View
    {
        ContentUnavailableView
        {
            Label("本地学业数据读取失败", systemImage: "exclamationmark.triangle")
        } description: {
            Text("原有的学业记录仍保存在本机，没有被覆盖。请先重试；如果仍然失败，可以尝试从旧版缓存找回。")
        } actions: {
            Button("重试") { user.retryLoadAcademic() }
                .buttonStyle(.borderedProminent)
            Button("尝试从旧版缓存找回") { showRecoveryConfirmation = true }
        }
    }

    private func openManual(_ record: AcademicRecord? = nil)
    {
        guard iapStore.hasActiveSubscription else { showSubscription = true; return }
        guard let selected = record?.period ?? period ?? periods.first else { return }
        manualRequest = ManualAcademicForm.Request(kind: page, period: selected, record: record,
                                                   account: user.account.school_id)
    }
}
