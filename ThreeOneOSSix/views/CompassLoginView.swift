import SwiftUI

/// License-key sign-in screen in the Compass style.
///
/// `onSubmit` receives the trimmed key and returns `nil` on success, or the
/// message to show in the failure alert. The screen owns no auth logic, so the
/// backend can be wired in without touching the layout.
struct CompassLoginView: View {
    @Environment(\.appLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var licenseKey = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showError = false
    @State private var logoScale: CGFloat = 0.8
    @State private var logoOpacity: Double = 0
    @State private var formOpacity: Double = 0

    var onSubmit: (String) async -> String?

    private var trimmedKey: String {
        licenseKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSubmit: Bool {
        !trimmedKey.isEmpty && !isLoading
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                backgroundGlow

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        Spacer(minLength: 60)

                        logoSection
                            .padding(.bottom, 40)

                        loginCard
                            .padding(.horizontal, 28)
                            .padding(.bottom, 24)

                        footerText
                            .padding(.bottom, 40)

                        Spacer(minLength: 20)
                    }
                    .frame(minHeight: geo.size.height)
                }
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onAppear(perform: startEntrance)
        .alert(language.text("login.failed_title"), isPresented: $showError) {
            Button(language.text("common.ok"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? language.text("login.error_unknown"))
        }
    }

    private var backgroundGlow: some View {
        ZStack {
            AppTheme.pageBackground
                .ignoresSafeArea()

            RadialGradient(
                colors: [
                    AppTheme.accent.opacity(0.15),
                    AppTheme.accent.opacity(0.05),
                    Color.clear
                ],
                center: .top,
                startRadius: 50,
                endRadius: 500
            )
            .ignoresSafeArea()

            RadialGradient(
                colors: [
                    AppTheme.accent.opacity(0.08),
                    Color.clear
                ],
                center: .bottomTrailing,
                startRadius: 10,
                endRadius: 400
            )
            .ignoresSafeArea()
        }
    }

    private var logoSection: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                AppTheme.accent.opacity(0.3),
                                AppTheme.accent.opacity(0.05),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 20,
                            endRadius: 70
                        )
                    )
                    .frame(width: 120, height: 120)

                AppLogo(size: 72)
                    .shadow(color: AppTheme.accent.opacity(0.4), radius: 20, y: 8)
            }
            .scaleEffect(logoScale)
            .opacity(logoOpacity)

            VStack(spacing: 6) {
                Text("Compass")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(.white)

                Text(language.text("login.subtitle"))
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.5))
            }
            .opacity(logoOpacity)
        }
    }

    private var loginCard: some View {
        VStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text(language.text("login.key_label"))
                    .font(.caption.weight(.bold))
                    .foregroundColor(.white.opacity(0.4))
                    .tracking(1.5)

                HStack(spacing: 12) {
                    Image(systemName: "key.fill")
                        .font(.body)
                        .foregroundColor(AppTheme.accent.opacity(0.7))
                        .accessibilityHidden(true)

                    TextField(
                        "",
                        text: $licenseKey,
                        prompt: Text("XXXX-XXXX-XXXX-XXXX")
                            .foregroundColor(Color.white.opacity(0.2))
                    )
                    .font(.body.monospaced())
                    .foregroundColor(.white)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit(submit)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            trimmedKey.isEmpty
                                ? Color.white.opacity(0.08)
                                : AppTheme.accent.opacity(0.4),
                            lineWidth: 1
                        )
                )
            }

            Button(action: submit) {
                HStack(spacing: 10) {
                    if isLoading {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(0.85)
                    } else {
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.body.weight(.semibold))
                    }
                    Text(isLoading
                         ? language.text("login.button_busy")
                         : language.text("login.button"))
                        .font(.body.weight(.bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(trimmedKey.isEmpty
                              ? AppTheme.accent.opacity(0.3)
                              : AppTheme.accent)
                )
                .shadow(color: AppTheme.accent.opacity(0.3), radius: 12, y: 6)
            }
            .disabled(!canSubmit)
        }
        .padding(24)
        .appCardBackground(cornerRadius: 20)
        .opacity(formOpacity)
    }

    private var footerText: some View {
        VStack(spacing: 6) {
            Text("v\(AppInfo.appVersion)")
                .font(.caption2.weight(.medium))
                .foregroundColor(.white.opacity(0.25))
            Text(language.text("login.footer"))
                .font(.caption2)
                .foregroundColor(.white.opacity(0.15))
        }
        .opacity(formOpacity)
    }

    private func startEntrance() {
        guard !reduceMotion else {
            logoScale = 1
            logoOpacity = 1
            formOpacity = 1
            return
        }
        withAnimation(.spring(response: 0.7, dampingFraction: 0.7).delay(0.1)) {
            logoScale = 1
            logoOpacity = 1
        }
        withAnimation(.easeOut(duration: 0.5).delay(0.3)) {
            formOpacity = 1
        }
    }

    private func submit() {
        let key = trimmedKey
        guard !key.isEmpty, !isLoading else { return }
        isLoading = true
        errorMessage = nil

        Task {
            let failure = await onSubmit(key)
            await MainActor.run {
                isLoading = false
                if let failure {
                    errorMessage = failure
                    showError = true
                }
            }
        }
    }
}
