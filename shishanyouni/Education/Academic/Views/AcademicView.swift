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

    private var keyword: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var periods: [AcademicPeriod] { AcademicPeriod.options(in: user.account.studyPeriod) }

    var body: some View
    {
        let academic = user.visibleAcademic
        let sections = academic.sections(for: page, year: period?.year, term: period?.term, search: keyword)
        VStack(spacing: 12)
        {
            Picker("学业", selection: Binding(get: { page }, set: { page = $0; focusedID = nil }))
            {
                ForEach(AcademicQueryKind.allCases, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            results(sections, lastImport: academic.lastQuery(kind: page, year: period?.year, term: period?.term))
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
                    kind: page, sections: sections,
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
        }
    }

    private var periodMenu: some View
    {
        Menu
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
        } label: {
            HStack(spacing: 4) {
                Text(period?.title ?? "全部学期")
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
            }
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .accessibilityLabel("筛选学期")
        .accessibilityValue(period?.title ?? "全部学期")
    }

    private func results(_ sections: [AcademicSection], lastImport: Date?) -> some View
    {
        ScrollViewReader
        { proxy in
            ScrollView
            {
                VStack(spacing: 12) {
                    if let lastImport {
                        Text("最近导入 \(lastImport.formatted(.dateTime.year().month().day().hour().minute()))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if sections.isEmpty {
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
        .id(page)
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

    private func openManual(_ record: AcademicRecord? = nil)
    {
        guard iapStore.hasActiveSubscription else { showSubscription = true; return }
        guard let selected = record?.period ?? period ?? periods.first else { return }
        manualRequest = ManualAcademicForm.Request(kind: page, period: selected, record: record,
                                                   account: user.account.school_id)
    }
}
