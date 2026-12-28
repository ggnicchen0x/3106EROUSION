import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLanguage) private var language
    @EnvironmentObject private var appState: AppState
    @AppStorage(AppLanguage.storageKey) private var languageCode = AppLanguage.english.rawValue
    @AppStorage("sound.effects.enabled") private var soundEffectsEnabled = true
    @AppStorage(FeatureVisibility.developerModeStorageKey) private var experimentalFeaturesEnabled = false
    @AppStorage("compass.unlock_degree") private var unlockDegree: Int = 0
    @State private var isLoggedIn = ByteAuthService.shared.isLoggedIn
    @State private var updateStatus: String?
    @State private var updateURL: URL?
    @State private var isCheckingUpdate = false

    private func checkUpdateManually() {
        isCheckingUpdate = true
        updateStatus = nil
        updateURL = nil
        Task {
            let outcome = await AppUpdateChecker.checkWithOutcome()
            await MainActor.run {
                isCheckingUpdate = false
                switch outcome {
                case .updateAvailable(let offer):
                    updateStatus = language.text("settings.update_new", offer.version)
                    updateURL = offer.downloadURL ?? offer.url
                case .upToDate:
                    updateStatus = language.text("settings.update_latest")
                case .failure(let reason):
                    updateURL = AppUpdateChecker.fallbackURL
                    switch reason {
                    case .offline:
                        updateStatus = language.text("update.failure.offline")
                    case .httpStatus(let code):
                        updateStatus = language.text("update.failure.http", Int64(code))
                    case .badResponse:
                        updateStatus = language.text("update.failure.bad_response")
                    case .other(let detail):
                        updateStatus = language.text("update.failure.other") + " " + detail
                    }
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        AppLogo()

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Compass").font(.headline)
                            Text(language.text("common.version", appVersion))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section(language.text("settings.language")) {
                    Picker(language.text("settings.language"), selection: $languageCode) {
                        ForEach(AppLanguage.allCases) { option in
                            Text(option.displayName).tag(option.rawValue)
                        }
                    }
                    .pickerStyle(.inline)
                }

                Section {
                    NavigationLink {
                        BackupCenterView()
                    } label: {
                        Label(
                            language.text("backup.title"),
                            systemImage: "externaldrive.badge.timemachine"
                        )
                    }

                    NavigationLink {
                        AcknowledgementsView()
                    } label: {
                        Label(
                            language.text("ack.title"),
                            systemImage: "heart.text.square.fill"
                        )
                    }

                    RespringButton()
                } header: {
                    Text(language.text("settings.backup"))
                }

                Section {
                    Toggle(isOn: $soundEffectsEnabled) {
                        Label(
                            language.text("settings.sound_effects"),
                            systemImage: "speaker.wave.2"
                        )
                    }
                    Toggle(isOn: Binding(
                        get: { StoreIconFallbackService.isEnabled },
                        set: { StoreIconFallbackService.setEnabled($0) }
                    )) {
                        Label(
                            language.text("settings.storeicon_fallback"),
                            systemImage: "network"
                        )
                    }
                } header: {
                    Text(language.text("settings.sound_effects"))
                } footer: {
                    Text(language.text("settings.sound_effects_footer"))
                }

                Section {
                    HStack {
                        Label("Unlock Degree", systemImage: "location.north.circle")
                        Spacer()
                        Picker("", selection: $unlockDegree) {
                            ForEach(Array(stride(from: 0, through: 350, by: 10)), id: \.self) { deg in
                                Text("\(deg)\u{00B0} \(cardinalName(for: Double(deg)))").tag(deg)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(.white)
                    }
                } header: {
                    Text("Compass Lock")
                } footer: {
                    Text("Point your device to this heading to unlock the app. Default is 0\u{00B0} (North).")
                }

                Section {
                    Button {
                        checkUpdateManually()
                    } label: {
                        HStack {
                            Label(
                                language.text("settings.check_update"),
                                systemImage: "arrow.down.circle"
                            )
                            Spacer()
                            if isCheckingUpdate {
                                ProgressView().controlSize(.small)
                            } else if let updateStatus {
                                Text(updateStatus)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(isCheckingUpdate)

                    if let updateURL {
                        Link(destination: updateURL) {
                            Label(language.text("update.open_download"), systemImage: "safari")
                                .foregroundStyle(AppTheme.accent)
                        }
                    }
                } header: {
                    Text(language.text("settings.update_header"))
                } footer: {
                    Text(language.text("settings.update_footer"))
                }

                Section {
                    Toggle(isOn: $experimentalFeaturesEnabled) {
                        Label(
                            language.text("settings.experimental"),
                            systemImage: "flask"
                        )
                    }
                } header: {
                    Text(language.text("settings.experimental_header"))
                } footer: {
                    Text(language.text("settings.experimental_footer"))
                }

                if WallpaperFeatureSupportPolicy.isSupported(
                    major: AppInfo.versionTuple.major
                ) {
                    Section {
                        NavigationLink {
                            WallpaperResetSettingsView()
                        } label: {
                            Label(
                                language.text("wallpaper.reset"),
                                systemImage: "arrow.counterclockwise"
                            )
                        }
                    } header: {
                        Text(language.text("tab.wallpapers"))
                    } footer: {
                        Text(language.text("wallpaper.reset_settings_footer"))
                    }
                }

                Section(language.text("common.device")) {
                    LabeledContent(language.text("dashboard.hardware_model"), value: AppInfo.displayMachineName)
                    LabeledContent(language.text("settings.ios_version"), value: "\(AppInfo.osVersion) (\(AppInfo.osBuild))")
                    LabeledContent(language.text("settings.access_backend"), value: SandboxAccess.backend.displayName)
                    LabeledContent(language.text("settings.app_group"), value: appGroupStatus)
                    NavigationLink {
                        SandboxDiagnosticsView()
                    } label: {
                        Label(language.text("sandbox.diag.title"), systemImage: "stethoscope")
                    }
                }

                Section {
                    HStack {
                        Text(language.text("settings.current_version"))
                        Spacer()
                        Text(language.text(appState.isSupported ? "settings.supported" : "settings.unsupported"))
                        .foregroundStyle(appState.isSupported ? Color.green : Color.red)
                    }
                    LabeledContent("iOS 17", value: ExploitSupportPolicy.verifiedIOS17Range)
                    LabeledContent("iOS 18", value: ExploitSupportPolicy.verifiedIOS18Range)
                    LabeledContent(
                        "iOS 26",
                        value: "\(ExploitSupportPolicy.verifiedIOS26BadQueryRange) · \(ExploitSupportPolicy.verifiedIOS26WorseQueryRange)"
                    )
                    LabeledContent("iOS 27", value: ExploitSupportPolicy.verifiedIOS27Range)
                    LabeledContent(
                        "iOS 27.3",
                        value: ExploitSupportPolicy.ios27BuildGatedDisplayValue
                    )
                    if let reason = appState.unsupportedMessage {
                        Text(reason)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } header: {
                    Text(language.text("settings.verified_versions"))
                } footer: {
                    Text(language.text("settings.supported_versions_footer"))
                }

                if isLoggedIn {
                    Section {
                        Button(role: .destructive) {
                            ByteAuthService.shared.logout()
                            withAnimation(.easeInOut(duration: 0.3)) {
                                isLoggedIn = false
                            }
                            NotificationCenter.default.post(name: .byteDidLogout, object: nil)
                            dismiss()
                        } label: {
                            HStack {
                                Spacer()
                                Label("Logout", systemImage: "rectangle.portrait.and.arrow.right")
                                    .font(.body.weight(.semibold))
                                Spacer()
                            }
                            .foregroundStyle(AppTheme.accent)
                        }
                    }
                }

                Section(language.text("settings.github")) {
                    if let destination = URL(string: "https://github.com/QuinnTangO/3106") {
                        Link(destination: destination) {
                            HStack(spacing: 12) {
                                Label("GitHub", systemImage: "link")
                                Spacer()
                                Text("QuinnTangO/3106")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                    }
                }
            }
            .tint(AppTheme.accent)
            .navigationTitle(language.text("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(language.text("common.done")) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private var appVersion: String { AppInfo.appVersion }

    private func cardinalName(for deg: Double) -> String {
        CompassDirection.cardinalName(for: deg)
    }

    private var appGroupStatus: String {
        guard SandboxAccess.needsWorseQuery else { return "—" }
        return SandboxAccess.appGroup ?? language.text("settings.app_group_missing")
    }
}
