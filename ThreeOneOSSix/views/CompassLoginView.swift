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
            LoginCompassDial(size: 240)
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

/// Compass dial from the original lock screen (CompassLockView), drawn with
/// the same proportions: tick ring, degree labels every 30 degrees, cardinal
/// letters, red north marker, 12 o'clock index and centre reticle. It shows a
/// fixed north-up heading, so it reads no sensors and gates nothing. It turns
/// into place once on appear and holds still under Reduce Motion.
private struct LoginCompassDial: View {
    var size: CGFloat = 240

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turn: Double = -90

    var body: some View {
        let s = size / 320

        ZStack {
            Canvas { context, canvasSize in
                let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                let radius = 128 * s

                for i in 0..<180 {
                    let deg = i * 2
                    let isMajor = deg % 30 == 0
                    let isMedium = deg % 10 == 0
                    let len: CGFloat = (isMajor ? 13 : (isMedium ? 9.5 : 5.5)) * s
                    let wid: CGFloat = (isMajor ? 1.8 : (isMedium ? 1.2 : 0.8)) * s
                    let opacity: Double = isMajor ? 1.0 : (isMedium ? 0.8 : 0.45)

                    let radians = Double(deg - 90) * .pi / 180
                    let dirX = CGFloat(cos(radians))
                    let dirY = CGFloat(sin(radians))

                    var path = Path()
                    path.move(to: CGPoint(x: center.x + radius * dirX, y: center.y + radius * dirY))
                    path.addLine(to: CGPoint(x: center.x + (radius - len) * dirX, y: center.y + (radius - len) * dirY))
                    context.stroke(path, with: .color(.white.opacity(opacity)), lineWidth: wid)
                }
            }
            .frame(width: 300 * s, height: 300 * s)

            Rectangle()
                .fill(Color.white)
                .frame(width: 2.5 * s, height: 30 * s)
                .offset(y: -140 * s)

            LoginDialNeedle()
                .fill(Color(red: 0.95, green: 0.25, blue: 0.2))
                .frame(width: 8 * s, height: 7 * s)
                .offset(y: -136 * s)

            ForEach(0..<12, id: \.self) { i in
                let deg = i * 30
                Text("\(deg)")
                    .font(.system(size: 14 * s, weight: .semibold))
                    .foregroundStyle(.white)
                    .offset(y: (deg == 0 ? -148 : -146) * s)
                    .rotationEffect(.degrees(Double(deg)))
            }

            ForEach(["N": 0, "E": 90, "S": 180, "W": 270].sorted(by: { $0.value < $1.value }), id: \.key) { key, deg in
                Text(key)
                    .font(.system(size: 24 * s, weight: .bold))
                    .foregroundStyle(.white)
                    .offset(y: -75 * s)
                    .rotationEffect(.degrees(Double(deg)))
            }

            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.12))
                    .frame(width: 60 * s, height: 60 * s)
                Rectangle()
                    .fill(Color.white.opacity(0.3))
                    .frame(width: 104 * s, height: 0.8)
                Rectangle()
                    .fill(Color.white.opacity(0.3))
                    .frame(width: 0.8, height: 104 * s)
                Rectangle()
                    .fill(Color.white.opacity(0.6))
                    .frame(width: 14 * s, height: 0.8)
                Rectangle()
                    .fill(Color.white.opacity(0.6))
                    .frame(width: 0.8, height: 14 * s)
            }
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(turn))
        .onAppear {
            guard !reduceMotion else {
                turn = 0
                return
            }
            withAnimation(.spring(response: 0.9, dampingFraction: 0.75).delay(0.1)) {
                turn = 0
            }
        }
        .accessibilityHidden(true)
    }
}

private struct LoginDialNeedle: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
