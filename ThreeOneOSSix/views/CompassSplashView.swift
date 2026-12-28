import SwiftUI

/// Launch splash in the Compass style: a progress ring around the app mark,
/// the title block, then a loading row. The ring fills over the hold time and
/// `onFinish` fires once it completes, so the caller can drop the overlay.
struct CompassSplashView: View {
    @Environment(\.appLanguage) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0
    @State private var logoScale: CGFloat = 0.8
    @State private var logoOpacity: Double = 0
    @State private var textOpacity: Double = 0
    @State private var loadingOpacity: Double = 0

    var onFinish: () -> Void

    /// Total time on screen. Matches the ring's fill duration plus its delay.
    private let holdNanoseconds: UInt64 = 3_300_000_000

    var body: some View {
        ZStack {
            AppTheme.pageBackground
                .ignoresSafeArea()

            GeometryReader { geo in
                let logoSide = min(geo.size.width * 0.35, 140.0)
                let innerSide = logoSide * 0.786
                let iconSide = logoSide * 0.5

                VStack(spacing: 0) {
                    Spacer()

                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.08), lineWidth: 6)
                            .frame(width: logoSide, height: logoSide)

                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(
                                AppTheme.accent,
                                style: StrokeStyle(lineWidth: 6, lineCap: .round)
                            )
                            .frame(width: logoSide, height: logoSide)
                            .rotationEffect(.degrees(-90))

                        ZStack {
                            Circle()
                                .fill(AppTheme.cardFill)
                                .frame(width: innerSide, height: innerSide)

                            Circle()
                                .stroke(Color.white.opacity(0.06), lineWidth: 1)
                                .frame(width: innerSide, height: innerSide)

                            AppLogo(size: iconSide)
                        }
                    }
                    .scaleEffect(logoScale)
                    .opacity(logoOpacity)

                    Text("Compass")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.top, 20)
                        .opacity(textOpacity)

                    Text(AppInfo.displayMachineName)
                        .font(.subheadline)
                        .foregroundStyle(Color.white.opacity(0.4))
                        .padding(.top, 4)
                        .opacity(textOpacity)

                    Spacer()

                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(Color.white.opacity(0.5))
                            .scaleEffect(0.8)
                        Text(language.text("splash.loading"))
                            .font(.subheadline)
                            .foregroundStyle(Color.white.opacity(0.4))
                    }
                    .opacity(loadingOpacity)
                    .padding(.bottom, 60)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear(perform: startEntrance)
        .task {
            try? await Task.sleep(nanoseconds: holdNanoseconds)
            onFinish()
        }
    }

    private func startEntrance() {
        guard !reduceMotion else {
            logoScale = 1
            logoOpacity = 1
            textOpacity = 1
            loadingOpacity = 1
            progress = 1
            return
        }
        withAnimation(.easeOut(duration: 0.5)) {
            logoScale = 1
            logoOpacity = 1
        }
        withAnimation(.easeOut(duration: 0.6).delay(0.3)) {
            textOpacity = 1
        }
        withAnimation(.easeOut(duration: 0.4).delay(0.5)) {
            loadingOpacity = 1
        }
        withAnimation(.easeInOut(duration: 2.6).delay(0.3)) {
            progress = 1
        }
    }
}
