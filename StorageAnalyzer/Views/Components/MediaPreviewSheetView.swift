import AVKit
import Photos
import PhotosUI
import SwiftUI

/// Full-screen media inspection modal supporting zoomable photos, genuine `PHLivePhotoView` playback,
/// native `AVPlayer` video playback, vertical swipe-down dismiss, HEVC video compression entry, and exact metadata.
struct MediaPreviewSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var viewModel: GalleryViewModel

    @State private var currentItem: MediaItem
    @State private var fullImage: UIImage?
    @State private var livePhoto: PHLivePhoto?
    @State private var livePhotoPlaybackNonce = 0
    @State private var player: AVPlayer?
    @State private var metadata: MediaInspectionMetadata?
    @State private var activeRequestID: PHImageRequestID = PHInvalidImageRequestID
    @State private var downloadProgress: Double?
    @State private var isLoadingMedia = true
    @State private var loadFailed = false
    @State private var isShowingMetadata = true
    @State private var isShowingCompressor = false
    @State private var dismissDragOffsetY: CGFloat = 0

    init(viewModel: GalleryViewModel, item: MediaItem) {
        self.viewModel = viewModel
        _currentItem = State(initialValue: item)
    }

    private var isVideoKind: Bool {
        currentItem.kind == .video || currentItem.kind == .screenRecording
    }

    private var isLivePhotoKind: Bool {
        currentItem.kind == .livePhoto
    }

    private var canCompressVideo: Bool {
        isVideoKind && currentItem.fileSize > QuickCleanupStats.compressibleVideoThresholdBytes
    }

    private var isSelected: Bool {
        viewModel.isSelected(currentItem)
    }

    private var currentIndex: Int? {
        viewModel.filteredItems.firstIndex(where: { $0.id == currentItem.id })
    }

    private var canGoPrevious: Bool {
        guard let index = currentIndex else { return false }
        return index > 0
    }

    private var canGoNext: Bool {
        guard let index = currentIndex else { return false }
        return index + 1 < viewModel.filteredItems.count
    }

    var body: some View {
        let dragProgress = min(1.0, max(0.0, dismissDragOffsetY / 240.0))

        return ZStack {
            Color.black
                .opacity(1.0 - (0.55 * dragProgress))
                .ignoresSafeArea()

            mediaContentView
                .ignoresSafeArea(edges: isVideoKind ? [] : .all)
                .offset(y: dismissDragOffsetY)
                .scaleEffect(reduceMotion ? 1.0 : (1.0 - (0.12 * dragProgress)))

            VStack(spacing: 0) {
                topBar
                Spacer()
                bottomInspectionPanel
            }
            .opacity(max(0.0, 1.0 - (dragProgress * 1.4)))
        }
        .preferredColorScheme(.dark)
        .simultaneousGesture(verticalSwipeDismissGesture)
        .sheet(isPresented: $isShowingCompressor) {
            VideoCompressorView(viewModel: viewModel, initialItem: currentItem)
        }
        .onAppear {
            loadMediaAndMetadata(for: currentItem)
        }
        .onChange(of: currentItem.id) { _ in
            cleanupResources()
            loadMediaAndMetadata(for: currentItem)
        }
        .onDisappear {
            cleanupResources()
        }
        .onChange(of: viewModel.items.count) { _ in
            if !viewModel.items.contains(where: { $0.id == currentItem.id }) {
                dismiss()
            }
        }
    }

    private var verticalSwipeDismissGesture: some Gesture {
        DragGesture(minimumDistance: 22)
            .onChanged { value in
                guard value.translation.height > 0,
                      abs(value.translation.height) > abs(value.translation.width) * 1.35 else {
                    return
                }
                dismissDragOffsetY = value.translation.height
            }
            .onEnded { value in
                guard dismissDragOffsetY > 0 else { return }
                if value.translation.height > 110 || value.predictedEndTranslation.height > 200 {
                    dismiss()
                } else {
                    let spring: Animation? = reduceMotion
                        ? nil
                        : .interpolatingSpring(stiffness: 320, damping: 26)
                    withAnimation(spring) {
                        dismissDragOffsetY = 0
                    }
                }
            }
    }

    // MARK: - Media Viewport

    @ViewBuilder
    private var mediaContentView: some View {
        if isVideoKind {
            if let player = player {
                VideoPlayer(player: player)
            } else {
                loadingPlaceholder
            }
        } else if isLivePhotoKind {
            if let livePhoto = livePhoto {
                LivePhotoPlayerView(livePhoto: livePhoto, playbackTrigger: livePhotoPlaybackNonce)
            } else {
                loadingPlaceholder
            }
        } else {
            if let fullImage = fullImage {
                ZoomableImageView(image: fullImage)
            } else {
                loadingPlaceholder
            }
        }
    }

    private var loadingPlaceholder: some View {
        VStack(spacing: 12) {
            if loadFailed {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 30))
                    .foregroundColor(.orange)

                Text(L10n.tr("preview.load_failed"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.9))
                    .multilineTextAlignment(.center)

                Button {
                    loadMediaAndMetadata(for: currentItem)
                } label: {
                    Text(L10n.tr("action.retry"))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.blue))
                }
                .buttonStyle(.plain)
            } else {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(1.15)

                if let progress = downloadProgress, progress < 1.0 {
                    Text(L10n.format("preview.downloading_icloud", Int((progress * 100).rounded())))
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundColor(.white.opacity(0.85))
                } else if isLoadingMedia {
                    Text(
                        isVideoKind
                            ? L10n.tr("preview.loading_video")
                            : (isLivePhotoKind ? L10n.tr("preview.loading_live") : L10n.tr("preview.loading_photo"))
                    )
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.75))
                }
            }
        }
        .padding(18)
        .frame(maxWidth: 260)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Top Controls

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(.ultraThinMaterial)
                    .clipShape(Circle())
            }
            .accessibilityLabel(L10n.tr("preview.a11y.close"))

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: currentItem.kind.systemImageName)
                    .font(.system(size: 12, weight: .semibold))
                Text(currentItem.kind.displayName)
                    .font(.system(size: 13, weight: .semibold))

                if let index = currentIndex {
                    Text("· \(index + 1)/\(viewModel.filteredItems.count)")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundColor(.white.opacity(0.75))
                }
            }
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())

            Spacer()

            HStack(spacing: 8) {
                if isLivePhotoKind && livePhoto != nil {
                    Button {
                        Haptics.selectionChanged()
                        livePhotoPlaybackNonce &+= 1
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "livephoto")
                                .font(.system(size: 13, weight: .semibold))
                            Text(L10n.tr("preview.live_button"))
                                .font(.system(size: 12, weight: .bold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                    }
                    .accessibilityLabel(L10n.tr("preview.a11y.play_live"))
                }

                if canCompressVideo {
                    Button {
                        player?.pause()
                        isShowingCompressor = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                                .font(.system(size: 12, weight: .semibold))
                            Text(L10n.tr("preview.compress_button"))
                                .font(.system(size: 12, weight: .bold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.teal.opacity(0.85)))
                    }
                    .accessibilityLabel(L10n.tr("preview.a11y.compress"))
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isShowingMetadata.toggle()
                    }
                } label: {
                    Image(systemName: isShowingMetadata ? "info.circle.fill" : "info.circle")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(.ultraThinMaterial)
                        .clipShape(Circle())
                }
                .accessibilityLabel(L10n.tr("preview.a11y.info"))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    // MARK: - Bottom Selection & Metadata Panel

    private var bottomInspectionPanel: some View {
        VStack(spacing: 10) {
            if isShowingMetadata {
                metadataCard
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            HStack(spacing: 10) {
                Button {
                    stepItem(delta: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white.opacity(canGoPrevious ? 1.0 : 0.35))
                        .frame(width: 46, height: 46)
                        .background(.ultraThinMaterial)
                        .clipShape(Circle())
                }
                .disabled(!canGoPrevious)
                .accessibilityLabel(L10n.tr("preview.a11y.prev"))

                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
                        viewModel.toggleSelection(for: currentItem)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 18, weight: .semibold))
                        Text(isSelected ? L10n.tr("preview.selected_delete") : L10n.tr("preview.select_delete"))
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(
                        Capsule()
                            .fill(isSelected ? Color(UIColor.systemBlue) : Color.white.opacity(0.18))
                    )
                    .overlay(
                        Capsule()
                            .stroke(isSelected ? Color.clear : Color.white.opacity(0.35), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    stepItem(delta: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white.opacity(canGoNext ? 1.0 : 0.35))
                        .frame(width: 46, height: 46)
                        .background(.ultraThinMaterial)
                        .clipShape(Circle())
                }
                .disabled(!canGoNext)
                .accessibilityLabel(L10n.tr("preview.a11y.next"))
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    private var metadataCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(metadata?.fileName ?? L10n.tr("preview.loading_filename"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)

                Spacer()

                HStack(spacing: 4) {
                    Image(systemName: currentItem.isLocallyAvailable ? "iphone" : "icloud")
                        .font(.system(size: 11, weight: .semibold))
                    Text(currentItem.isLocallyAvailable ? L10n.tr("location.on_iphone") : L10n.tr("location.icloud"))
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundColor(currentItem.isLocallyAvailable ? Color(UIColor.systemGreen) : Color(UIColor.systemBlue))
            }

            Divider()
                .background(Color.white.opacity(0.15))

            VStack(spacing: 6) {
                metadataRow(
                    label: L10n.tr("preview.meta.size"),
                    value: "\(currentItem.formattedFileSize) (\(currentItem.formattedExactBytes))"
                )

                metadataRow(
                    label: L10n.tr("preview.meta.resolution"),
                    value: currentItem.formattedDimensions.isEmpty ? "—" : "\(currentItem.formattedDimensions) px"
                )

                if isVideoKind {
                    metadataRow(
                        label: L10n.tr("preview.meta.fps"),
                        value: metadata?.formattedFrameRate ?? "—"
                    )
                }

                metadataRow(
                    label: L10n.tr("preview.meta.date"),
                    value: currentItem.creationDate.map { L10n.formatDate($0, dateStyle: .medium, timeStyle: .short) } ?? L10n.tr("media.unknown")
                )
            }
        }
        .padding(14)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.16), lineWidth: 0.5)
        )
    }

    private func metadataRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.68))

            Spacer()

            Text(value)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundColor(.white)
                .multilineTextAlignment(.trailing)
        }
    }

    // MARK: - Paging, Loading & Cleanup

    private func stepItem(delta: Int) {
        guard let index = currentIndex else { return }
        let nextIndex = index + delta
        guard nextIndex >= 0 && nextIndex < viewModel.filteredItems.count else { return }
        currentItem = viewModel.filteredItems[nextIndex]
    }

    private func loadMediaAndMetadata(for targetItem: MediaItem) {
        isLoadingMedia = true
        loadFailed = false
        metadata = nil
        downloadProgress = nil

        let targetID = targetItem.id

        Task {
            let inspected = await viewModel.inspectMetadata(for: targetItem)
            guard currentItem.id == targetID else { return }
            metadata = inspected
        }

        if targetItem.kind == .video || targetItem.kind == .screenRecording {
            activeRequestID = viewModel.loadPlayerItem(
                for: targetItem,
                progressHandler: { progress in
                    guard self.currentItem.id == targetID else { return }
                    self.downloadProgress = progress
                },
                completion: { playerItem in
                    guard self.currentItem.id == targetID else { return }
                    self.isLoadingMedia = false
                    self.downloadProgress = nil
                    self.activeRequestID = PHInvalidImageRequestID
                    guard let playerItem = playerItem else {
                        self.loadFailed = true
                        return
                    }

                    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
                    let avPlayer = AVPlayer(playerItem: playerItem)
                    self.player = avPlayer
                    avPlayer.play()

                    if self.metadata?.frameRate == nil {
                        playerItem.asset.loadTracks(withMediaType: .video) { tracks, _ in
                            let fps = tracks?.first?.nominalFrameRate
                            guard let fps = fps, fps > 0 else { return }
                            DispatchQueue.main.async {
                                guard self.currentItem.id == targetID else { return }
                                let currentName = self.metadata?.fileName ?? "Video"
                                self.metadata = MediaInspectionMetadata(fileName: currentName, frameRate: fps)
                            }
                        }
                    }
                }
            )
        } else if targetItem.kind == .livePhoto {
            activeRequestID = viewModel.loadLivePhoto(
                for: targetItem,
                targetSize: CGSize(width: 1200, height: 1200),
                progressHandler: { progress in
                    guard self.currentItem.id == targetID else { return }
                    self.downloadProgress = progress
                },
                completion: { loadedLivePhoto, isDegraded in
                    guard self.currentItem.id == targetID else { return }
                    if let loadedLivePhoto = loadedLivePhoto {
                        self.livePhoto = loadedLivePhoto
                    }
                    if !isDegraded {
                        self.isLoadingMedia = false
                        self.downloadProgress = nil
                        self.activeRequestID = PHInvalidImageRequestID
                        if self.livePhoto == nil {
                            self.loadFailed = true
                        }
                    }
                }
            )
        } else {
            activeRequestID = viewModel.loadFullResolutionImage(
                for: targetItem,
                progressHandler: { progress in
                    guard self.currentItem.id == targetID else { return }
                    self.downloadProgress = progress
                },
                completion: { image, isDegraded in
                    guard self.currentItem.id == targetID else { return }
                    if let image = image {
                        self.fullImage = image
                    }
                    if !isDegraded {
                        self.isLoadingMedia = false
                        self.downloadProgress = nil
                        self.activeRequestID = PHInvalidImageRequestID
                        if self.fullImage == nil {
                            self.loadFailed = true
                        }
                    }
                }
            )
        }
    }

    private func cleanupResources() {
        if activeRequestID != PHInvalidImageRequestID {
            viewModel.cancelThumbnailRequest(activeRequestID)
            activeRequestID = PHInvalidImageRequestID
        }
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        livePhoto = nil
        fullImage = nil
    }
}

// MARK: - Native PHLivePhotoView Host

private struct LivePhotoPlayerView: UIViewRepresentable {
    let livePhoto: PHLivePhoto
    let playbackTrigger: Int

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        view.backgroundColor = .clear
        view.isMuted = false
        view.livePhoto = livePhoto
        return view
    }

    func updateUIView(_ uiView: PHLivePhotoView, context: Context) {
        if uiView.livePhoto !== livePhoto {
            uiView.livePhoto = livePhoto
        }
        if context.coordinator.lastPlaybackTrigger != playbackTrigger {
            context.coordinator.lastPlaybackTrigger = playbackTrigger
            uiView.startPlayback(with: .full)
        }
    }

    final class Coordinator {
        var lastPlaybackTrigger = 0
    }
}

// MARK: - UIScrollView Pinch & Double-Tap Zoom View

private struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.backgroundColor = .clear
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 5.0
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.bouncesZoom = true

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        imageView.frame = scrollView.bounds

        scrollView.addSubview(imageView)
        context.coordinator.imageView = imageView
        context.coordinator.scrollView = scrollView

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        return scrollView
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        if context.coordinator.imageView?.image !== image {
            context.coordinator.imageView?.image = image
            uiView.setZoomScale(1.0, animated: false)
        }
        if uiView.zoomScale == 1.0 {
            context.coordinator.imageView?.frame = uiView.bounds
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?
        weak var scrollView: UIScrollView?

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView = scrollView else { return }
            if scrollView.zoomScale > 1.05 {
                scrollView.setZoomScale(1.0, animated: true)
            } else {
                let point = gesture.location(in: imageView)
                let zoomScale: CGFloat = 2.5
                let width = scrollView.bounds.width / zoomScale
                let height = scrollView.bounds.height / zoomScale
                let zoomRect = CGRect(
                    x: point.x - width / 2,
                    y: point.y - height / 2,
                    width: width,
                    height: height
                )
                scrollView.zoom(to: zoomRect, animated: true)
            }
        }
    }
}
