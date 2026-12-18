import SwiftUI

struct SchoolBusView: View
{
    var body: some View
    {
        CampusWebView(urlString: SchoolDirectAPI.campusBusURL)
            .navigationTitle("校车查询")
            .toolbar(.hidden, for: .tabBar)
            .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview
{
    SchoolBusView()
}
