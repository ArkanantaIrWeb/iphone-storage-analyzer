import SwiftUI

/// Entry container supporting both:
/// 1) Candidate video list when pushed from Tab 1 (`Ringkasan`)
/// 2) Direct single-video compression sheet when launched from `MediaPreviewSheetView`.
struct VideoCompressorView: View {
    @ObservedObject var viewModel: GalleryViewModel
    let initialItem: MediaItem?

    init(viewModel: GalleryViewModel, initialItem: MediaItem? = nil) {
        self.viewModel = viewModel
        self.initialItem = initialItem
    }

    var body: some View {
        if let targetItem = initialItem {
            NavigationView {
                VideoCompressionDetailView(
                    viewModel: viewModel,
                    item: targetItem,
                    isPresentedModally: true
                )
            }
            .navigationViewStyle(.stack)
        } else {
            VideoCompressionListView(viewModel: viewModel)
        }
    }
}

// MARK: - Candidate List View (Tab 1 Push)

private struct VideoCompressionListView: View {
    @ObservedObject var viewModel: GalleryViewModel

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    private var videos: [MediaItem] {
        viewModel.compressibleVideos
    }

    var body: some View {
        List {
            if videos.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 38))
                            .foregroundStyle(.green)

                        Text(L10n.tr("compress.empty_title"))
                            .font(.headline)
                            .foregroundStyle(.primary)

                        Text(L10n.tr("compress.empty_sub"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                }
            } else {
                Section {
                    ForEach(videos) { video in
                        NavigationLink {
                            VideoCompressionDetailView(
                                viewModel: viewModel,
                                item: video,
                                isPresentedModally: false
                            )
                        } label: {
                            HStack(spacing: 12) {
                                MediaThumbnailView(
                                    item: video,
                                    targetSize: CGSize(width: 140, height: 140),
                                    cornerRadius: 8,
                                    loadThumbnail: viewModel.loadThumbnail,
                                    cancelRequest: viewModel.cancelThumbnailRequest
                                )
                                .frame(width: 60, height: 60)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(video.formattedFileSize)
                                        .font(.subheadline.bold().monospacedDigit())
                                        .foregroundStyle(.primary)

                                    HStack(spacing: 5) {
                                        if let duration = video.formattedDuration {
                                            Text(duration)
                                        }
                                        if !video.formattedDimensions.isEmpty {
                                            Text("· \(video.formattedDimensions)")
                                        }
                                    }
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)

                                    if let date = video.creationDate {
                                        Text(Self.dateFormatter.string(from: date))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer()

                                let est = VideoCompressionPreset.balanced1080p.estimate(for: video)
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("-\(est.savingsPercent)%")
                                        .font(.caption.bold().monospacedDigit())
                                        .foregroundStyle(.teal)
                                    Text("~\(est.formattedEstimatedOutput)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    Text(L10n.format("compress.list_header", videos.count))
                } footer: {
                    Text(L10n.tr("compress.list_footer"))
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L10n.tr("compress.title"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Compression Studio View

struct VideoCompressionDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var viewModel: GalleryViewModel

    let item: MediaItem
    let isPresentedModally: Bool

    @State private var selectedPreset: VideoCompressionPreset = .balanced1080p
    @State private var didDeleteOriginal = false

    private static let detailDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        List {
            originalVideoHeroSection

            if !didDeleteOriginal {
                presetsSection
            }

            compressionActionAndResultSection(compressionState: viewModel.compressionState)
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L10n.tr("compress.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if isPresentedModally {
                    Button(L10n.tr("action.close")) {
                        viewModel.cancelVideoCompression()
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            if viewModel.compressionState.result?.originalItem.id != item.id {
                viewModel.resetVideoCompressionState()
            }
        }
        .onDisappear {
            if !viewModel.compressionState.isCompressing {
                viewModel.resetVideoCompressionState()
            }
        }
    }

    // MARK: - Hero Section

    private var originalVideoHeroSection: some View {
        Section {
            HStack(spacing: 14) {
                MediaThumbnailView(
                    item: item,
                    targetSize: CGSize(width: 220, height: 220),
                    cornerRadius: 10,
                    loadThumbnail: viewModel.loadThumbnail,
                    cancelRequest: viewModel.cancelThumbnailRequest
                )
                .frame(width: 78, height: 78)

                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.format("compress.original_hero", item.formattedFileSize))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.primary)

                    HStack(spacing: 6) {
                        if let duration = item.formattedDuration {
                            Text(duration)
                        }
                        if !item.formattedDimensions.isEmpty {
                            Text("· \(item.formattedDimensions) px")
                        }
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                    if let date = item.creationDate {
                        Text(Self.detailDateFormatter.string(from: date))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Presets Section

    private var presetsSection: some View {
        Section {
            ForEach(VideoCompressionPreset.allCases) { preset in
                let estimate = preset.estimate(for: item)
                let isSelected = (selectedPreset == preset)

                Button {
                    guard !viewModel.compressionState.isCompressing else { return }
                    Haptics.selectionChanged()
                    selectedPreset = preset
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(isSelected ? Color.blue : Color(UIColor.tertiaryLabel))
                            .padding(.top, 2)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(preset.title)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.primary)

                                Text(preset.badgeText)
                                    .font(.caption2.bold())
                                    .foregroundStyle(.teal)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.teal.opacity(0.14)))
                            }

                            Text(preset.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                            Text(
                                L10n.format(
                                    "compress.estimate_line",
                                    estimate.formattedEstimatedOutput,
                                    estimate.formattedEstimatedSaved,
                                    estimate.savingsPercent
                                )
                            )
                            .font(.caption.bold().monospacedDigit())
                            .foregroundStyle(.blue)
                            .padding(.top, 2)
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text(L10n.tr("compress.choose_quality"))
        }
    }

    // MARK: - Action & Verified Result Section

    @ViewBuilder
    private func compressionActionAndResultSection(compressionState: VideoCompressionState) -> some View {
        CompressionControlSectionView(
            viewModel: viewModel,
            compressionState: compressionState,
            item: item,
            selectedPreset: selectedPreset,
            didDeleteOriginal: $didDeleteOriginal,
            onDismissFlow: { dismiss() }
        )
    }
}

private struct CompressionControlSectionView: View {
    @ObservedObject var viewModel: GalleryViewModel
    @ObservedObject var compressionState: VideoCompressionState

    let item: MediaItem
    let selectedPreset: VideoCompressionPreset
    @Binding var didDeleteOriginal: Bool
    let onDismissFlow: () -> Void

    @State private var sharePayload: ShareAchievementPayload?

    var body: some View {
        Group {
            if didDeleteOriginal, let result = compressionState.result {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 46))
                            .foregroundStyle(.green)

                        Text(L10n.tr("compress.original_deleted_title"))
                            .font(.headline)
                            .foregroundStyle(.primary)

                        Text(L10n.format("compress.original_deleted_sub", result.formattedSavedSize))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        if result.savedBytes > 50_000_000 {
                            Button {
                                sharePayload = ShareAchievementPayload(
                                    formattedSize: result.formattedSavedSize
                                )
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.caption.bold())
                                    Text(L10n.tr("action.share_achievement"))
                                        .font(.subheadline.bold())
                                }
                                .foregroundStyle(.blue)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Capsule().fill(Color.blue.opacity(0.12)))
                            }
                            .buttonStyle(.plain)
                        }

                        Button(L10n.tr("action.done"), action: onDismissFlow)
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Color.blue))
                            .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
            } else if compressionState.isCompressing {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(compressionState.statusMessage)
                                .font(.subheadline.bold().monospacedDigit())
                                .foregroundStyle(.primary)

                            Spacer()

                            Text("\(Int((compressionState.progress * 100).rounded()))%")
                                .font(.subheadline.bold().monospacedDigit())
                                .foregroundStyle(.blue)
                        }

                        ProgressView(value: compressionState.progress, total: 1.0)
                            .tint(.blue)

                        Button(L10n.tr("compress.cancel_cta"), action: viewModel.cancelVideoCompression)
                            .font(.caption.bold())
                            .foregroundStyle(.red)
                    }
                    .padding(.vertical, 6)
                }
            } else if let result = compressionState.result, result.originalItem.id == item.id {
                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.green)

                            Text(L10n.tr("compress.saved_title"))
                                .font(.headline)
                                .foregroundStyle(.primary)
                        }

                        Text(result.comparisonSummary)
                            .font(.title3.bold().monospacedDigit())
                            .foregroundStyle(.blue)

                        Text(L10n.format("compress.verified_note", result.compressedItem.formattedFileSize))
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if let error = compressionState.errorMessage {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }

                        VStack(spacing: 10) {
                            Button {
                                Task {
                                    let deleted = await viewModel.deleteOriginalVideoAfterCompression(result)
                                    if deleted {
                                        didDeleteOriginal = true
                                    }
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    if compressionState.isDeletingOriginal {
                                        ProgressView()
                                            .tint(.white)
                                    } else {
                                        Image(systemName: "trash.fill")
                                    }
                                    Text(L10n.format("compress.delete_original_cta", result.formattedSavedSize))
                                        .font(.subheadline.bold().monospacedDigit())
                                }
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Capsule().fill(Color.red))
                            }
                            .buttonStyle(.plain)
                            .disabled(compressionState.isDeletingOriginal)

                            Button(L10n.tr("compress.keep_both_cta"), action: onDismissFlow)
                                .font(.subheadline.bold())
                                .foregroundStyle(.blue)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                } header: {
                    Text(L10n.tr("compress.result_section"))
                }
            } else {
                Section {
                    if let error = compressionState.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    Button {
                        viewModel.startVideoCompression(for: item, preset: selectedPreset)
                    } label: {
                        HStack {
                            Spacer()
                            Label(
                                L10n.format("compress.start_cta", selectedPreset.badgeText),
                                systemImage: "arrow.down.right.and.arrow.up.left"
                            )
                            .font(.headline)
                            .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.blue))
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(Color.clear)
                }
            }
        }
        .sheet(item: $sharePayload) { payload in
            ActivityShareSheet(items: payload.activityItems)
        }
    }
}

struct VideoCompressorView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationView {
            VideoCompressorView(viewModel: GalleryViewModel())
        }
        .navigationViewStyle(.stack)
    }
}
