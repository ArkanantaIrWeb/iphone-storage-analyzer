import SwiftUI

/// Minimalist, beginner-friendly PhotoKit permission screen in plain Indonesian.
struct PermissionView: View {
    let authorizationState: PhotoAuthorizationState
    let onRequestAccess: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(spacing: 26) {
            Spacer()

            VStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(Color(UIColor.systemBlue).opacity(0.12))
                        .frame(width: 88, height: 88)

                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 38, weight: .medium))
                        .foregroundColor(Color(UIColor.systemBlue))
                }

                Text(titleText)
                    .font(.system(size: 26, weight: .bold))
                    .multilineTextAlignment(.center)
                    .foregroundColor(.primary)

                Text(subtitleText)
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 12)
            }

            VStack(alignment: .leading, spacing: 10) {
                featureRow(
                    icon: "lock.shield.fill",
                    color: Color(UIColor.systemGreen),
                    text: L10n.tr("permission.feature.privacy")
                )
                featureRow(
                    icon: "sparkles",
                    color: Color(UIColor.systemBlue),
                    text: L10n.tr("permission.feature.smart")
                )
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
            )

            Spacer()

            actionArea
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
        .navigationBarHidden(true)
    }

    private func featureRow(icon: String, color: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 22)

            Text(text)
                .font(.footnote)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var actionArea: some View {
        switch authorizationState {
        case .notDetermined:
            Button(action: onRequestAccess) {
                Text(L10n.tr("permission.allow_button"))
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

        case .denied:
            VStack(spacing: 12) {
                Button(action: onOpenSettings) {
                    Label(L10n.tr("permission.open_settings"), systemImage: "gear")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Text(L10n.tr("permission.denied_hint"))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }

        case .restricted:
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                Text(L10n.tr("permission.restricted_hint"))
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.leading)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
            )

        case .authorized, .limited:
            EmptyView()
        }
    }

    private var titleText: String {
        switch authorizationState {
        case .notDetermined:
            return L10n.tr("permission.title.not_determined")
        case .denied:
            return L10n.tr("permission.title.denied")
        case .restricted:
            return L10n.tr("permission.title.restricted")
        case .authorized, .limited:
            return L10n.tr("permission.title.ready")
        }
    }

    private var subtitleText: String {
        switch authorizationState {
        case .notDetermined:
            return L10n.tr("permission.subtitle.not_determined")
        case .denied:
            return L10n.tr("permission.subtitle.denied")
        case .restricted:
            return L10n.tr("permission.subtitle.restricted")
        case .authorized, .limited:
            return L10n.tr("permission.subtitle.ready")
        }
    }
}

struct PermissionView_Previews: PreviewProvider {
    static var previews: some View {
        PermissionView(
            authorizationState: .notDetermined,
            onRequestAccess: {},
            onOpenSettings: {}
        )
    }
}
