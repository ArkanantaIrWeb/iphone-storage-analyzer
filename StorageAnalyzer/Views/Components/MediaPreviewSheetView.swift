import AVFoundation
import Photos
import PhotosUI
import SwiftUI

/// Full-screen media inspection modal supporting zoomable photos, genuine `PHLivePhotoView` playback,
/// custom zero-overlap `AVPlayerLayer` video controls (scrubbing, ±10s skip, 0.5×–2× speed, mute),
/// vertical swipe-down dismiss, HEVC video compression entry, and exact metadata.
struct MediaPreviewSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var viewModel: GalleryViewModel

    @StateObject private var videoController = PreviewVideoPlayerController()

    @State private var currentItem: MediaItem
    @State private var fullImage: UIImage?
    @State private var livePhoto: PHLivePhoto?
    @State private var livePhotoPlaybackNonce = 0
    @State private var metadata: MediaInspectionMetadata?
    @State private var activeRequestID: PHImageRequestID = PHInvalidImageRequestID
    @State private var downloadProgress: Double?
    @State private var isLoadingMedia = true
    @State private var loadFailed = false
    @State private var isShowingMetadata = true
    @State private var isChromeVisible = true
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
                .ignoresSafeArea(edges: .all)
                .offset(y: dismissDragOffsetY)
                .scaleEffect(reduceMotion ? 1.0 : (1.0 - (0.12 * dragProgress)))
                .gesture(verticalSwipeDismissGesture)

            if isChromeVisible {
                VStack(spacing: 0) {
                    topBar
                    Spacer(minLength: 8)
                    bottomInspectionPanel
                }
                .opacity(max(0.0, 1.0 - (dragProgress * 1.4)))
                .transition(.opacity)
            } else {
                VStack {
                    HStack {
                        closeButton
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    Spacer()
                }
                .opacity(max(0.0, 1.0 - (dragProgress * 1.4)))
                .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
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
        DragGesture(minimumDistance: 24)
            .onChanged { value in
                guard !videoController.isScrubbing,
                      value.translation.height > 0,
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
            if let player = videoController.player {
                PreviewVideoLayerView(player: player)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            isChromeVisible.toggle()
                        }
                    }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(L10n.tr("preview.a11y.toggle_hud"))
            } else {
                loadingPlaceholder
            }
        } else if isLivePhotoKind {
            if let livePhoto = livePhoto {
                LivePhotoPlayerView(livePhoto: livePhoto, playbackTrigger: livePhotoPlaybackNonce)
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            isChromeVisible.toggle()
                        }
                    }
            } else {
                loadingPlaceholder
            }
        } else {
            if let fullImage = fullImage {
                ZoomableImageView(image: fullImage) {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isChromeVisible.toggle()
                    }
                }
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

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 34, height: 34)
                .background(.ultraThinMaterial)
                .clipShape(Circle())
        }
        .accessibilityLabel(L10n.tr("preview.a11y.close"))
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            closeButton

            HStack(spacing: 5) {
                Image(systemName: currentItem.kind.systemImageName)
                    .font(.system(size: 11, weight: .semibold))
                Text(currentItem.kind.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)

                if let index = currentIndex {
                    Text("· \(index + 1)/\(viewModel.filteredItems.count)")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundColor(.white.opacity(0.78))
                        .lineLimit(1)
                }
            }
            .foregroundColor(.white)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                if isLivePhotoKind && livePhoto != nil {
                    Button {
                        Haptics.selectionChanged()
                        livePhotoPlaybackNonce &+= 1
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "livephoto")
                                .font(.system(size: 12, weight: .semibold))
                            Text(L10n.tr("preview.live_button"))
                                .font(.system(size: 11, weight: .bold))
                                .lineLimit(1)
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                    }
                    .accessibilityLabel(L10n.tr("preview.a11y.play_live"))
                }

                if canCompressVideo {
                    Button {
                        videoController.pause()
                        isShowingCompressor = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                                .font(.system(size: 11, weight: .semibold))
                            Text(L10n.tr("preview.compress_button"))
                                .font(.system(size: 11, weight: .bold))
                                .lineLimit(1)
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.teal.opacity(0.88)))
                    }
                    .accessibilityLabel(L10n.tr("preview.a11y.compress"))
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isShowingMetadata.toggle()
                    }
                } label: {
                    Image(systemName: isShowingMetadata ? "info.circle.fill" : "info.circle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                        .background(.ultraThinMaterial)
                        .clipShape(Circle())
                }
                .accessibilityLabel(L10n.tr("preview.a11y.info"))
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
    }

    // MARK: - Bottom Transport, Metadata & Selection Dock

    private var bottomInspectionPanel: some View {
        VStack(spacing: 8) {
            if isVideoKind && videoController.player != nil {
                videoTransportCard
            }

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
                        .frame(width: 44, height: 44)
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
                            .font(.system(size: 17, weight: .semibold))
                        Text(isSelected ? L10n.tr("preview.selected_delete") : L10n.tr("preview.select_delete"))
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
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
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial)
                        .clipShape(Circle())
                }
                .disabled(!canGoNext)
                .accessibilityLabel(L10n.tr("preview.a11y.next"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
        .padding(.top, 16)
        .background(
            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.55)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }

    private var videoTransportCard: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text(videoController.formattedElapsedTime)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundColor(.white.opacity(0.85))
                    .frame(minWidth: 38, alignment: .leading)

                Slider(
                    value: Binding(
                        get: { videoController.sliderPosition },
                        set: { newValue in
                            videoController.updateScrub(to: newValue)
                        }
                    ),
                    in: 0...max(videoController.duration, 0.1),
                    onEditingChanged: { editing in
                        videoController.setScrubbing(editing)
                    }
                )
                .tint(.white)

                Text(videoController.formattedRemainingTime)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundColor(.white.opacity(0.85))
                    .frame(minWidth: 44, alignment: .trailing)
            }

            HStack(spacing: 0) {
                Button {
                    videoController.toggleMute()
                } label: {
                    Image(systemName: videoController.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 30)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    videoController.isMuted ? L10n.tr("swipe.video.unmute_a11y") : L10n.tr("swipe.video.mute_a11y")
                )

                Spacer()

                HStack(spacing: 22) {
                    Button {
                        videoController.skip(by: -10)
                    } label: {
                        Image(systemName: "gobackward.10")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.tr("preview.a11y.rewind_10"))

                    Button {
                        videoController.togglePlayback()
                    } label: {
                        Image(systemName: videoController.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 36, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(videoController.isPlaying ? L10n.tr("preview.a11y.pause") : L10n.tr("preview.a11y.play"))

                    Button {
                        videoController.skip(by: 10)
                    } label: {
                        Image(systemName: "goforward.10")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.tr("preview.a11y.forward_10"))
                }

                Spacer()

                Menu {
                    ForEach(PreviewPlaybackSpeed.allCases) { speed in
                        Button {
                            videoController.setPlaybackSpeed(speed.rate)
                        } label: {
                            if abs(videoController.playbackRate - speed.rate) < 0.05 {
                                Label(speed.label, systemImage: "checkmark")
                            } else {
                                Text(speed.label)
                            }
                        }
                    }
                } label: {
                    Text(PreviewPlaybackSpeed.displayLabel(for: videoController.playbackRate))
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .foregroundColor(videoController.playbackRate > 1.05 ? .black : .white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(videoController.playbackRate > 1.05 ? Color.yellow : Color.white.opacity(0.16))
                        )
                }
                .accessibilityLabel(L10n.tr("preview.a11y.speed"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(Color.white.opacity(0.16), lineWidth: 0.5)
        )
    }

    private var metadataCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(metadata?.fileName ?? L10n.tr("preview.loading_filename"))
                    .font(.system(size: 13, weight: .semibold))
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

            VStack(spacing: 4) {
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
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(Color.white.opacity(0.16), lineWidth: 0.5)
        )
    }

    private func metadataRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(.white.opacity(0.68))

            Spacer()

            Text(value)
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundColor(.white)
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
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

                    self.videoController.loadAndPlay(playerItem: playerItem)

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
        videoController.release()
        livePhoto = nil
        fullImage = nil
    }
}

// MARK: - Playback Speed Presets & Custom Controller

private enum PreviewPlaybackSpeed: CaseIterable, Identifiable {
    case half
    case normal
    case oneQuarter
    case oneHalf
    case double

    var id: Float { rate }

    var rate: Float {
        switch self {
        case .half: return 0.5
        case .normal: return 1.0
        case .oneQuarter: return 1.25
        case .oneHalf: return 1.5
        case .double: return 2.0
        }
    }

    var label: String {
        Self.displayLabel(for: rate)
    }

    static func displayLabel(for rate: Float) -> String {
        if abs(rate - 0.5) < 0.05 { return "0.5×" }
        if abs(rate - 1.25) < 0.05 { return "1.25×" }
        if abs(rate - 1.5) < 0.05 { return "1.5×" }
        if abs(rate - 2.0) < 0.05 { return "2×" }
        return "1×"
    }
}

@MainActor
private final class PreviewVideoPlayerController: ObservableObject {
    @Published private(set) var player: AVPlayer?
    @Published private(set) var isPlaying = false
    @Published private(set) var isMuted = false
    @Published private(set) var playbackRate: Float = 1.0
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var isScrubbing = false

    private var scrubValue: Double = 0
    private var timeObserverToken: Any?
    private var endObserver: NSObjectProtocol?

    deinit {
        if let endObserver = endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
    }

    var sliderPosition: Double {
        isScrubbing ? scrubValue : currentTime
    }

    var formattedElapsedTime: String {
        Self.formatTimestamp(sliderPosition)
    }

    var formattedRemainingTime: String {
        let remaining = max(0, duration - sliderPosition)
        return "-\(Self.formatTimestamp(remaining))"
    }

    func loadAndPlay(playerItem: AVPlayerItem) {
        release()

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        let avPlayer = AVPlayer(playerItem: playerItem)
        avPlayer.isMuted = isMuted
        avPlayer.actionAtItemEnd = .pause

        let itemDuration = playerItem.asset.duration.seconds
        duration = (itemDuration.isFinite && itemDuration > 0) ? itemDuration : 0
        currentTime = 0
        scrubValue = 0

        timeObserverToken = avPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.15, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self = self, !self.isScrubbing else { return }
                let sec = time.seconds
                if sec.isFinite && sec >= 0 {
                    self.currentTime = sec
                }
                if self.duration <= 0, let dur = self.player?.currentItem?.duration.seconds, dur.isFinite, dur > 0 {
                    self.duration = dur
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: playerItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.isPlaying = false
                if self.duration > 0 {
                    self.currentTime = self.duration
                }
            }
        }

        player = avPlayer
        avPlayer.playImmediately(atRate: playbackRate)
        isPlaying = true
    }

    func togglePlayback() {
        guard let player = player else { return }
        Haptics.selectionChanged()
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            if duration > 0 && currentTime >= duration - 0.15 {
                currentTime = 0
                player.seek(to: .zero)
            }
            player.playImmediately(atRate: playbackRate)
            isPlaying = true
        }
    }

    func pause() {
        guard let player = player, isPlaying else { return }
        player.pause()
        isPlaying = false
    }

    func toggleMute() {
        isMuted.toggle()
        player?.isMuted = isMuted
        Haptics.selectionChanged()
    }

    func setPlaybackSpeed(_ rate: Float) {
        playbackRate = rate
        Haptics.selectionChanged()
        if isPlaying {
            player?.playImmediately(atRate: rate)
        }
    }

    func skip(by seconds: Double) {
        guard let player = player else { return }
        let upper = duration > 0 ? duration : max(currentTime + seconds, 0)
        let target = min(upper, max(0, currentTime + seconds))
        currentTime = target
        scrubValue = target
        Haptics.selectionChanged()
        player.seek(
            to: CMTime(seconds: target, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
    }

    func updateScrub(to value: Double) {
        scrubValue = value
        if isScrubbing, let player = player {
            player.seek(
                to: CMTime(seconds: value, preferredTimescale: 600),
                toleranceBefore: CMTime(seconds: 0.05, preferredTimescale: 600),
                toleranceAfter: CMTime(seconds: 0.05, preferredTimescale: 600)
            )
        }
    }

    func setScrubbing(_ active: Bool) {
        if active {
            isScrubbing = true
            scrubValue = currentTime
        } else {
            let finalTarget = scrubValue
            currentTime = finalTarget
            isScrubbing = false
            player?.seek(
                to: CMTime(seconds: finalTarget, preferredTimescale: 600),
                toleranceBefore: .zero,
                toleranceAfter: .zero
            )
            if isPlaying {
                player?.playImmediately(atRate: playbackRate)
            }
        }
    }

    func release() {
        if let token = timeObserverToken, let existingPlayer = player {
            existingPlayer.removeTimeObserver(token)
            timeObserverToken = nil
        }
        if let endObserver = endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        isPlaying = false
        isScrubbing = false
        currentTime = 0
        scrubValue = 0
        duration = 0
    }

    private static func formatTimestamp(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

// MARK: - Hardware AVPlayerLayer Host (Zero System Overlay Overlap)

private struct PreviewVideoLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerHostView {
        let view = PlayerLayerHostView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerLayerHostView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }

    final class PlayerLayerHostView: UIView {
        override static var layerClass: AnyClass {
            AVPlayerLayer.self
        }

        var playerLayer: AVPlayerLayer {
            layer as! AVPlayerLayer
        }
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

// MARK: - UIScrollView Pinch & Single/Double-Tap Zoom View

private struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage
    let onSingleTap: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSingleTap: onSingleTap)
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

        let singleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleSingleTap)
        )
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        scrollView.addGestureRecognizer(singleTap)

        return scrollView
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        context.coordinator.onSingleTap = onSingleTap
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
        var onSingleTap: () -> Void

        init(onSingleTap: @escaping () -> Void) {
            self.onSingleTap = onSingleTap
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        @objc func handleSingleTap() {
            onSingleTap()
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
