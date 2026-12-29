import SwiftUI

struct CompassLicenseView: View {
    @Environment(\.appLanguage) private var language
    @EnvironmentObject private var authService: CompassAuthService

    @State private var showLoginSheet = false
    @State private var showLogoutConfirm = false
    @State private var showServerConfigSheet = false
    @State private var validationMessage: String?

    var body: some View {
        List {
            if let notice = authService.statusNotice {
                Section {
                    CompassStatusBanner(notice: notice) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            authService.dismissNotice()
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }

            if let maintenance = authService.maintenanceNotice {
                Section {
                    CompassMaintenanceBanner(message: maintenance.message)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            } else if let update = authService.updateNotice {
                Section {
                    CompassUpdateBanner(
                        version: update.latestVersion,
                        downloadURL: update.downloadURL
                    )
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }

            statusHeaderSection

            if let session = authService.session {
                sessionDetailsSection(session)
            } else {
                unauthenticatedEmptySection
            }

            deviceSection
            serverSection
            actionsSection
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(AppTheme.pageBackground.ignoresSafeArea())
        .listRowBackground(AppTheme.cardFill)
        .navigationTitle(language.text("compass.license_title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarBackground(Color(white: 0.06), for: .navigationBar)
        .sheet(isPresented: $showLoginSheet) {
            NavigationStack {
                CompassLoginView { key in
                    let result = await authService.login(licenseKey: key)
                    switch result {
                    case .success:
                        showLoginSheet = false
                        return nil
                    case .failure(let error):
                        return error.localizedDescription
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(language.text("common.cancel")) {
                            showLoginSheet = false
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showServerConfigSheet) {
            CompassServerConfigSheet()
                .environmentObject(authService)
                .environment(\.appLanguage, language)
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

    private var statusHeaderSection: some View {
        Section {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(statusColor.opacity(0.14))
                        .frame(width: 44, height: 44)
                    Image(systemName: statusIcon)
                        .font(.title3.weight(.semibold))
                        .foregroundColor(statusColor)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(statusTitle)
                        .font(.headline)
                    Text(statusSubtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                PulsingDot(color: statusColor)
            }
            .padding(14)
            .appCardBackground(cornerRadius: 16)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        }
        .listRowBackground(Color.clear)
    }

    private func sessionDetailsSection(_ session: CompassSession) -> some View {
        Section(language.text("compass.license_details")) {
            LabeledContent(language.text("login.key_label"), value: session.maskedLicenseKey)
                .font(.footnote.monospaced())

            if session.isLifetime {
                LabeledContent(language.text("compass.expiration"), value: language.text("compass.lifetime"))
            } else if let remaining = session.remainingSeconds() {
                LabeledContent(
                    language.text("compass.remaining"),
                    value: CompassSession.formatRemaining(remaining)
                )
            }

            if let expiryDate = session.expiryDate {
                LabeledContent(
                    language.text("compass.expires_on"),
                    value: expiryDate.formatted(date: .abbreviated, time: .shortened)
                )
            }

            if let lastValidated = authService.lastValidatedAt {
                LabeledContent(
                    language.text("compass.last_validated"),
                    value: lastValidated.formatted(date: .omitted, time: .shortened)
                )
            }

            if let validationMessage {
                Text(validationMessage)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var unauthenticatedEmptySection: some View {
        Section {
            VStack(spacing: 10) {
                Image(systemName: "key.horizontal")
                    .font(.system(size: AppTheme.emptyIconSize, weight: .light))
                    .foregroundColor(AppTheme.accent)
                Text(language.text("compass.no_session_title"))
                    .font(.subheadline.weight(.semibold))
                Text(language.text("compass.no_session_message"))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    showLoginSheet = true
                } label: {
                    Text(language.text("compass.sign_in"))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
    }

    private var deviceSection: some View {
        Section(language.text("common.device")) {
            LabeledContent(language.text("dashboard.hardware_model"), value: AppInfo.displayMachineName)
            LabeledContent(language.text("settings.ios_version"), value: "\(AppInfo.osVersion) (\(AppInfo.osBuild))")
            LabeledContent(
                language.text("compass.device_id"),
                value: truncatedID(authService.deviceIdentifier)
            )
            .font(.caption.monospaced())
            if let udid = authService.enrolledUDID {
                LabeledContent(language.text("compass.enrolled_udid"), value: truncatedID(udid))
                    .font(.caption.monospaced())
            }
        }
    }

    private var serverSection: some View {
        Section(language.text("compass.server_section")) {
            LabeledContent(
                language.text("compass.server_status"),
                value: authService.isConfigured
                    ? (authService.configuration.baseURL?.host ?? language.text("compass.configured"))
                    : language.text("compass.not_configured")
            )
            if let serverStatus = authService.serverStatus {
                LabeledContent(
                    language.text("compass.service_state"),
                    value: serverStatus.appStatus
                )
            }
            Button {
                showServerConfigSheet = true
            } label: {
                Label(language.text("compass.configure_server"), systemImage: "server.rack")
            }
        }
    }

    private var actionsSection: some View {
        Section {
            if authService.isAuthenticated {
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
                        Spacer()
                        if authService.isValidating {
                            ProgressView().controlSize(.small)
                        }
                    }
                }
                .disabled(authService.isValidating || !authService.isConfigured)

                Button(role: .destructive) {
                    showLogoutConfirm = true
                } label: {
                    Label(language.text("compass.sign_out"), systemImage: "rectangle.portrait.and.arrow.right")
                }
            } else {
                Button {
                    showLoginSheet = true
                } label: {
                    Label(language.text("compass.sign_in"), systemImage: "arrow.right.circle")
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
