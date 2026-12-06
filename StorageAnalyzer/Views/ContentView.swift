import SwiftUI

/// Root container enforcing iOS 15.0 authorization routing and the 3-tab Apple HIG architecture.
struct ContentView: View {
    @ObservedObject var viewModel: GalleryViewModel

    var body: some View {
        Group {
            if viewModel.authorizationState.canAccessLibrary {
                TabView(selection: $viewModel.selectedTab) {
                    NavigationView {
                        SummaryCockpitView(viewModel: viewModel)
                    }
                    .navigationViewStyle(.stack)
                    .tabItem {
                        Label(L10n.tr("tab.summary"), systemImage: "chart.pie.fill")
                    }
                    .tag(AppTab.summary)

                    NavigationView {
                        GalleryView(viewModel: viewModel)
                    }
                    .navigationViewStyle(.stack)
                    .tabItem {
                        Label(L10n.tr("tab.explore"), systemImage: "photo.on.rectangle.angled")
                    }
                    .tag(AppTab.explore)

                    NavigationView {
                        SwipeTriageView(viewModel: viewModel)
                    }
                    .navigationViewStyle(.stack)
                    .tabItem {
                        Label(L10n.tr("tab.swipe"), systemImage: "rectangle.stack.fill")
                    }
                    .tag(AppTab.swipe)
                }
                .id(viewModel.appLanguage)
            } else {
                NavigationView {
                    PermissionView(
                        authorizationState: viewModel.authorizationState,
                        onRequestAccess: viewModel.requestAuthorization,
                        onOpenSettings: viewModel.openAppSettings
                    )
                }
                .navigationViewStyle(.stack)
                .id(viewModel.appLanguage)
            }
        }
        .onAppear {
            viewModel.onAppear()
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView(viewModel: GalleryViewModel())
    }
}
