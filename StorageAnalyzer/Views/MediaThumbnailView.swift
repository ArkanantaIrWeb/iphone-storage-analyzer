import Photos
import SwiftUI

/// Lightweight PhotoKit thumbnail view decoupled from `ObservableObject` view models
/// with strict `onDisappear` cancellation and stale-callback guarding for zero memory leaks.
struct MediaThumbnailView: View {
    let item: MediaItem
    let targetSize: CGSize
    let cornerRadius: CGFloat
    let loadThumbnail: (MediaItem, CGSize, @escaping (UIImage?, Bool) -> Void) -> PHImageRequestID
    let cancelRequest: (PHImageRequestID) -> Void

    @State private var image: UIImage?
    @State private var activeRequestID: PHImageRequestID = PHInvalidImageRequestID
    @State private var loadedItemID: String?

    var body: some View {
        Group {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .clipped()
            } else {
                ZStack {
                    Color(UIColor.tertiarySystemFill)
                    Image(systemName: item.kind.systemImageName)
                        .font(.system(size: 18, weight: .regular))
                        .foregroundColor(.secondary)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .onAppear {
            loadIfNeeded(for: item)
        }
        .onChange(of: item.id) { _ in
            loadIfNeeded(for: item)
        }
        .onDisappear {
            cancelActiveRequest()
            loadedItemID = nil
            image = nil
        }
    }

    private func loadIfNeeded(for targetItem: MediaItem) {
        if loadedItemID == targetItem.id && image != nil {
            return
        }

        cancelActiveRequest()
        image = nil
        loadedItemID = targetItem.id

        let targetID = targetItem.id
        activeRequestID = loadThumbnail(targetItem, targetSize) { fetchedImage, isDegraded in
            // Guard against callbacks arriving after the cell was recycled or went off-screen.
            guard self.loadedItemID == targetID else { return }
            if let fetchedImage = fetchedImage {
                self.image = fetchedImage
            }
            if !isDegraded {
                self.activeRequestID = PHInvalidImageRequestID
            }
        }
    }

    private func cancelActiveRequest() {
        if activeRequestID != PHInvalidImageRequestID {
            cancelRequest(activeRequestID)
            activeRequestID = PHInvalidImageRequestID
        }
    }
}
