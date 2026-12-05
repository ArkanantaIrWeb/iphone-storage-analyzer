import SwiftUI

/// Root container enforcing iOS 15.0 `NavigationView` stack navigation and authorization routing.
struct ContentView: View {
    @ObservedObject var viewModel: GalleryViewModel

    var body: some View {
        NavigationView {
            Group {
                if viewModel.authorizationState.canAccessLibrary {
                    GalleryView(viewModel: viewModel)
                } else {
                    PermissionView(
                        authorizationState: viewModel.authorizationState,
                        onRequestAccess: viewModel.requestAuthorization,
                        onOpenSettings: viewModel.openAppSettings
                    )
                }
            }
        }
        .navigationViewStyle(.stack)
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
