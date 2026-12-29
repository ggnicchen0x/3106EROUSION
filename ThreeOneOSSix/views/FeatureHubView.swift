import SwiftUI

/// Tools tab, shown when signed in. Utilities are grouped under capsule
/// category selectors and presented as compact cards, using the same capsule
/// and card components as the original Compass screens. Everything that used
/// to occupy its own bottom-bar slot (Files, Search, Cleaner, Backup and the
/// rest) is reachable from here.
struct FeatureHubView: View {
    @Environment(\.appLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var taskCenter: MigrationTaskCenter
    @State private var entranceShown = false
    @State private var searchText = ""
    @State private var selectedCategory: ToolCategory = .all
    let onSelectTab: (AppSection) -> Void
    let onOpenSettings: () -> Void
    let onOpenLogs: () -> Void

    private enum ToolCategory: String, CaseIterable, Identifiable {
        case all
        case device
        case apps
        case data
        case toolbox
        case about

        var id: String { rawValue }
        var labelKey: String { "tools.cat.\(rawValue)" }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                AppSearchField(
                    text: $searchText,
                    prompt: language.text("hub.search_prompt"),
                    clearLabel: language.text("common.clear")
                )
                .padding(.horizontal, 16)
                .padding(.top, 8)

                if !isSearching {
                    categoryBar
                }

                ScrollView {
                    VStack(spacing: 14) {
                        if isSearching {
                            searchResults
                        } else {
                            group(.device, titleKey: "home.section.device") {
                                deviceCards
                            }
                            group(.apps, titleKey: "home.section.apps") {
                                appCards
                            }
                            group(.data, titleKey: "home.section.data") {
                                dataCards
                            }
                            group(.toolbox, titleKey: "home.section.toolbox") {
                                toolboxCards
                            }
                            group(.about, titleKey: "home.section.about") {
                                aboutCards
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                    .frame(maxWidth: 600)
                    .frame(maxWidth: .infinity)
                }
            }
            .background(AppTheme.pageBackground.ignoresSafeArea())
            .navigationTitle(language.text("tab.tools"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(Color(white: 0.06), for: .navigationBar)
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

    // MARK: - Category selector

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ToolCategory.allCases) { category in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedCategory = category
                        }
                    } label: {
                        Text(language.text(category.labelKey))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(selectedCategory == category ? Color.black : Color.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(selectedCategory == category ? AppTheme.accent : Color(white: 0.10))
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        selectedCategory == category ? Color.clear : Color.white.opacity(0.08),
                                        lineWidth: 0.5
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func isShown(_ category: ToolCategory) -> Bool {
        selectedCategory == .all || selectedCategory == category
    }

    @ViewBuilder
    private func group<Content: View>(
        _ category: ToolCategory,
        titleKey: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        if isShown(category) {
            VStack(spacing: 10) {
                if selectedCategory == .all {
                    sectionTitle(language.text(titleKey))
                }
                content()
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .textCase(.uppercase)
            .tracking(0.5)
            .foregroundStyle(Color(white: 0.45))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
    }

    // MARK: - Card groups

    @ViewBuilder
    private var deviceCards: some View {
        link(PersonalizationHubView(), "home.card.personalization", "home.card.personalization_detail", "paintpalette.fill")
        link(GestaltCardsView(), "home.card.gestalt", "home.card.gestalt_detail", "cpu.fill")
        link(KeypadThemeView(), "home.card.keypad", "home.card.keypad_detail", "keyboard")
        link(SupervisedModeView(), "home.card.supervised", "home.card.supervised_detail", "checkmark.shield")
        link(SystemSettingsView(), "home.card.systemsettings", "home.card.systemsettings_detail", "text.bubble")
        link(LaunchArtworkView(), "home.card.launchartwork", "home.card.launchartwork_detail", "photo.on.rectangle.angled")
        link(
            WallpaperLabView(onOpenSettings: onOpenSettings, onOpenLogs: onOpenLogs),
            "home.card.wallpapers",
            "home.card.wallpapers_detail",
            "photo.on.rectangle.angled"
        )
    }

    @ViewBuilder
    private var appCards: some View {
        link(
            PatchProjectsView(onOpenSettings: onOpenSettings, onOpenLogs: onOpenLogs),
            "home.card.patches",
            "home.card.patches_detail",
            "square.stack.3d.up.fill"
        )
        link(
            RepositoryNewView(onOpenSettings: onOpenSettings, onOpenLogs: onOpenLogs),
            "home.card.market",
            "home.card.market_detail",
            "sparkles"
        )
        link(
            RepositorySourcesView(onOpenSettings: onOpenSettings, onOpenLogs: onOpenLogs),
            "home.card.sources",
            "home.card.sources_detail",
            "shippingbox.fill"
        )
    }

    @ViewBuilder
    private var dataCards: some View {
        link(
            HubDestinationView(itemID: "e_files", onOpenSettings: onOpenSettings, onOpenLogs: onOpenLogs),
            "home.card.files",
            "home.card.files_detail",
            "folder.fill"
        )
        link(
            HubDestinationView(itemID: "e_search", onOpenSettings: onOpenSettings, onOpenLogs: onOpenLogs),
            "home.card.search",
            "home.card.search_detail",
            "magnifyingglass"
        )
        link(
            HubDestinationView(itemID: "e_cleaner", onOpenSettings: onOpenSettings, onOpenLogs: onOpenLogs),
            "home.card.cleaner",
            "home.card.cleaner_detail",
            "sparkles"
        )
        link(NotificationSoundView(), "home.card.sounds", "home.card.sounds_detail", "speaker.wave.2.fill")
        link(BackupCenterView(), "home.card.backups", "home.card.backups_detail", "externaldrive.fill")
        link(WiFiShareView(), "home.card.wifishare", "home.card.wifishare_detail", "wifi")
        link(AdCacheBlockerView(), "home.card.adlock", "home.card.adlock_detail", "megaphone.fill")
        link(AppSaveBackupView(), "home.card.savebackups", "home.card.savebackups_detail", "arrow.down.doc.fill")
        link(FileReplaceView(), "home.card.filereplace", "home.card.filereplace_detail", "arrow.triangle.2.circlepath")
        link(
            MigrationView(),
            "home.card.migration",
            "home.card.migration_detail",
            "arrow.left.arrow.right.square.fill",
            badge: taskCenter.pendingResumes.count
        )
    }

    @ViewBuilder
    private var toolboxCards: some View {
        ForEach(HubCatalog.newToolboxItems()) { item in
            NavigationLink {
                HubDestinationView(
                    itemID: item.id,
                    onSelectTab: onSelectTab,
                    onOpenSettings: onOpenSettings,
                    onOpenLogs: onOpenLogs
                )
            } label: {
                toolCard(
                    title: language.text(item.titleKey),
                    detail: language.text(item.detailKey),
                    icon: item.icon
                )
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var aboutCards: some View {
        link(LogView(), "home.card.logs", "home.card.logs_detail", "apple.terminal.fill")
        link(AcknowledgementsView(), "home.card.ack", "home.card.ack_detail", "heart.text.square.fill")
        RespringButton()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .appCardBackground(cornerRadius: 16)
        Button(action: onOpenSettings) {
            toolCard(
                title: language.text("home.card.settings"),
                detail: language.text("home.card.settings_detail"),
                icon: "gear"
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Search

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @ViewBuilder
    private var searchResults: some View {
        let results = HubSearchCore.search(
            HubCatalog.allGlobalSearchItems(),
            query: searchText,
            textForKey: { language.text($0) }
        )
        sectionTitle(language.text("hub.search_results"))
        if results.isEmpty {
            Text(language.text("hub.search_empty"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
        }
        ForEach(results) { item in
            if item.id == "e_settings" {
                Button {
                    searchText = ""
                    onOpenSettings()
                } label: {
                    toolCard(
                        title: language.text(item.titleKey),
                        detail: language.text(item.detailKey) + " · " + language.text("hub.open_settings_hint"),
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
                    toolCard(
                        title: language.text(item.titleKey),
                        detail: language.text(item.detailKey),
                        icon: item.icon
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Card components

    private func link<Destination: View>(
        _ destination: Destination,
        _ titleKey: String,
        _ detailKey: String,
        _ icon: String,
        badge: Int = 0
    ) -> some View {
        NavigationLink {
            destination
        } label: {
            toolCard(
                title: language.text(titleKey),
                detail: language.text(detailKey),
                icon: icon,
                badge: badge
            )
        }
        .buttonStyle(.plain)
    }

    /// Compact utility card: circular icon well, title and detail, optional
    /// count badge, and the chevron inside the card.
    private func toolCard(title: String, detail: String, icon: String, badge: Int = 0) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color(white: 0.10))
                    .frame(width: 44, height: 44)
                Image(systemName: icon)
                    .font(.body.weight(.medium))
                    .foregroundStyle(AppTheme.accent)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }

            Spacer(minLength: 8)

            if badge > 0 {
                Text("\(badge)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(AppTheme.accent, in: Capsule())
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.medium))
                .foregroundStyle(Color(white: 0.3))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCardBackground(cornerRadius: 16)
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
