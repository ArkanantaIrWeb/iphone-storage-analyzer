import Photos
import SwiftUI

private enum SimilarDetectorTab: String, CaseIterable, Identifiable {
    case similar
    case blurry

    var id: String { rawValue }
}

/// Native Apple HIG view displaying Vision-detected Similar/Duplicate photo clusters
/// with "Pilihan Terbaik" auto-selection alongside the Blurry Photos bucket.
struct SimilarPhotosView: View {
    @ObservedObject var viewModel: GalleryViewModel

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selectedMode: SimilarDetectorTab = .similar
    @State private var previewingItem: MediaItem?

    private static let groupDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private var similarGroups: [SimilarPhotoGroup] {
        viewModel.similarAnalysisResult?.similarGroups ?? []
    }

    private var blurryItems: [MediaItem] {
        viewModel.similarAnalysisResult?.blurryItems ?? []
    }

    var body: some View {
        List {
            controlsSection

            SimilarProgressBannerSection(
                progressState: viewModel.similarProgressState,
                onCancel: viewModel.cancelSimilarAnalysis,
                onRetry: {
                    viewModel.startSimilarAnalysis(ignoreCache: false)
                }
            )

            if selectedMode == .similar {
                similarContentSections
            } else {
                blurryContentSections
            }
        }
        .listStyle(.insetGrouped)
        .selectionFloatingChrome(viewModel: viewModel)
        .navigationTitle(L10n.tr("similar.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                SimilarScanToolbarButton(
                    progressState: viewModel.similarProgressState,
                    onRescan: {
                        viewModel.startSimilarAnalysis(ignoreCache: true)
                    },
                    onCancel: viewModel.cancelSimilarAnalysis
                )
            }
        }
        .fullScreenCover(item: $previewingItem) { item in
            MediaPreviewSheetView(viewModel: viewModel, item: item)
        }
        .onAppear {
            if viewModel.similarAnalysisResult == nil && !viewModel.similarProgressState.isAnalyzing {
                viewModel.startSimilarAnalysis(ignoreCache: false)
            }
        }
        .padding(.bottom, viewModel.selectedCount > 0 ? 64 : 0)
    }

    // MARK: - Controls Section

    private var controlsSection: some View {
        Section {
            Picker(L10n.tr("similar.title"), selection: $selectedMode) {
                Text(L10n.format("similar.mode.similar", similarGroups.count))
                    .tag(SimilarDetectorTab.similar)
                Text(L10n.format("similar.mode.blurry", blurryItems.count))
                    .tag(SimilarDetectorTab.blurry)
            }
            .pickerStyle(.segmented)
            .padding(.vertical, 2)

            if selectedMode == .similar {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L10n.tr("similar.sensitivity.title"))
                            .font(.subheadline)
                            .foregroundStyle(.primary)

                        Spacer()

                        Text(viewModel.similaritySensitivity.title)
                            .font(.caption.bold())
                            .foregroundStyle(.blue)
                    }

                    Picker(L10n.tr("similar.sensitivity.title"), selection: $viewModel.similaritySensitivity) {
                        ForEach(SimilaritySensitivity.allCases) { sensitivity in
                            Text(sensitivity.title).tag(sensitivity)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(viewModel.similaritySensitivity.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Similar Groups

    @ViewBuilder
    private var similarContentSections: some View {
        if !similarGroups.isEmpty {
            let preview = viewModel.duplicateSelectionPreviewStats

            Section {
                Button {
                    viewModel.selectAllNonBestDuplicates()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles.rectangle.stack.fill")
                            .font(.title3)
                            .foregroundStyle(.blue)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.tr("similar.select_all_duplicates"))
                                .font(.subheadline.bold())
                                .foregroundStyle(.primary)
                            Text(
                                L10n.format(
                                    "similar.select_all_duplicates_sub",
                                    preview.count,
                                    MediaSizeFormatter.string(fromByteCount: preview.bytes)
                                )
                            )
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }

                        Spacer()
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            } footer: {
                Text(L10n.tr("similar.footer_tip"))
            }

            ForEach(similarGroups) { group in
                let keptID = viewModel.effectiveBestShotID(for: group)
                let reclaimable = group.reclaimableBytes(keeping: keptID)

                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.averageDate.map { Self.groupDateFormatter.string(from: $0) } ?? L10n.tr("media.unknown_date"))
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.primary)
                                Text(L10n.format("similar.group_count", group.items.count))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Text(L10n.format("similar.save_amount", MediaSizeFormatter.string(fromByteCount: reclaimable)))
                                .font(.caption.bold().monospacedDigit())
                                .foregroundStyle(.blue)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(group.items) { item in
                                    SimilarComparisonTileView(
                                        item: item,
                                        isBestShot: item.id == keptID,
                                        isQueuedForDeletion: viewModel.isSelected(item),
                                        sharpnessScore: viewModel.similarAnalysisResult?.sharpnessScoresByID[item.id],
                                        loadThumbnail: viewModel.loadThumbnail,
                                        cancelRequest: viewModel.cancelThumbnailRequest,
                                        onSwapBest: {
                                            viewModel.swapBestShot(item, in: group)
                                        },
                                        onToggleDelete: {
                                            viewModel.toggleSelection(for: item)
                                        },
                                        onOpenPreview: {
                                            previewingItem = item
                                        }
                                    )
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        } else if !viewModel.similarProgressState.isAnalyzing {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "photo.stack")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)

                    Text(L10n.tr("similar.empty.title"))
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Text(
                        viewModel.similaritySensitivity == .strict
                            ? L10n.tr("similar.empty.strict")
                            : L10n.tr("similar.empty.similar")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
        }
    }

    // MARK: - Blurry Photos

    @ViewBuilder
    private var blurryContentSections: some View {
        if !blurryItems.isEmpty {
            let blurryBytes = viewModel.similarAnalysisResult?.totalBlurryBytes ?? 0
            let columnCount = (horizontalSizeClass == .regular) ? 5 : 3
            let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: columnCount)

            Section {
                Button {
                    viewModel.selectAllBlurryPhotos()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "camera.metering.unknown")
                            .font(.title3)
                            .foregroundStyle(.orange)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.format("similar.blurry.select_all", blurryItems.count))
                                .font(.subheadline.bold().monospacedDigit())
                                .foregroundStyle(.primary)
                            Text(
                                L10n.format(
                                    "similar.blurry.select_all_sub",
                                    MediaSizeFormatter.string(fromByteCount: blurryBytes)
                                )
                            )
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }

                        Spacer()
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            } footer: {
                Text(L10n.tr("similar.blurry.footer"))
            }

            Section {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(blurryItems) { item in
                        BlurryPhotoGridTileView(
                            item: item,
                            isSelected: viewModel.isSelected(item),
                            loadThumbnail: viewModel.loadThumbnail,
                            cancelRequest: viewModel.cancelThumbnailRequest,
                            onTapToggle: {
                                viewModel.toggleSelection(for: item)
                            },
                            onOpenPreview: {
                                previewingItem = item
                            }
                        )
                    }
                }
                .padding(.vertical, 4)
            }
        } else if !viewModel.similarProgressState.isAnalyzing {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "camera.aperture")
                        .font(.system(size: 36))
                        .foregroundStyle(.green)

                    Text(L10n.tr("similar.blurry.empty_title"))
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Text(L10n.tr("similar.blurry.empty_sub"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
        }
    }
}

// MARK: - Subviews

private struct SimilarProgressBannerSection: View {
    @ObservedObject var progressState: SimilarScanProgressState
    let onCancel: () -> Void
    let onRetry: () -> Void

    var body: some View {
        if progressState.isAnalyzing {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(progressState.statusMessage)
                            .font(.subheadline.bold().monospacedDigit())
                            .foregroundStyle(.primary)

                        Spacer()

                        Button(L10n.tr("action.cancel"), action: onCancel)
                            .font(.caption.bold())
                            .foregroundStyle(.red)
                    }

                    ProgressView(value: progressState.fraction, total: 1.0)
                        .tint(.blue)
                }
                .padding(.vertical, 4)
            }
        } else if let error = progressState.errorMessage {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.tr("action.retry"), action: onRetry)
                        .font(.caption.bold())
                }
            }
        }
    }
}

private struct SimilarComparisonTileView: View {
    let item: MediaItem
    let isBestShot: Bool
    let isQueuedForDeletion: Bool
    let sharpnessScore: Double?
    let loadThumbnail: (MediaItem, CGSize, @escaping (UIImage?, Bool) -> Void) -> PHImageRequestID
    let cancelRequest: (PHImageRequestID) -> Void
    let onSwapBest: () -> Void
    let onToggleDelete: () -> Void
    let onOpenPreview: () -> Void

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            MediaThumbnailView(
                item: item,
                targetSize: CGSize(width: 220, height: 280),
                cornerRadius: 10,
                loadThumbnail: loadThumbnail,
                cancelRequest: cancelRequest
            )
            .frame(width: 106, height: 136)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onTapGesture(perform: onSwapBest)

            if isQueuedForDeletion {
                Color.red.opacity(0.18)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .allowsHitTesting(false)
            }

            // Top badges: left "Terbaik", right selection toggle circle.
            VStack {
                HStack(spacing: 4) {
                    if isBestShot {
                        Text(L10n.tr("similar.best_badge"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.teal))
                    }

                    Spacer()

                    Button(action: onToggleDelete) {
                        Image(systemName: isQueuedForDeletion ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(isQueuedForDeletion ? Color.red : Color.white)
                            .background(
                                Circle()
                                    .fill(isQueuedForDeletion ? Color.white : Color.black.opacity(0.32))
                                    .padding(2)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isQueuedForDeletion ? L10n.tr("similar.unmark_delete") : L10n.tr("similar.mark_delete"))
                }
                .padding(6)

                Spacer()
            }

            // Bottom micro indicators: size + optional favorite star / live badge.
            HStack(spacing: 4) {
                if item.isFavorite {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.pink)
                }

                if item.kind == .livePhoto {
                    Image(systemName: "livephoto")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white)
                }

                Spacer(minLength: 2)

                Text(item.formattedFileSize)
                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.68)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .allowsHitTesting(false)
        }
        .frame(width: 106, height: 136)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(
                    isBestShot ? Color.teal : (isQueuedForDeletion ? Color.red : Color.clear),
                    lineWidth: isBestShot || isQueuedForDeletion ? 2.5 : 0
                )
        )
        .contextMenu {
            if !isBestShot {
                Button(action: onSwapBest) {
                    Label(L10n.tr("similar.make_best"), systemImage: "star.fill")
                }
            }

            Button(action: onToggleDelete) {
                Label(
                    isQueuedForDeletion ? L10n.tr("similar.unmark_delete") : L10n.tr("similar.mark_delete"),
                    systemImage: isQueuedForDeletion ? "minus.circle" : "trash"
                )
            }

            Button(action: onOpenPreview) {
                Label(L10n.tr("similar.full_preview"), systemImage: "arrow.up.left.and.arrow.down.right")
            }

            if let sharpness = sharpnessScore {
                Text(L10n.format("similar.sharpness_score", Int(sharpness.rounded())))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.kind.displayName), \(item.formattedFileSize)")
        .accessibilityValue(
            isBestShot
                ? L10n.tr("a11y.best_shot")
                : (isQueuedForDeletion ? L10n.tr("a11y.queued_for_deletion") : L10n.tr("a11y.not_selected"))
        )
    }
}

private struct BlurryPhotoGridTileView: View {
    let item: MediaItem
    let isSelected: Bool
    let loadThumbnail: (MediaItem, CGSize, @escaping (UIImage?, Bool) -> Void) -> PHImageRequestID
    let cancelRequest: (PHImageRequestID) -> Void
    let onTapToggle: () -> Void
    let onOpenPreview: () -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomTrailing) {
                MediaThumbnailView(
                    item: item,
                    targetSize: CGSize(width: 240, height: 240),
                    cornerRadius: 4,
                    loadThumbnail: loadThumbnail,
                    cancelRequest: cancelRequest
                )
                .frame(width: geo.size.width, height: geo.size.width)

                if isSelected {
                    Color.red.opacity(0.22)

                    VStack {
                        HStack {
                            Spacer()
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(.red)
                                .background(Circle().fill(Color.white).padding(2))
                                .padding(5)
                        }
                        Spacer()
                    }
                }

                Text(item.formattedFileSize)
                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.62))
                    .clipShape(Capsule())
                    .padding(5)
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(item.kind.displayName), \(item.formattedFileSize)")
            .accessibilityValue(isSelected ? L10n.tr("a11y.selected") : L10n.tr("a11y.not_selected"))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
            .onTapGesture(perform: onTapToggle)
            .contextMenu {
                Button(action: onTapToggle) {
                    Label(
                        isSelected ? L10n.tr("similar.unmark_delete") : L10n.tr("similar.mark_delete"),
                        systemImage: isSelected ? "minus.circle" : "trash"
                    )
                }
                Button(action: onOpenPreview) {
                    Label(L10n.tr("similar.full_preview"), systemImage: "arrow.up.left.and.arrow.down.right")
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

private struct SimilarScanToolbarButton: View {
    @ObservedObject var progressState: SimilarScanProgressState
    let onRescan: () -> Void
    let onCancel: () -> Void

    var body: some View {
        if progressState.isAnalyzing {
            Button(action: onCancel) {
                Label(L10n.tr("action.cancel"), systemImage: "xmark.circle")
                    .labelStyle(.iconOnly)
            }
        } else {
            Button(action: onRescan) {
                Label(L10n.tr("similar.rescan"), systemImage: "arrow.clockwise")
                    .labelStyle(.iconOnly)
            }
        }
    }
}

struct SimilarPhotosView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationView {
            SimilarPhotosView(viewModel: GalleryViewModel())
        }
        .navigationViewStyle(.stack)
    }
}
