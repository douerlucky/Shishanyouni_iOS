import SwiftUI

struct LeaveRegionPicker: View
{
    let regions: [LeaveRegion]
    let onSelect: (_ code: String, _ name: String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View
    {
        NavigationStack
        {
            LeaveRegionLevel(regions: regions, path: [])
            { code, name in
                onSelect(code, name)
                dismiss()
            }
            .navigationTitle("选择前往地址")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar
            {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
        }
    }
}

private struct LeaveRegionLevel: View
{
    let regions: [LeaveRegion]
    let path: [String]
    let onSelect: (String, String) -> Void

    var body: some View
    {
        List(regions)
        { region in
            if region.children.isEmpty
            {
                Button(region.label) { onSelect(region.value, (path + [region.label]).joined(separator: " ")) }
            }
            else
            {
                NavigationLink(region.label)
                {
                    LeaveRegionLevel(regions: region.children, path: path + [region.label], onSelect: onSelect)
                        .navigationTitle(region.label)
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
        }
    }
}
