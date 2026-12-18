import SwiftUI

struct HomeStackScrollEdgeEffect: ViewModifier
{
    func body(content: Content) -> some View
    {
        if #available(iOS 26.0, *)
        {
            content.scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
        }
        else
        {
            content
        }
    }
}
