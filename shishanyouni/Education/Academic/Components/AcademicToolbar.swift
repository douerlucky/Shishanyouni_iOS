import SwiftUI

/// 学业总览的分析和下载按钮。
struct AcademicToolbar: View
{
    let kind: AcademicQueryKind
    let sections: [AcademicSection]
    @Binding var showSubscription: Bool

    @EnvironmentObject private var iapStore: IAPStore
    @AppStorage(PreferenceKey.showCampusPassFeatures) private var showCampusPassFeatures = true
    @State private var isExporting = false
    @State private var showResult = false
    @State private var exportError: String?

    var body: some View
    {
        if showCampusPassFeatures, !sections.isEmpty
        {
            if kind == .grade
            {
                let selected = sections.compactMap(\.selectedGrades)
                if sections.contains(where: { !$0.courseGrades.isEmpty })
                {
                    NavigationLink {
                        GPAnalysisView(sections: selected)
                    } label: {
                        Label("分析", systemImage: "chart.bar.xaxis.ascending")
                            .labelStyle(.titleAndIcon)
                    }
                    .disabled(selected.allSatisfy { $0.courseGrades.isEmpty })
                }
                downloadButton("下载成绩", sections: selected)
                    .disabled(selected.isEmpty)
            }
            else if kind == .exam
            {
                downloadButton("下载考试安排", sections: sections)
            }
        }
    }

    private func downloadButton(_ title: LocalizedStringKey, sections: [AcademicSection]) -> some View
    {
        Button(title, systemImage: "square.and.arrow.down") {
            download(sections)
        }
        .disabled(isExporting)
        .alert(exportError == nil ? "保存成功" : "保存失败", isPresented: $showResult) {
            Button("好的", role: .cancel) {}
        } message: {
            Text(exportError ?? "已保存到相册")
        }
    }

    private func download(_ sections: [AcademicSection])
    {
        guard iapStore.hasActiveSubscription else { showSubscription = true; return }
        guard !isExporting else { return }
        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                try await exportAcademicImage(kind: kind, sections: sections)
                exportError = nil
            } catch {
                exportError = error.localizedDescription
            }
            UINotificationFeedbackGenerator().notificationOccurred(exportError == nil ? .success : .error)
            showResult = true
        }
    }
}
