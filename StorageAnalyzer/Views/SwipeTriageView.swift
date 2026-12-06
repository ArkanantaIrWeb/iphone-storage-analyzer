import SwiftUI

/// Tab 3: Flagship Apple HIG Swipe-to-Clean triage view synced with the shared Review Basket.
struct SwipeTriageView: View {
    @ObservedObject var viewModel: GalleryViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @StateObject private var videoController = SwipeCardVideoPlayerController()
    @State private var dragOffset: CGSize = .zero
    @State private var outgoingCard: OutgoingSwipeCard?
    @State private var clearOutgoingTask: Task<Void, Never>?
    @State private var previewingItem: MediaItem?
    @State private var isShowingReviewSheet = false

    private var remainingItems: [MediaItem] {
        viewModel.swipeRemainingItems
    }

    private var currentItem: MediaItem? {
        remainingItems.first
    }

    private var totalInSession: Int {
        viewModel.swipeTotalCountInSession
    }

    private var reviewedInSession: Int {
        viewModel.swipeReviewedCountInSession
    }

    private var progressFraction: Double {
        guard totalInSession > 0 else { return 0 }
        return Double(reviewedInSession) / Double(totalInSession)
    }

    var body: some View {
        VStack(spacing: 12) {
            sessionPickerHeader
                .zIndex(10)

            if let item = currentItem {
                sessionProgressRow

                SwipeDeckView(
                    viewModel: viewModel,
                    videoController: videoController,
                    remainingItems: remainingItems,
                    dragOffset: $dragOffset,
                    outgoingCard: outgoingCard,
                    onCommitSwipe: { swipedItem, markForDeletion in
                        performSwipeCommit(for: swipedItem, markForDeletion: markForDeletion)
                    },
                    onOpenFullScreen: { tappedItem in
                        videoController.releasePlayer()
                        previewingItem = tappedItem
                    }
                )
                .padding(.horizontal, 16)

                bottomControlsDock(for: item)
            } else if totalInSession > 0 {
                completionSummaryView
            } else {
                emptyCategoryStateView
            }
        }
        .padding(.bottom, 10)
        .selectionFloatingChrome(viewModel: viewModel, showsFloatingBar: false)
        .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(L10n.tr("tab.swipe"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    if !viewModel.allMonthsBySize.isEmpty {
                        Menu(L10n.tr("swipe.session.choose_month")) {
                            ForEach(viewModel.allMonthsBySize) { month in
                                Button {
                                    viewModel.selectSwipeSession(.month(month))
                                } label: {
                                    Text("\(month.title) • \(month.formattedSize) (\(month.itemCount))")
                                }
                            }
                        }
                    }

                    if reviewedInSession > 0 {
                        Button(role: .destructive) {
                            viewModel.resetActiveSwipeSession()
                        } label: {
                            Label(L10n.tr("swipe.session.restart"), systemImage: "arrow.counterclockwise")
                        }
                    }
                } label: {
                    Label(L10n.tr("swipe.session.options"), systemImage: "ellipsis.circle")
                        .labelStyle(.iconOnly)
                }
            }
        }
        .fullScreenCover(item: $previewingItem) { item in
            MediaPreviewSheetView(viewModel: viewModel, item: item)
        }
        .sheet(isPresented: $isShowingReviewSheet) {
            ReviewBasketSheetView(viewModel: viewModel)
        }
        .onChange(of: viewModel.activeSwipeSession.sessionStorageKey) { _ in
            dragOffset = .zero
            outgoingCard = nil
        }
        .onDisappear {
            clearOutgoingTask?.cancel()
            videoController.releasePlayer()
        }
    }

    // MARK: - Session Picker Header

    private var sessionPickerHeader: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    sessionPillButton(
                        title: L10n.tr("swipe.session.biggest_videos"),
                        systemImage: "video.fill",
                        isSelected: viewModel.activeSwipeSession == .biggestVideos
                    ) {
                        viewModel.selectSwipeSession(.biggestVideos)
                    }

                    heaviestMonthHeaderChip

                    sessionPillButton(
                        title: L10n.tr("swipe.session.screenshots"),
                        systemImage: "camera.viewfinder",
                        isSelected: viewModel.activeSwipeSession == .screenshots
                    ) {
                        viewModel.selectSwipeSession(.screenshots)
                    }

                    sessionPillButton(
                        title: L10n.tr("swipe.session.on_this_day_short"),
                        systemImage: "clock.arrow.circlepath",
                        isSelected: isOnThisDayActive
                    ) {
                        viewModel.selectSwipeSession(.onThisDay())
                    }

                    sessionPillButton(
                        title: L10n.tr("swipe.session.all_media"),
                        systemImage: "rectangle.stack.fill",
                        isSelected: viewModel.activeSwipeSession == .allMedia
                    ) {
                        viewModel.selectSwipeSession(.allMedia)
                    }
                }
                .padding(.leading, 16)
                .padding(.trailing, viewModel.allMonthsBySize.count > 1 ? 4 : 16)
                .padding(.vertical, 4)
            }

            if viewModel.allMonthsBySize.count > 1 {
                Menu {
                    ForEach(viewModel.allMonthsBySize) { entry in
                        Button {
                            viewModel.selectSwipeSession(.month(entry))
                        } label: {
                            Text("\(entry.title) • \(entry.formattedSize)")
                        }
                    }
                } label: {
                    Image(systemName: "calendar.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(isMonthSessionActive ? Color.blue : Color.secondary)
                }
                .padding(.trailing, 14)
                .accessibilityLabel(L10n.tr("swipe.session.choose_month"))
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private var heaviestMonthHeaderChip: some View {
        if let month = displayedMonthInHeader {
            sessionPillButton(
                title: "\(month.title) • \(month.formattedSize)",
                systemImage: "calendar",
                isSelected: isMonthSessionActive
            ) {
                viewModel.selectSwipeSession(.month(month))
            }
        }
    }

    private var displayedMonthInHeader: MonthStorageSummary? {
        if case .month(let summary) = viewModel.activeSwipeSession {
            return summary
        }
        return viewModel.allMonthsBySize.first
    }

    private var isMonthSessionActive: Bool {
        if case .month = viewModel.activeSwipeSession { return true }
        return false
    }

    private var isOnThisDayActive: Bool {
        if case .onThisDay = viewModel.activeSwipeSession { return true }
        return false
    }

    private func sessionPillButton(
        title: String,
        systemImage: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            sessionChipLabel(
                title: title,
                systemImage: systemImage,
                trailingChevron: false,
                isSelected: isSelected
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func sessionChipLabel(
        title: String,
        systemImage: String,
        trailingChevron: Bool,
        isSelected: Bool
    ) -> some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.caption.bold())
            Text(title)
                .font(.caption.bold())
                .lineLimit(1)
            if trailingChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
            }
        }
        .foregroundStyle(isSelected ? Color.white : Color.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            Capsule()
                .fill(isSelected ? Color.blue : Color(UIColor.secondarySystemGroupedBackground))
        )
    }

    private var sessionProgressRow: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text("\(reviewedInSession) / \(totalInSession)")
                    .font(.footnote.bold().monospacedDigit())
                    .foregroundStyle(.primary)

                Text("•")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Text(L10n.format("swipe.progress.ready_to_delete", viewModel.formattedSelectedSize))
                    .font(.footnote.bold().monospacedDigit())
                    .foregroundStyle(viewModel.selectedCount > 0 ? Color.red : Color.secondary)

                Spacer()
            }

            ProgressView(value: progressFraction, total: 1.0)
                .tint(.blue)
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Bottom 3-Button Dock & Review Basket

    private func bottomControlsDock(for item: MediaItem) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 34) {
                Button {
                    performSwipeCommit(for: item, markForDeletion: true)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "trash.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 58, height: 58)
                            .background(Circle().fill(Color.red))
                            .shadow(color: Color.red.opacity(0.24), radius: 8, x: 0, y: 4)

                        Text(L10n.tr("swipe.dock.delete"))
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.tr("swipe.dock.delete_a11y"))

                Button {
                    performUndo()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(viewModel.swipeCanUndo ? Color.primary : Color(UIColor.tertiaryLabel))
                            .frame(width: 46, height: 46)
                            .background(
                                Circle()
                                    .fill(Color(UIColor.secondarySystemGroupedBackground))
                            )

                        Text(L10n.tr("swipe.dock.undo"))
                            .font(.caption2.bold())
                            .foregroundStyle(viewModel.swipeCanUndo ? Color.secondary : Color(UIColor.tertiaryLabel))
                    }
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.swipeCanUndo)
                .accessibilityLabel(L10n.tr("swipe.dock.undo_a11y"))

                Button {
                    performSwipeCommit(for: item, markForDeletion: false)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 58, height: 58)
                            .background(Circle().fill(Color.green))
                            .shadow(color: Color.green.opacity(0.24), radius: 8, x: 0, y: 4)

                        Text(L10n.tr("swipe.dock.keep"))
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.tr("swipe.dock.keep_a11y"))
            }

            if viewModel.selectedCount > 0 {
                reviewBasketButton
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 16)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85), value: viewModel.selectedCount > 0)
    }

    private var reviewBasketButton: some View {
        Button {
            isShowingReviewSheet = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "trash.circle.fill")
                    .font(.body.bold())
                Text(L10n.format("swipe.dock.review_basket", viewModel.selectedCount, viewModel.formattedSelectedSize))
                    .font(.subheadline.bold().monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: 420)
            .padding(.vertical, 12)
            .padding(.horizontal, 18)
            .background(Capsule().fill(Color.red))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Completion & Empty States

    private var completionSummaryView: some View {
        let queued = viewModel.swipeSessionQueuedStats
        let queuedSizeText = MediaSizeFormatter.string(fromByteCount: queued.bytes)
        let nextMonth = viewModel.nextHeaviestUnfinishedMonth

        return ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.green)

                    Text(L10n.tr("swipe.complete.title"))
                        .font(.title2.bold())
                        .foregroundStyle(.primary)

                    Text(L10n.format("swipe.complete.subtitle", totalInSession, viewModel.activeSwipeSession.title))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 20)

                VStack(spacing: 0) {
                    summaryMetricRow(
                        icon: "checkmark.circle",
                        iconColor: .blue,
                        title: L10n.tr("swipe.complete.reviewed"),
                        value: L10n.format("format.item_count", totalInSession)
                    )

                    Divider().padding(.leading, 44)

                    summaryMetricRow(
                        icon: "trash",
                        iconColor: .red,
                        title: L10n.tr("swipe.complete.queued"),
                        value: queued.count > 0
                            ? "\(L10n.format("format.item_count", queued.count)) • \(queuedSizeText)"
                            : L10n.format("format.item_count", 0)
                    )

                    if viewModel.swipeSessionFreedBytes > 0 {
                        Divider().padding(.leading, 44)

                        summaryMetricRow(
                            icon: "sparkles",
                            iconColor: .green,
                            title: L10n.tr("swipe.complete.freed"),
                            value: viewModel.formattedSwipeSessionFreedSize
                        )
                    }
                }
                .background(Color(UIColor.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(spacing: 10) {
                    if viewModel.selectedCount > 0 {
                        reviewBasketButton
                    }

                    if let nextMonth = nextMonth {
                        Button {
                            viewModel.openSwipeForMonth(nextMonth)
                        } label: {
                            HStack(spacing: 6) {
                                Text(L10n.format("swipe.complete.next_month", nextMonth.title, nextMonth.formattedSize))
                                    .font(.subheadline.bold().monospacedDigit())
                                Image(systemName: "arrow.right")
                                    .font(.caption.bold())
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: 420)
                            .padding(.vertical, 12)
                            .padding(.horizontal, 18)
                            .background(Capsule().fill(Color.blue))
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 20) {
                        if viewModel.swipeCanUndo {
                            Button(L10n.tr("swipe.complete.undo_last")) {
                                performUndo()
                            }
                            .font(.subheadline.bold())
                            .foregroundStyle(.secondary)
                        }

                        Button(L10n.tr("swipe.complete.restart_session")) {
                            viewModel.resetActiveSwipeSession()
                        }
                        .font(.subheadline.bold())
                        .foregroundStyle(.blue)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 500)
        }
        .frame(maxWidth: .infinity)
    }

    private func summaryMetricRow(
        icon: String,
        iconColor: Color,
        title: String,
        value: String
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.bold())
                .foregroundStyle(iconColor)
                .frame(width: 24)

            Text(title)
                .font(.subheadline)
                .foregroundStyle(.primary)

            Spacer()

            Text(value)
                .font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private var emptyCategoryStateView: some View {
        VStack(spacing: 14) {
            Spacer()

            Image(systemName: emptyStateIcon)
                .font(.system(size: 46))
                .foregroundStyle(.secondary)

            Text(emptyStateTitle)
                .font(.title3.bold())
                .foregroundStyle(.primary)

            Text(emptyStateSubtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)

            if !viewModel.items.isEmpty && viewModel.activeSwipeSession != .allMedia {
                Button(L10n.tr("swipe.empty.open_all")) {
                    viewModel.selectSwipeSession(.allMedia)
                }
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(Capsule().fill(Color.blue))
                .padding(.top, 4)
            }

            if viewModel.selectedCount > 0 {
                reviewBasketButton
                    .padding(.top, 6)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var emptyStateIcon: String {
        viewModel.items.isEmpty ? "rectangle.stack" : viewModel.activeSwipeSession.systemImageName
    }

    private var emptyStateTitle: String {
        if viewModel.items.isEmpty {
            return L10n.tr("swipe.empty.no_media")
        }
        switch viewModel.activeSwipeSession {
        case .biggestVideos:
            return L10n.tr("swipe.empty.no_big_videos")
        case .screenshots:
            return L10n.tr("swipe.empty.no_screenshots")
        case .onThisDay:
            return L10n.tr("swipe.empty.no_on_this_day")
        case .month(let summary):
            return L10n.format("swipe.empty.no_month_media", summary.title)
        case .allMedia:
            return L10n.tr("swipe.empty.library")
        }
    }

    private var emptyStateSubtitle: String {
        if viewModel.items.isEmpty {
            return L10n.tr("swipe.empty.scan_hint")
        }
        return L10n.tr("swipe.empty.switch_hint")
    }

    // MARK: - Actions

    private func performSwipeCommit(for item: MediaItem, markForDeletion: Bool) {
        clearOutgoingTask?.cancel()
        videoController.releasePlayer()

        if reduceMotion {
            dragOffset = .zero
            outgoingCard = nil
            viewModel.commitSwipeDecision(for: item, markForDeletion: markForDeletion)
            return
        }

        let releaseOffset = dragOffset
        dragOffset = .zero
        outgoingCard = OutgoingSwipeCard(
            item: item,
            markForDeletion: markForDeletion,
            offset: releaseOffset,
            opacity: 1.0
        )

        withAnimation(.interpolatingSpring(stiffness: 290, damping: 25)) {
            viewModel.commitSwipeDecision(for: item, markForDeletion: markForDeletion)
        }

        DispatchQueue.main.async {
            withAnimation(.interpolatingSpring(stiffness: 240, damping: 24)) {
                outgoingCard?.offset = CGSize(
                    width: markForDeletion ? -480 : 480,
                    height: releaseOffset.height + 16
                )
                outgoingCard?.opacity = 0.0
            }
        }

        clearOutgoingTask = Task {
            try? await Task.sleep(nanoseconds: 280_000_000)
            guard !Task.isCancelled else { return }
            outgoingCard = nil
        }
    }

    private func performUndo() {
        clearOutgoingTask?.cancel()
        outgoingCard = nil
        videoController.releasePlayer()

        let spring: Animation? = reduceMotion ? nil : .interpolatingSpring(stiffness: 300, damping: 25)
        withAnimation(spring) {
            dragOffset = .zero
            viewModel.undoLastSwipeDecision()
        }
    }
}

struct SwipeTriageView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationView {
            SwipeTriageView(viewModel: GalleryViewModel())
        }
        .navigationViewStyle(.stack)
    }
}
