import SwiftUI

/// Profile page in the original Compass layout: a membership card with the
/// red accent bar, the license login card when signed out, license details,
/// device and server cards, and sign-out. All state comes from
/// `CompassAuthService`; this view only presents it.
struct CompassLicenseView: View {
    @Environment(\.appLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var authService: CompassAuthService

    @State private var entranceShown = false
    @State private var licenseKey = ""
    @State private var isLoggingIn = false
    @State private var loginErrorMessage: String?
    @State private var showLoginError = false
    @State private var showSettings = false
    @State private var showServerConfigSheet = false
    @State private var showLogoutConfirm = false
    @State private var validationMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                banners
                membershipCard
                if authService.isAuthenticated, let session = authService.session {
                    licenseDetailsCard(session)
                } else {
                    loginCard
                    getKeyCard
                }
                deviceCard
                serverCard
                if authService.isAuthenticated {
                    actionsCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .background(AppTheme.pageBackground.ignoresSafeArea())
        .navigationTitle(language.text("tab.profile"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarBackground(Color(white: 0.06), for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gear")
                        .foregroundStyle(AppTheme.accent)
                }
            }
        }
        .opacity(entranceShown ? 1 : 0)
        .offset(y: entranceShown ? 0 : 10)
        .onAppear {
            guard !entranceShown, !reduceMotion else {
                entranceShown = true
                return
            }
            withAnimation(.easeOut(duration: 0.3)) {
                entranceShown = true
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(authService)
                .environment(\.appLanguage, language)
        }
        .sheet(isPresented: $showServerConfigSheet) {
            CompassServerConfigSheet()
                .environmentObject(authService)
                .environment(\.appLanguage, language)
        }
        .alert(language.text("login.failed_title"), isPresented: $showLoginError) {
            Button(language.text("common.ok"), role: .cancel) {}
        } message: {
            Text(loginErrorMessage ?? language.text("login.error_unknown"))
        }
        .confirmationDialog(
            language.text("compass.logout_confirm_title"),
            isPresented: $showLogoutConfirm,
            titleVisibility: .visible
        ) {
            Button(language.text("compass.sign_out"), role: .destructive) {
                authService.logout(reason: language.text("compass.signed_out_message"))
            }
            Button(language.text("common.cancel"), role: .cancel) {}
        } message: {
            Text(language.text("compass.logout_confirm_message"))
        }
    }

    // MARK: - Notices

    @ViewBuilder
    private var banners: some View {
        if let notice = authService.statusNotice {
            CompassStatusBanner(notice: notice) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    authService.dismissNotice()
                }
            }
        }
        if let maintenance = authService.maintenanceNotice {
            CompassMaintenanceBanner(message: maintenance.message)
        } else if let update = authService.updateNotice {
            CompassUpdateBanner(
                version: update.latestVersion,
                downloadURL: update.downloadURL
            )
        }
    }

    // MARK: - Membership

    @ViewBuilder
    private var membershipCard: some View {
        if authService.isAuthenticated {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(statusColor.opacity(0.14))
                        .frame(width: 56, height: 56)
                    Image(systemName: statusIcon)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(statusColor)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(statusTitle)
                        .font(.title3.weight(.medium))
                    Text(statusSubtitle)
                        .font(.caption.monospaced())
                        .foregroundStyle(Color(white: 0.45))
                }

                Spacer()

                PulsingDot(color: statusColor)
            }
            .padding(16)
            .background(AccentBarCard(cornerRadius: 16))
        } else {
            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Color(white: 0.10))
                        .frame(width: 72, height: 72)
                    Image(systemName: "lock.fill")
                        .font(.system(size: 26, weight: .regular))
                        .foregroundStyle(Color(white: 0.4))
                }

                Text(language.text("account.no_membership"))
                    .font(.title3.weight(.medium))

                Text(language.text("account.activate_key"))
                    .font(.caption)
                    .foregroundStyle(Color(white: 0.45))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .background(AccentBarCard(cornerRadius: 16))
        }
    }

    // MARK: - Signed out

    private var loginCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            cardHeader(icon: "key.fill", title: language.text("account.license_login"))

            VStack(alignment: .leading, spacing: 8) {
                Text(language.text("account.license_key_label"))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color(white: 0.4))
                    .tracking(1.2)

                HStack(spacing: 12) {
                    Image(systemName: "key.fill")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.accent.opacity(0.6))

                    TextField(
                        "",
                        text: $licenseKey,
                        prompt: Text("XXXX-XXXX-XXXX-XXXX").foregroundColor(Color(white: 0.3))
                    )
                    .font(.callout.monospaced())
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit { performLogin() }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(white: 0.07))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            trimmedKey.isEmpty ? Color.white.opacity(0.06) : AppTheme.accent.opacity(0.3),
                            lineWidth: 0.5
                        )
                )
            }

            Button(action: performLogin) {
                HStack(spacing: 8) {
                    if isLoggingIn {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(0.85)
                    } else {
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.body.weight(.medium))
                    }
                    Text(isLoggingIn ? language.text("account.authenticating") : language.text("account.login"))
                        .font(.body.weight(.medium))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(trimmedKey.isEmpty ? AppTheme.accent.opacity(0.3) : AppTheme.accent)
                )
            }
            .disabled(isLoggingIn || trimmedKey.isEmpty)

            HStack(spacing: 6) {
                Image(systemName: "lock.shield.fill")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.statusGreen)
                Text("Device ID: \(authService.deviceIdentifier.prefix(12))...")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.white.opacity(0.35))
            }
            .padding(.top, 4)
        }
        .padding(16)
        .appCardBackground(cornerRadius: 14)
    }

    private var getKeyCard: some View {
        Button {
            if let url = URL(string: "https://t.me/nxvoid12") {
                UIApplication.shared.open(url)
            }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [AppTheme.accent.opacity(0.18), AppTheme.accent.opacity(0.06)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 40, height: 40)
                    Image(systemName: "key.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppTheme.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(language.text("account.get_key"))
                        .font(.subheadline.weight(.medium))
                    Text(language.text("account.get_key_subtitle"))
                        .font(.caption)
                        .foregroundStyle(Color(white: 0.45))
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color(white: 0.3))
            }
            .padding(14)
            .background(AccentBarCard(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Signed in

    private func licenseDetailsCard(_ session: CompassSession) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            cardHeader(icon: "key.fill", title: language.text("compass.license_details"))

            infoRow(
                label: language.text("login.key_label"),
                value: session.maskedLicenseKey,
                valueFont: .caption.monospaced()
            )
            Divider().overlay(Color(white: 0.15))

            if session.isLifetime {
                infoRow(
                    label: language.text("compass.expiration"),
                    value: language.text("compass.lifetime"),
                    valueColor: AppTheme.statusGreen
                )
            } else if let remaining = session.remainingSeconds() {
                infoRow(
                    label: language.text("compass.remaining"),
                    value: CompassSession.formatRemaining(remaining),
                    valueColor: AppTheme.statusGreen
                )
            }

            if let expiryDate = session.expiryDate {
                infoRow(
                    label: language.text("compass.expires_on"),
                    value: expiryDate.formatted(date: .abbreviated, time: .shortened)
                )
            }

            if let lastValidated = authService.lastValidatedAt {
                infoRow(
                    label: language.text("compass.last_validated"),
                    value: lastValidated.formatted(date: .omitted, time: .shortened)
                )
            }

            if let validationMessage {
                Text(validationMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .appCardBackground(cornerRadius: 14)
    }

    private var deviceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardHeader(icon: "iphone", title: language.text("common.device"))

            infoRow(label: language.text("dashboard.hardware_model"), value: AppInfo.displayMachineName)
            Divider().overlay(Color(white: 0.15))
            infoRow(
                label: language.text("settings.ios_version"),
                value: "\(AppInfo.osVersion) (\(AppInfo.osBuild))"
            )
            Divider().overlay(Color(white: 0.15))
            infoRow(
                label: language.text("compass.device_id"),
                value: truncatedID(authService.deviceIdentifier),
                valueFont: .caption.monospaced()
            )
            if let udid = authService.enrolledUDID {
                Divider().overlay(Color(white: 0.15))
                infoRow(
                    label: language.text("compass.enrolled_udid"),
                    value: truncatedID(udid),
                    valueFont: .caption.monospaced()
                )
            }
        }
        .padding(16)
        .appCardBackground(cornerRadius: 14)
    }

    private var serverCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardHeader(icon: "server.rack", title: language.text("compass.server_section"))

            infoRow(
                label: language.text("compass.server_status"),
                value: authService.isConfigured
                    ? (authService.configuration.baseURL?.host ?? language.text("compass.configured"))
                    : language.text("compass.not_configured")
            )
            if let serverStatus = authService.serverStatus {
                Divider().overlay(Color(white: 0.15))
                infoRow(label: language.text("compass.service_state"), value: serverStatus.appStatus)
            }

            Divider().overlay(Color(white: 0.15))
            Button {
                showServerConfigSheet = true
            } label: {
                HStack {
                    Text(language.text("compass.configure_server"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppTheme.accent)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color(white: 0.3))
                }
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .appCardBackground(cornerRadius: 14)
    }

    private var actionsCard: some View {
        VStack(spacing: 0) {
            Button {
                Task {
                    validationMessage = nil
                    let result = await authService.validateSession()
                    validationMessage = result.valid
                        ? language.text("compass.validation_ok")
                        : (result.detail ?? language.text("compass.validation_failed"))
                }
            } label: {
                HStack {
                    Label(language.text("compass.validate_now"), systemImage: "checkmark.shield")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    if authService.isValidating {
                        ProgressView().controlSize(.small)
                    }
                }
                .foregroundStyle(.white)
                .padding(16)
            }
            .disabled(authService.isValidating || !authService.isConfigured)

            Divider().overlay(Color(white: 0.15))

            Button(role: .destructive) {
                showLogoutConfirm = true
            } label: {
                HStack {
                    Label(language.text("compass.sign_out"), systemImage: "rectangle.portrait.and.arrow.right")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                }
                .foregroundStyle(AppTheme.accent)
                .padding(16)
            }
        }
        .buttonStyle(.plain)
        .appCardBackground(cornerRadius: 14)
    }

    // MARK: - Shared pieces

    private func cardHeader(icon: String, title: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppTheme.accent)
            Text(title)
                .font(.caption.weight(.medium))
                .textCase(.uppercase)
                .foregroundStyle(Color(white: 0.45))
                .tracking(0.5)
        }
        .padding(.bottom, 4)
    }

    private func infoRow(
        label: String,
        value: String,
        valueFont: Font = .subheadline,
        valueColor: Color? = nil
    ) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Color(white: 0.45))
            Spacer()
            Text(value)
                .font(valueFont)
                .foregroundStyle(valueColor ?? .primary)
        }
    }

    // MARK: - Actions

    private var trimmedKey: String {
        licenseKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func performLogin() {
        let key = trimmedKey
        guard !key.isEmpty, !isLoggingIn else { return }
        isLoggingIn = true
        loginErrorMessage = nil
        Task {
            let result = await authService.login(licenseKey: key)
            await MainActor.run {
                isLoggingIn = false
                switch result {
                case .success:
                    licenseKey = ""
                case .failure(let error):
                    loginErrorMessage = error.localizedDescription
                    showLoginError = true
                }
            }
        }
    }

    private func truncatedID(_ id: String) -> String {
        guard id.count > 16 else { return id }
        return "\(id.prefix(8))…\(id.suffix(6))"
    }

    private var statusColor: Color {
        switch authService.status {
        case .active: return AppTheme.statusGreen
        case .expired, .banned, .revoked: return .red
        case .maintenance, .updateRequired: return .orange
        case .unconfigured, .unauthenticated: return .secondary
        }
    }

    private var statusIcon: String {
        switch authService.status {
        case .active: return "checkmark.shield.fill"
        case .expired: return "clock.badge.exclamationmark"
        case .banned, .revoked: return "xmark.shield.fill"
        case .maintenance: return "wrench.and.screwdriver.fill"
        case .updateRequired: return "arrow.down.app.fill"
        case .unconfigured: return "server.rack"
        case .unauthenticated: return "person.crop.circle.badge.questionmark"
        }
    }

    private var statusTitle: String {
        switch authService.status {
        case .active: return language.text("compass.status_active")
        case .expired: return language.text("compass.status_expired")
        case .banned: return language.text("compass.status_banned")
        case .revoked: return language.text("compass.status_revoked")
        case .maintenance: return language.text("compass.maintenance_title")
        case .updateRequired: return language.text("compass.update_required_title")
        case .unconfigured: return language.text("compass.not_configured")
        case .unauthenticated: return language.text("compass.status_signed_out")
        }
    }

    private var statusSubtitle: String {
        switch authService.status {
        case .active:
            return authService.session?.maskedLicenseKey ?? ""
        case .unconfigured:
            return language.text("compass.not_configured_hint")
        case .unauthenticated:
            return language.text("compass.no_session_message")
        default:
            return authService.lastError ?? ""
        }
    }
}

private struct CompassServerConfigSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLanguage) private var language
    @EnvironmentObject private var authService: CompassAuthService

    @State private var urlText = ""
    @State private var allowInsecureHTTP = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://api.example.com", text: $urlText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
#if DEBUG
                    Toggle(language.text("compass.allow_http_dev"), isOn: $allowInsecureHTTP)
#endif
                } header: {
                    Text(language.text("compass.server_url_label"))
                } footer: {
                    Text(language.text("compass.server_url_footer"))
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle(language.text("compass.configure_server"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language.text("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("common.done")) {
                        let result = authService.updateServerConfiguration(
                            rawURL: urlText,
                            allowInsecureHTTP: allowInsecureHTTP
                        )
                        switch result {
                        case .success:
                            dismiss()
                        case .failure(let error):
                            errorMessage = error.localizedDescription
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                urlText = authService.configuration.baseURL?.absoluteString ?? ""
                allowInsecureHTTP = authService.configuration.allowInsecureHTTP
            }
        }
    }
}
