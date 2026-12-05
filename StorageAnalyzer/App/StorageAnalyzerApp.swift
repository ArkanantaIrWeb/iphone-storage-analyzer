import SwiftUI

@main
struct StorageAnalyzerApp: App {
    @StateObject private var galleryViewModel = GalleryViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: galleryViewModel)
                .onReceive(
                    NotificationCenter.default.publisher(
                        for: UIApplication.willEnterForegroundNotification
                    )
                ) { _ in
                    galleryViewModel.refreshAuthorization(autoScanIfAuthorized: true)
                }
        }
    }
}
