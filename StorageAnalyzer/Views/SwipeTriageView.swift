import Photos
import SwiftUI

/// Tab 3: Apple HIG Swipe Triage deck scaffold synced with `GalleryViewModel` selection state.
struct SwipeTriageView: View {
    @ObservedObject var viewModel: GalleryViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var triagedIDs: Set<String> = []
    @State private var history: [(id: String, markedForDeletion: Bool)] = []
    @State private var dragOffset: CGSize = .zero
    @State private var previewingItem: MediaItem?

    private let swipeThreshold: CGFloat = 95

    private var candidates: [MediaItem] {
        viewModel.items.filter { !triagedIDs.contains($0.id) }
    }

    private var currentItem: MediaItem? {
        candidates.first
    }

    private var nextItem: MediaItem? {
        candidates.dropFirst().first
    }

    var body: some View {
        VStack(spacing: 16) {
            if let item = currentItem {
                progressHeader(remainingCount: candidates.count, totalCount: viewModel.items.count)

                Spacer(minLength: 4)

                ZStack {
                    if let upcoming = nextItem {
                        triageCard(for: upcoming)
                            .scaleEffect(0.95)
                            .opacity(0.55)
                            .allowsHitTesting(false)
                    }

                    triageCard(for: item)
                        .offset(x: dragOffset.width, y: dragOffset.height * 0.12)
                        .rotationEffect(reduceMotion ? .zero : .degrees(Double(dragOffset.width / 24)))
                        .gesture(cardDragGesture(for: item))
                }
                .padding(.horizontal, 16)

                Spacer(minLength: 4)

                actionControls(for: item)
                    .padding(.bottom, viewModel.selectedCount > 0 ? 74 : 16)
            } else {
                emptyOrCompletedState
            }
        }
        .selectionFloatingChrome(viewModel: viewModel)
        .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("Swipe")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if !triagedIDs.isEmpty {
                    Button("Ulang") {
                        resetDeck()
                    }
                    .foregroundStyle(.blue)
                }
            }
        }
        .fullScreenCover(item: $previewingItem) { item in
            MediaPreviewSheetView(viewModel: viewModel, item: item)
        }
    }

    // MARK: - Subviews

    private func progressHeader(remainingCount: Int, totalCount: Int) -> some View {
        HStack {
            Text("\(remainingCount) dari \(totalCount) tersisa")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)

            Spacer()

            Text("Geser kiri hapus · kanan simpan")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private func triageCard(for item: MediaItem) -> some View {
        GeometryReader { geo in
            let cardSize = geo.size
            let targetSize = CGSize(width: 700, height: 700)

            ZStack(alignment: .bottomLeading) {
                MediaThumbnailView(
                    item: item,
                    targetSize: targetSize,
                    cornerRadius: 20,
                    loadThumbnail: viewModel.loadThumbnail,
                    cancelRequest: viewModel.cancelThumbnailRequest
                )
                .frame(width: cardSize.width, height: cardSize.height)
                .background(Color(UIColor.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.68)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(item.formattedFileSize)
                            .font(.title3.bold().monospacedDigit())
                            .foregroundStyle(.white)

                        if let duration = item.formattedDuration {
                            Text("• \(duration)")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.9))
                        }

                        Spacer()

                        Label(
                            item.isLocallyAvailable ? "Di iPhone" : "iCloud",
                            systemImage: item.isLocallyAvailable ? "iphone" : "icloud"
                        )
                        .font(.caption.bold())
                        .foregroundStyle(.white.opacity(0.9))
                    }

                    HStack(spacing: 6) {
                        Text(item.kind.indonesianShortName)
                        if let date = item.creationDate {
                            Text("·")
                            Text(date, style: .date)
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.82))
                }
                .padding(16)

                swipeDecisionBadge
            }
            .onAppear {
                viewModel.updateThumbnailPreheatWindow(
                    for: Array(candidates.prefix(4)),
                    targetSize: targetSize
                )
            }
        }
        .frame(maxWidth: 440, maxHeight: 500)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.kind.indonesianShortName), \(item.formattedFileSize)")
    }

    @ViewBuilder
    private var swipeDecisionBadge: some View {
        if dragOffset.width < -24 {
            VStack {
                HStack {
                    Spacer()
                    Text("HAPUS")
                        .font(.headline.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.red.opacity(0.92)))
                        .opacity(min(1, Double(-dragOffset.width - 24) / 60))
                }
                Spacer()
            }
            .padding(16)
        } else if dragOffset.width > 24 {
            VStack {
                HStack {
                    Text("SIMPAN")
                        .font(.headline.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.green.opacity(0.92)))
                        .opacity(min(1, Double(dragOffset.width - 24) / 60))
                    Spacer()
                }
                Spacer()
            }
            .padding(16)
        }
    }

    private func actionControls(for item: MediaItem) -> some View {
        HStack(spacing: 26) {
            Button {
                undoLastSwipe()
            } label: {
                Image(systemName: "arrow.uturn.backward.circle.fill")
                    .font(.system(size: 38))
                    .foregroundStyle(history.isEmpty ? Color(UIColor.quaternaryLabel) : Color.secondary)
            }
            .buttonStyle(.plain)
            .disabled(history.isEmpty)
            .accessibilityLabel("Batalkan Geseran Terakhir")

            Button {
                commitSwipe(for: item, markForDeletion: true)
            } label: {
                Image(systemName: "trash.circle.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tandai Untuk Dihapus")

            Button {
                previewingItem = item
            } label: {
                Image(systemName: "eye.circle.fill")
                    .font(.system(size: 38))
                    .foregroundStyle(.blue)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Pratinjau Penuh")

            Button {
                commitSwipe(for: item, markForDeletion: false)
            } label: {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(.green)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Simpan Item")
        }
    }

    private var emptyOrCompletedState: some View {
        VStack(spacing: 14) {
            Spacer()

            Image(systemName: viewModel.items.isEmpty ? "rectangle.stack" : "checkmark.seal.fill")
                .font(.system(size: 46))
                .foregroundStyle(viewModel.items.isEmpty ? Color.secondary : Color.green)

            Text(viewModel.items.isEmpty ? "Belum Ada Media" : "Semua Item Sudah Ditinjau")
                .font(.title3.bold())
                .foregroundStyle(.primary)

            Text(
                viewModel.items.isEmpty
                    ? "Pindai galeri terlebih dahulu untuk mulai meninjau file satu per satu."
                    : "Buka tombol Tinjau di bawah untuk menghapus item yang sudah Anda tandai."
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 36)

            if !viewModel.items.isEmpty && !triagedIDs.isEmpty {
                Button("Mulai Tinjau Lagi") {
                    resetDeck()
                }
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(Capsule().fill(Color.blue))
                .padding(.top, 4)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Actions

    private func cardDragGesture(for item: MediaItem) -> some Gesture {
        DragGesture()
            .onChanged { value in
                dragOffset = value.translation
            }
            .onEnded { value in
                if value.translation.width <= -swipeThreshold {
                    commitSwipe(for: item, markForDeletion: true)
                } else if value.translation.width >= swipeThreshold {
                    commitSwipe(for: item, markForDeletion: false)
                } else {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) {
                        dragOffset = .zero
                    }
                }
            }
    }

    private func commitSwipe(for item: MediaItem, markForDeletion: Bool) {
        Haptics.selectionChanged()
        viewModel.setSelection(markForDeletion, for: item)

        let animation: Animation? = reduceMotion ? nil : .easeOut(duration: 0.2)
        withAnimation(animation) {
            triagedIDs.insert(item.id)
            history.append((id: item.id, markedForDeletion: markForDeletion))
            dragOffset = .zero
        }
    }

    private func undoLastSwipe() {
        guard let last = history.popLast() else { return }
        Haptics.selectionChanged()
        triagedIDs.remove(last.id)
        if last.markedForDeletion, let item = viewModel.items.first(where: { $0.id == last.id }) {
            viewModel.setSelection(false, for: item)
        }
    }

    private func resetDeck() {
        Haptics.selectionChanged()
        triagedIDs.removeAll()
        history.removeAll()
        dragOffset = .zero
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
