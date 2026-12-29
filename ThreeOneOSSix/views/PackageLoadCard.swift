import SwiftUI

/// Compact package card for the market list: circular icon, title, status line,
/// optional progress, and a Load / Cancel / Retry control on the trailing edge.
/// Every state comes from `PackageInstallStateMapper`, so the card and the
/// detail page always agree.
struct PackageLoadCard: View {
    @Environment(\.appLanguage) private var language
    @EnvironmentObject private var repositoryStore: PackageRepositoryStore
    let record: RepositoryPackageRecord

    var body: some View {
        let state = repositoryStore.loadState(for: record)
        HStack(spacing: 14) {
            NavigationLink(value: record) {
                HStack(spacing: 14) {
                    iconWell(loaded: state == .loaded)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(record.package.name)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(statusText(for: state))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(statusColor(for: state))
                            .lineLimit(1)
                        progressView(for: state)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)
            PackageLoadActionButton(record: record)
        }
        .padding(14)
        .background(AccentBarCard(cornerRadius: 14, barColor: AppTheme.accent))
    }

    private func iconWell(loaded: Bool) -> some View {
        ZStack {
            Circle()
                .fill(loaded ? AppTheme.statusGreen.opacity(0.15) : Color(white: 0.10))
            RepositoryPackageIcon(package: record.package, size: 48)
                .clipShape(Circle())
        }
        .frame(width: 48, height: 48)
    }

    @ViewBuilder
    private func progressView(for state: PackageLoadState) -> some View {
        switch state {
        case .downloading(let fraction):
            if let value = fraction {
                ProgressView(value: value)
                    .tint(AppTheme.accent)
            } else {
                ProgressView()
                    .controlSize(.small)
            }
        case .connecting, .verifying:
            ProgressView()
                .controlSize(.small)
        default:
            EmptyView()
        }
    }

    private func statusText(for state: PackageLoadState) -> String {
        let base = language.text(PackageInstallStateMapper.statusKey(for: state))
        if case .downloading(let fraction) = state, let value = fraction {
            return "\(base) \(Int((value * 100).rounded()))%"
        }
        return base
    }

    private func statusColor(for state: PackageLoadState) -> Color {
        switch state {
        case .loaded: return AppTheme.statusGreen
        case .failed: return .orange
        default: return .secondary
        }
    }
}

/// Load, Cancel or Retry control. Used by the compact card and the detail page.
struct PackageLoadActionButton: View {
    @Environment(\.appLanguage) private var language
    @EnvironmentObject private var repositoryStore: PackageRepositoryStore
    let record: RepositoryPackageRecord

    var body: some View {
        let state = repositoryStore.loadState(for: record)
        let action = PackageInstallStateMapper.action(for: state)
        if state == .loaded {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(AppTheme.statusGreen)
                .accessibilityLabel(language.text("repository.state_loaded"))
        } else if action == .cancel {
            Button {
                perform(action)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(language.text("common.cancel"))
        } else if let key = PackageInstallStateMapper.buttonKey(for: action) {
            Button {
                perform(action)
            } label: {
                Text(language.text(key))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(AppTheme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private func perform(_ action: PackageLoadAction) {
        switch action {
        case .load:
            repositoryStore.install(record)
        case .cancel:
            repositoryStore.cancelDownload(for: record)
        case .retry:
            repositoryStore.retryDownload(record)
        case .none:
            break
        }
    }
}

/// Full-width lifecycle block for the package detail page.
struct PackageLoadControls: View {
    @Environment(\.appLanguage) private var language
    @EnvironmentObject private var repositoryStore: PackageRepositoryStore
    let record: RepositoryPackageRecord

    var body: some View {
        let state = repositoryStore.loadState(for: record)
        let action = PackageInstallStateMapper.action(for: state)
        VStack(spacing: 8) {
            stateBlock(for: state)
            if let key = PackageInstallStateMapper.buttonKey(for: action) {
                Button(role: action == .cancel ? .cancel : nil) {
                    perform(action)
                } label: {
                    Text(language.text(key))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
        }
    }

    @ViewBuilder
    private func stateBlock(for state: PackageLoadState) -> some View {
        switch state {
        case .connecting, .downloading, .verifying:
            activeProgress(for: state)
        case .failed(let error):
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Text(language.text(error.localizationKey))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .loaded:
            Label(language.text("repository.state_loaded"), systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.statusGreen)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .unsupported, .incompatible, .cancelled:
            Text(language.text(PackageInstallStateMapper.statusKey(for: state)))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .notLoaded:
            EmptyView()
        }
    }

    @ViewBuilder
    private func activeProgress(for state: PackageLoadState) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                if case .downloading(let fraction) = state, let value = fraction {
                    ProgressView(value: value)
                        .tint(AppTheme.accent)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(statusText(for: state))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            elapsedLabel
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(AppTheme.cardFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var elapsedLabel: some View {
        let startedAt = repositoryStore.downloadStartedAt(for: record) ?? Date()
        return TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(language.text(
                "repository.downloading_elapsed",
                RepositoryDownloadDurationFormatter.string(
                    elapsedSeconds: context.date.timeIntervalSince(startedAt)
                )
            ))
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .lineLimit(1)
        }
    }

    private func statusText(for state: PackageLoadState) -> String {
        let base = language.text(PackageInstallStateMapper.statusKey(for: state))
        if case .downloading(let fraction) = state, let value = fraction {
            return "\(base) \(Int((value * 100).rounded()))%"
        }
        return base
    }

    private func perform(_ action: PackageLoadAction) {
        switch action {
        case .load:
            repositoryStore.install(record)
        case .cancel:
            repositoryStore.cancelDownload(for: record)
        case .retry:
            repositoryStore.retryDownload(record)
        case .none:
            break
        }
    }
}
