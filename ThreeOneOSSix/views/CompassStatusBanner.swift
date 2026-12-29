import SwiftUI

struct PulsingDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPulsing = false

    var color: Color
    var size: CGFloat = 8

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.3))
                .frame(width: size * 2.2, height: size * 2.2)
                .scaleEffect(isPulsing ? 1.0 : 0.5)
                .opacity(isPulsing ? 0.0 : 0.6)

            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(
                .easeInOut(duration: 1.2)
                .repeatForever(autoreverses: false)
            ) {
                isPulsing = true
            }
        }
        .accessibilityHidden(true)
    }
}

struct CompassStatusBanner: View {
    let notice: CompassStatusNotice
    var onDismiss: (() -> Void)?

    private var tint: Color {
        switch notice.kind {
        case .info: return AppTheme.accent
        case .success: return AppTheme.statusGreen
        case .warning: return .orange
        case .error: return .red
        }
    }

    private var iconName: String {
        switch notice.kind {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: iconName)
                .font(.body.weight(.semibold))
                .foregroundColor(tint)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(notice.title)
                    .font(.footnote.weight(.bold))
                    .foregroundColor(.primary)
                Text(notice.message)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let actionTitle = notice.actionTitle, let actionURL = notice.actionURL {
                    Button {
                        UIApplication.shared.open(actionURL)
                    } label: {
                        Text(actionTitle)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(tint)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
            }

            Spacer(minLength: 4)

            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.secondary)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(AppTheme.cardFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(tint.opacity(0.08))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(tint.opacity(0.32), lineWidth: 0.8)
        )
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

struct CompassMaintenanceBanner: View {
    @Environment(\.appLanguage) private var language
    let message: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "wrench.and.screwdriver.fill")
                .font(.title3)
                .foregroundColor(.white)

            VStack(alignment: .leading, spacing: 2) {
                Text(language.text("compass.maintenance_title"))
                    .font(.footnote.weight(.bold))
                    .foregroundColor(.white)
                Text(message)
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.8))
                    .lineLimit(3)
            }

            Spacer()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.orange, Color.orange.opacity(0.75)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.15), lineWidth: 0.5)
        )
    }
}

struct CompassUpdateBanner: View {
    @Environment(\.appLanguage) private var language
    let version: String
    let downloadURL: URL?

    var body: some View {
        Button {
            if let downloadURL {
                UIApplication.shared.open(downloadURL)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.title3)
                    .foregroundColor(.white)

                VStack(alignment: .leading, spacing: 2) {
                    Text(language.text("compass.update_detected", version))
                        .font(.footnote.weight(.bold))
                        .foregroundColor(.white)
                    Text(language.text("compass.update_tap_hint"))
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.75))
                }

                Spacer()

                if downloadURL != nil {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white.opacity(0.7))
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [AppTheme.accent, AppTheme.accent.opacity(0.75)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.15), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .disabled(downloadURL == nil)
    }
}
