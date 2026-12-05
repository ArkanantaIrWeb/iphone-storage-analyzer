import SwiftUI

/// Minimalist Apple-style onboarding and permission handling screen for PhotoKit `.readWrite` access.
struct PermissionView: View {
    let authorizationState: PhotoAuthorizationState
    let onRequestAccess: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(spacing: 28) {
            Spacer()

            VStack(spacing: 18) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(Color.accentColor.opacity(0.12))
                        .frame(width: 88, height: 88)

                    Image(systemName: iconName)
                        .font(.system(size: 38, weight: .medium))
                        .foregroundColor(.accentColor)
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

            HStack(spacing: 10) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.green)

                Text("100% on-device analysis. Your photos never leave your iPhone.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(.secondarySystemBackground))
            )

            Spacer()

            actionArea
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground).ignoresSafeArea())
        .navigationBarHidden(true)
    }

    @ViewBuilder
    private var actionArea: some View {
        switch authorizationState {
        case .notDetermined:
            Button(action: onRequestAccess) {
                Text("Allow Photo Library Access")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

        case .denied:
            VStack(spacing: 12) {
                Button(action: onOpenSettings) {
                    Label("Open Settings", systemImage: "gear")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Text("Enable Photos access in Settings → Storage Analyzer → Photos.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }

        case .restricted:
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                Text("Photo library access is restricted on this device (e.g., Screen Time or MDM).")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.leading)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(.secondarySystemBackground))
            )

        case .authorized, .limited:
            EmptyView()
        }
    }

    private var iconName: String {
        switch authorizationState {
        case .denied, .restricted:
            return "photo.on.rectangle.angled"
        case .notDetermined, .authorized, .limited:
            return "photo.on.rectangle.angled"
        }
    }

    private var titleText: String {
        switch authorizationState {
        case .notDetermined:
            return "See What Takes Up Space"
        case .denied:
            return "Photo Access Needed"
        case .restricted:
            return "Photo Access Restricted"
        case .authorized, .limited:
            return "Ready to Scan"
        }
    }

    private var subtitleText: String {
        switch authorizationState {
        case .notDetermined:
            return "Storage Analyzer inspects your photos, Live Photos, videos, and screen recordings locally to calculate exact file sizes."
        case .denied:
            return "Access to your photo library is currently turned off. Allow Read & Write access in Settings to analyze and clean large media."
        case .restricted:
            return "System restrictions prevent this app from accessing the photo library."
        case .authorized, .limited:
            return "Your library is ready to analyze."
        }
    }
}

struct PermissionView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            PermissionView(
                authorizationState: .notDetermined,
                onRequestAccess: {},
                onOpenSettings: {}
            )
            PermissionView(
                authorizationState: .denied,
                onRequestAccess: {},
                onOpenSettings: {}
            )
            PermissionView(
                authorizationState: .restricted,
                onRequestAccess: {},
                onOpenSettings: {}
            )
        }
    }
}
