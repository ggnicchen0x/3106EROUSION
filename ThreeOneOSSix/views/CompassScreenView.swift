import SwiftUI
import CoreLocation
import UIKit

/// Full-screen compass, ported from the original CompassLockView dial: black
/// background, tick ring, degree labels, cardinal letters, red north marker,
/// 12 o'clock index and centre reticle. The dial turns with the live heading
/// from CoreLocation. The original hold-to-unlock gate is not ported. Location
/// is requested only when this screen opens, and only while it is visible.
struct CompassScreenView: View {
    @Environment(\.appLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    @StateObject private var compass = CompassHeadingService()

    var body: some View {
        GeometryReader { geo in
            let dialSize = dialSize(for: geo.size)
            let s = dialSize / 320

            ZStack {
                Color.black.ignoresSafeArea()

                VStack(spacing: 0) {
                    Spacer()

                    ZStack {
                        compassDial(scale: s)
                            .rotationEffect(.degrees(-compass.heading))
                            .animation(.linear(duration: 0.15), value: compass.heading)

                        centerReticle(scale: s)

                        Rectangle()
                            .fill(Color.white)
                            .frame(width: 2.5 * s, height: 30 * s)
                            .offset(y: -140 * s)
                    }
                    .frame(width: dialSize, height: dialSize)

                    Spacer().frame(height: 36 * s)

                    readout(scale: s)

                    Spacer()
                }
                .padding(.horizontal, 24)
            }
        }
        .overlay(alignment: .topLeading) {
            closeButton
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            compass.start()
        }
        .onDisappear {
            compass.stop()
        }
    }

    private func dialSize(for size: CGSize) -> CGFloat {
        let shorter = min(size.width, size.height)
        let available = shorter - 48
        return min(max(available * 0.75, 220), 500)
    }

    // MARK: - Close

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.white.opacity(0.12)))
        }
        .accessibilityLabel(language.text("common.close"))
        .padding(.leading, 16)
        .padding(.top, 8)
    }

    // MARK: - Readout and access states

    @ViewBuilder
    private func readout(scale s: CGFloat) -> some View {
        switch compass.access {
        case .granted:
            Text("\(Int(compass.heading))\u{00B0} \(CompassDirection.cardinalName(for: compass.heading))")
                .font(.system(size: min(60 * s, 72), weight: .light))
                .foregroundStyle(.white)
                .monospacedDigit()

            if let coordinate = compass.coordinate {
                Text(formatCoordinate(coordinate))
                    .font(.system(size: min(17 * s, 22)))
                    .foregroundStyle(.white)
                    .padding(.top, 8)
            }

            if !compass.placeName.isEmpty {
                Text(compass.placeName)
                    .font(.system(size: min(21 * s, 28), weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.top, 4)
            }

            if compass.altitude != 0 {
                Text(language.text("compass.elevation", formatElevation(compass.altitude)))
                    .font(.system(size: min(17 * s, 22)))
                    .foregroundStyle(.white)
                    .padding(.top, 2)
            }

            if !CLLocationManager.headingAvailable() {
                Text(language.text("compass.heading_unavailable"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 10)
            }

        case .undetermined:
            ProgressView()
                .tint(.white)

        case .denied:
            accessMessage(
                title: language.text("compass.location_denied_title"),
                detail: language.text("compass.location_denied_message")
            )
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Text(language.text("compass.open_settings"))
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(AppTheme.accent)
                    )
            }
            .padding(.top, 14)

        case .servicesOff:
            accessMessage(
                title: language.text("compass.location_denied_title"),
                detail: language.text("compass.location_services_off")
            )
        }
    }

    private func accessMessage(title: String, detail: String) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - Dial (ported from CompassLockView)

    private func centerReticle(scale s: CGFloat) -> some View {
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

    private func compassDial(scale s: CGFloat) -> some View {
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = 128 * s

                for i in 0..<180 {
                    let deg = i * 2
                    let isMajor = deg % 30 == 0
                    let isMedium = deg % 10 == 0
                    let len: CGFloat = (isMajor ? 13 : (isMedium ? 9.5 : 5.5)) * s
                    let wid: CGFloat = (isMajor ? 1.8 : (isMedium ? 1.2 : 0.8)) * s
                    let opacity: Double = isMajor ? 1.0 : (isMedium ? 0.8 : 0.45)

                    let radians = Double(deg - 90) * .pi / 180
                    let cosValue = CGFloat(cos(radians))
                    let sinValue = CGFloat(sin(radians))

                    var path = Path()
                    path.move(to: CGPoint(x: center.x + radius * cosValue, y: center.y + radius * sinValue))
                    path.addLine(to: CGPoint(x: center.x + (radius - len) * cosValue, y: center.y + (radius - len) * sinValue))
                    context.stroke(path, with: .color(.white.opacity(opacity)), lineWidth: wid)
                }
            }
            .frame(width: 300 * s, height: 300 * s)

            CompassNorthMarker()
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
        }
    }

    // MARK: - Formatting

    private func formatCoordinate(_ coord: CLLocationCoordinate2D) -> String {
        let lat = coord.latitude
        let lon = coord.longitude
        let latDir = lat >= 0 ? "N" : "S"
        let lonDir = lon >= 0 ? "E" : "W"
        let absLat = abs(lat)
        let absLon = abs(lon)
        let latDeg = Int(absLat)
        let latMin = Int((absLat - Double(latDeg)) * 60)
        let latSec = Int(((absLat - Double(latDeg)) * 60 - Double(latMin)) * 60)
        let lonDeg = Int(absLon)
        let lonMin = Int((absLon - Double(lonDeg)) * 60)
        let lonSec = Int(((absLon - Double(lonDeg)) * 60 - Double(lonMin)) * 60)
        return "\(latDeg)°\(latMin)'\(latSec)\" \(latDir) \(lonDeg)°\(lonMin)'\(lonSec)\" \(lonDir)"
    }

    private func formatElevation(_ altitude: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: Int(altitude))) ?? "\(Int(altitude))"
    }
}

/// Live heading and location for `CompassScreenView`. Reports the access state
/// so the screen can explain a denied or disabled location instead of showing
/// a silent zero.
final class CompassHeadingService: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Access: Equatable {
        case undetermined
        case granted
        case denied
        case servicesOff
    }

    @Published private(set) var access: Access = .undetermined
    @Published private(set) var heading: Double = 0
    @Published private(set) var coordinate: CLLocationCoordinate2D?
    @Published private(set) var altitude: Double = 0
    @Published private(set) var placeName: String = ""

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var lastGeocodeTime: Date = .distantPast

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.headingFilter = 1
        manager.distanceFilter = 10
    }

    /// Called when the compass screen appears. The permission prompt is shown
    /// here, the first time the user opens the compass.
    func start() {
        guard CLLocationManager.locationServicesEnabled() else {
            access = .servicesOff
            return
        }
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        apply(status)
    }

    func stop() {
        manager.stopUpdatingHeading()
        manager.stopUpdatingLocation()
    }

    private func apply(_ status: CLAuthorizationStatus) {
        switch status {
        case .authorizedWhenInUse, .authorizedAlways:
            access = .granted
            manager.startUpdatingLocation()
            if CLLocationManager.headingAvailable() {
                manager.startUpdatingHeading()
            }
        case .denied, .restricted:
            access = .denied
            stop()
        case .notDetermined:
            access = .undetermined
        @unknown default:
            access = .denied
            stop()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard CLLocationManager.locationServicesEnabled() else {
            access = .servicesOff
            return
        }
        apply(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard newHeading.headingAccuracy >= 0 else { return }
        heading = newHeading.trueHeading > 0 ? newHeading.trueHeading : newHeading.magneticHeading
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        coordinate = location.coordinate
        altitude = location.altitude

        let now = Date()
        guard now.timeIntervalSince(lastGeocodeTime) > 5 else { return }
        lastGeocodeTime = now
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
            guard let place = placemarks?.first else { return }
            DispatchQueue.main.async {
                self?.placeName = place.locality
                    ?? place.administrativeArea
                    ?? place.country
                    ?? ""
            }
        }
    }
}

private struct CompassNorthMarker: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
