import SwiftUI

struct SchoolGISView: View
{
    var body: some View
    {
        CampusWebView(urlString: SchoolDirectAPI.campusMapURL)
            .navigationTitle("校园地图")
            .toolbar(.hidden, for: .tabBar)
            .navigationBarTitleDisplayMode(.inline)
            .ignoresSafeArea(edges: .bottom)
    }
}

#Preview
{
    SchoolGISView()
}
