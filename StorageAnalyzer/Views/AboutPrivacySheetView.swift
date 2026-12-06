import SwiftUI

/// Native `.insetGrouped` Indie Privacy, Quick Settings, Developer Credits, and Achievement Sharing sheet.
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
                quickSettingsSection
                freeAndPrivacyPromiseSection
                developerSection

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
        .id(viewModel.appLanguage)
    }

    // MARK: - Sections

    private var appIdentitySection: some View {
        Section {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.blue)
                        .frame(width: 54, height: 54)

                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 24, weight: .semibold))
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

    private var quickSettingsSection: some View {
        Section {
            Picker(L10n.tr("language.title"), selection: $viewModel.appLanguage) {
                ForEach(AppLanguage.allCases) { language in
                    Text(language.title).tag(language)
                }
            }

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

    private var freeAndPrivacyPromiseSection: some View {
        Section {
            promiseRow(
                icon: "lock.shield.fill",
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

    private var developerSection: some View {
        Section {
            HStack(spacing: 12) {
                SettingsIconSquare(systemImage: "person.fill", color: .blue)

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.tr("about.developer.creator"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Arkananta Irsyadillah")
                        .font(.subheadline.bold())
                        .foregroundStyle(.primary)
                }
            }
            .padding(.vertical, 2)

            if let igURL = URL(string: "https://instagram.com/flyto.sugar") {
                Link(destination: igURL) {
                    HStack(spacing: 12) {
                        SettingsIconSquare(systemImage: "camera.fill", color: .purple)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.tr("about.developer.instagram"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("@flyto.sugar")
                                .font(.subheadline.bold())
                                .foregroundStyle(.blue)
                        }

                        Spacer()

                        Image(systemName: "arrow.up.right")
                            .font(.caption.bold())
                            .foregroundStyle(Color(UIColor.tertiaryLabel))
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, 2)
                }
            }
        } header: {
            Text(L10n.tr("about.developer.section"))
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
            SettingsIconSquare(systemImage: icon, color: color)
                .padding(.top, 2)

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
        .padding(.vertical, 3)
    }
}

private struct SettingsIconSquare: View {
    let systemImage: String
    let color: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7)
                .fill(color)
                .frame(width: 28, height: 28)

            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
        }
        .accessibilityHidden(true)
    }
}

struct AboutPrivacySheetView_Previews: PreviewProvider {
    static var previews: some View {
        AboutPrivacySheetView(viewModel: GalleryViewModel())
    }
}
