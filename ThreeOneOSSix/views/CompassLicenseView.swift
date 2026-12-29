import SwiftUI
import Combine
import PhotosUI
import UIKit

/// Profile tab, ported from the original Compass account page.
///
/// Signed out: the membership card with the lock, the license login card,
/// and the Get Key card. Signed in: the avatar card (photo, name, Licensed
/// badge) and the compact license card. Name and photo are local preferences
/// and do not depend on the license session. Server, validation and sign-out
/// live in Settings.
struct CompassLicenseView: View {
    @Environment(\.appLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var authService: CompassAuthService

    let onOpenSettings: () -> Void

    @State private var entranceShown = false
    @State private var licenseKey = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showError = false
    @State private var showNamePrompt = false
    @State private var nameInput = ""
    @State private var profileImage: UIImage? = CompassProfileAvatar.load()
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var glowRotation: Double = 0
    @State private var remainingText = ""
    @State private var expiryColor: Color = AppTheme.statusGreen
    private let countdownTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if authService.isAuthenticated {
                    avatarCard
                    licenseInfoCard
                } else {
                    membershipCard
                    loginCard
                    getKeyCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .frame(maxWidth: 500)
            .frame(maxWidth: .infinity)
        }
        .background(AppTheme.pageBackground)
        .navigationTitle(language.text("tab.profile"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarBackground(Color(white: 0.06), for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { onOpenSettings() } label: {
                    Image(systemName: "gear")
                        .foregroundStyle(AppTheme.accent)
                }
            }
        }
        .opacity(entranceShown ? 1 : 0)
        .offset(y: entranceShown ? 0 : 10)
        .onAppear {
            updateRemainingText()
            guard !entranceShown, !reduceMotion else {
                entranceShown = true
                return
            }
            withAnimation(.easeOut(duration: 0.3)) {
                entranceShown = true
            }
        }
        .onReceive(countdownTimer) { _ in
            guard authService.isAuthenticated else { return }
            updateRemainingText()
        }
        .onChange(of: authService.session) { _ in
            updateRemainingText()
        }
        .onChange(of: selectedPhoto) { newItem in
            loadSelectedPhoto(newItem)
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhoto, matching: .images)
        .alert(language.text("account.login_failed"), isPresented: $showError) {
            Button(language.text("common.ok"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? language.text("account.unknown_error"))
        }
        .overlay {
            if showNamePrompt {
                namePromptOverlay
            }
        }
    }

    // MARK: - Name prompt (shown once, after the first successful login)

    private var namePromptOverlay: some View {
        ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
                .onTapGesture {}

            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(AppTheme.accent.opacity(0.15))
                        .frame(width: 56, height: 56)
                    Image(systemName: "person.fill")
                        .font(.title2)
                        .foregroundStyle(AppTheme.accent)
                }

                Text(language.text("account.welcome"))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)

                Text(language.text("account.name_prompt"))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)

                TextField(language.text("account.name_placeholder"), text: $nameInput)
                    .font(.body)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5)
                    )
                    .foregroundStyle(.white)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.words)
                    .padding(.horizontal, 4)

                HStack(spacing: 10) {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) {
                            showNamePrompt = false
                        }
                    } label: {
                        Text(language.text("account.skip"))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(AppTheme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    Button {
                        let trimmed = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty {
                            authService.userName = trimmed
                        }
                        withAnimation(.easeOut(duration: 0.2)) {
                            showNamePrompt = false
                        }
                    } label: {
                        Text(language.text("account.save"))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(white: 0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
            )
            .padding(.horizontal, 32)
        }
        .transition(.opacity)
    }

    // MARK: - Signed out

    private var membershipCard: some View {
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
                        prompt: Text("BYTE-XXXX-XXXX-XXXX").foregroundColor(Color(white: 0.3))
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
                    if isLoading {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(0.85)
                    } else {
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.body.weight(.medium))
                    }
                    Text(isLoading ? language.text("account.authenticating") : language.text("account.login"))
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
            .disabled(isLoading || trimmedKey.isEmpty)

            HStack(spacing: 6) {
                Image(systemName: "lock.shield.fill")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.statusGreen)
                Text("\(authService.enrolledUDID != nil ? "UDID" : language.text("compass.device_id")): \(authService.deviceIdentifier.prefix(12))...")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.white.opacity(0.35))
            }
            .padding(.top, 4)
        }
        .padding(16)
        .background(
            AppTheme.cardFill,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.04), lineWidth: 0.5)
        )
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

    private var avatarCard: some View {
        VStack(spacing: 14) {
            Button {
                showPhotoPicker = true
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    ZStack {
                        if profileImage != nil {
                            glowRing
                        }

                        if let image = profileImage {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 80, height: 80)
                                .clipShape(Circle())
                        } else {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [AppTheme.accent.opacity(0.7), AppTheme.accent.opacity(0.4)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 80, height: 80)
                                .overlay(
                                    Image(systemName: "person.fill")
                                        .font(.system(size: 30, weight: .regular))
                                        .foregroundStyle(.white.opacity(0.9))
                                )
                        }
                    }

                    ZStack {
                        Circle()
                            .fill(Color(white: 0.1))
                            .frame(width: 26, height: 26)
                        Circle()
                            .strokeBorder(Color(white: 0.2), lineWidth: 0.5)
                            .frame(width: 26, height: 26)
                        Image(systemName: "camera.fill")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(white: 0.7))
                    }
                    .offset(x: 2, y: 2)
                }
            }
            .buttonStyle(.plain)

            Text(authService.userName ?? language.text("account.default_name"))
                .font(.title3.weight(.medium))

            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(AppTheme.statusGreen)
                    .font(.caption)
                Text(language.text("account.licensed"))
                    .font(.caption)
                    .foregroundStyle(AppTheme.statusGreen)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(AppTheme.statusGreen.opacity(0.10), in: Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .background(AccentBarCard(cornerRadius: 16))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 4).repeatForever(autoreverses: false)) {
                glowRotation = 360
            }
        }
    }

    private var glowRing: some View {
        Circle()
            .stroke(
                AngularGradient(
                    gradient: Gradient(colors: [
                        AppTheme.accent.opacity(0.0),
                        AppTheme.accent.opacity(0.6),
                        AppTheme.accent,
                        AppTheme.accent.opacity(0.6),
                        AppTheme.accent.opacity(0.0)
                    ]),
                    center: .center,
                    startAngle: .degrees(0),
                    endAngle: .degrees(360)
                ),
                lineWidth: 2.5
            )
            .frame(width: 94, height: 94)
            .rotationEffect(.degrees(glowRotation))
            .blur(radius: 3)
            .overlay(
                Circle()
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [
                                AppTheme.accent.opacity(0.0),
                                AppTheme.accent.opacity(0.4),
                                AppTheme.accent.opacity(0.8),
                                AppTheme.accent.opacity(0.4),
                                AppTheme.accent.opacity(0.0)
                            ]),
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360)
                        ),
                        lineWidth: 1.5
                    )
                    .frame(width: 92, height: 92)
                    .rotationEffect(.degrees(glowRotation))
            )
    }

    private var licenseInfoCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardHeader(icon: "key.fill", title: language.text("account.license"))

            if let session = authService.session {
                infoRow(
                    label: language.text("account.key"),
                    value: session.maskedLicenseKey,
                    valueFont: .caption.monospaced()
                )
            }

            Divider().overlay(Color(white: 0.15))

            if authService.session?.isLifetime == true {
                infoRow(
                    label: language.text("account.expiry"),
                    value: language.text("account.lifetime"),
                    valueColor: AppTheme.statusGreen
                )
            } else if !remainingText.isEmpty {
                infoRow(
                    label: language.text("account.expiry"),
                    value: remainingText,
                    valueColor: expiryColor
                )
            } else {
                infoRow(
                    label: language.text("account.expiry"),
                    value: language.text("account.active"),
                    valueColor: AppTheme.statusGreen
                )
            }
        }
        .padding(16)
        .background(
            AppTheme.cardFill,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.04), lineWidth: 0.5)
        )
    }

    private func updateRemainingText() {
        guard let session = authService.session, !session.isLifetime else {
            remainingText = ""
            expiryColor = AppTheme.statusGreen
            return
        }
        guard let seconds = session.remainingSeconds() else {
            remainingText = ""
            expiryColor = AppTheme.statusGreen
            return
        }
        remainingText = CompassSession.formatRemaining(seconds)
        if seconds <= 0 {
            expiryColor = .red
        } else if seconds < 300 {
            expiryColor = .red
        } else if seconds < 3600 {
            expiryColor = .orange
        } else {
            expiryColor = AppTheme.statusGreen
        }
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
        guard !key.isEmpty, !isLoading else { return }
        isLoading = true
        errorMessage = nil

        Task {
            let result = await authService.login(licenseKey: key)
            await MainActor.run {
                isLoading = false
                switch result {
                case .success:
                    licenseKey = ""
                    updateRemainingText()
                    if authService.userName == nil {
                        nameInput = ""
                        showNamePrompt = true
                    }
                case .failure(let error):
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
        }
    }

    private func loadSelectedPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                let cropped = cropToSquare(image)
                CompassProfileAvatar.save(cropped)
                await MainActor.run {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        profileImage = cropped
                    }
                }
            }
        }
    }

    private func cropToSquare(_ image: UIImage) -> UIImage {
        let side = min(image.size.width, image.size.height)
        let x = (image.size.width - side) / 2
        let y = (image.size.height - side) / 2
        let rect = CGRect(x: x, y: y, width: side, height: side)
        guard let cgImage = image.cgImage?.cropping(to: rect) else { return image }
        return UIImage(cgImage: cgImage, scale: image.scale, orientation: image.imageOrientation)
    }
}

/// Local profile photo. Stored in Documents under the original file name, so
/// photos set in the original app carry over. It is not tied to the license
/// session: signing out keeps it.
enum CompassProfileAvatar {
    private static var fileURL: URL? {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("compass_profile.jpg")
    }

    static func load() -> UIImage? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    static func save(_ image: UIImage) {
        guard let url = fileURL, let data = image.jpegData(compressionQuality: 0.8) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

/// Server URL editor, opened from Settings > Authentication.
struct CompassServerConfigSheet: View {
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
