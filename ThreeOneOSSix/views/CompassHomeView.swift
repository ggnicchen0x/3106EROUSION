import SwiftUI

/// Home page in the original Compass layout: a branding card with the logo,
/// version and support badge, then the device status card. Maintenance and
/// update notices from the auth service sit above the cards.
struct CompassHomeView: View {
    @Environment(\.appLanguage) private var language
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var authService: CompassAuthService
    let onOpenSettings: () -> Void
    let onOpenLogs: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let maintenance = authService.maintenanceNotice {
                        CompassMaintenanceBanner(message: maintenance.message)
                    } else if let update = authService.updateNotice {
                        CompassUpdateBanner(
                            version: update.latestVersion,
                            downloadURL: update.downloadURL
                        )
                    }
                    NavigationLink {
                        CompassScreenView()
                    } label: {
                        appCard
                    }
                    .buttonStyle(.plain)
                    deviceStatusSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 24)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .background(
                ZStack {
                    Color.black
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.02),
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.35)
                    )
                    .ignoresSafeArea()
                }
            )
            .navigationTitle(language.text("tab.home"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(Color(white: 0.06), for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 12) {
                        Button { onOpenLogs() } label: {
                            Image(systemName: "apple.terminal.fill")
                                .foregroundStyle(AppTheme.accent)
                        }
                        Button { onOpenSettings() } label: {
                            Image(systemName: "gear")
                                .foregroundStyle(AppTheme.accent)
                        }
                    }
                }
            }
        }
    }

    private var appCard: some View {
        HStack(spacing: 12) {
            AppLogo(size: 46)

            VStack(alignment: .leading, spacing: 2) {
                Text("Compass")
                    .font(.callout.weight(.semibold))
                Text(language.text("home.header_subtitle"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                supportedBadge

                Text("v\(AppInfo.appVersion)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .appCardBackground()
    }

    private var supportedBadge: some View {
        let tint = appState.isSupported ? AppTheme.statusGreen : Color.red
        return HStack(spacing: 4) {
            Image(systemName: appState.isSupported ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.caption2)
                .foregroundStyle(tint)
            Text(language.text(appState.isSupported ? "settings.supported" : "settings.unsupported"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tint)
                .lineLimit(1)
                .fixedSize()
        }
        .fixedSize()
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tint.opacity(0.12), in: Capsule())
    }

    private var deviceStatusSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(language.text("home.device_status"))
                .font(.footnote.weight(.bold))

            VStack(spacing: 0) {
                row(
                    icon: "iphone",
                    label: language.text("dashboard.hardware_model"),
                    value: AppInfo.displayMachineName
                )
                Divider().padding(.leading, 44)
                row(
                    icon: "gearshape",
                    label: language.text("settings.ios_version"),
                    value: "\(AppInfo.osVersion) (\(AppInfo.osBuild))"
                )
                Divider().padding(.leading, 44)

                HStack(spacing: 10) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(width: 26)
                    Text(language.text("home.exploit_compatibility"))
                        .font(.footnote)
                        .lineLimit(1)
                        .layoutPriority(-1)
                    Spacer(minLength: 4)
                    HStack(spacing: 5) {
                        PulsingDot(color: appState.isSupported ? AppTheme.statusGreen : .red)
                        Text(language.text(appState.isSupported ? "settings.supported" : "settings.unsupported"))
                            .font(.footnote)
                            .foregroundStyle(appState.isSupported ? AppTheme.statusGreen : .red)
                    }
                    .fixedSize()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
            }
            .appCardBackground()
        }
    }

    private func row(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(width: 26)
            Text(label)
                .font(.footnote)
            Spacer()
            Text(value)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
    }
}
