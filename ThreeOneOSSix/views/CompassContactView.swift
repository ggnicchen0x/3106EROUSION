import SwiftUI

/// Contact page in the Compass support layout: a header card, then one card
/// per Telegram channel. Pushed from the home list, so it owns no
/// NavigationStack of its own.
struct CompassContactView: View {
    @Environment(\.appLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entranceShown = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                headerCard
                contactLinks
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .background(AppTheme.pageBackground.ignoresSafeArea())
        .navigationTitle(language.text("contact.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarBackground(Color(white: 0.06), for: .navigationBar)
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
    }

    private var headerCard: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(AppTheme.accent.opacity(0.15))
                    .frame(width: 56, height: 56)
                Image(systemName: "headphones.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(AppTheme.accent)
                    .accessibilityHidden(true)
            }

            Text(language.text("contact.heading"))
                .font(.title3.weight(.bold))

            Text(language.text("contact.subtitle"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 16)
        .appCardBackground(cornerRadius: 16)
    }

    private var contactLinks: some View {
        VStack(spacing: 10) {
            contactRow(
                icon: "person.fill.questionmark",
                title: language.text("contact.support"),
                handle: "@nxvoid12",
                url: "https://t.me/nxvoid12"
            )

            contactRow(
                icon: "megaphone.fill",
                title: language.text("contact.updates"),
                handle: "@byteios",
                url: "https://t.me/byteios"
            )
        }
    }

    private func contactRow(icon: String, title: String, handle: String, url: String) -> some View {
        Button {
            if let link = URL(string: url) {
                UIApplication.shared.open(link)
            }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(AppTheme.accent.opacity(0.12))
                        .frame(width: 44, height: 44)
                    Image(systemName: icon)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(handle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
            .appCardBackground(cornerRadius: 14)
        }
        .buttonStyle(.plain)
    }
}
