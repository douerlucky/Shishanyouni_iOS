import SwiftUI

/// 考试与成绩均按入学年、学制和日期提供已开始的学期。
struct AcademicImportPicker: View
{
    @EnvironmentObject private var user: User
    @Binding var selection: AcademicImportRange
    @State private var showPicker = false
    @State private var draft = AcademicImportRange()

    private var study: StudyPeriod { user.account.studyPeriod }

    private var terms: [Int]
    {
        guard let year = draft.year else { return [] }
        return study.terms(in: year)
    }

    var body: some View
    {
        Button {
            draft = selection
            showPicker = true
        } label: {
            LabeledContent("导入学年学期") {
                HStack(spacing: 5) {
                    Text(selection.title)
                    Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
                }
                .foregroundStyle(.tint)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showPicker)
        {
            VStack(spacing: 16)
            {
                Text("选择导入范围")
                    .font(.headline)
                    .padding(.top)
                HStack(spacing: 0)
                {
                    Picker("学年", selection: Binding(get: { draft.year }, set: { draft.selectYear($0, in: study) }))
                    {
                        Text("全部学期").tag(Int?.none)
                        ForEach(study.years, id: \.self) { year in
                            Text("\(String(year))–\(String(year + 1)) 学年").tag(Optional(year))
                        }
                    }
                    .pickerStyle(.wheel)
                    if draft.year != nil
                    {
                        Picker("学期", selection: $draft.term)
                        {
                            if terms.count > 1 { Text("全学年").tag(Int?.none) }
                            ForEach(terms, id: \.self) { term in
                                Text(term == 1 ? "第一学期" : "第二学期").tag(Optional(term))
                            }
                        }
                        .pickerStyle(.wheel)
                        .disabled(terms.count == 1)
                    }
                }
                if draft.year == nil
                {
                    let count = AcademicPeriod.options(in: study).count
                    Text("将依次查询已开始的 \(count) 个学期")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                AcceptButton("确定") {
                    selection = draft
                    showPicker = false
                }
                .padding(.horizontal, 25)
                .padding(.bottom)
            }
            .presentationDetents([.height(370)])
        }
    }
}
