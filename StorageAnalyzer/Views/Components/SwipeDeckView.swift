import AVFoundation
import Photos
import SwiftUI

/// Strictly manages at most one lightweight `AVPlayer` for the currently active Swipe card,
/// immediately pausing and releasing buffers as soon as the card changes or leaves screen.
@MainActor
final class SwipeCardVideoPlayerController: ObservableObject {
    @Published private(set) var player: AVPlayer?
    @Published private(set) var activeVideoID: String?
    @Published private(set) var isPlaying = false
    @Published private(set) var isMuted = true
    @Published private(set) var isLoadingVideo = false
    @Published private(set) var downloadProgress: Double?

    private var pendingAutoLoadTask: Task<Void, Never>?
    private var activeRequestID: PHImageRequestID = PHInvalidImageRequestID
    private var loopObserver: NSObjectProtocol?
    private var lastCancelHandler: ((PHImageRequestID) -> Void)?

    deinit {
        pendingAutoLoadTask?.cancel()
        if let loopObserver = loopObserver {
            NotificationCenter.default.removeObserver(loopObserver)
        }
    }

    func syncActiveItem(
        _ item: MediaItem?,
        isTabVisible: Bool,
        loadPlayerItem: @escaping (MediaItem, ((Double) -> Void)?, @escaping (AVPlayerItem?) -> Void) -> PHImageRequestID,
        cancelRequest: @escaping (PHImageRequestID) -> Void
    ) {
        self.lastCancelHandler = cancelRequest

        guard isTabVisible,
              let item = item,
              item.kind == .video || item.kind == .screenRecording else {
            releasePlayer()
            return
        }

        guard item.id != activeVideoID else { return }

        releasePlayer()
        activeVideoID = item.id

        // Auto-preview only locally available videos after a brief settle delay so rapid flinging stays effortless.
        guard item.isLocallyAvailable else { return }

        let targetID = item.id
        pendingAutoLoadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled, let self = self, self.activeVideoID == targetID else { return }
            self.startLoadingAndPlay(
                item: item,
                loadPlayerItem: loadPlayerItem,
                cancelRequest: cancelRequest
            )
        }
    }

    func togglePlayback(
        for item: MediaItem,
        loadPlayerItem: @escaping (MediaItem, ((Double) -> Void)?, @escaping (AVPlayerItem?) -> Void) -> PHImageRequestID,
        cancelRequest: @escaping (PHImageRequestID) -> Void
    ) {
        self.lastCancelHandler = cancelRequest

        if activeVideoID == item.id, let player = player {
            if isPlaying {
                player.pause()
                isPlaying = false
            } else {
                player.play()
                isPlaying = true
            }
            Haptics.selectionChanged()
            return
        }

        pendingAutoLoadTask?.cancel()
        pendingAutoLoadTask = nil
        if activeVideoID != item.id {
            releasePlayer()
            activeVideoID = item.id
        }

        Haptics.selectionChanged()
        startLoadingAndPlay(
            item: item,
            loadPlayerItem: loadPlayerItem,
            cancelRequest: cancelRequest
        )
    }

    func toggleMute() {
        isMuted.toggle()
        player?.isMuted = isMuted
        Haptics.selectionChanged()
    }

    func releasePlayer() {
        pendingAutoLoadTask?.cancel()
        pendingAutoLoadTask = nil

        if activeRequestID != PHInvalidImageRequestID {
            lastCancelHandler?(activeRequestID)
            activeRequestID = PHInvalidImageRequestID
        }

        if let loopObserver = loopObserver {
            NotificationCenter.default.removeObserver(loopObserver)
            self.loopObserver = nil
        }

        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        activeVideoID = nil
        isPlaying = false
        isLoadingVideo = false
        downloadProgress = nil
    }

    private func startLoadingAndPlay(
        item: MediaItem,
        loadPlayerItem: @escaping (MediaItem, ((Double) -> Void)?, @escaping (AVPlayerItem?) -> Void) -> PHImageRequestID,
        cancelRequest: @escaping (PHImageRequestID) -> Void
    ) {
        guard !isLoadingVideo else { return }
        self.lastCancelHandler = cancelRequest
        isLoadingVideo = true
        downloadProgress = nil

        let targetID = item.id
        activeRequestID = loadPlayerItem(
            item,
            { [weak self] progress in
                guard let self = self, self.activeVideoID == targetID else { return }
                self.downloadProgress = progress
            },
            { [weak self] playerItem in
                guard let self = self, self.activeVideoID == targetID else { return }
                self.isLoadingVideo = false
                self.downloadProgress = nil
                self.activeRequestID = PHInvalidImageRequestID

                guard let playerItem = playerItem else { return }
                try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
                let avPlayer = AVPlayer(playerItem: playerItem)
                avPlayer.isMuted = self.isMuted
                avPlayer.actionAtItemEnd = .none

                self.loopObserver = NotificationCenter.default.addObserver(
                    forName: .AVPlayerItemDidPlayToEndTime,
                    object: playerItem,
                    queue: .main
                ) { [weak avPlayer] _ in
                    avPlayer?.seek(to: .zero)
                    avPlayer?.play()
                }

                self.player = avPlayer
                avPlayer.play()
                self.isPlaying = true
            }
        )
    }
}

/// Represents a card currently flying off-screen after being swiped or tapped out.
struct OutgoingSwipeCard: Equatable {
    let item: MediaItem
    let markForDeletion: Bool
    var offset: CGSize
    var opacity: Double
}

/// Tactile, physics-driven card stack preloading strictly the active card + next 2 cards.
struct SwipeDeckView: View {
    @ObservedObject var viewModel: GalleryViewModel
    @ObservedObject var videoController: SwipeCardVideoPlayerController

    let remainingItems: [MediaItem]
    let outgoingCard: OutgoingSwipeCard?
    let onCommitSwipe: (MediaItem, Bool, CGSize) -> Void
    let onOpenFullScreen: (MediaItem) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragOffset: CGSize = .zero
    @State private var crossedThresholdDirection = 0

    private let swipeThreshold: CGFloat = 95
    private let cardTargetSize = CGSize(width: 720, height: 900)

    private struct StackEntry: Identifiable {
        let item: MediaItem
        let depth: Int
        var id: String { item.id }
    }

    private var activeItem: MediaItem? { remainingItems.first }

    /// Back-to-front top-3 stack preserving each card's SwiftUI identity (`item.id`) across promotions.
    private var visibleStackEntries: [StackEntry] {
        Array(remainingItems.prefix(3).enumerated())
            .reversed()
            .map { StackEntry(item: $0.element, depth: $0.offset) }
    }

    private var dragProgress: CGFloat {
        min(1.0, abs(dragOffset.width) / swipeThreshold)
    }

    var body: some View {
        ZStack {
            ForEach(visibleStackEntries) { entry in
                let isActive = (entry.depth == 0)
                let item = entry.item
                let scale: CGFloat = {
                    if reduceMotion { return 1.0 }
                    switch entry.depth {
                    case 0: return 1.0
                    case 1: return 0.94 + (0.06 * dragProgress)
                    default: return 0.88
                    }
                }()
                let yDepthOffset: CGFloat = {
                    if reduceMotion { return 0 }
                    switch entry.depth {
                    case 0: return 0
                    case 1: return 12 * (1.0 - dragProgress)
                    default: return 24
                    }
                }()
                let cardOpacity: Double = {
                    switch entry.depth {
                    case 0: return 1.0
                    case 1: return 0.72 + (0.28 * Double(dragProgress))
                    default: return 0.38
                    }
                }()

                SwipeCardSurfaceView(
                    item: item,
                    targetSize: cardTargetSize,
                    viewModel: viewModel,
                    videoController: isActive ? videoController : nil,
                    dragOffset: isActive ? dragOffset : .zero,
                    swipeThreshold: swipeThreshold,
                    isActiveCard: isActive,
                    onToggleMute: isActive ? { videoController.toggleMute() } : nil,
                    onOpenFullScreen: isActive ? { onOpenFullScreen(item) } : nil
                )
                .scaleEffect(scale)
                .offset(
                    x: isActive ? dragOffset.width : 0,
                    y: isActive ? (dragOffset.height * 0.14) : yDepthOffset
                )
                .rotationEffect(
                    isActive && !reduceMotion
                        ? .degrees(Double(dragOffset.width / 22))
                        : .zero
                )
                .opacity(cardOpacity)
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .allowsHitTesting(isActive)
                .onTapGesture {
                    if isActive {
                        handleCardTap(for: item)
                    }
                }
                .gesture(cardDragGesture(for: item))
                .zIndex(Double(3 - entry.depth))
            }

            if let outgoing = outgoingCard {
                SwipeCardSurfaceView(
                    item: outgoing.item,
                    targetSize: cardTargetSize,
                    viewModel: viewModel,
                    videoController: nil,
                    dragOffset: CGSize(
                        width: outgoing.markForDeletion ? -swipeThreshold : swipeThreshold,
                        height: 0
                    ),
                    swipeThreshold: swipeThreshold,
                    isActiveCard: false,
                    onToggleMute: nil,
                    onOpenFullScreen: nil
                )
                .id("outgoing-\(outgoing.item.id)")
                .offset(x: outgoing.offset.width, y: outgoing.offset.height * 0.14)
                .rotationEffect(reduceMotion ? .zero : .degrees(Double(outgoing.offset.width / 22)))
                .opacity(outgoing.opacity)
                .allowsHitTesting(false)
                .zIndex(4)
            }
        }
        .frame(maxWidth: 460, maxHeight: .infinity)
        .clipped()
        .onAppear {
            syncMemoryWindowAndVideo()
        }
        .onChange(of: activeItem?.id) { _ in
            dragOffset = .zero
            crossedThresholdDirection = 0
            syncMemoryWindowAndVideo()
        }
        .onChange(of: viewModel.activeSwipeSession.sessionStorageKey) { _ in
            dragOffset = .zero
            crossedThresholdDirection = 0
        }
        .onChange(of: viewModel.selectedTab) { tab in
            if tab == .swipe {
                syncMemoryWindowAndVideo()
            } else {
                videoController.releasePlayer()
            }
        }
        .onDisappear {
            videoController.releasePlayer()
            viewModel.updateThumbnailPreheatWindow(for: [], targetSize: cardTargetSize)
        }
    }

    private func handleCardTap(for item: MediaItem) {
        if item.kind == .video || item.kind == .screenRecording {
            videoController.togglePlayback(
                for: item,
                loadPlayerItem: viewModel.loadPlayerItem,
                cancelRequest: viewModel.cancelThumbnailRequest
            )
        } else {
            onOpenFullScreen(item)
        }
    }

    private func cardDragGesture(for item: MediaItem) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                guard activeItem?.id == item.id, outgoingCard?.item.id != item.id else { return }
                dragOffset = value.translation

                let nextDirection: Int
                if value.translation.width <= -swipeThreshold {
                    nextDirection = -1
                } else if value.translation.width >= swipeThreshold {
                    nextDirection = 1
                } else {
                    nextDirection = 0
                }

                if nextDirection != crossedThresholdDirection {
                    crossedThresholdDirection = nextDirection
                    if nextDirection != 0 {
                        Haptics.selectionChanged()
                    }
                }
            }
            .onEnded { value in
                guard activeItem?.id == item.id, outgoingCard?.item.id != item.id else {
                    dragOffset = .zero
                    crossedThresholdDirection = 0
                    return
                }
                let width = value.translation.width
                let predictedWidth = value.predictedEndTranslation.width
                let releaseOffset = dragOffset

                if width <= -swipeThreshold || predictedWidth <= -155 {
                    crossedThresholdDirection = 0
                    dragOffset = .zero
                    onCommitSwipe(item, true, releaseOffset)
                } else if width >= swipeThreshold || predictedWidth >= 155 {
                    crossedThresholdDirection = 0
                    dragOffset = .zero
                    onCommitSwipe(item, false, releaseOffset)
                } else {
                    crossedThresholdDirection = 0
                    let snapSpring: Animation? = reduceMotion
                        ? nil
                        : .interpolatingSpring(stiffness: 320, damping: 24)
                    withAnimation(snapSpring) {
                        dragOffset = .zero
                    }
                }
            }
    }

    private func syncMemoryWindowAndVideo() {
        // Strictly preload active card + next 2 cards only.
        let boundedPreload = Array(remainingItems.prefix(3))
        viewModel.updateThumbnailPreheatWindow(for: boundedPreload, targetSize: cardTargetSize)

        videoController.syncActiveItem(
            activeItem,
            isTabVisible: viewModel.selectedTab == .swipe,
            loadPlayerItem: viewModel.loadPlayerItem,
            cancelRequest: viewModel.cancelThumbnailRequest
        )
    }

    fileprivate static func formattedDate(for date: Date?) -> String? {
        guard let date = date else { return nil }
        return L10n.formatDate(date, dateStyle: .medium, timeStyle: .none)
    }
}

// MARK: - Card Surface

private struct SwipeCardSurfaceView: View {
    let item: MediaItem
    let targetSize: CGSize
    let viewModel: GalleryViewModel
    let videoController: SwipeCardVideoPlayerController?
    let dragOffset: CGSize
    let swipeThreshold: CGFloat
    let isActiveCard: Bool
    let onToggleMute: (() -> Void)?
    let onOpenFullScreen: (() -> Void)?

    private var isVideoKind: Bool {
        item.kind == .video || item.kind == .screenRecording
    }

    private var activeVideoPlayer: AVPlayer? {
        guard isActiveCard,
              let controller = videoController,
              controller.activeVideoID == item.id else {
            return nil
        }
        return controller.player
    }

    private var swipeStrength: Double {
        min(1.0, max(0.0, Double(abs(dragOffset.width)) / Double(swipeThreshold)))
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let cornerRadius: CGFloat = 22

            ZStack {
                MediaThumbnailView(
                    item: item,
                    targetSize: targetSize,
                    cornerRadius: cornerRadius,
                    loadThumbnail: viewModel.loadThumbnail,
                    cancelRequest: viewModel.cancelThumbnailRequest
                )
                .frame(width: size.width, height: size.height)

                if let player = activeVideoPlayer {
                    SwipeVideoLayerView(player: player)
                        .frame(width: size.width, height: size.height)
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                }

                // Bottom legibility gradient for crisp metadata.
                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.76)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))

                // Swipe decision translucent color wash & symbol feedback.
                decisionTintOverlay(cornerRadius: cornerRadius)

                VStack(spacing: 0) {
                    if isActiveCard {
                        topControlsRow
                    }

                    Spacer()

                    if isActiveCard && isVideoKind && activeVideoPlayer == nil {
                        videoCenterStatusBadge
                            .padding(.bottom, 10)
                    }

                    bottomMetadataRow
                }
                .padding(16)
            }
            .frame(width: size.width, height: size.height)
            .background(Color(UIColor.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color(UIColor.separator).opacity(0.28), lineWidth: 0.5)
            )
            .shadow(color: Color.black.opacity(0.10), radius: 8, x: 0, y: 4)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.kind.displayName), \(item.formattedFileSize)")
        .accessibilityValue(item.isLocallyAvailable ? L10n.tr("location.on_iphone") : L10n.tr("location.icloud"))
        .accessibilityHint(L10n.tr("a11y.swipe_card_hint"))
    }

    @ViewBuilder
    private func decisionTintOverlay(cornerRadius: CGFloat) -> some View {
        if dragOffset.width < -14 {
            ZStack(alignment: .topTrailing) {
                Color.red.opacity(0.32 * swipeStrength)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))

                Label(L10n.tr("swipe.badge.delete"), systemImage: "trash.fill")
                    .font(.headline.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.red.opacity(0.92)))
                    .padding(18)
                    .opacity(min(1.0, Double(-dragOffset.width - 14) / 56.0))
            }
        } else if dragOffset.width > 14 {
            ZStack(alignment: .topLeading) {
                Color.green.opacity(0.28 * swipeStrength)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))

                Label(L10n.tr("swipe.badge.keep"), systemImage: "checkmark")
                    .font(.headline.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.green.opacity(0.92)))
                    .padding(18)
                    .opacity(min(1.0, Double(dragOffset.width - 14) / 56.0))
            }
        }
    }

    private var topControlsRow: some View {
        HStack(spacing: 8) {
            if isVideoKind, let controller = videoController {
                if controller.player != nil, let onToggleMute = onToggleMute {
                    Button(action: onToggleMute) {
                        HStack(spacing: 5) {
                            Image(systemName: controller.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.caption.bold())
                            Text(
                                controller.isPlaying
                                    ? (controller.isMuted ? L10n.tr("swipe.video.muted") : L10n.tr("swipe.video.sound"))
                                    : L10n.tr("swipe.video.paused")
                            )
                            .font(.caption.bold())
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        controller.isMuted ? L10n.tr("swipe.video.unmute_a11y") : L10n.tr("swipe.video.mute_a11y")
                    )
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill")
                            .font(.caption2.bold())
                        Text(L10n.tr("swipe.video.tap_to_play"))
                            .font(.caption.bold())
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                }
            }

            Spacer()

            if let onOpenFullScreen = onOpenFullScreen {
                Button(action: onOpenFullScreen) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(.ultraThinMaterial)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.tr("preview.a11y.open_full"))
            }
        }
    }

    @ViewBuilder
    private var videoCenterStatusBadge: some View {
        if let controller = videoController, controller.isLoadingVideo {
            HStack(spacing: 8) {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(0.85)
                if let progress = controller.downloadProgress, progress < 1.0 {
                    Text("iCloud \(Int((progress * 100).rounded()))%")
                        .font(.caption.bold().monospacedDigit())
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())
        }
    }

    private var bottomMetadataRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.formattedFileSize)
                    .font(.title2.bold().monospacedDigit())
                    .foregroundStyle(.white)

                if let duration = item.formattedDuration {
                    Text("• \(duration)")
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(.white.opacity(0.92))
                }

                Spacer()

                HStack(spacing: 4) {
                    Image(systemName: item.isLocallyAvailable ? "iphone" : "icloud")
                        .font(.caption2.bold())
                    Text(item.isLocallyAvailable ? L10n.tr("location.on_iphone") : L10n.tr("location.icloud"))
                        .font(.caption.bold())
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(Color.black.opacity(0.36))
                )
            }

            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: item.kind.systemImageName)
                        .font(.caption2.bold())
                    Text(item.kind.displayName)
                        .font(.caption.bold())
                }
                .foregroundStyle(.white.opacity(0.95))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                )

                if let dateText = SwipeDeckView.formattedDate(for: item.creationDate) {
                    Text("·")
                        .foregroundStyle(.white.opacity(0.75))
                    Text(dateText)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.88))
                }
            }
        }
    }
}

// MARK: - Lightweight AVPlayerLayer Host

private struct SwipeVideoLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerHostView {
        let view = PlayerLayerHostView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspectFill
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
            // Safe cast guaranteed by `layerClass` override above.
            layer as! AVPlayerLayer
        }
    }
}
