import SwiftUI

/// The landing page: a local feature hub instead of a remote repository feed.
/// Everything that used to occupy its own tab bar slot (market, sources,
/// installed patches) is reachable from here, keeping the bottom bar at five
/// fixed destinations.
struct FeatureHubView: View {
    @Environment(\.appLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var authService: CompassAuthService
    @EnvironmentObject private var taskCenter: MigrationTaskCenter
    // Page-level single entrance: the whole card list fades/slides in once.
    // Per-row @State animations would replay when List recycles rows.
    @State private var entranceShown = false
    @State private var searchText = ""
    let onSelectTab: (AppSection) -> Void
    let onOpenSettings: () -> Void
    let onOpenLogs: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                AppSearchField(
                    text: $searchText,
                    prompt: language.text("hub.search_prompt"),
                    clearLabel: language.text("common.clear")
                )
            List {
                if isSearching {
                    searchResultsSection
                } else {

                Section {
                    NavigationLink {
                        PersonalizationHubView()
                    } label: {
                        card(
                            "home.card.personalization",
                            detail: "home.card.personalization_detail",
                            icon: "paintpalette.fill"
                        )
                    }

                    NavigationLink {
                        GestaltCardsView()
                    } label: {
                        card(
                            "home.card.gestalt",
                            detail: "home.card.gestalt_detail",
                            icon: "cpu.fill"
                        )
                    }

                    NavigationLink {
                        KeypadThemeView()
                    } label: {
                        card(
                            "home.card.keypad",
                            detail: "home.card.keypad_detail",
                            icon: "keyboard"
                        )
                    }

                    NavigationLink {
                        SupervisedModeView()
                    } label: {
                        card(
                            "home.card.supervised",
                            detail: "home.card.supervised_detail",
                            icon: "checkmark.shield"
                        )
                    }

                    NavigationLink {
                        SystemSettingsView()
                    } label: {
                        card(
                            "home.card.systemsettings",
                            detail: "home.card.systemsettings_detail",
                            icon: "text.bubble"
                        )
                    }

                    NavigationLink {
                        LaunchArtworkView()
                    } label: {
                        card(
                            "home.card.launchartwork",
                            detail: "home.card.launchartwork_detail",
                            icon: "photo.on.rectangle.angled"
                        )
                    }

                    NavigationLink {
                        WallpaperLabView(
                            onOpenSettings: onOpenSettings,
                            onOpenLogs: onOpenLogs
                        )
                    } label: {
                        card(
                            "home.card.wallpapers",
                            detail: "home.card.wallpapers_detail",
                            icon: "photo.on.rectangle.angled"
                        )
                    }
                } header: {
                    sectionTitle(language.text("home.section.device"))
                }

                Section {
                    NavigationLink {
                        PatchProjectsView(
                            onOpenSettings: onOpenSettings,
                            onOpenLogs: onOpenLogs
                        )
                    } label: {
                        card(
                            "home.card.patches",
                            detail: "home.card.patches_detail",
                            icon: "square.stack.3d.up.fill"
                        )
                    }

                    NavigationLink {
                        RepositoryNewView(
                            onOpenSettings: onOpenSettings,
                            onOpenLogs: onOpenLogs
                        )
                    } label: {
                        card(
                            "home.card.market",
                            detail: "home.card.market_detail",
                            icon: "sparkles"
                        )
                    }

                    NavigationLink {
                        RepositorySourcesView(
                            onOpenSettings: onOpenSettings,
                            onOpenLogs: onOpenLogs
                        )
                    } label: {
                        card(
                            "home.card.sources",
                            detail: "home.card.sources_detail",
                            icon: "shippingbox.fill"
                        )
                    }
                } header: {
                    sectionTitle(language.text("home.section.apps"))
                }

                Section {
                    NavigationLink {
                        HubDestinationView(
                            itemID: "e_files",
                            onOpenSettings: onOpenSettings,
                            onOpenLogs: onOpenLogs
                        )
                    } label: {
                        card(
                            "home.card.files",
                            detail: "home.card.files_detail",
                            icon: "folder.fill"
                        )
                    }

                    NavigationLink {
                        HubDestinationView(
                            itemID: "e_search",
                            onOpenSettings: onOpenSettings,
                            onOpenLogs: onOpenLogs
                        )
                    } label: {
                        card(
                            "home.card.search",
                            detail: "home.card.search_detail",
                            icon: "magnifyingglass"
                        )
                    }

                    NavigationLink {
                        HubDestinationView(
                            itemID: "e_cleaner",
                            onOpenSettings: onOpenSettings,
                            onOpenLogs: onOpenLogs
                        )
                    } label: {
                        card(
                            "home.card.cleaner",
                            detail: "home.card.cleaner_detail",
                            icon: "sparkles"
                        )
                    }

                    NavigationLink {
                        NotificationSoundView()
                    } label: {
                        card(
                            "home.card.sounds",
                            detail: "home.card.sounds_detail",
                            icon: "speaker.wave.2.fill"
                        )
                    }

                    NavigationLink {
                        BackupCenterView()
                    } label: {
                        card(
                            "home.card.backups",
                            detail: "home.card.backups_detail",
                            icon: "externaldrive.fill"
                        )
                    }

                    NavigationLink {
                        WiFiShareView()
                    } label: {
                        card(
                            "home.card.wifishare",
                            detail: "home.card.wifishare_detail",
                            icon: "wifi"
                        )
                    }

                    NavigationLink {
                        AdCacheBlockerView()
                    } label: {
                        card(
                            "home.card.adlock",
                            detail: "home.card.adlock_detail",
                            icon: "megaphone.fill"
                        )
                    }

                    NavigationLink {
                        AppSaveBackupView()
                    } label: {
                        card(
                            "home.card.savebackups",
                            detail: "home.card.savebackups_detail",
                            icon: "arrow.down.doc.fill"
                        )
                    }

                    NavigationLink {
                        FileReplaceView()
                    } label: {
                        card(
                            "home.card.filereplace",
                            detail: "home.card.filereplace_detail",
                            icon: "arrow.triangle.2.circlepath"
                        )
                    }

                    NavigationLink {
                        MigrationView()
                    } label: {
                        card(
                            "home.card.migration",
                            detail: "home.card.migration_detail",
                            icon: "arrow.left.arrow.right.square.fill"
                        )
                    }
                    .badge(taskCenter.pendingResumes.count)
                } header: {
                    sectionTitle(language.text("home.section.data"))
                }

                Section {
                    ForEach(HubCatalog.newToolboxItems()) { item in
                        NavigationLink {
                            HubDestinationView(
                                itemID: item.id,
                                onSelectTab: onSelectTab,
                                onOpenSettings: onOpenSettings,
                                onOpenLogs: onOpenLogs
                            )
                        } label: {
                            HubItemRowLabel(
                                title: language.text(item.titleKey),
                                detail: language.text(item.detailKey),
                                icon: item.icon
                            )
                        }
                    }
                } header: {
                    sectionTitle(language.text("home.section.toolbox"))
                }

                Section {
                    NavigationLink {
                        LogView()
                    } label: {
                        card(
                            "home.card.logs",
                            detail: "home.card.logs_detail",
                            icon: "apple.terminal.fill"
                        )
                    }

                    NavigationLink {
                        AcknowledgementsView()
                    } label: {
                        card(
                            "home.card.ack",
                            detail: "home.card.ack_detail",
                            icon: "heart.text.square.fill"
                        )
                    }

                    RespringButton()

                    Button(action: onOpenSettings) {
                        card(
                            "home.card.settings",
                            detail: "home.card.settings_detail",
                            icon: "gear"
                        )
                    }
                    .buttonStyle(.plain)
                } header: {
                    sectionTitle(language.text("home.section.about"))
                }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(AppTheme.pageBackground.ignoresSafeArea())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listSectionSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
            }
            .navigationTitle(language.text("tab.tools"))
            .navigationBarTitleDisplayMode(.inline)
            .opacity(entranceShown ? 1 : 0)
            .offset(y: entranceShown ? 0 : 10)
            .onAppear {
                guard !entranceShown, !reduceMotion else {
                    entranceShown = true
                    taskCenter.refreshPendingResumes()
                    return
                }
                withAnimation(.easeOut(duration: 0.3)) {
                    entranceShown = true
                }
                taskCenter.refreshPendingResumes()
            }
            .toolbar {
                AppUtilityToolbar(
                    language: language,
                    onOpenSettings: onOpenSettings,
                    onOpenLogs: onOpenLogs
                )
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .textCase(.uppercase)
            .tracking(0.5)
            .foregroundStyle(.secondary)
    }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @ViewBuilder
    private var searchResultsSection: some View {
        let results = HubSearchCore.search(
            HubCatalog.allGlobalSearchItems(),
            query: searchText,
            textForKey: { language.text($0) }
        )
        Section {
            if results.isEmpty {
                Text(language.text("hub.search_empty"))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(results) { item in
                    if item.id == "e_settings" {
                        Button {
                            searchText = ""
                            onOpenSettings()
                        } label: {
                            HubItemRowLabel(
                                title: language.text(item.titleKey),
                                detail: language.text(item.detailKey) + " · " + language.text("hub.open_settings_hint"),
                                icon: item.icon
                            )
                        }
                        .buttonStyle(.plain)
                    } else if let tabAction = HubCatalog.tabForExistingItem(item.id, onSelectTab: onSelectTab) {
                        Button {
                            searchText = ""
                            tabAction()
                        } label: {
                            HubItemRowLabel(
                                title: language.text(item.titleKey),
                                detail: language.text(item.detailKey) + " · " + language.text("hub.switch_tab_hint"),
                                icon: item.icon
                            )
                        }
                        .buttonStyle(.plain)
                    } else {
                        NavigationLink {
                            HubDestinationView(
                                itemID: item.id,
                                onSelectTab: onSelectTab,
                                onOpenSettings: onOpenSettings,
                                onOpenLogs: onOpenLogs
                            )
                        } label: {
                            HubItemRowLabel(
                                title: language.text(item.titleKey),
                                detail: language.text(item.detailKey),
                                icon: item.icon
                            )
                        }
                    }
                }
            }
        } header: {
            sectionTitle(language.text("hub.search_results"))
        }
    }


    private func card(
        _ titleKey: String,
        detail: String,
        icon: String
    ) -> some View {
        HStack(spacing: 12) {
            AppRowIcon(systemName: icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(language.text(titleKey))
                    .foregroundStyle(.primary)
                Text(language.text(detail))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCardBackground()
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    private var appGroupText: String {
        SandboxAccess.appGroup ?? language.text("home.app_group_missing")
    }
}

/// Files utility, pushed from Tools. Owns its own file-tab session so the
/// browser state lives as long as the page, without a bottom tab.
struct ToolFilesView: View {
    @State private var session = FilesTabSession()
    var onOpenSettings: () -> Void = {}
    var onOpenLogs: () -> Void = {}

    var body: some View {
        AppDataBrowserView(
            tabSession: $session,
            onOpenSettings: onOpenSettings,
            onOpenLogs: onOpenLogs
        )
    }
}
