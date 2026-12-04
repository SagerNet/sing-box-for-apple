import SwiftUI

func NavigationDestinationCompat(isPresented: Binding<Bool>, @ViewBuilder destination: () -> some View) -> some View {
    NavigationLink(
        destination: Group {
            #if os(iOS)
                destination()
                    .environment(\.tabBottomInset, 0)
            #else
                destination()
            #endif
        },
        isActive: isPresented,
        label: {
            EmptyView()
        }
    )
}
