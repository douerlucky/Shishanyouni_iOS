import SwiftUI

/// 打开学校提供的充电桩查询网页，不使用校园账号。
struct WheresElectronicView: View
{
    var body: some View
    {
        CampusWebView(urlString: SchoolDirectAPI.chargingStationURL)
            .navigationTitle("充电桩在哪儿")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
    }
}
