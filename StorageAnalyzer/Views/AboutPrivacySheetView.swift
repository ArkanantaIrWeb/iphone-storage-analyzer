import SwiftUI

/// Native `.insetGrouped` Indie Privacy, Quick Settings, and Achievement Sharing sheet.
struct AboutPrivacySheetView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var viewModel: GalleryViewModel

    @State private var didClearCacheFeedback = false
    @State private var sharePayload: ShareAchievementPayload?

    private var appVersionText: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return L10n.format("about.version", short)
    }

    var body: some View {
        NavigationView {
            List {
                appIdentitySection
                freeAndPrivacyPromiseSection
                quickSettingsSection

                if viewModel.lifetimeFreedBytes > 0 {
                    shareMilestoneSection
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(L10n.tr("about.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(L10n.tr("action.done")) {
                        dismiss()
                    }
                    .font(.body.bold())
                }
            }
            .sheet(item: $sharePayload) { payload in
                ActivityShareSheet(items: payload.activityItems)
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - Sections

    private var appIdentitySection: some View {
        Section {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.blue)
                        .frame(width: 58, height: 58)

                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Storage Analyzer")
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Text(appVersionText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                    Text(L10n.tr("about.tagline"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var freeAndPrivacyPromiseSection: some View {
        Section {
            Text(L10n.tr("about.promise.headline"))
                .font(.subheadline.bold())
                .foregroundStyle(.blue)
                .padding(.vertical, 4)

            promiseRow(
                icon: "iphone.radiowaves.left.and.right",
                color: .green,
                title: L10n.tr("about.promise.offline_title"),
                subtitle: L10n.tr("about.promise.offline_sub")
            )

            promiseRow(
                icon: "heart.fill",
                color: .pink,
                title: L10n.tr("about.promise.free_title"),
                subtitle: L10n.tr("about.promise.free_sub")
            )

            promiseRow(
                icon: "trash.slash.fill",
                color: .orange,
                title: L10n.tr("about.promise.safe_title"),
                subtitle: L10n.tr("about.promise.safe_sub")
            )
        } header: {
            Text(L10n.tr("about.promise.section"))
        }
    }

    private var quickSettingsSection: some View {
        Section {
            Picker(L10n.tr("about.settings.grid_density"), selection: $viewModel.gridDensity) {
                ForEach(GridDensity.allCases) { density in
                    Text(density.title).tag(density)
                }
            }

            Picker(L10n.tr("about.settings.similarity"), selection: $viewModel.similaritySensitivity) {
                ForEach(SimilaritySensitivity.allCases) { sensitivity in
                    Text(sensitivity.title).tag(sensitivity)
                }
            }

            Button {
                viewModel.clearAllCachesAndRescan()
                didClearCacheFeedback = true
            } label: {
                HStack {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundStyle(.red)
                    Text(L10n.tr("about.settings.clear_cache"))
                        .foregroundStyle(.red)
                    Spacer()
                }
            }
            .buttonStyle(.plain)

            if didClearCacheFeedback {
                Text(L10n.tr("about.settings.cache_cleared"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.tr("about.settings.section"))
        }
    }

    private var shareMilestoneSection: some View {
        Section {
            Button {
                sharePayload = ShareAchievementPayload(
                    formattedSize: viewModel.formattedLifetimeFreedSize
                )
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.body.bold())
                        .foregroundStyle(.blue)

                    Text(L10n.format("about.share.cta", viewModel.formattedLifetimeFreedSize))
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(.blue)

                    Spacer()
                }
            }
            .buttonStyle(.plain)
        } header: {
            Text(L10n.tr("about.share.section"))
        }
    }

    private func promiseRow(
        icon: String,
        color: Color,
        title: String,
        subtitle: String
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 7)
                    .fill(color)
                    .frame(width: 28, height: 28)

                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }
}

struct AboutPrivacySheetView_Previews: PreviewProvider {
    static var previews: some View {
        AboutPrivacySheetView(viewModel: GalleryViewModel())
    }
}
