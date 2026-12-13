import SwiftUI
import SwiftData
import MapKit
import CoreLocation

extension Gym {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    var location: CLLocation { CLLocation(latitude: lat, longitude: lon) }
}

/// The user's location, asked for only when they tap "my location" (or if already allowed).
@Observable
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var location: CLLocation?
    /// Increments each time the user declines, so the screen can react.
    var deniedCount = 0

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var isAuthorized: Bool {
        manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways
    }

    /// Asks for permission if needed, then for one location fix.
    func request() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        default: deniedCount += 1
        }
    }

    /// Quietly refreshes the location if permission was given earlier.
    func refreshIfAllowed() {
        if isAuthorized { manager.requestLocation() }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        case .denied, .restricted: deniedCount += 1
        default: break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        location = locations.last
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

/// Gyms map: all 12 Toronto climbing gyms from the database, numbered pins and chips,
/// distance from you (or downtown), open/closed from real hours, and directions.
struct GymsMapView: View {
    /// Open with a gym preselected, e.g. "Basecamp Queen West · Queen West" from a route.
    var focusGymLabel: String?

    @Query(sort: \Gym.sortOrder) private var gyms: [Gym]
    @State private var position: MapCameraPosition = .automatic
    @State private var camera: MapCamera?
    @State private var selected = 0
    @State private var locator = LocationProvider()
    @State private var centerOnNextFix = false
    @State private var didSetUp = false

    // Used for distances when we don't have the user's real location
    private static let downtown = CLLocation(latitude: 43.6453, longitude: -79.3806) // Union Station
    private static let torontoRadiusMeters: CLLocationDistance = 100_000

    /// The user's location, if they're around Toronto.
    private var nearbyLocation: CLLocation? {
        guard let location = locator.location,
              location.distance(from: Self.downtown) <= Self.torontoRadiusMeters else { return nil }
        return location
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .trailing) {
                map
                mapButtons.padding(.trailing, 12)
            }
            if !gyms.isEmpty { infoPanel }
        }
        .background(Color.paper)
        .navigationTitle("Climbing gyms")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: setUp)
        .onChange(of: gyms.count) { _, _ in setUp() }
        .onChange(of: locator.location) { _, _ in onLocationFix() }
        .onChange(of: locator.deniedCount) { _, _ in
            Toast.show("Location permission denied. Showing distances from downtown.")
            withAnimation { position = .region(region(around: Self.downtown.coordinate, meters: 8000)) }
        }
    }

    private var map: some View {
        Map(position: $position) {
            ForEach(Array(gyms.enumerated()), id: \.offset) { index, gym in
                Annotation(gym.name, coordinate: gym.coordinate, anchor: .center) {
                    GymPin(number: index + 1, selected: index == selected)
                        .onTapGesture { select(index) }
                }
                .annotationTitles(.hidden)
            }
            UserAnnotation()
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls { MapCompass() }
        .onMapCameraChange { context in camera = context.camera }
    }

    private var mapButtons: some View {
        VStack(spacing: 10) {
            mapButton("plus") { zoom(by: 0.5) }
            mapButton("minus") { zoom(by: 2) }
            mapButton("location.fill") {
                centerOnNextFix = true
                if locator.location != nil && locator.isAuthorized { onLocationFix() }
                Toast.show("Finding your location…")
                locator.request()
            }
        }
    }

    private func mapButton(_ systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.headline)
                .foregroundStyle(Color.ink)
                .frame(width: 44, height: 44)
                .background(Color.white, in: Circle())
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
        }
    }

    private var infoPanel: some View {
        let gym = gyms[min(selected, gyms.count - 1)]
        return VStack(alignment: .leading, spacing: 12) {
            Text("\(gyms.count) climbing gyms across Toronto")
                .font(.caption)
                .foregroundStyle(Color.muted)
                .padding(.horizontal, 16)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(gyms.enumerated()), id: \.offset) { index, g in
                            Button { select(index) } label: {
                                ChipLabel(text: g.chipLabel, selected: index == selected)
                            }
                            .buttonStyle(.plain)
                            .id(index)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .onChange(of: selected) { _, index in
                    withAnimation { proxy.scrollTo(index, anchor: .center) }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Eyebrow("Selected gym")
                Text(gym.name).font(.title3.weight(.heavy)).foregroundStyle(Color.ink)
                Text(gym.address).font(.subheadline).foregroundStyle(Color.muted)
                Text("\(gym.types)  ·  \(gym.dayPass) day pass").font(.caption).foregroundStyle(Color.ink)
                HStack(spacing: 24) {
                    distanceView(gym)
                    hoursView(gym)
                    Spacer()
                }
                Button { openDirections(gym) } label: {
                    Label("Get directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                }
                .buttonStyle(DarkButtonStyle(compact: true))
            }
            .card()
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 12)
    }

    private func distanceView(_ gym: Gym) -> some View {
        let from = nearbyLocation ?? Self.downtown
        let km = from.distance(from: gym.location) / 1000
        return VStack(alignment: .leading, spacing: 2) {
            Text(String(format: "%.1f km", km)).font(.headline).foregroundStyle(Color.ink)
            Text(nearbyLocation != nil ? "from you" : "from downtown").font(.caption).foregroundStyle(Color.muted)
        }
    }

    private func hoursView(_ gym: Gym) -> some View {
        let now = Date()
        let cal = Calendar.current
        let (open, close) = gym.hours(weekday: cal.component(.weekday, from: now))
        let time = Double(cal.component(.hour, from: now)) + Double(cal.component(.minute, from: now)) / 60
        let isOpen = time >= open && time < close
        let detail = isOpen ? "until \(Fmt.hour(close))" : (time < open ? "opens \(Fmt.hour(open))" : "opens tomorrow")
        return VStack(alignment: .leading, spacing: 2) {
            Text(isOpen ? "Open" : "Closed")
                .font(.headline)
                .foregroundStyle(isOpen ? Color.sbGreen : Color(hex: 0xD64545))
            Text(detail).font(.caption).foregroundStyle(Color.muted)
        }
    }

    // MARK: Actions

    private func setUp() {
        guard !didSetUp, !gyms.isEmpty else { return }
        didSetUp = true
        if let label = focusGymLabel {
            // Opened from a route ("View on map"): zoom to that gym
            selected = findGymIndex(label)
            position = .region(region(around: gyms[selected].coordinate, meters: 3000))
        } else {
            position = .automatic // fits every gym on screen
        }
        locator.refreshIfAllowed() // shows the blue dot quietly if permission was given earlier
    }

    private func select(_ index: Int) {
        guard gyms.indices.contains(index) else { return }
        selected = index
        withAnimation(.easeInOut(duration: 0.6)) {
            position = .region(region(around: gyms[index].coordinate, meters: 2500))
        }
    }

    private func zoom(by factor: Double) {
        guard let camera else { return }
        withAnimation {
            position = .camera(MapCamera(centerCoordinate: camera.centerCoordinate,
                                         distance: min(max(camera.distance * factor, 300), 200_000),
                                         heading: camera.heading, pitch: camera.pitch))
        }
    }

    private func onLocationFix() {
        guard centerOnNextFix, let location = locator.location else { return }
        centerOnNextFix = false
        if nearbyLocation == nil {
            // e.g. the simulator's default location is in California
            Toast.show("You're outside Toronto. Showing distances from downtown.")
            withAnimation { position = .region(region(around: Self.downtown.coordinate, meters: 6000)) }
        } else {
            withAnimation { position = .region(region(around: location.coordinate, meters: 3000)) }
        }
    }

    private func region(around center: CLLocationCoordinate2D, meters: CLLocationDistance) -> MKCoordinateRegion {
        MKCoordinateRegion(center: center, latitudinalMeters: meters, longitudinalMeters: meters)
    }

    /// Matches a route's gym label like "Joe Rockhead's · Liberty Village" to a gym in the list.
    private func findGymIndex(_ label: String) -> Int {
        let parts = label.split(separator: "·").map { $0.trimmingCharacters(in: .whitespaces) }
        let brand = parts.first ?? ""
        let area = parts.count > 1 ? parts[1] : ""
        let sameBrand = gyms.indices.filter { gyms[$0].name.localizedCaseInsensitiveContains(brand) }
        return sameBrand.first { gyms[$0].area.localizedCaseInsensitiveContains(area) } ?? sameBrand.first ?? 0
    }

    private func openDirections(_ gym: Gym) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: gym.coordinate))
        item.name = gym.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
    }
}

/// Round numbered pin: lime and bigger when selected, dark otherwise.
private struct GymPin: View {
    let number: Int
    let selected: Bool

    var body: some View {
        Text("\(number)")
            .font(.system(size: selected ? 15 : 13, weight: .heavy))
            .foregroundStyle(selected ? Color.ink : .white)
            .frame(width: selected ? 40 : 32, height: selected ? 40 : 32)
            .background(selected ? Color.lime : Color.ink, in: Circle())
            .overlay(Circle().stroke(Color.white, lineWidth: 3))
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            .animation(.spring(duration: 0.25), value: selected)
    }
}
