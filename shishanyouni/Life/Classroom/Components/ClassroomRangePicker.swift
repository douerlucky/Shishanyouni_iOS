import SwiftUI

// MARK: - 教室位置选择器

struct ClassroomRangePicker: View
{
    @Environment(\.dismiss) var dismiss

    @Binding var query: ClassroomQuery

    var body: some View
    {
        NavigationView
        {
            VStack(spacing: 20)
            {
                Text("教室位置")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, 20)

                HStack(spacing: 0)
                {
                    Picker("教学楼", selection: $query.selectedBuilding)
                    {
                        ForEach(ClassroomQuery.buildings, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.wheel)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .onChange(of: query.selectedBuilding) { query.validateLocation() }

                    let wingDisabled = query.availableWings.count == 1

                    Picker("栋号", selection: $query.selectedWing)
                    {
                        ForEach(query.availableWings, id: \.self)
                        { wing in
                            Text(wing == "无" ? "不分栋" : "\(wing)栋").tag(wing)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(width: 80)
                    .clipped()
                    .onChange(of: query.selectedWing) { query.validateLocation() }
                    .opacity(wingDisabled ? 0.3 : 1.0)
                    .disabled(wingDisabled)

                    Picker("楼层", selection: $query.selectedFloor)
                    {
                        ForEach(1 ... query.maxFloor, id: \.self) { Text("\($0) 楼").tag($0) }
                    }
                    .pickerStyle(.wheel)
                    .frame(width: 80)
                    .clipped()
                }
                .padding(.horizontal, 10)

                Spacer()
            }
            .navigationTitle("教学楼过滤")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar
            {
                ToolbarItem(placement: .confirmationAction)
                {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.height(300), .medium])
    }
}
