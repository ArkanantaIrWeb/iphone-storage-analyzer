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

                        Text("Tidak Ada Video Besar (> 30 MB)")
                            .font(.headline)
                            .foregroundStyle(.primary)

                        Text("Semua video di galeri Anda sudah berukuran ringkas.")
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
                    Text("Video di Atas 30 MB (\(videos.count))")
                } footer: {
                    Text("Kompresi menggunakan format HEVC (H.265) di perangkat dan tetap menyimpan tanggal, lokasi, serta status favorit video asli.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Kompres Video")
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
        .navigationTitle("Kompres Video")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if isPresentedModally {
                    Button("Tutup") {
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
                    Text("Video Asli · \(item.formattedFileSize)")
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

                            Text("Estimasi: \(estimate.formattedEstimatedOutput) · Hemat ~\(estimate.formattedEstimatedSaved) (\(estimate.savingsPercent)%)")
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
            Text("Pilih Kualitas Kompresi")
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

    var body: some View {
        if didDeleteOriginal, let result = compressionState.result {
            Section {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 46))
                        .foregroundStyle(.green)

                    Text("Video Asli Dihapus Aman")
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Text("Anda berhasil menghemat \(result.formattedSavedSize) sementara salinan terkompresi tetap aman di Galeri Foto.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Button("Selesai", action: onDismissFlow)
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

                    Button("Batalkan Kompresi", action: viewModel.cancelVideoCompression)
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

                        Text("Berhasil Disimpan ke Galeri")
                            .font(.headline)
                            .foregroundStyle(.primary)
                    }

                    Text(result.comparisonSummary)
                        .font(.title3.bold().monospacedDigit())
                        .foregroundStyle(.blue)

                    Text("Video baru (\(result.compressedItem.formattedFileSize)) sudah diverifikasi tersimpan di Galeri Foto dengan tanggal, lokasi, & status favorit asli.")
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
                                Text("Hapus Video Asli (Hemat \(result.formattedSavedSize))")
                                    .font(.subheadline.bold().monospacedDigit())
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Color.red))
                        }
                        .buttonStyle(.plain)
                        .disabled(compressionState.isDeletingOriginal)

                        Button("Simpan Keduanya", action: onDismissFlow)
                            .font(.subheadline.bold())
                            .foregroundStyle(.blue)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
            } header: {
                Text("Hasil Kompresi")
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
                        Label("Mulai Kompres (\(selectedPreset.badgeText))", systemImage: "arrow.down.right.and.arrow.up.left")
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
}

struct VideoCompressorView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationView {
            VideoCompressorView(viewModel: GalleryViewModel())
        }
        .navigationViewStyle(.stack)
    }
}
