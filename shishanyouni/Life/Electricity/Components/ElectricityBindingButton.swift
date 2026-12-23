import SwiftUI

struct ElectricityBindingButton: View
{
    var prepareBinding: () -> Void
    var savedRoomId: String
    var savedRoomName: String = ""

    var body: some View
    {
        VStack(spacing: 6)
        {
            HStack(spacing: 20)
            {
                LiquidGlassCapsuleButton(
                    title: savedRoomId.isEmpty ? "绑定房间" : "重新绑定",
                    tint: savedRoomId.isEmpty ? appActionBlue : .red,
                    action: prepareBinding
                )
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 20)
            .glassBackground(cornerRadius: 64)
            .padding(.horizontal, 20)

            if !savedRoomId.isEmpty, !savedRoomName.isEmpty
            {
                Text("已绑定：\(savedRoomName)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.bottom, 30) // 距离底部安全区域的距离
    }
}

#Preview
{
    ElectricityView()
        .environmentObject(User())
}
