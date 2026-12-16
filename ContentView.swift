import SwiftUI
import MapKit
import CoreLocation
import AudioToolbox
import UniformTypeIdentifiers
import MapLibre
import Network
import Compression

// MARK: - النماذج

struct TrackPoint: Codable, Identifiable {
    var id = UUID()
    var lat: Double
    var lon: Double
    var time: Date
    var speed: Double      // م/ث، -1 إن لم تتوفر
    var altitude: Double
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    var location: CLLocation { CLLocation(latitude: lat, longitude: lon) }
}

struct SavedRoute: Codable, Identifiable {
    var id = UUID()
    var name: String
    var note: String
    var createdAt: Date
    var points: [TrackPoint]
    var distanceMeters: Double
    var durationSeconds: Double
    var coordinates: [CLLocationCoordinate2D] { points.map { $0.coordinate } }
}

struct SavedPlace: Codable, Identifiable {
    var id = UUID()
    var name: String
    var note: String
    var lat: Double
    var lon: Double
    var icon: String
    var colorName: String
    var createdAt: Date
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

enum MarkerStyle: String, CaseIterable, Identifiable {
    case dot, arrow, car, star, flag
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dot: return "نقطة"
        case .arrow: return "سهم اتجاه"
        case .car: return "سيارة"
        case .star: return "نجمة"
        case .flag: return "علم"
        }
    }
    var symbol: String {
        switch self {
        case .dot: return "circle.fill"
        case .arrow: return "location.north.fill"
        case .car: return "car.fill"
        case .star: return "star.fill"
        case .flag: return "flag.fill"
        }
    }
}

enum MapKind: String, CaseIterable, Identifiable {
    case standard, satellite, hybrid
    var id: String { rawValue }
    var title: String {
        switch self {
        case .standard: return "خريطة"
        case .satellite: return "قمر صناعي"
        case .hybrid: return "هجينة"
        }
    }
    var mkType: MKMapType {
        switch self {
        case .standard: return .standard
        case .satellite: return .satellite
        case .hybrid: return .hybrid
        }
    }
}

enum MapEngine: String, CaseIterable, Identifiable {
    case apple, offline
    var id: String { rawValue }
    var title: String { self == .apple ? "أبل" : "بدون نت" }
    var symbol: String { self == .apple ? "apple.logo" : "wifi.slash" }
}

enum OfflineStyle {
    static let liberty = URL(string: "https://tiles.openfreemap.org/styles/liberty")!
    static let dark = URL(string: "https://tiles.openfreemap.org/styles/dark")!
    static func url(darkMode: Bool) -> URL { darkMode ? dark : liberty }
}

// MARK: - تنسيق وحسابات

enum Fmt {
    static func distance(_ m: Double) -> String {
        if m < 1000 { return "\(Int(m.rounded())) م" }
        return String(format: "%.2f كم", m / 1000)
    }
    static func duration(_ s: Double) -> String {
        let t = Int(s.rounded())
        let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, sec) }
        return String(format: "%02d:%02d", m, sec)
    }
    static func speedKmh(_ ms: Double) -> String {
        guard ms >= 0 else { return "—" }
        return "\(Int((ms * 3.6).rounded())) كم/س"
    }
    static func date(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar")
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: d)
    }
    static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        var deg = atan2(y, x) * 180 / .pi
        if deg < 0 { deg += 360 }
        return deg
    }
    static func compass(_ deg: Double) -> String {
        let names = ["شمال", "شمال شرق", "شرق", "جنوب شرق", "جنوب", "جنوب غرب", "غرب", "شمال غرب"]
        let i = Int((deg / 45).rounded()) % 8
        return names[i]
    }
}

func placeColor(_ name: String) -> Color {
    switch name {
    case "green": return .green
    case "blue": return .blue
    case "purple": return .purple
    case "red": return .red
    case "teal": return .teal
    default: return .orange
    }
}
func placeUIColor(_ name: String) -> UIColor {
    switch name {
    case "green": return .systemGreen
    case "blue": return .systemBlue
    case "purple": return .systemPurple
    case "red": return .systemRed
    case "teal": return .systemTeal
    default: return .systemOrange
    }
}

// MARK: - مخزن البيانات الدائم

final class Store: ObservableObject {
    @Published var routes: [SavedRoute] = []
    @Published var places: [SavedPlace] = []
    @Published var selectedTab: Int = 0
    @Published var previewRoute: SavedRoute? = nil
    @Published var centerRequest: (coordinate: CLLocationCoordinate2D, token: UUID)? = nil
    @Published var boundsRequest: (sw: CLLocationCoordinate2D, ne: CLLocationCoordinate2D, token: UUID)? = nil
    @Published var pickingDestination = false
    @Published var destinationRequest: (coordinate: CLLocationCoordinate2D, token: UUID)? = nil
    @Published var directRoute = false

    private var routesURL: URL { docs.appendingPathComponent("routes.json") }
    private var placesURL: URL { docs.appendingPathComponent("places.json") }
    private var docs: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    init() { load() }

    func load() {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: routesURL),
           let r = try? dec.decode([SavedRoute].self, from: data) { routes = r }
        if let data = try? Data(contentsOf: placesURL),
           let p = try? dec.decode([SavedPlace].self, from: data) { places = p }
    }
    func saveRoutes() {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(routes) { try? data.write(to: routesURL, options: .atomic) }
    }
    func savePlaces() {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(places) { try? data.write(to: placesURL, options: .atomic) }
    }
    func addRoute(_ r: SavedRoute) { routes.insert(r, at: 0); saveRoutes() }
    func deleteRoute(_ r: SavedRoute) {
        routes.removeAll { $0.id == r.id }
        if previewRoute?.id == r.id { previewRoute = nil }
        saveRoutes()
    }
    func renameRoute(_ r: SavedRoute, name: String, note: String) {
        if let i = routes.firstIndex(where: { $0.id == r.id }) {
            routes[i].name = name; routes[i].note = note; saveRoutes()
        }
    }
    func addPlace(_ p: SavedPlace) { places.insert(p, at: 0); savePlaces() }
    func deletePlace(_ p: SavedPlace) { places.removeAll { $0.id == p.id }; savePlaces() }
    func updatePlace(_ p: SavedPlace) {
        if let i = places.firstIndex(where: { $0.id == p.id }) { places[i] = p; savePlaces() }
    }
    func showOnMap(coordinate: CLLocationCoordinate2D) {
        centerRequest = (coordinate, UUID())
        selectedTab = 0
    }
    func showBoundsOnOfflineMap(sw: CLLocationCoordinate2D, ne: CLLocationCoordinate2D) {
        UserDefaults.standard.set(MapEngine.offline.rawValue, forKey: "mapEngine")
        boundsRequest = (sw, ne, UUID())
        selectedTab = 0
    }
}

// MARK: - محرك الموقع والتسجيل والملاحة والإنذار

final class Tracker: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var authStatus: CLAuthorizationStatus = .notDetermined
    @Published var location: CLLocation? = nil
    @Published var heading: Double = -1
    @Published var followMe: Bool = true {
        didSet { UserDefaults.standard.set(followMe, forKey: "followMe") }
    }
    @Published var nowTick = Date()

    // التسجيل
    enum RecordState { case idle, recording, paused }
    @Published var recordState: RecordState = .idle
    @Published var recordPoints: [TrackPoint] = []
    @Published var recordDistance: Double = 0
    @Published var recordMaxSpeed: Double = 0
    private var recordStart: Date? = nil
    private var pauseStart: Date? = nil
    private var pausedTotal: Double = 0

    // الملاحة على مسار محفوظ
    @Published var navRoute: SavedRoute? = nil
    @Published var navReversed: Bool = false
    @Published var distanceToRoute: Double? = nil
    @Published var remainingDistance: Double = 0
    @Published var navProgress: Double = 0
    @Published var bearingToTarget: Double? = nil
    @Published var offRoute: Bool = false
    @Published var completedCoords: [CLLocationCoordinate2D] = []
    @Published var remainingCoords: [CLLocationCoordinate2D] = []
    @Published var alarmMutedUntil: Date? = nil
    private var navPoints: [TrackPoint] = []
    private var navCumulative: [Double] = []
    private var navTotal: Double = 0
    private var lastAlarmAt: Date? = nil

    private let manager = CLLocationManager()
    private var timer: Timer? = nil

    var isNavigating: Bool { navRoute != nil }
    var recordElapsed: Double {
        guard let start = recordStart else { return 0 }
        var e = nowTick.timeIntervalSince(start) - pausedTotal
        if recordState == .paused, let p = pauseStart { e -= nowTick.timeIntervalSince(p) }
        return max(0, e)
    }
    var alarmEnabled: Bool { UserDefaults.standard.bool(forKey: "alarmEnabled") }
    var alarmDistance: Double { UserDefaults.standard.double(forKey: "alarmDistance") }

    override init() {
        super.init()
        UserDefaults.standard.register(defaults: [
            "alarmEnabled": true,
            "alarmDistance": 50.0,
            "markerStyle": MarkerStyle.arrow.rawValue,
            "mapKind": MapKind.hybrid.rawValue,
            "mapEngine": MapEngine.apple.rawValue,
            "appearanceMode": "light",
            "followMe": true
        ])
        followMe = UserDefaults.standard.bool(forKey: "followMe")
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .automotiveNavigation
        authStatus = manager.authorizationStatus
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.nowTick = Date()
            self.repeatAlarmIfNeeded()
        }
    }
    deinit { timer?.invalidate() }

    func requestPermission() {
        if authStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }
    func requestAlwaysIfNeeded() {
        if authStatus == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
        }
    }
    func startUpdates() {
        guard authStatus == .authorizedWhenInUse || authStatus == .authorizedAlways else { return }
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }
    private func updateBackgroundMode() {
        let active = recordState != .idle || isNavigating
        manager.allowsBackgroundLocationUpdates = active
        manager.showsBackgroundLocationIndicator = active
        manager.pausesLocationUpdatesAutomatically = !active
    }

    // MARK: التسجيل
    func startRecording() {
        requestAlwaysIfNeeded()
        recordPoints = []
        recordDistance = 0
        recordMaxSpeed = 0
        pausedTotal = 0
        pauseStart = nil
        recordStart = Date()
        recordState = .recording
        if let loc = location { appendPoint(loc, force: true) }
        updateBackgroundMode()
        startUpdates()
    }
    func pauseRecording() {
        guard recordState == .recording else { return }
        pauseStart = Date()
        recordState = .paused
    }
    func resumeRecording() {
        guard recordState == .paused else { return }
        if let p = pauseStart { pausedTotal += Date().timeIntervalSince(p) }
        pauseStart = nil
        recordState = .recording
    }
    func finishRecording(name: String, note: String) -> SavedRoute? {
        let pts = recordPoints
        let dist = recordDistance
        let dur = recordElapsed
        resetRecording()
        guard pts.count >= 2 else { return nil }
        return SavedRoute(name: name, note: note, createdAt: Date(),
                          points: pts, distanceMeters: dist, durationSeconds: dur)
    }
    func discardRecording() { resetRecording() }
    private func resetRecording() {
        recordState = .idle
        recordPoints = []
        recordDistance = 0
        recordMaxSpeed = 0
        recordStart = nil
        pauseStart = nil
        pausedTotal = 0
        updateBackgroundMode()
    }
    private func appendPoint(_ loc: CLLocation, force: Bool = false) {
        let p = TrackPoint(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                           time: loc.timestamp, speed: loc.speed, altitude: loc.altitude)
        if let last = recordPoints.last {
            let d = loc.distance(from: last.location)
            let dt = loc.timestamp.timeIntervalSince(last.time)
            if !force {
                if d < 4 && dt < 10 { return }              // حركة ضئيلة
                if dt > 0 && d / dt > 70 { return }          // قفزة غير منطقية (>252 كم/س)
            }
            recordDistance += d
        }
        recordPoints.append(p)
        if loc.speed > recordMaxSpeed { recordMaxSpeed = loc.speed }
    }

    // MARK: الملاحة
    func startNavigation(route: SavedRoute, reversed: Bool) {
        requestAlwaysIfNeeded()
        navRoute = route
        navReversed = reversed
        navPoints = reversed ? Array(route.points.reversed()) : route.points
        navCumulative = [0]
        var total = 0.0
        for i in 1..<navPoints.count {
            total += navPoints[i].location.distance(from: navPoints[i - 1].location)
            navCumulative.append(total)
        }
        navTotal = total
        remainingDistance = total
        navProgress = 0
        offRoute = false
        distanceToRoute = nil
        completedCoords = []
        remainingCoords = navPoints.map { $0.coordinate }
        alarmMutedUntil = nil
        lastAlarmAt = nil
        followMe = true
        updateBackgroundMode()
        startUpdates()
        if let loc = location { updateNavigation(loc) }
    }
    func stopNavigation() {
        navRoute = nil
        navPoints = []
        navCumulative = []
        offRoute = false
        distanceToRoute = nil
        completedCoords = []
        remainingCoords = []
        bearingToTarget = nil
        updateBackgroundMode()
    }
    func muteAlarm(minutes: Double = 5) {
        alarmMutedUntil = Date().addingTimeInterval(minutes * 60)
    }

    /// أقرب مسافة من الموقع إلى خط المسار بإسقاط محلي مستوٍ حول الموقع الحالي.
    private func updateNavigation(_ loc: CLLocation) {
        guard isNavigating, navPoints.count >= 2 else { return }
        guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 65 else {
            distanceToRoute = nil
            offRoute = false
            return
        }
        let R = 6371000.0
        let lat0 = loc.coordinate.latitude * .pi / 180
        func xy(_ c: CLLocationCoordinate2D) -> (Double, Double) {
            let x = R * cos(lat0) * (c.longitude - loc.coordinate.longitude) * .pi / 180
            let y = R * (c.latitude - loc.coordinate.latitude) * .pi / 180
            return (x, y)
        }
        var bestDist = Double.greatestFiniteMagnitude
        var bestSeg = 0
        var bestT = 0.0
        for i in 0..<(navPoints.count - 1) {
            let a = xy(navPoints[i].coordinate)
            let b = xy(navPoints[i + 1].coordinate)
            let dx = b.0 - a.0, dy = b.1 - a.1
            let len2 = dx * dx + dy * dy
            var t = 0.0
            if len2 > 0 { t = max(0, min(1, (-a.0 * dx - a.1 * dy) / len2)) }
            let cx = a.0 + t * dx, cy = a.1 + t * dy
            let d = sqrt(cx * cx + cy * cy)
            if d < bestDist { bestDist = d; bestSeg = i; bestT = t }
        }
        let segLen = navCumulative[bestSeg + 1] - navCumulative[bestSeg]
        let along = navCumulative[bestSeg] + bestT * segLen
        distanceToRoute = bestDist
        remainingDistance = max(0, navTotal - along)
        navProgress = navTotal > 0 ? min(1, along / navTotal) : 0

        // أقرب نقطة على الخط (استيفاء خطي) وتقسيم الخط منجز/متبقٍ
        let a = navPoints[bestSeg].coordinate, b = navPoints[bestSeg + 1].coordinate
        let nearest = CLLocationCoordinate2D(
            latitude: a.latitude + bestT * (b.latitude - a.latitude),
            longitude: a.longitude + bestT * (b.longitude - a.longitude))
        completedCoords = Array(navPoints[0...bestSeg].map { $0.coordinate }) + [nearest]
        remainingCoords = [nearest] + Array(navPoints[(bestSeg + 1)...].map { $0.coordinate })

        // هدف التوجيه: أقرب نقطة إن كنت بعيداً، وإلا نقطة أمامك على المسار بنحو 60م
        if bestDist > alarmDistance {
            bearingToTarget = Fmt.bearing(from: loc.coordinate, to: nearest)
        } else {
            var target = navPoints.last!.coordinate
            let want = along + 60
            for i in 0..<navPoints.count where navCumulative[i] >= want {
                target = navPoints[i].coordinate
                break
            }
            bearingToTarget = Fmt.bearing(from: loc.coordinate, to: target)
        }

        let wasOff = offRoute
        offRoute = bestDist > alarmDistance
        if offRoute && !wasOff { fireAlarm() }
    }

    private func fireAlarm() {
        guard alarmEnabled else { return }
        if let m = alarmMutedUntil, Date() < m { return }
        lastAlarmAt = Date()
        AudioServicesPlaySystemSound(1005)
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
    private func repeatAlarmIfNeeded() {
        guard offRoute, alarmEnabled else { return }
        if let m = alarmMutedUntil, Date() < m { return }
        if let last = lastAlarmAt, Date().timeIntervalSince(last) < 5 { return }
        fireAlarm()
    }

    // MARK: CLLocationManagerDelegate
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authStatus = manager.authorizationStatus
        if authStatus == .authorizedWhenInUse || authStatus == .authorizedAlways {
            startUpdates()
        }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        guard loc.horizontalAccuracy >= 0 else { return }
        location = loc
        if recordState == .recording, loc.horizontalAccuracy <= 100 {
            appendPoint(loc)
        }
        if isNavigating { updateNavigation(loc) }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        heading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // أخطاء مؤقتة شائعة في البر؛ نكتفي بعدم إزعاج المستخدم
    }
}

// MARK: - خريطة MapKit (MKMapView لأضمن دعم للخطوط والعلامات في iOS 16)

struct OverlaySpec {
    var id: String
    var coordinates: [CLLocationCoordinate2D]
    var color: UIColor
    var width: CGFloat
    var dashed: Bool = false
}

enum AnnotationKind: Equatable {
    case user(style: MarkerStyle, rotation: Double)
    case start, end
    case place(icon: String, colorName: String)
    case waypoint
}
struct AnnotationSpec {
    var id: String
    var coordinate: CLLocationCoordinate2D
    var kind: AnnotationKind
    var title: String? = nil
}

final class RoutePolyline: MKPolyline {
    var specID = ""
    var strokeColor: UIColor = .orange
    var lineWidth: CGFloat = 5
    var dashed = false
}
final class MapAnnotation: NSObject, MKAnnotation {
    var specID = ""
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var kind: AnnotationKind = .waypoint
    var title: String?
    init(coordinate: CLLocationCoordinate2D) { self.coordinate = coordinate }
}

enum MarkerImages {
    static func circle(symbol: String, bg: UIColor, fg: UIColor = .white, size: CGFloat = 40) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { ctx in
            let rect = CGRect(x: 2, y: 2, width: size - 4, height: size - 4)
            ctx.cgContext.setShadow(offset: CGSize(width: 0, height: 1), blur: 3,
                                    color: UIColor.black.withAlphaComponent(0.35).cgColor)
            bg.setFill()
            ctx.cgContext.fillEllipse(in: rect)
            UIColor.white.setStroke()
            ctx.cgContext.setLineWidth(2.5)
            ctx.cgContext.strokeEllipse(in: rect)
            let cfg = UIImage.SymbolConfiguration(pointSize: size * 0.48, weight: .bold)
            if let img = UIImage(systemName: symbol, withConfiguration: cfg)?
                .withTintColor(fg, renderingMode: .alwaysOriginal) {
                let s = img.size
                img.draw(in: CGRect(x: (size - s.width) / 2, y: (size - s.height) / 2,
                                    width: s.width, height: s.height))
            }
        }
    }
    static func dot(size: CGFloat = 26) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { ctx in
            UIColor.systemBlue.withAlphaComponent(0.25).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: size, height: size))
            let r = CGRect(x: size * 0.28, y: size * 0.28, width: size * 0.44, height: size * 0.44)
            UIColor.systemBlue.setFill()
            ctx.cgContext.fillEllipse(in: r)
            UIColor.white.setStroke()
            ctx.cgContext.setLineWidth(2.5)
            ctx.cgContext.strokeEllipse(in: r)
        }
    }
    static func arrow(size: CGFloat = 44) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { ctx in
            let c = ctx.cgContext
            c.setShadow(offset: CGSize(width: 0, height: 1), blur: 3,
                        color: UIColor.black.withAlphaComponent(0.4).cgColor)
            let path = UIBezierPath()
            path.move(to: CGPoint(x: size / 2, y: 3))
            path.addLine(to: CGPoint(x: size * 0.82, y: size * 0.92))
            path.addLine(to: CGPoint(x: size / 2, y: size * 0.72))
            path.addLine(to: CGPoint(x: size * 0.18, y: size * 0.92))
            path.close()
            UIColor.systemOrange.setFill()
            path.fill()
            UIColor.white.setStroke()
            path.lineWidth = 2.5
            path.stroke()
        }
    }
    static func image(for kind: AnnotationKind) -> UIImage {
        switch kind {
        case .user(let style, _):
            switch style {
            case .dot: return dot()
            case .arrow: return arrow()
            case .car: return circle(symbol: "car.fill", bg: .systemOrange, size: 44)
            case .star: return circle(symbol: "star.fill", bg: .systemPurple, size: 42)
            case .flag: return circle(symbol: "flag.fill", bg: .systemRed, size: 42)
            }
        case .start: return circle(symbol: "play.fill", bg: .systemGreen, size: 36)
        case .end: return circle(symbol: "flag.checkered", bg: .systemRed, size: 36)
        case .place(let icon, let colorName):
            return circle(symbol: icon, bg: placeUIColor(colorName), size: 38)
        case .waypoint: return dot(size: 18)
        }
    }
}

struct MapViewRepresentable: UIViewRepresentable {
    var mapType: MKMapType
    var overlays: [OverlaySpec]
    var annotations: [AnnotationSpec]
    var followCoordinate: CLLocationCoordinate2D?
    var centerRequest: (coordinate: CLLocationCoordinate2D, token: UUID)?
    var onUserPan: () -> Void
    var onTap: (CLLocationCoordinate2D) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(onUserPan: onUserPan) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.showsCompass = true
        map.showsScale = true
        map.showsUserLocation = false
        map.mapType = mapType
        map.setRegion(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 24.7136, longitude: 46.6753),
            span: MKCoordinateSpan(latitudeDelta: 0.4, longitudeDelta: 0.4)), animated: false)
        let pan = UIPanGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.panned(_:)))
        pan.delegate = context.coordinator
        map.addGestureRecognizer(pan)
        let tap = UITapGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.tapped(_:)))
        tap.delegate = context.coordinator
        map.addGestureRecognizer(tap)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.onUserPan = onUserPan
        context.coordinator.onTap = onTap
        if map.mapType != mapType { map.mapType = mapType }

        // الخطوط: مزامنة بالمعرّف
        let wantedOverlays = Dictionary(uniqueKeysWithValues: overlays.map { ($0.id, $0) })
        for overlay in map.overlays {
            guard let line = overlay as? RoutePolyline else { continue }
            if let spec = wantedOverlays[line.specID] {
                let lastSame: Bool = {
                    guard line.pointCount > 0, let last = spec.coordinates.last else { return false }
                    let p = line.points()[line.pointCount - 1].coordinate
                    return abs(p.latitude - last.latitude) < 0.0000001
                        && abs(p.longitude - last.longitude) < 0.0000001
                }()
                if line.pointCount != spec.coordinates.count || !lastSame {
                    map.removeOverlay(line)
                    map.addOverlay(makeLine(spec))
                }
            } else {
                map.removeOverlay(line)
            }
        }
        let existingIDs = Set(map.overlays.compactMap { ($0 as? RoutePolyline)?.specID })
        for spec in overlays where !existingIDs.contains(spec.id) && spec.coordinates.count >= 2 {
            map.addOverlay(makeLine(spec))
        }

        // العلامات: مزامنة بالمعرّف
        let wanted = Dictionary(uniqueKeysWithValues: annotations.map { ($0.id, $0) })
        var existing: [String: MapAnnotation] = [:]
        for ann in map.annotations {
            guard let a = ann as? MapAnnotation else { continue }
            if wanted[a.specID] == nil { map.removeAnnotation(a) } else { existing[a.specID] = a }
        }
        for spec in annotations {
            if let a = existing[spec.id] {
                a.coordinate = spec.coordinate
                a.title = spec.title
                if a.kind != spec.kind {
                    a.kind = spec.kind
                    if let view = map.view(for: a) {
                        view.image = MarkerImages.image(for: spec.kind)
                    }
                }
                if case .user(_, let rotation) = spec.kind, let view = map.view(for: a) {
                    view.transform = CGAffineTransform(rotationAngle: CGFloat(rotation * .pi / 180))
                }
            } else {
                let a = MapAnnotation(coordinate: spec.coordinate)
                a.specID = spec.id
                a.kind = spec.kind
                a.title = spec.title
                map.addAnnotation(a)
            }
        }

        // طلب تمركز صريح
        if let req = centerRequest, context.coordinator.lastCenterToken != req.token {
            context.coordinator.lastCenterToken = req.token
            map.setRegion(MKCoordinateRegion(center: req.coordinate,
                                             span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)),
                          animated: true)
        } else if let follow = followCoordinate {
            let c = map.centerCoordinate
            let dLat = abs(c.latitude - follow.latitude)
            let dLon = abs(c.longitude - follow.longitude)
            if dLat > 0.00005 || dLon > 0.00005 {
                map.setCenter(follow, animated: false)
            }
        }
    }

    private func makeLine(_ spec: OverlaySpec) -> RoutePolyline {
        var coords = spec.coordinates
        let line = RoutePolyline(coordinates: &coords, count: coords.count)
        line.specID = spec.id
        line.strokeColor = spec.color
        line.lineWidth = spec.width
        line.dashed = spec.dashed
        return line
    }

    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var onUserPan: () -> Void
        var onTap: (CLLocationCoordinate2D) -> Void = { _ in }
        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let map = g.view as? MKMapView else { return }
            onTap(map.convert(g.location(in: map), toCoordinateFrom: map))
        }
        var lastCenterToken: UUID? = nil
        init(onUserPan: @escaping () -> Void) { self.onUserPan = onUserPan }

        @objc func panned(_ g: UIPanGestureRecognizer) {
            if g.state == .began { onUserPan() }
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? RoutePolyline else { return MKOverlayRenderer(overlay: overlay) }
            let r = MKPolylineRenderer(polyline: line)
            r.strokeColor = line.strokeColor
            r.lineWidth = line.lineWidth
            r.lineCap = .round
            r.lineJoin = .round
            if line.dashed { r.lineDashPattern = [2, 10] }
            return r
        }
        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let a = annotation as? MapAnnotation else { return nil }
            let reuse = "ann"
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: reuse)
                ?? MKAnnotationView(annotation: a, reuseIdentifier: reuse)
            view.annotation = a
            view.image = MarkerImages.image(for: a.kind)
            view.canShowCallout = a.title != nil
            if case .user(_, _) = a.kind {
                view.displayPriority = .required
                view.zPriority = .max
            } else {
                view.displayPriority = .defaultHigh
                view.zPriority = .defaultUnselected
            }
            return view
        }
    }
}

// MARK: - خرائط بدون إنترنت (MapLibre + OpenFreeMap)

struct OfflineRegionContext: Codable {
    var id: String
    var name: String
    var createdAt: Date
    var swLat: Double
    var swLon: Double
    var neLat: Double
    var neLon: Double
    var maxZoom: Double
    var style: String   // liberty أو dark
}

struct OfflineRegionGroup: Identifiable {
    var id: String
    var name: String
    var createdAt: Date
    var sw: CLLocationCoordinate2D
    var ne: CLLocationCoordinate2D
    var maxZoom: Double
    var packs: [MLNOfflinePack]
    var completed: UInt64 { packs.reduce(0) { $0 + $1.progress.countOfResourcesCompleted } }
    var expected: UInt64 { packs.reduce(0) { $0 + $1.progress.countOfResourcesExpected } }
    var bytes: UInt64 { packs.reduce(0) { $0 + $1.progress.countOfBytesCompleted } }
    var isComplete: Bool { !packs.isEmpty && packs.allSatisfy { $0.state == .complete } }
    var isActive: Bool { packs.contains { $0.state == .active } }
    var fraction: Double {
        guard expected > 0, expected < UInt64.max / 2 else { return isComplete ? 1 : 0 }
        return min(1, Double(completed) / Double(expected))
    }
    var stateTitle: String {
        if isComplete { return "مكتملة — تعمل بدون نت" }
        if isActive { return "جارٍ التنزيل…" }
        return "متوقفة — اضغط استئناف وأنت عندك نت"
    }
}

enum TileMath {
    /// تقدير عدد البلاطات في هرم من minZoom إلى maxZoom داخل الحدود (Web Mercator).
    static func estimate(sw: CLLocationCoordinate2D, ne: CLLocationCoordinate2D,
                         minZoom: Int, maxZoom: Int) -> Int {
        var total = 0
        for z in minZoom...maxZoom {
            let n = pow(2.0, Double(z))
            func xTile(_ lon: Double) -> Int {
                Int(floor((lon + 180) / 360 * n))
            }
            func yTile(_ lat: Double) -> Int {
                let r = max(-85.05, min(85.05, lat)) * .pi / 180
                return Int(floor((1 - log(tan(r) + 1 / cos(r)) / .pi) / 2 * n))
            }
            let xs = max(1, abs(xTile(ne.longitude) - xTile(sw.longitude)) + 1)
            let ys = max(1, abs(yTile(sw.latitude) - yTile(ne.latitude)) + 1)
            total += xs * ys
        }
        return total
    }
    static func estimatedBytes(tiles: Int) -> Double {
        // متوسط تقريبي لبلاطة متجهات + ملفات النمط والخطوط
        Double(tiles) * 25_000 + 2_000_000
    }
    static func sizeText(_ bytes: Double) -> String {
        if bytes < 1_000_000 { return "\(Int(bytes / 1000)) كيلوبايت" }
        return String(format: "%.1f ميغابايت", bytes / 1_000_000)
    }
}

final class OfflineManager: ObservableObject {
    static let shared = OfflineManager()
    @Published var groups: [OfflineRegionGroup] = []
    @Published var lastError: String? = nil
    @Published var isOnline: Bool = true
    // آخر حدود ظاهرة في خريطة MapLibre (لزر حفظ المنطقة الحالية)
    @Published var visibleSW: CLLocationCoordinate2D? = nil
    @Published var visibleNE: CLLocationCoordinate2D? = nil
    @Published var visibleZoom: Double = 12

    private let monitor = NWPathMonitor()
    private var observers: [NSObjectProtocol] = []

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async { self?.isOnline = path.status == .satisfied }
        }
        monitor.start(queue: DispatchQueue(label: "net.monitor"))
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSNotification.Name.MLNOfflinePackProgressChanged, object: nil, queue: .main
        ) { [weak self] _ in self?.reload() })
        observers.append(center.addObserver(
            forName: NSNotification.Name.MLNOfflinePackError, object: nil, queue: .main
        ) { [weak self] note in
            let err = note.userInfo?.values.compactMap { $0 as? Error }.first
            self?.lastError = "تعذر تنزيل المنطقة. تأكد من اتصال الإنترنت ثم اضغط استئناف."
                + (err.map { " (\($0.localizedDescription))" } ?? "")
            self?.reload()
        })
        observers.append(center.addObserver(
            forName: NSNotification.Name.MLNOfflinePackMaximumMapboxTilesReached, object: nil, queue: .main
        ) { [weak self] _ in
            self?.lastError = "وصلت المنطقة لحد البلاطات الأقصى. صغّر المنطقة أو قلّل مستوى التفاصيل."
            self?.reload()
        })
        reload()
    }

    func reload() {
        let packs = MLNOfflineStorage.shared.packs ?? []
        var byID: [String: (ctx: OfflineRegionContext, packs: [MLNOfflinePack])] = [:]
        for pack in packs {
            guard let ctx = try? JSONDecoder().decode(OfflineRegionContext.self, from: pack.context)
            else { continue }
            if byID[ctx.id] == nil { byID[ctx.id] = (ctx, []) }
            byID[ctx.id]?.packs.append(pack)
            if pack.state == .unknown { pack.requestProgress() }
        }
        groups = byID.values.map { entry in
            OfflineRegionGroup(
                id: entry.ctx.id, name: entry.ctx.name, createdAt: entry.ctx.createdAt,
                sw: CLLocationCoordinate2D(latitude: entry.ctx.swLat, longitude: entry.ctx.swLon),
                ne: CLLocationCoordinate2D(latitude: entry.ctx.neLat, longitude: entry.ctx.neLon),
                maxZoom: entry.ctx.maxZoom, packs: entry.packs)
        }.sorted { $0.createdAt > $1.createdAt }
    }

    /// ينزّل المنطقة بنمطي النهار والليل معاً حتى تعمل دون اتصال في الوضعين.
    func download(name: String, sw: CLLocationCoordinate2D, ne: CLLocationCoordinate2D, maxZoom: Double) {
        lastError = nil
        let groupID = UUID().uuidString
        let minZoom = max(0, maxZoom - 5)
        let bounds = MLNCoordinateBounds(sw: sw, ne: ne)
        for (styleName, styleURL) in [("liberty", OfflineStyle.liberty), ("dark", OfflineStyle.dark)] {
            let ctx = OfflineRegionContext(
                id: groupID, name: name, createdAt: Date(),
                swLat: sw.latitude, swLon: sw.longitude,
                neLat: ne.latitude, neLon: ne.longitude,
                maxZoom: maxZoom, style: styleName)
            guard let data = try? JSONEncoder().encode(ctx) else { continue }
            let region = MLNTilePyramidOfflineRegion(
                styleURL: styleURL, bounds: bounds,
                fromZoomLevel: minZoom, toZoomLevel: maxZoom)
            MLNOfflineStorage.shared.addPack(for: region, withContext: data) { [weak self] pack, error in
                DispatchQueue.main.async {
                    if let error = error {
                        self?.lastError = "تعذر بدء التنزيل: \(error.localizedDescription)"
                    }
                    pack?.resume()
                    self?.reload()
                }
            }
        }
    }

    func suspend(_ group: OfflineRegionGroup) {
        group.packs.forEach { $0.suspend() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.reload() }
    }
    func resume(_ group: OfflineRegionGroup) {
        lastError = nil
        group.packs.forEach { $0.resume() }
        reload()
    }
    func delete(_ group: OfflineRegionGroup) {
        for pack in group.packs {
            MLNOfflineStorage.shared.removePack(pack, withCompletionHandler: { [weak self] _ in
                DispatchQueue.main.async { self?.reload() }
            })
        }
        groups.removeAll { $0.id == group.id }
    }
}




// MARK: - التنقل الصحراوي (شبكة طرق ودروب السعودية)
final class DesertGraphManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = DesertGraphManager()
    static let downloadURL = URL(string: "https://github.com/atmnh2010/DuplicateContacts/releases/download/desert-graph-v2/desert-graph4.zz")!
    static var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("desert-graph4.zz")
    }
    @Published var installed = FileManager.default.fileExists(atPath: DesertGraphManager.fileURL.path)
    @Published var progress: Double? = nil
    @Published var errorText: String? = nil
    private var task: URLSessionDownloadTask? = nil
    func download() {
        guard progress == nil else { return }
        errorText = nil; progress = 0
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        task = session.downloadTask(with: Self.downloadURL); task?.resume()
    }
    func cancel() { task?.cancel(); task = nil; progress = nil }
    func delete() { try? FileManager.default.removeItem(at: Self.fileURL); installed = false }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 { progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) }
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        let dest = Self.fileURL
        try? FileManager.default.removeItem(at: dest)
        do { try FileManager.default.moveItem(at: location, to: dest); installed = true }
        catch { errorText = "تعذر حفظ شبكة التنقل على الجهاز." }
        progress = nil; task = nil
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error, (error as NSError).code != NSURLErrorCancelled {
            errorText = "تعذر تنزيل شبكة التنقل، تأكد من الاتصال وحاول مرة أخرى."
        }
        if error != nil { progress = nil; self.task = nil }
    }
}

final class DesertRouter: ObservableObject {
    static let shared = DesertRouter()
    @Published var busy = false
    @Published var statusText: String? = nil
    private var loaded = false
    private var nodeCount = 0
    private var coords: [Int32] = []
    private var offsets: [UInt32] = []
    private var edges: [UInt32] = []   // to, weight, geomOffset, geomCount
    private var geom: [Int32] = []
    private var grid: [Int64: [Int32]] = [:]

    private func decompress(_ data: Data) -> Data? {
        let capacity = 260_000_000
        let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { dst.deallocate() }
        func attempt(_ src: Data) -> Data? {
            let written = src.withUnsafeBytes { raw -> Int in
                guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(dst, capacity, base, src.count, nil, COMPRESSION_ZLIB)
            }
            return written > 0 ? Data(bytes: dst, count: written) : nil
        }
        if let out = attempt(data) { return out }
        if data.count > 6 { return attempt(data.subdata(in: 2..<(data.count - 4))) }
        return nil
    }

    private func loadIfNeeded() -> Bool {
        if loaded { return true }
        guard let raw = try? Data(contentsOf: DesertGraphManager.fileURL),
              let data = decompress(raw), data.count > 18,
              String(bytes: data[0..<6], encoding: .ascii) == "MSARG2" else { return false }
        func u32(_ offset: Int) -> Int {
            data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
        }
        nodeCount = u32(6)
        let edgeCount = u32(10)
        let geomCount = u32(14)
        var i = 18
        func int32s(_ count: Int) -> [Int32] {
            defer { i += count * 4 }
            return data.withUnsafeBytes { raw in
                Array(UnsafeBufferPointer(start: raw.baseAddress!.advanced(by: i)
                    .assumingMemoryBound(to: Int32.self), count: count))
            }
        }
        func uint32s(_ count: Int) -> [UInt32] {
            defer { i += count * 4 }
            return data.withUnsafeBytes { raw in
                Array(UnsafeBufferPointer(start: raw.baseAddress!.advanced(by: i)
                    .assumingMemoryBound(to: UInt32.self), count: count))
            }
        }
        coords = int32s(nodeCount * 2)
        offsets = uint32s(nodeCount + 1)
        edges = uint32s(edgeCount * 4)
        geom = int32s(geomCount * 2)
        grid = [:]
        for node in 0..<nodeCount {
            let key = Int64(coords[node * 2] / 5000) * 100000 + Int64(coords[node * 2 + 1] / 5000)
            grid[key, default: []].append(Int32(node))
        }
        loaded = true
        return true
    }

    private func nearestNode(to c: CLLocationCoordinate2D) -> Int32? {
        let x = Int32(c.longitude * 100000), y = Int32(c.latitude * 100000)
        let cx = x / 5000, cy = y / 5000
        var best: Int32? = nil
        var bestD = Int64.max
        for ring in 0...12 {
            for gx in (cx - Int32(ring))...(cx + Int32(ring)) {
                for gy in (cy - Int32(ring))...(cy + Int32(ring)) {
                    if ring > 0 && abs(gx - cx) != ring && abs(gy - cy) != ring { continue }
                    let key = Int64(gx) * 100000 + Int64(gy)
                    for node in grid[key] ?? [] {
                        let dx = Int64(coords[Int(node) * 2] - x)
                        let dy = Int64(coords[Int(node) * 2 + 1] - y)
                        let d = dx * dx + dy * dy
                        if d < bestD { bestD = d; best = node }
                    }
                }
            }
            if best != nil && ring >= 1 { break }
        }
        return best
    }

    func route(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D,
               completion: @escaping (SavedRoute?) -> Void) {
        busy = true
        statusText = "جارٍ حساب الطريق عبر الدروب…"
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let result = computeRoute(from: from, to: to)
            DispatchQueue.main.async {
                self.busy = false
                self.statusText = result == nil
                    ? "تعذر إيجاد طريق لهذه الوجهة عبر الدروب، جرّب نقطة أقرب لطريق أو درب."
                    : nil
                completion(result)
            }
        }
    }

    private func computeRoute(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) -> SavedRoute? {
        guard loadIfNeeded(),
              let start = nearestNode(to: from),
              let goal = nearestNode(to: to) else { return nil }
        let goalX = Double(coords[Int(goal) * 2]), goalY = Double(coords[Int(goal) * 2 + 1])
        func heuristic(_ node: Int32) -> UInt32 {
            let dx = (Double(coords[Int(node) * 2]) - goalX) * 0.95
            let dy = Double(coords[Int(node) * 2 + 1]) - goalY
            return UInt32((dx * dx + dy * dy).squareRoot() * 1.1)
        }
        var dist = [UInt32](repeating: UInt32.max, count: nodeCount)
        var prevEdge = [Int32](repeating: -1, count: nodeCount)
        var prevNode = [Int32](repeating: -1, count: nodeCount)
        var heapF: [UInt32] = []
        var heapN: [Int32] = []
        func push(_ f: UInt32, _ node: Int32) {
            heapF.append(f); heapN.append(node)
            var i = heapF.count - 1
            while i > 0 {
                let p = (i - 1) / 2
                if heapF[p] <= heapF[i] { break }
                heapF.swapAt(p, i); heapN.swapAt(p, i); i = p
            }
        }
        func pop() -> Int32? {
            guard !heapF.isEmpty else { return nil }
            let top = heapN[0]
            let lastF = heapF.removeLast(), lastN = heapN.removeLast()
            if !heapF.isEmpty {
                heapF[0] = lastF; heapN[0] = lastN
                var i = 0
                while true {
                    var smallest = i
                    let l = i * 2 + 1, r = l + 1
                    if l < heapF.count && heapF[l] < heapF[smallest] { smallest = l }
                    if r < heapF.count && heapF[r] < heapF[smallest] { smallest = r }
                    if smallest == i { break }
                    heapF.swapAt(i, smallest); heapN.swapAt(i, smallest); i = smallest
                }
            }
            return top
        }
        dist[Int(start)] = 0
        push(heuristic(start), start)
        var found = false
        while let node = pop() {
            if node == goal { found = true; break }
            let base = dist[Int(node)]
            if base == UInt32.max { continue }
            for ei in Int(offsets[Int(node)])..<Int(offsets[Int(node) + 1]) {
                let next = Int32(edges[ei * 4])
                let nd = base + edges[ei * 4 + 1]
                if nd < dist[Int(next)] {
                    dist[Int(next)] = nd
                    prevEdge[Int(next)] = Int32(ei)
                    prevNode[Int(next)] = node
                    push(nd + heuristic(next), next)
                }
            }
        }
        guard found || dist[Int(goal)] != UInt32.max else { return nil }
        var edgeChain: [Int] = []
        var cur = goal
        while cur != start {
            let ei = prevEdge[Int(cur)]
            if ei < 0 { return nil }
            edgeChain.append(Int(ei))
            cur = prevNode[Int(cur)]
        }
        edgeChain.reverse()
        var points: [TrackPoint] = [TrackPoint(lat: from.latitude, lon: from.longitude,
                                               time: Date(), speed: -1, altitude: 0)]
        var total = 0.0
        var last = from
        for ei in edgeChain {
            let go = Int(edges[ei * 4 + 2]), gc = Int(edges[ei * 4 + 3])
            for k in 0..<gc {
                let c = CLLocationCoordinate2D(latitude: Double(geom[(go + k) * 2 + 1]) / 100000,
                                               longitude: Double(geom[(go + k) * 2]) / 100000)
                total += CLLocation(latitude: last.latitude, longitude: last.longitude)
                    .distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
                last = c
                points.append(TrackPoint(lat: c.latitude, lon: c.longitude,
                                         time: Date(), speed: -1, altitude: 0))
            }
        }
        points.append(TrackPoint(lat: to.latitude, lon: to.longitude,
                                 time: Date(), speed: -1, altitude: 0))
        return SavedRoute(name: "تنقل صحراوي", note: "", createdAt: Date(),
                          points: points, distanceMeters: total, durationSeconds: 0)
    }
}

// MARK: - طبقة دروب السعودية (كل المملكة)
final class DesertLayerManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = DesertLayerManager()
    static let downloadURL = URL(string: "https://github.com/atmnh2010/DuplicateContacts/releases/download/desert-sa-v3/desert-sa3.mbtiles")!
    static var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("desert-sa3.mbtiles")
    }
    @Published var installed = FileManager.default.fileExists(atPath: DesertLayerManager.fileURL.path)
    @Published var progress: Double? = nil
    @Published var errorText: String? = nil
    private var task: URLSessionDownloadTask? = nil

    var sizeText: String {
        let bytes = (try? FileManager.default.attributesOfItem(atPath: Self.fileURL.path)[.size] as? NSNumber)?.doubleValue ?? 0
        return TileMath.sizeText(bytes)
    }
    func download() {
        guard progress == nil else { return }
        errorText = nil
        progress = 0
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        task = session.downloadTask(with: Self.downloadURL)
        task?.resume()
    }
    func cancel() { task?.cancel(); task = nil; progress = nil }
    func delete() {
        try? FileManager.default.removeItem(at: Self.fileURL)
        installed = false
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 {
            progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        }
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        let dest = Self.fileURL
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.moveItem(at: location, to: dest)
            installed = true
        } catch {
            errorText = "تعذر حفظ طبقة الدروب على الجهاز."
        }
        progress = nil
        task = nil
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error, (error as NSError).code != NSURLErrorCancelled {
            errorText = "تعذر تنزيل طبقة الدروب، تأكد من الاتصال وحاول مرة أخرى."
        }
        if error != nil { progress = nil; self.task = nil }
    }
}

// MARK: - النمط الصحراوي لخريطة بدون نت
// طبقات تُضاف فوق نمط OpenFreeMap لإبراز الدروب والأودية والرمال والقمم ومصادر المياه
// من نفس بيانات OpenStreetMap، فتعمل داخل المناطق المحفوظة بدون إنترنت.
enum DesertStyle {
    static let layerIDs = ["desert-sand", "desert-rock", "desert-wadi", "desert-track-casing",
                           "desert-track", "desert-unpaved", "desert-peak", "desert-water-poi",
                           "sa-wadis", "sa-tracks-casing", "sa-tracks", "sa-unpaved",
                           "sa-satellite", "sa-unpaved-names", "sa-sabkha-names", "sa-sand-names", "sa-track-names", "sa-wadi-names",
                           "sa-erg-names", "sa-place-names", "sa-water-names",
                           "sa-paved", "sa-paved-names", "sa-sabkha", "sa-waterpoly",
                           "sa-sandpoly", "sa-peak-names", "sa-watersrc"]

    static func remove(from style: MLNStyle) {
        for id in layerIDs {
            if let layer = style.layer(withIdentifier: id) { style.removeLayer(layer) }
        }
        if let src = style.source(withIdentifier: "desert-sa") { style.removeSource(src) }
        if let src = style.source(withIdentifier: "sa-sat") { style.removeSource(src) }
    }

    static func apply(to style: MLNStyle, dark: Bool) {
        remove(from: style)
        guard let source = style.source(withIdentifier: "openmaptiles") else { return }
        let anchor = style.layer(withIdentifier: "label_other")
        func insert(_ layer: MLNStyleLayer) {
            if let anchor { style.insertLayer(layer, below: anchor) } else { style.addLayer(layer) }
        }
        func expr(_ value: Any) -> NSExpression { NSExpression(forConstantValue: value) }
        func width(_ stops: [NSNumber: NSNumber]) -> NSExpression {
            NSExpression(format: "mgl_interpolate:withCurveType:parameters:stops:($zoomLevel, 'linear', nil, %@)", stops)
        }

        // الرمال والصخور/السباخ بألوان أوضح
        let sand = MLNFillStyleLayer(identifier: "desert-sand", source: source)
        sand.sourceLayerIdentifier = "landcover"
        sand.predicate = NSPredicate(format: "%K == %@", "class", "sand")
        sand.fillColor = expr(dark ? UIColor(red: 0.45, green: 0.36, blue: 0.18, alpha: 1)
                                   : UIColor(red: 0.96, green: 0.85, blue: 0.55, alpha: 1))
        sand.fillOpacity = expr(0.85)
        insert(sand)

        let rock = MLNFillStyleLayer(identifier: "desert-rock", source: source)
        rock.sourceLayerIdentifier = "landcover"
        rock.predicate = NSPredicate(format: "%K IN %@", "class", ["rock", "wetland"])
        rock.fillColor = expr(dark ? UIColor(red: 0.35, green: 0.33, blue: 0.30, alpha: 1)
                                   : UIColor(red: 0.78, green: 0.74, blue: 0.68, alpha: 1))
        rock.fillOpacity = expr(0.8)
        insert(rock)

        // الأودية والمجاري الموسمية بخط أزرق متقطع واضح من بعيد
        let wadi = MLNLineStyleLayer(identifier: "desert-wadi", source: source)
        wadi.sourceLayerIdentifier = "waterway"
        wadi.minimumZoomLevel = 9
        wadi.lineColor = expr(dark ? UIColor(red: 0.35, green: 0.65, blue: 0.95, alpha: 1)
                                   : UIColor(red: 0.10, green: 0.45, blue: 0.85, alpha: 1))
        wadi.lineWidth = width([9: 1.2, 12: 2.2, 15: 4])
        wadi.lineDashPattern = expr([3, 1.5])
        wadi.lineCap = expr("round")
        insert(wadi)

        // الدروب البرية: حدّ فاتح ثم خط بني متقطع عريض يظهر من زوم بعيد
        let casing = MLNLineStyleLayer(identifier: "desert-track-casing", source: source)
        casing.sourceLayerIdentifier = "transportation"
        casing.predicate = NSPredicate(format: "%K IN %@", "class", ["track", "path"])
        casing.minimumZoomLevel = 9
        casing.lineColor = expr(dark ? UIColor.black.withAlphaComponent(0.55)
                                     : UIColor.white.withAlphaComponent(0.75))
        casing.lineWidth = width([9: 2.6, 12: 4.2, 15: 7])
        casing.lineCap = expr("round")
        casing.lineJoin = expr("round")
        insert(casing)

        let track = MLNLineStyleLayer(identifier: "desert-track", source: source)
        track.sourceLayerIdentifier = "transportation"
        track.predicate = NSPredicate(format: "%K IN %@", "class", ["track", "path"])
        track.minimumZoomLevel = 9
        track.lineColor = expr(dark ? UIColor(red: 0.95, green: 0.65, blue: 0.30, alpha: 1)
                                    : UIColor(red: 0.62, green: 0.34, blue: 0.08, alpha: 1))
        track.lineWidth = width([9: 1.6, 12: 2.6, 15: 4.5])
        track.lineDashPattern = expr([2.5, 1.2])
        track.lineCap = expr("round")
        track.lineJoin = expr("round")
        insert(track)

        // الطرق غير المعبدة الأكبر بخط برتقالي
        let unpaved = MLNLineStyleLayer(identifier: "desert-unpaved", source: source)
        unpaved.sourceLayerIdentifier = "transportation"
        unpaved.predicate = NSPredicate(format: "%K == %@ AND NOT (%K IN %@)",
                                        "surface", "unpaved", "class", ["track", "path"])
        unpaved.minimumZoomLevel = 10
        unpaved.lineColor = expr(dark ? UIColor(red: 1.0, green: 0.72, blue: 0.35, alpha: 1)
                                      : UIColor(red: 0.85, green: 0.45, blue: 0.10, alpha: 1))
        unpaved.lineWidth = width([10: 1.8, 13: 3, 16: 5])
        unpaved.lineCap = expr("round")
        insert(unpaved)

        // أسماء القمم والجبال
        let peak = MLNSymbolStyleLayer(identifier: "desert-peak", source: source)
        peak.sourceLayerIdentifier = "mountain_peak"
        peak.minimumZoomLevel = 10
        peak.text = NSExpression(format: "CAST(name, 'NSString')")
        peak.textFontNames = expr(["Noto Sans Bold"])
        peak.textFontSize = width([10: 11, 14: 14])
        peak.textColor = expr(dark ? UIColor(red: 0.95, green: 0.85, blue: 0.65, alpha: 1)
                                   : UIColor(red: 0.45, green: 0.28, blue: 0.10, alpha: 1))
        peak.textHaloColor = expr(dark ? UIColor.black : UIColor.white)
        peak.textHaloWidth = expr(1.2)
        peak.textAllowsOverlap = expr(false)
        insert(peak)

        // مصادر المياه: عيون وآبار وموارد
        let water = MLNSymbolStyleLayer(identifier: "desert-water-poi", source: source)
        water.sourceLayerIdentifier = "poi"
        water.predicate = NSPredicate(format: "%K IN %@", "subclass",
                                      ["spring", "water_well", "watering_place", "drinking_water"])
        water.minimumZoomLevel = 11
        water.text = NSExpression(format: "CAST(name, 'NSString')")
        water.textFontNames = expr(["Noto Sans Bold"])
        water.textFontSize = expr(12)
        water.textColor = expr(dark ? UIColor(red: 0.45, green: 0.80, blue: 1.0, alpha: 1)
                                    : UIColor(red: 0.0, green: 0.40, blue: 0.80, alpha: 1))
        water.textHaloColor = expr(dark ? UIColor.black : UIColor.white)
        water.textHaloWidth = expr(1.2)
        insert(water)


        // طبقة كل دروب السعودية المحملة (MBTiles) إن وُجدت على الجهاز
        if FileManager.default.fileExists(atPath: DesertLayerManager.fileURL.path),
           style.source(withIdentifier: "desert-sa") == nil,
           let saURL = URL(string: "mbtiles://\(DesertLayerManager.fileURL.path)") {
            let sa = MLNVectorTileSource(identifier: "desert-sa", configurationURL: saURL)
            style.addSource(sa)
            func saLayer(_ id: String, _ kind: String, _ color: UIColor,
                         _ stops: [NSNumber: NSNumber], dash: [NSNumber]? = nil) {
                let layer = MLNLineStyleLayer(identifier: id, source: sa)
                layer.sourceLayerIdentifier = "desert"
                layer.predicate = NSPredicate(format: "%K == %@", "kind", kind)
                layer.minimumZoomLevel = 6
                layer.lineColor = expr(color)
                layer.lineWidth = width(stops)
                if let dash { layer.lineDashPattern = expr(dash) }
                layer.lineCap = expr("round")
                layer.lineJoin = expr("round")
                insert(layer)
            }
            saLayer("sa-wadis", "wadis",
                    dark ? UIColor(red: 0.35, green: 0.65, blue: 0.95, alpha: 0.9)
                         : UIColor(red: 0.10, green: 0.45, blue: 0.85, alpha: 0.9),
                    [6: 0.6, 9: 1.0, 12: 1.8], dash: [3, 1.5])
            saLayer("sa-tracks-casing", "tracks",
                    dark ? UIColor.black.withAlphaComponent(0.55) : UIColor.white.withAlphaComponent(0.7),
                    [6: 3.2, 9: 5.2, 12: 8.5])
            saLayer("sa-tracks", "tracks",
                    dark ? UIColor(red: 1.0, green: 0.75, blue: 0.25, alpha: 1)
                         : UIColor(red: 0.55, green: 0.16, blue: 0.02, alpha: 1),
                    [6: 2.0, 9: 3.4, 12: 5.6])
            saLayer("sa-unpaved", "unpaved",
                    dark ? UIColor(red: 1.0, green: 0.72, blue: 0.35, alpha: 1)
                         : UIColor(red: 0.85, green: 0.45, blue: 0.10, alpha: 1),
                    [6: 1.8, 9: 3.0, 12: 5.0])

            // أسماء الدروب والأودية على خطوطها، والعروق والأماكن والمياه كنقاط
            func nameLayer(_ id: String, _ kind: String, _ color: UIColor,
                           _ minZoom: Float, alongLine: Bool, overlap: Bool = false) {
                let layer = MLNSymbolStyleLayer(identifier: id, source: sa)
                layer.sourceLayerIdentifier = "desert"
                layer.predicate = NSPredicate(format: "%K == %@ AND name != nil", "kind", kind)
                layer.minimumZoomLevel = minZoom
                layer.text = NSExpression(format: "CAST(name, 'NSString')")
                layer.textFontNames = expr(["Noto Sans Bold"])
                layer.textFontSize = width([7: 12, 10: 13.5, 13: 15, 15: 16])
                layer.textColor = expr(color)
                layer.textHaloColor = expr(dark ? UIColor.black : UIColor.white)
                layer.textHaloWidth = expr(1.4)
                if alongLine {
                    layer.symbolPlacement = expr("line")
                    layer.symbolSpacing = expr(220)
                }
                if overlap {
                    layer.textAllowsOverlap = expr(true)
                    layer.iconAllowsOverlap = expr(true)
                }
                insert(layer)
            }
            nameLayer("sa-wadi-names", "wadis",
                      dark ? UIColor(red: 0.55, green: 0.80, blue: 1.0, alpha: 1)
                           : UIColor(red: 0.05, green: 0.30, blue: 0.75, alpha: 1), 7, alongLine: true)
            nameLayer("sa-track-names", "tracks",
                      dark ? UIColor(red: 1.0, green: 0.85, blue: 0.55, alpha: 1)
                           : UIColor(red: 0.30, green: 0.15, blue: 0.05, alpha: 1), 7, alongLine: true)
            nameLayer("sa-erg-names", "erg",
                      dark ? UIColor(red: 1.0, green: 0.75, blue: 0.65, alpha: 1)
                           : UIColor(red: 0.80, green: 0.35, blue: 0.30, alpha: 1), 6, alongLine: false, overlap: true)
            nameLayer("sa-water-names", "water",
                      dark ? UIColor(red: 0.55, green: 0.80, blue: 1.0, alpha: 1)
                           : UIColor(red: 0.05, green: 0.30, blue: 0.75, alpha: 1), 7, alongLine: false)
            nameLayer("sa-place-names", "place",
                      dark ? UIColor.white : UIColor(red: 0.15, green: 0.15, blue: 0.15, alpha: 1),
                      6, alongLine: false, overlap: true)
            nameLayer("sa-peak-names", "peak",
                      dark ? UIColor(red: 0.95, green: 0.85, blue: 0.65, alpha: 1)
                           : UIColor(red: 0.45, green: 0.28, blue: 0.10, alpha: 1), 7, alongLine: false, overlap: true)
            nameLayer("sa-watersrc", "watersrc",
                      dark ? UIColor(red: 0.55, green: 0.85, blue: 1.0, alpha: 1)
                           : UIColor(red: 0.0, green: 0.45, blue: 0.85, alpha: 1), 8, alongLine: false)
            nameLayer("sa-paved-names", "paved",
                      dark ? UIColor(red: 0.9, green: 0.9, blue: 0.9, alpha: 1)
                           : UIColor(red: 0.25, green: 0.25, blue: 0.25, alpha: 1), 8, alongLine: true)
            nameLayer("sa-unpaved-names", "unpaved",
                      dark ? UIColor(red: 1.0, green: 0.85, blue: 0.60, alpha: 1)
                           : UIColor(red: 0.55, green: 0.30, blue: 0.05, alpha: 1), 8, alongLine: true)
            nameLayer("sa-sabkha-names", "sabkha",
                      dark ? UIColor(red: 0.80, green: 0.90, blue: 0.95, alpha: 1)
                           : UIColor(red: 0.25, green: 0.45, blue: 0.55, alpha: 1), 7, alongLine: false, overlap: true)
            nameLayer("sa-sand-names", "sandpoly",
                      dark ? UIColor(red: 1.0, green: 0.85, blue: 0.60, alpha: 1)
                           : UIColor(red: 0.70, green: 0.45, blue: 0.15, alpha: 1), 7, alongLine: false, overlap: true)
            saLayer("sa-paved", "paved",
                    dark ? UIColor(red: 0.85, green: 0.85, blue: 0.85, alpha: 0.95)
                         : UIColor(red: 0.98, green: 0.80, blue: 0.35, alpha: 0.95),
                    [6: 1.4, 9: 2.4, 12: 4.2])
            func fillLayer(_ id: String, _ kind: String, _ color: UIColor, _ opacity: Double) {
                let layer = MLNFillStyleLayer(identifier: id, source: sa)
                layer.sourceLayerIdentifier = "desert"
                layer.predicate = NSPredicate(format: "%K == %@", "kind", kind)
                layer.minimumZoomLevel = 6
                layer.fillColor = expr(color)
                layer.fillOpacity = expr(opacity)
                insert(layer)
            }
            fillLayer("sa-sandpoly", "sandpoly",
                      dark ? UIColor(red: 0.45, green: 0.36, blue: 0.18, alpha: 1)
                           : UIColor(red: 0.96, green: 0.85, blue: 0.55, alpha: 1), 0.35)
            fillLayer("sa-sabkha", "sabkha",
                      dark ? UIColor(red: 0.55, green: 0.60, blue: 0.62, alpha: 1)
                           : UIColor(red: 0.88, green: 0.92, blue: 0.94, alpha: 1), 0.65)
            fillLayer("sa-waterpoly", "waterpoly",
                      dark ? UIColor(red: 0.15, green: 0.40, blue: 0.75, alpha: 1)
                           : UIColor(red: 0.35, green: 0.65, blue: 0.95, alpha: 1), 0.75)
        }

        // قمر صناعي كخلفية تحت الدروب والأسماء (يحتاج نت للبلاطات الجديدة ويُخزَّن مؤقتاً)
        if style.source(withIdentifier: "sa-sat") == nil {
            let sat = MLNRasterTileSource(
                identifier: "sa-sat",
                tileURLTemplates: [UserDefaults.standard.bool(forKey: "satClarity")
                    ? "https://clarity.maptiles.arcgis.com/arcgis/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}?blankTile=false"
                    : "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}"],
                options: [.tileSize: 256, .minimumZoomLevel: 1, .maximumZoomLevel: 18,
                          .attributionInfos: [MLNAttributionInfo(
                            title: NSAttributedString(string: "Esri World Imagery"),
                            url: URL(string: "https://www.esri.com"))]])
            style.addSource(sat)
            let satLayer = MLNRasterStyleLayer(identifier: "sa-satellite", source: sat)
            satLayer.rasterOpacity = expr(NSNumber(value: UserDefaults.standard.object(forKey: "satOpacity") as? Double ?? 0.85))
            if let anchor = style.layer(withIdentifier: "sa-wadis") {
                style.insertLayer(satLayer, below: anchor)
            } else if style.layers.count > 1 {
                style.insertLayer(satLayer, below: style.layers[1])
            } else {
                style.addLayer(satLayer)
            }
        }

        // أسماء الهجر والأماكن الصغيرة من زوم أبعد وبحجم أكبر
        if let labels = style.layer(withIdentifier: "label_other") as? MLNSymbolStyleLayer {
            labels.minimumZoomLevel = 7
            labels.textFontSize = width([7: 11, 12: 13, 15: 15])
        }
    }
}

// MARK: - خريطة MapLibre (بدون نت)

final class MLNRouteLine: MLNPolyline {
    var specID = ""
    var strokeColor: UIColor = .orange
    var width: CGFloat = 5
    var coordCount = 0
    var lastCoord: CLLocationCoordinate2D? = nil
}
final class MLNMapPin: MLNPointAnnotation {
    var specID = ""
    var kind: AnnotationKind = .waypoint
}

struct OfflineMapRepresentable: UIViewRepresentable {
    var darkMode: Bool
    var desertStyle: Bool
    var satOpacity: Double = 0.85
    var satClarity: Bool = false
    var overlays: [OverlaySpec]
    var annotations: [AnnotationSpec]
    var followCoordinate: CLLocationCoordinate2D?
    var centerRequest: (coordinate: CLLocationCoordinate2D, token: UUID)?
    var boundsRequest: (sw: CLLocationCoordinate2D, ne: CLLocationCoordinate2D, token: UUID)?
    var onUserPan: () -> Void
    var onTap: (CLLocationCoordinate2D) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(onUserPan: onUserPan, desertStyle: desertStyle, darkMode: darkMode) }

    func makeUIView(context: Context) -> MLNMapView {
        let map = MLNMapView(frame: .zero, styleURL: OfflineStyle.url(darkMode: darkMode))
        map.delegate = context.coordinator
        map.showsUserLocation = false
        map.setCenter(CLLocationCoordinate2D(latitude: 24.7136, longitude: 46.6753),
                      zoomLevel: 9, animated: false)
        let pan = UIPanGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.panned(_:)))
        pan.delegate = context.coordinator
        map.addGestureRecognizer(pan)
        let tap = UITapGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.tapped(_:)))
        tap.delegate = context.coordinator
        map.addGestureRecognizer(tap)
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        context.coordinator.onUserPan = onUserPan
        context.coordinator.onTap = onTap
        if let layer = map.style?.layer(withIdentifier: "sa-satellite") as? MLNRasterStyleLayer {
            layer.rasterOpacity = NSExpression(forConstantValue: NSNumber(value: satOpacity))
        }
        if context.coordinator.satClarity != satClarity {
            context.coordinator.satClarity = satClarity
            UserDefaults.standard.set(satClarity, forKey: "satClarity")
            if desertStyle, let style = map.style {
                DesertStyle.apply(to: style, dark: context.coordinator.darkMode)
            }
        }
        context.coordinator.desertStyle = desertStyle
        context.coordinator.darkMode = darkMode
        let wantedStyle = OfflineStyle.url(darkMode: darkMode)
        if map.styleURL != wantedStyle { map.styleURL = wantedStyle }
        if let style = map.style {
            let applied = style.layer(withIdentifier: "desert-track") != nil
            if desertStyle && !applied {
                DesertStyle.apply(to: style, dark: darkMode)
            } else if !desertStyle && applied {
                DesertStyle.remove(from: style)
            }
        }

        // الخطوط: مزامنة بالمعرّف
        let wantedLines = Dictionary(uniqueKeysWithValues: overlays.map { ($0.id, $0) })
        let existingLines = (map.overlays ?? []).compactMap { $0 as? MLNRouteLine }
        for line in existingLines {
            if let spec = wantedLines[line.specID] {
                let lastSame: Bool = {
                    guard let p = line.lastCoord, let last = spec.coordinates.last else { return false }
                    return abs(p.latitude - last.latitude) < 0.0000001
                        && abs(p.longitude - last.longitude) < 0.0000001
                }()
                if line.coordCount != spec.coordinates.count || !lastSame {
                    map.remove(line)
                    map.add(makeLine(spec))
                }
            } else {
                map.remove(line)
            }
        }
        let lineIDs = Set(existingLines.map { $0.specID })
        for spec in overlays where !lineIDs.contains(spec.id) && spec.coordinates.count >= 2 {
            map.add(makeLine(spec))
        }

        // العلامات: مزامنة بالمعرّف
        let wanted = Dictionary(uniqueKeysWithValues: annotations.map { ($0.id, $0) })
        var existing: [String: MLNMapPin] = [:]
        for ann in map.annotations ?? [] {
            guard let pin = ann as? MLNMapPin else { continue }
            if wanted[pin.specID] == nil { map.removeAnnotation(pin) } else { existing[pin.specID] = pin }
        }
        for spec in annotations {
            if let pin = existing[spec.id] {
                pin.coordinate = spec.coordinate
                pin.title = spec.title
                if pin.kind != spec.kind {
                    pin.kind = spec.kind
                    if let view = map.view(for: pin) as? MLNPinView {
                        view.setImage(MarkerImages.image(for: spec.kind))
                    }
                }
                if case .user(_, let rotation) = spec.kind, let view = map.view(for: pin) {
                    view.transform = CGAffineTransform(rotationAngle: CGFloat(rotation * .pi / 180))
                }
            } else {
                let pin = MLNMapPin()
                pin.coordinate = spec.coordinate
                pin.specID = spec.id
                pin.kind = spec.kind
                pin.title = spec.title
                map.addAnnotation(pin)
            }
        }

        if let req = boundsRequest, context.coordinator.lastBoundsToken != req.token {
            context.coordinator.lastBoundsToken = req.token
            map.setVisibleCoordinateBounds(
                MLNCoordinateBounds(sw: req.sw, ne: req.ne),
                edgePadding: UIEdgeInsets(top: 60, left: 30, bottom: 220, right: 30),
                animated: true)
        } else if let req = centerRequest, context.coordinator.lastCenterToken != req.token {
            context.coordinator.lastCenterToken = req.token
            map.setCenter(req.coordinate, zoomLevel: max(map.zoomLevel, 14), animated: true)
        } else if let follow = followCoordinate {
            let c = map.centerCoordinate
            if abs(c.latitude - follow.latitude) > 0.00005
                || abs(c.longitude - follow.longitude) > 0.00005 {
                map.setCenter(follow, animated: false)
            }
        }

        // نشر الحدود الظاهرة لزر حفظ المنطقة
        let b = map.visibleCoordinateBounds
        let zoom = map.zoomLevel
        DispatchQueue.main.async {
            let mgr = OfflineManager.shared
            func differs(_ a: CLLocationCoordinate2D?, _ c: CLLocationCoordinate2D) -> Bool {
                guard let a = a else { return true }
                return abs(a.latitude - c.latitude) > 0.0001 || abs(a.longitude - c.longitude) > 0.0001
            }
            if differs(mgr.visibleSW, b.sw) || differs(mgr.visibleNE, b.ne) {
                mgr.visibleSW = b.sw
                mgr.visibleNE = b.ne
            }
            if abs(mgr.visibleZoom - zoom) > 0.05 { mgr.visibleZoom = zoom }
        }
    }

    private func makeLine(_ spec: OverlaySpec) -> MLNRouteLine {
        var coords = spec.coordinates
        let line = MLNRouteLine(coordinates: &coords, count: UInt(coords.count))
        line.specID = spec.id
        line.strokeColor = spec.color
        line.width = spec.width
        line.coordCount = spec.coordinates.count
        line.lastCoord = spec.coordinates.last
        return line
    }

    final class Coordinator: NSObject, MLNMapViewDelegate, UIGestureRecognizerDelegate {
        var onUserPan: () -> Void
        var onTap: (CLLocationCoordinate2D) -> Void = { _ in }
        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let map = g.view as? MLNMapView else { return }
            onTap(map.convert(g.location(in: map), toCoordinateFrom: map))
        }
        var satClarity: Bool = UserDefaults.standard.bool(forKey: "satClarity")
        var desertStyle: Bool
        var darkMode: Bool
        var lastCenterToken: UUID? = nil
        var lastBoundsToken: UUID? = nil
        init(onUserPan: @escaping () -> Void, desertStyle: Bool, darkMode: Bool) {
            self.onUserPan = onUserPan
            self.desertStyle = desertStyle
            self.darkMode = darkMode
        }

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            if desertStyle { DesertStyle.apply(to: style, dark: darkMode) }
        }

        @objc func panned(_ g: UIPanGestureRecognizer) {
            if g.state == .began { onUserPan() }
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        func mapView(_ mapView: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? {
            guard let pin = annotation as? MLNMapPin else { return nil }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: "pin") as? MLNPinView
                ?? MLNPinView(reuseIdentifier: "pin")
            view.setImage(MarkerImages.image(for: pin.kind))
            return view
        }
        func mapView(_ mapView: MLNMapView, annotationCanShowCallout annotation: MLNAnnotation) -> Bool {
            (annotation as? MLNMapPin)?.title != nil
        }
        func mapView(_ mapView: MLNMapView, strokeColorForShapeAnnotation annotation: MLNShape) -> UIColor {
            (annotation as? MLNRouteLine)?.strokeColor ?? .orange
        }
        func mapView(_ mapView: MLNMapView, lineWidthForPolylineAnnotation annotation: MLNPolyline) -> CGFloat {
            (annotation as? MLNRouteLine)?.width ?? 5
        }
        func mapView(_ mapView: MLNMapView, alphaForShapeAnnotation annotation: MLNShape) -> CGFloat { 1 }
    }
}

final class MLNPinView: MLNAnnotationView {
    private let imageView = UIImageView()
    override init(reuseIdentifier: String?) {
        super.init(reuseIdentifier: reuseIdentifier)
        addSubview(imageView)
        isUserInteractionEnabled = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func setImage(_ image: UIImage) {
        imageView.image = image
        bounds = CGRect(origin: .zero, size: image.size)
        imageView.frame = bounds
    }
}

// MARK: - الواجهة الرئيسية

struct ContentView: View {
    @StateObject private var store = Store()
    @StateObject private var tracker = Tracker()
    @AppStorage("appearanceMode") private var appearanceMode = "light"

    var body: some View {
        TabView(selection: $store.selectedTab) {
            MapScreen()
                .tabItem { Label("الخريطة", systemImage: "map.fill") }
                .tag(0)
            RoutesScreen()
                .tabItem { Label("مساراتي", systemImage: "point.topleft.down.curvedto.point.bottomright.up") }
                .tag(1)
            PlacesScreen()
                .tabItem { Label("أماكني", systemImage: "mappin.and.ellipse") }
                .tag(2)
            OfflineMapsScreen()
                .tabItem { Label("خرائط محفوظة", systemImage: "arrow.down.circle.fill") }
                .tag(3)
            SettingsScreen()
                .tabItem { Label("الإعدادات", systemImage: "gearshape.fill") }
                .tag(4)
        }
        .environmentObject(store)
        .environmentObject(tracker)
        .preferredColorScheme(appearanceMode == "dark" ? .dark : .light)
        .tint(.orange)
        .onAppear {
            tracker.requestPermission()
            tracker.startUpdates()
        }
        .onOpenURL { url in
            let imported = TrackImport.importFile(from: url)
            imported.routes.forEach { store.addRoute($0) }
            imported.places.forEach { store.addPlace($0) }
            if let first = imported.routes.first {
                store.previewRoute = first
                store.selectedTab = 0
            } else if let place = imported.places.first {
                store.showOnMap(coordinate: place.coordinate)
            }
        }
    }
}

struct AppearanceToggle: View {
    @AppStorage("appearanceMode") private var appearanceMode = "light"
    var body: some View {
        Button {
            appearanceMode = appearanceMode == "dark" ? "light" : "dark"
        } label: {
            Image(systemName: appearanceMode == "dark" ? "sun.max.fill" : "moon.fill")
                .font(.title3)
                .padding(9)
                .background(.ultraThinMaterial, in: Circle())
        }
    }
}

struct StatBox: View {
    var title: String
    var value: String
    var symbol: String
    var body: some View {
        VStack(spacing: 2) {
            Label(title, systemImage: symbol)
                .font(.caption2)
                .foregroundColor(.secondary)
            Text(value)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - شاشة الخريطة

struct MapScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tracker: Tracker
    @AppStorage("markerStyle") private var markerStyleRaw = MarkerStyle.arrow.rawValue
    @AppStorage("mapKind") private var mapKindRaw = MapKind.hybrid.rawValue
    @AppStorage("mapEngine") private var mapEngineRaw = MapEngine.apple.rawValue
    @AppStorage("appearanceMode") private var appearanceMode = "light"
    @AppStorage("desertStyle") private var desertStyle = true
    @AppStorage("satOpacity") private var satOpacity = 0.85
    @AppStorage("satClarity") private var satClarity = false
    @ObservedObject private var offline = OfflineManager.shared
    @ObservedObject private var router = DesertRouter.shared
    @State private var sheet: MapSheet? = nil
    @State private var showDiscardConfirm = false

    enum MapSheet: Identifiable {
        case saveRoute, savePlace, markerPicker, saveRegion, desertNav, nameSearch
        var id: Int {
            switch self {
            case .saveRoute: return 0
            case .savePlace: return 1
            case .markerPicker: return 2
            case .saveRegion: return 3
            case .desertNav: return 4
            case .nameSearch: return 5
            }
        }
    }
    var markerStyle: MarkerStyle { MarkerStyle(rawValue: markerStyleRaw) ?? .arrow }
    var mapKind: MapKind { MapKind(rawValue: mapKindRaw) ?? .hybrid }
    var mapEngine: MapEngine { MapEngine(rawValue: mapEngineRaw) ?? .apple }

    var userRotation: Double {
        if let loc = tracker.location, loc.course >= 0, loc.speed > 1 { return loc.course }
        if tracker.heading >= 0 { return tracker.heading }
        return 0
    }

    var overlays: [OverlaySpec] {
        var list: [OverlaySpec] = []
        if let preview = store.previewRoute, !tracker.isNavigating {
            list.append(OverlaySpec(id: "preview", coordinates: preview.coordinates,
                                    color: .systemPurple, width: 5))
        }
        if tracker.isNavigating {
            if tracker.completedCoords.count >= 2 {
                list.append(OverlaySpec(id: "nav-done", coordinates: tracker.completedCoords,
                                        color: UIColor.systemGray.withAlphaComponent(0.8), width: 6))
            }
            if tracker.remainingCoords.count >= 2 {
                list.append(OverlaySpec(id: "nav-left", coordinates: tracker.remainingCoords,
                                        color: .systemGreen, width: 7))
            }
        }
        if tracker.recordPoints.count >= 2 {
            list.append(OverlaySpec(id: "recording",
                                    coordinates: tracker.recordPoints.map { $0.coordinate },
                                    color: .systemOrange, width: 6))
        }
        return list
    }

    var annotations: [AnnotationSpec] {
        var list: [AnnotationSpec] = []
        for place in store.places {
            list.append(AnnotationSpec(id: "place-\(place.id.uuidString)",
                                       coordinate: place.coordinate,
                                       kind: .place(icon: place.icon, colorName: place.colorName),
                                       title: place.name))
        }
        func endpoints(_ pts: [TrackPoint], prefix: String) {
            guard let first = pts.first, let last = pts.last, pts.count >= 2 else { return }
            list.append(AnnotationSpec(id: "\(prefix)-start", coordinate: first.coordinate,
                                       kind: .start, title: "البداية"))
            list.append(AnnotationSpec(id: "\(prefix)-end", coordinate: last.coordinate,
                                       kind: .end, title: "النهاية"))
        }
        if let preview = store.previewRoute, !tracker.isNavigating {
            endpoints(preview.points, prefix: "preview")
        }
        if let nav = tracker.navRoute {
            let pts = tracker.navReversed ? Array(nav.points.reversed()) : nav.points
            endpoints(pts, prefix: "nav")
        }
        if tracker.recordPoints.count >= 1, let first = tracker.recordPoints.first {
            list.append(AnnotationSpec(id: "rec-start", coordinate: first.coordinate,
                                       kind: .start, title: "بداية التسجيل"))
        }
        if let loc = tracker.location {
            list.append(AnnotationSpec(id: "user", coordinate: loc.coordinate,
                                       kind: .user(style: markerStyle, rotation: userRotation)))
        }
        return list
    }

    var body: some View {
        ZStack(alignment: .top) {
            Group {
                if mapEngine == .offline {
                    OfflineMapRepresentable(
                        darkMode: appearanceMode == "dark",
                        desertStyle: desertStyle,
                        satOpacity: satOpacity,
                        satClarity: satClarity,
                        overlays: overlays,
                        annotations: annotations,
                        followCoordinate: tracker.followMe ? tracker.location?.coordinate : nil,
                        centerRequest: store.centerRequest,
                        boundsRequest: store.boundsRequest,
                        onUserPan: { if tracker.followMe { tracker.followMe = false } },
                        onTap: { c in
                            if store.pickingDestination {
                                store.pickingDestination = false
                                store.destinationRequest = (c, UUID())
                            }
                        }
                    )
                } else {
                    MapViewRepresentable(
                        mapType: mapKind.mkType,
                        overlays: overlays,
                        annotations: annotations,
                        followCoordinate: tracker.followMe ? tracker.location?.coordinate : nil,
                        centerRequest: store.centerRequest,
                        onUserPan: { if tracker.followMe { tracker.followMe = false } },
                        onTap: { c in
                            if store.pickingDestination {
                                store.pickingDestination = false
                                store.destinationRequest = (c, UUID())
                            }
                        }
                    )
                }
            }
            .ignoresSafeArea(edges: .top)

            VStack(spacing: 8) {
                topBar
                if mapEngine == .offline && desertStyle {
                    HStack(spacing: 8) {
                        Image(systemName: "globe.asia.australia.fill").foregroundColor(.orange)
                        Text("القمر الصناعي").font(.caption.bold())
                        Slider(value: $satOpacity, in: 0...1).tint(.orange)
                        Toggle("Clarity", isOn: $satClarity).labelsHidden().tint(.orange)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
                if tracker.offRoute { offRouteBanner }
                if tracker.authStatus == .denied || tracker.authStatus == .restricted {
                    permissionBanner
                }
                if mapEngine == .apple && !offline.isOnline {
                    noNetBanner
                }
                if store.pickingDestination {
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.circle.fill").font(.title2).foregroundColor(.orange)
                        Text("المس وجهتك على الخريطة").font(.headline)
                        Spacer()
                        Button("إلغاء") { store.pickingDestination = false }
                            .font(.subheadline.bold())
                    }
                    .padding(12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
                if router.busy || router.statusText != nil {
                    HStack(spacing: 10) {
                        if router.busy { ProgressView() }
                        Text(router.statusText ?? "").font(.subheadline)
                        Spacer()
                    }
                    .padding(12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
                Spacer()
                sideButtons
                bottomPanel
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .onChange(of: mapEngineRaw) { raw in
            if raw == MapEngine.offline.rawValue { desertStyle = true }
        }
        .onChange(of: store.destinationRequest?.token) { _ in
            guard let dest = store.destinationRequest?.coordinate,
                  let from = tracker.location?.coordinate else { return }
            if store.directRoute {
                let d = CLLocation(latitude: from.latitude, longitude: from.longitude)
                    .distance(from: CLLocation(latitude: dest.latitude, longitude: dest.longitude))
                store.previewRoute = SavedRoute(
                    name: "توجيه مباشر", note: "", createdAt: Date(),
                    points: [TrackPoint(lat: from.latitude, lon: from.longitude, time: Date(), speed: -1, altitude: 0),
                             TrackPoint(lat: dest.latitude, lon: dest.longitude, time: Date(), speed: -1, altitude: 0)],
                    distanceMeters: d, durationSeconds: 0)
                return
            }
            router.route(from: from, to: dest) { route in
                if let route { store.previewRoute = route }
            }
        }
        .sheet(item: $sheet) { s in
            switch s {
            case .saveRoute: SaveRouteSheet { sheet = nil }
            case .savePlace: SavePlaceSheet(place: nil) { sheet = nil }
            case .markerPicker: MarkerPickerSheet { sheet = nil }
            case .saveRegion: SaveRegionSheet { sheet = nil }
            case .desertNav: DesertNavSheet { sheet = nil }
            case .nameSearch: NameSearchSheet { sheet = nil }
            }
        }
    }

    var topBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("مساري")
                    .font(.title2.bold())
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: Capsule())
                Spacer()
                if mapEngine == .offline {
                    Button { desertStyle.toggle() } label: {
                        Image(systemName: desertStyle ? "mountain.2.fill" : "mountain.2")
                            .font(.title3).padding(9)
                            .foregroundColor(desertStyle ? .orange : .primary)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .accessibilityLabel("النمط الصحراوي")
                }
                if mapEngine == .apple {
                    Menu {
                        ForEach(MapKind.allCases) { kind in
                            Button { mapKindRaw = kind.rawValue } label: {
                                Label(kind.title, systemImage: mapKind == kind ? "checkmark" : "map")
                            }
                        }
                    } label: {
                        Image(systemName: "square.3.layers.3d")
                            .font(.title3).padding(9)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                }
                Button { sheet = .nameSearch } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.title3).padding(9)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("بحث بالأسماء")
                AppearanceToggle()
            }
            Picker("مصدر الخريطة", selection: $mapEngineRaw) {
                ForEach(MapEngine.allCases) { engine in
                    Text(engine.title).tag(engine.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    var offRouteBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").font(.title2)
            VStack(alignment: .leading, spacing: 1) {
                Text("أنت خارج المسار!").font(.headline)
                if let d = tracker.distanceToRoute {
                    Text("بعدك عن الخط \(Fmt.distance(d))").font(.subheadline)
                }
            }
            Spacer()
            Button("كتم ٥ دقائق") { tracker.muteAlarm() }
                .font(.subheadline.bold())
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Color.white.opacity(0.25), in: Capsule())
        }
        .foregroundColor(.white)
        .padding(12)
        .background(Color.red, in: RoundedRectangle(cornerRadius: 16))
        .shadow(radius: 6)
    }

    var permissionBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "location.slash.fill")
            Text("إذن الموقع مرفوض، فعّله من الإعدادات ليعمل التسجيل والإنذار.")
                .font(.subheadline)
            Spacer()
            Button("الإعدادات") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .font(.subheadline.bold())
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    var noNetBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.slash")
            Text(offline.groups.contains(where: { $0.isComplete })
                 ? "لا يوجد إنترنت، وخرائط أبل قد لا تظهر. عندك منطقة محفوظة تعمل بدون نت."
                 : "لا يوجد إنترنت، وخرائط أبل قد لا تظهر. احفظ منطقة من تبويب «خرائط محفوظة» قبل دخول البر.")
                .font(.subheadline)
            Spacer()
            if offline.groups.contains(where: { $0.isComplete }) {
                Button("بدّل لبدون نت") { mapEngineRaw = MapEngine.offline.rawValue }
                    .font(.subheadline.bold())
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    var sideButtons: some View {
        HStack {
            Spacer()
            VStack(spacing: 10) {
                Button {
                    tracker.followMe = true
                    if let c = tracker.location?.coordinate { store.centerRequest = (c, UUID()) }
                } label: {
                    Image(systemName: tracker.followMe ? "location.fill" : "location")
                        .font(.title3).padding(11)
                        .background(.ultraThinMaterial, in: Circle())
                }
                Button { sheet = .markerPicker } label: {
                    Image(systemName: markerStyle.symbol)
                        .font(.title3).padding(11)
                        .background(.ultraThinMaterial, in: Circle())
                }
                if mapEngine == .offline {
                    Button { sheet = .saveRegion } label: {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.title3).padding(11)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                }
            }
        }
    }

    @ViewBuilder
    var bottomPanel: some View {
        VStack(spacing: 12) {
            if tracker.isNavigating {
                navigationPanel
            } else if tracker.recordState != .idle {
                recordingPanel
            } else {
                idlePanel
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
        .shadow(radius: 8)
    }

    var idlePanel: some View {
        VStack(spacing: 10) {
            if let preview = store.previewRoute {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(preview.name).font(.headline)
                        Text("\(Fmt.distance(preview.distanceMeters)) • \(Fmt.date(preview.createdAt))")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("إخفاء") { store.previewRoute = nil }
                        .font(.subheadline.bold())
                }
                HStack(spacing: 10) {
                    Button {
                        tracker.startNavigation(route: preview, reversed: true)
                        store.previewRoute = nil
                    } label: {
                        Label("ابدأ الرجوع", systemImage: "arrow.uturn.backward")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .background(Color.green, in: RoundedRectangle(cornerRadius: 14))
                    .foregroundColor(.white)
                    Button {
                        tracker.startNavigation(route: preview, reversed: false)
                        store.previewRoute = nil
                    } label: {
                        Label("اتبع المسار", systemImage: "arrow.forward")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .background(Color.blue, in: RoundedRectangle(cornerRadius: 14))
                    .foregroundColor(.white)
                }
            }
            HStack(spacing: 10) {
                Button {
                    tracker.requestPermission()
                    tracker.startRecording()
                } label: {
                    Label("بدء تسجيل مسار", systemImage: "record.circle.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                }
                .background(Color.orange, in: RoundedRectangle(cornerRadius: 14))
                .foregroundColor(.white)
                Button { sheet = .savePlace } label: {
                    Label("سجّل مكاني", systemImage: "mappin.and.ellipse")
                        .font(.headline).padding(.vertical, 14).padding(.horizontal, 14)
                }
                .background(Color.teal, in: RoundedRectangle(cornerRadius: 14))
                .foregroundColor(.white)
            }
            Button { sheet = .desertNav } label: {
                Label("تنقل صحراوي لوجهة", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            .background(Color.brown, in: RoundedRectangle(cornerRadius: 14))
            .foregroundColor(.white)
            if let loc = tracker.location {
                Text("دقة GPS: \(Int(loc.horizontalAccuracy.rounded())) م • السرعة \(Fmt.speedKmh(loc.speed))")
                    .font(.caption).foregroundColor(.secondary)
            } else {
                Text("جارٍ تحديد موقعك…").font(.caption).foregroundColor(.secondary)
            }
        }
    }

    var recordingPanel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(tracker.recordState == .recording ? Color.red : Color.gray)
                    .frame(width: 12, height: 12)
                Text(tracker.recordState == .recording ? "جارٍ التسجيل" : "إيقاف مؤقت")
                    .font(.headline)
                Spacer()
                Text("\(tracker.recordPoints.count) نقطة")
                    .font(.caption).foregroundColor(.secondary)
            }
            HStack {
                StatBox(title: "المسافة", value: Fmt.distance(tracker.recordDistance), symbol: "road.lanes")
                StatBox(title: "المدة", value: Fmt.duration(tracker.recordElapsed), symbol: "timer")
                StatBox(title: "السرعة", value: Fmt.speedKmh(tracker.location?.speed ?? -1), symbol: "speedometer")
                StatBox(title: "القصوى", value: Fmt.speedKmh(tracker.recordMaxSpeed), symbol: "gauge.high")
            }
            HStack(spacing: 10) {
                if tracker.recordState == .recording {
                    Button { tracker.pauseRecording() } label: {
                        Label("إيقاف مؤقت", systemImage: "pause.fill")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .background(Color.gray.opacity(0.25), in: RoundedRectangle(cornerRadius: 14))
                } else {
                    Button { tracker.resumeRecording() } label: {
                        Label("استئناف", systemImage: "play.fill")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .background(Color.green, in: RoundedRectangle(cornerRadius: 14))
                    .foregroundColor(.white)
                }
                Button { sheet = .savePlace } label: {
                    Image(systemName: "mappin.and.ellipse").font(.headline)
                        .padding(.vertical, 12).padding(.horizontal, 16)
                }
                .background(Color.teal, in: RoundedRectangle(cornerRadius: 14))
                .foregroundColor(.white)
                Button { sheet = .saveRoute } label: {
                    Label("إنهاء وحفظ", systemImage: "stop.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .background(Color.red, in: RoundedRectangle(cornerRadius: 14))
                .foregroundColor(.white)
            }
        }
    }

    var navigationPanel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                if let bearing = tracker.bearingToTarget {
                    let rel = bearing - (tracker.heading >= 0 ? tracker.heading : userRotation)
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 44))
                        .foregroundColor(tracker.offRoute ? .red : .green)
                        .rotationEffect(.degrees(rel))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text((tracker.navReversed ? "رجوع: " : "اتباع: ") + (tracker.navRoute?.name ?? ""))
                        .font(.headline).lineLimit(1)
                    if let b = tracker.bearingToTarget {
                        Text("الاتجاه \(Fmt.compass(b)) (\(Int(b.rounded()))°)")
                            .font(.subheadline).foregroundColor(.secondary)
                    }
                }
                Spacer()
                Button("إنهاء") { tracker.stopNavigation() }
                    .font(.headline)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Color.red.opacity(0.15), in: Capsule())
                    .foregroundColor(.red)
            }
            ProgressView(value: tracker.navProgress)
                .tint(.green)
            HStack {
                StatBox(title: "المتبقي", value: Fmt.distance(tracker.remainingDistance), symbol: "flag.checkered")
                StatBox(title: "بعدك عن الخط",
                        value: tracker.distanceToRoute.map { Fmt.distance($0) } ?? "—",
                        symbol: "arrow.left.and.right")
                StatBox(title: "التقدم", value: "\(Int((tracker.navProgress * 100).rounded()))٪", symbol: "chart.bar.fill")
                StatBox(title: "السرعة", value: Fmt.speedKmh(tracker.location?.speed ?? -1), symbol: "speedometer")
            }
        }
    }
}

// MARK: - أوراق الحفظ والاختيار

// MARK: - بحث الأسماء العربية بدون نت
struct NameEntry: Identifiable {
    var id: String { "\(name)-\(lat)-\(lon)" }
    var name: String; var kind: String; var lat: Double; var lon: Double
    var kindTitle: String {
        switch kind {
        case "tracks": return "درب"
        case "unpaved": return "طريق غير معبد"
        case "paved": return "طريق"
        case "wadis": return "وادٍ"
        case "place": return "مكان"
        case "peak": return "قمة"
        case "erg": return "عرق"
        case "watersrc": return "مصدر مياه"
        case "water", "waterpoly": return "مياه"
        case "sabkha": return "سبخة"
        default: return "معلم"
        }
    }
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

final class NameIndex: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = NameIndex()
    static let downloadURL = URL(string: "https://github.com/atmnh2010/DuplicateContacts/releases/download/desert-names-v1/desert-names.zz")!
    static var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("desert-names.zz")
    }
    @Published var installed = FileManager.default.fileExists(atPath: NameIndex.fileURL.path)
    @Published var downloading = false
    @Published var errorText: String? = nil
    private var entries: [NameEntry] = []
    private var normalized: [String] = []
    private var loaded = false

    func download() {
        guard !downloading else { return }
        downloading = true; errorText = nil
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        session.downloadTask(with: Self.downloadURL).resume()
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        try? FileManager.default.removeItem(at: Self.fileURL)
        do {
            try FileManager.default.moveItem(at: location, to: Self.fileURL)
            installed = true; loaded = false
        } catch { errorText = "تعذر حفظ فهرس الأسماء." }
        downloading = false
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if error != nil { downloading = false; errorText = "تعذر تنزيل فهرس الأسماء، تأكد من الاتصال." }
    }
    private func loadIfNeeded() {
        guard !loaded, let raw = try? Data(contentsOf: Self.fileURL) else { return }
        let capacity = 12_000_000
        let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { dst.deallocate() }
        func attempt(_ src: Data) -> Data? {
            let written = src.withUnsafeBytes { r -> Int in
                guard let base = r.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(dst, capacity, base, src.count, nil, COMPRESSION_ZLIB)
            }
            return written > 0 ? Data(bytes: dst, count: written) : nil
        }
        let data = attempt(raw) ?? (raw.count > 6 ? attempt(raw.subdata(in: 2..<(raw.count - 4))) : nil)
        guard let data, let text = String(data: data, encoding: .utf8) else { return }
        entries = text.split(separator: "\n").compactMap { line in
            let p = line.split(separator: "\t")
            guard p.count == 4, let lat = Double(p[2]), let lon = Double(p[3]) else { return nil }
            return NameEntry(name: String(p[0]), kind: String(p[1]), lat: lat, lon: lon)
        }
        normalized = entries.map { Self.normalize($0.name) }
        loaded = true
    }
    static func normalize(_ s: String) -> String {
        var t = s.lowercased()
        for (a, b) in [("إ","ا"),("أ","ا"),("آ","ا"),("ة","ه"),("ى","ي"),("ؤ","و"),("ئ","ي"),("ـ","")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t.trimmingCharacters(in: .whitespaces)
    }
    func search(_ query: String, near: CLLocationCoordinate2D?) -> [NameEntry] {
        loadIfNeeded()
        let q = Self.normalize(query)
        guard q.count >= 2 else { return [] }
        var scored: [(Int, Double, NameEntry)] = []
        for (idx, e) in entries.enumerated() {
            let n = normalized[idx]
            guard n.contains(q) else { continue }
            let rank = n.hasPrefix(q) ? 0 : (n.contains(" " + q) ? 1 : 2)
            var dist = 0.0
            if let near {
                dist = CLLocation(latitude: near.latitude, longitude: near.longitude)
                    .distance(from: CLLocation(latitude: e.lat, longitude: e.lon))
            }
            scored.append((rank, dist, e))
        }
        return scored.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.prefix(60).map { $0.2 }
    }
}

struct NameSearchSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tracker: Tracker
    @ObservedObject var index = NameIndex.shared
    @ObservedObject var offline = OfflineManager.shared
    var onDone: () -> Void
    @State private var query = ""
    @State private var results: [NameEntry] = []

    var body: some View {
        NavigationStack {
            Group {
                if !index.installed {
                    VStack(spacing: 14) {
                        Image(systemName: "text.magnifyingglass")
                            .font(.system(size: 50)).foregroundColor(.orange)
                        Text("بحث الأسماء العربية بدون نت").font(.title3.bold())
                        Text("نزّل فهرس الأسماء مرة واحدة (نحو 1.3 ميغابايت) وابحث في أكثر من 118 ألف اسم: أماكن ودروب وأودية وقمم وعروق ومصادر مياه، بدون اتصال.")
                            .multilineTextAlignment(.center).foregroundColor(.secondary).padding(.horizontal, 24)
                        if index.downloading {
                            ProgressView()
                            Text("جارٍ تنزيل الفهرس…").font(.caption).foregroundColor(.secondary)
                        } else {
                            Button { index.download() } label: {
                                Label("تنزيل فهرس الأسماء", systemImage: "arrow.down.circle.fill").font(.headline)
                            }
                            .buttonStyle(.borderedProminent).tint(.orange)
                            .disabled(!offline.isOnline)
                            if !offline.isOnline {
                                Text("يحتاج التنزيل اتصالاً مرة واحدة.").font(.caption).foregroundColor(.red)
                            }
                        }
                        if let err = index.errorText {
                            Text(err).font(.subheadline).foregroundColor(.red)
                        }
                    }
                } else {
                    List(results) { entry in
                        Button {
                            onDone()
                            store.showOnMap(coordinate: entry.coordinate)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.name).font(.headline).foregroundColor(.primary)
                                    Text(entry.kindTitle).font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                if let loc = tracker.location {
                                    Text(Fmt.distance(loc.distance(from: CLLocation(
                                        latitude: entry.lat, longitude: entry.lon))))
                                        .font(.caption).foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                    .overlay {
                        if query.count >= 2 && results.isEmpty {
                            Text("لا نتائج لـ«\(query)»").foregroundColor(.secondary)
                        } else if query.count < 2 {
                            Text("اكتب اسم مكان أو درب أو وادٍ…").foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("بحث بالأسماء")
            .searchable(text: $query, prompt: "ابحث بالعربية")
            .onChange(of: query) { q in
                let near = tracker.location?.coordinate
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25) {
                    guard q == query else { return }
                    let found = index.search(q, near: near)
                    DispatchQueue.main.async { if q == query { results = found } }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { onDone() } }
            }
        }
        .presentationDetents([.large])
    }
}


struct DesertNavSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tracker: Tracker
    @ObservedObject var graph = DesertGraphManager.shared
    @ObservedObject var offline = OfflineManager.shared
    var onDone: () -> Void
    @State private var coordsText = ""

    var body: some View {
        NavigationStack {
            Form {
                if !graph.installed {
                    Section("شبكة التنقل الصحراوي") {
                        Text("يحتاج التنقل الصحراوي تنزيل شبكة طرق ودروب السعودية مرة واحدة (نحو 68 ميغابايت)، وبعدها يحسب الطريق عبر الدروب والطرق غير المعبدة بدون نت.")
                            .font(.subheadline).foregroundColor(.secondary)
                        if let p = graph.progress {
                            ProgressView(value: p).tint(.orange)
                            Text("جارٍ التنزيل… \(Int(p * 100))٪").font(.caption).foregroundColor(.secondary)
                            Button("إلغاء التنزيل") { graph.cancel() }
                        } else {
                            Button { graph.download() } label: {
                                Label("تنزيل شبكة التنقل", systemImage: "arrow.down.circle.fill").font(.headline)
                            }
                            .disabled(!offline.isOnline)
                            if !offline.isOnline {
                                Text("يحتاج التنزيل اتصالاً مرة واحدة.").font(.caption).foregroundColor(.red)
                            }
                        }
                        if let err = graph.errorText {
                            Label(err, systemImage: "exclamationmark.triangle.fill")
                                .foregroundColor(.red).font(.subheadline)
                        }
                    }
                } else {
                    Section("طريقة التوجيه") {
                        Picker("الطريقة", selection: $store.directRoute) {
                            Text("عبر الطرق والدروب").tag(false)
                            Text("خط مباشر للوجهة").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                    Section("اختر وجهتك") {
                        Button {
                            onDone()
                            store.pickingDestination = true
                        } label: {
                            Label("المس نقطة على الخريطة", systemImage: "mappin.and.ellipse").font(.headline)
                        }
                        if store.places.isEmpty {
                            Text("لا أماكن محفوظة بعد.").foregroundColor(.secondary)
                        }
                        ForEach(store.places) { place in
                            Button {
                                onDone()
                                store.destinationRequest = (place.coordinate, UUID())
                            } label: {
                                Label(place.name, systemImage: place.icon)
                            }
                        }
                    }
                    Section("أو الصق إحداثيات الوجهة") {
                        TextField("مثال: 24.7136, 46.6753", text: $coordsText)
                            .keyboardType(.numbersAndPunctuation)
                        Button("احسب الطريق للإحداثيات") {
                            let parts = coordsText.split(whereSeparator: { $0 == "," || $0 == " " })
                                .compactMap { Double($0) }
                            if parts.count >= 2 {
                                onDone()
                                store.destinationRequest = (
                                    CLLocationCoordinate2D(latitude: parts[0], longitude: parts[1]), UUID())
                            }
                        }
                        .disabled(coordsText.isEmpty)
                    }
                    Section {
                        Text("يُحسب الطريق من موقعك الحالي مفضّلاً الطرق المعبدة ثم غير المعبدة ثم الدروب، ويظهر خطه على الخريطة؛ اضغط «اتبع المسار» لبدء الإرشاد وإنذار الخروج عنه. الدروب في البيانات قد تكون مغلقة أو متغيرة على الأرض، فلا تعتمد عليها وحدها.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("تنقل صحراوي")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { onDone() } }
            }
        }
        .presentationDetents([.large])
    }
}


struct SaveRouteSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tracker: Tracker
    var onDone: () -> Void
    @State private var name = ""
    @State private var note = ""
    @State private var showDiscard = false

    var defaultName: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar")
        f.dateFormat = "رحلة d MMMM yyyy - h:mm a"
        return f.string(from: Date())
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("اسم المسار") {
                    TextField(defaultName, text: $name)
                    TextField("ملاحظة (اختياري)", text: $note)
                }
                Section {
                    LabeledContent("المسافة", value: Fmt.distance(tracker.recordDistance))
                    LabeledContent("المدة", value: Fmt.duration(tracker.recordElapsed))
                    LabeledContent("النقاط", value: "\(tracker.recordPoints.count)")
                }
                Section {
                    Button(role: .destructive) { showDiscard = true } label: {
                        Text("حذف التسجيل بدون حفظ")
                    }
                }
            }
            .navigationTitle("حفظ المسار")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("رجوع") { onDone() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") {
                        let finalName = name.trimmingCharacters(in: .whitespaces).isEmpty ? defaultName : name
                        if let route = tracker.finishRecording(name: finalName, note: note) {
                            store.addRoute(route)
                        }
                        onDone()
                    }
                    .bold()
                    .disabled(tracker.recordPoints.count < 2)
                }
            }
            .confirmationDialog("حذف التسجيل نهائياً؟", isPresented: $showDiscard, titleVisibility: .visible) {
                Button("حذف", role: .destructive) {
                    tracker.discardRecording()
                    onDone()
                }
                Button("إلغاء", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct SavePlaceSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tracker: Tracker
    var place: SavedPlace?
    var onDone: () -> Void
    @State private var name = ""
    @State private var note = ""
    @State private var icon = "mappin"
    @State private var colorName = "orange"

    let icons = ["mappin", "tent.fill", "drop.fill", "tree.fill", "house.fill",
                 "fuelpump.fill", "car.fill", "star.fill", "flag.fill", "mountain.2.fill"]
    let colors = ["orange", "green", "blue", "purple", "red", "teal"]

    var body: some View {
        NavigationStack {
            Form {
                Section("المكان") {
                    TextField("الاسم (مخيم، بئر، مدخل…)", text: $name)
                    TextField("ملاحظة (اختياري)", text: $note)
                }
                Section("الأيقونة") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 52))], spacing: 12) {
                        ForEach(icons, id: \.self) { ic in
                            Button { icon = ic } label: {
                                Image(systemName: ic)
                                    .font(.title2)
                                    .frame(width: 48, height: 48)
                                    .background(icon == ic ? placeColor(colorName).opacity(0.25) : Color.gray.opacity(0.12),
                                                in: Circle())
                                    .foregroundColor(placeColor(colorName))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section("اللون") {
                    HStack(spacing: 14) {
                        ForEach(colors, id: \.self) { c in
                            Button { colorName = c } label: {
                                Circle().fill(placeColor(c))
                                    .frame(width: 34, height: 34)
                                    .overlay(Circle().stroke(Color.primary, lineWidth: colorName == c ? 3 : 0))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if place == nil, tracker.location == nil {
                    Section {
                        Label("لا يوجد موقع GPS حالي بعد، انتظر ثواني ثم حاول.", systemImage: "location.slash")
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle(place == nil ? "سجّل مكاني" : "تعديل المكان")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { onDone() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") {
                        let finalName = name.trimmingCharacters(in: .whitespaces).isEmpty ? "مكان محفوظ" : name
                        if var p = place {
                            p.name = finalName; p.note = note; p.icon = icon; p.colorName = colorName
                            store.updatePlace(p)
                        } else if let loc = tracker.location {
                            store.addPlace(SavedPlace(
                                name: finalName, note: note,
                                lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                                icon: icon, colorName: colorName, createdAt: Date()))
                        }
                        onDone()
                    }
                    .bold()
                    .disabled(place == nil && tracker.location == nil)
                }
            }
            .onAppear {
                if let p = place {
                    name = p.name; note = p.note; icon = p.icon; colorName = p.colorName
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct MarkerPickerSheet: View {
    @AppStorage("markerStyle") private var markerStyleRaw = MarkerStyle.arrow.rawValue
    var onDone: () -> Void
    var body: some View {
        NavigationStack {
            List(MarkerStyle.allCases) { style in
                Button {
                    markerStyleRaw = style.rawValue
                    onDone()
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: style.symbol)
                            .font(.title2)
                            .frame(width: 44, height: 44)
                            .background(Color.orange.opacity(0.15), in: Circle())
                            .foregroundColor(.orange)
                        Text(style.title).foregroundColor(.primary)
                        Spacer()
                        if markerStyleRaw == style.rawValue {
                            Image(systemName: "checkmark").foregroundColor(.orange).bold()
                        }
                    }
                }
            }
            .navigationTitle("شكل علامة موقعي")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { onDone() } }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - GPX

enum GPX {
    static func export(route: SavedRoute) -> URL? {
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        s += "<gpx version=\"1.1\" creator=\"مساري\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n"
        s += "<trk><name>\(escape(route.name))</name><trkseg>\n"
        let f = ISO8601DateFormatter()
        for p in route.points {
            s += "<trkpt lat=\"\(p.lat)\" lon=\"\(p.lon)\"><ele>\(p.altitude)</ele><time>\(f.string(from: p.time))</time></trkpt>\n"
        }
        s += "</trkseg></trk></gpx>"
        let safe = route.name.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe).gpx")
        do { try s.write(to: url, atomically: true, encoding: .utf8); return url } catch { return nil }
    }
    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
    static func importRoute(from url: URL) -> SavedRoute? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let pattern = "lat=\"([\\-0-9.]+)\"\\s+lon=\"([\\-0-9.]+)\""
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        var points: [TrackPoint] = []
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if let lat = Double(ns.substring(with: m.range(at: 1))),
               let lon = Double(ns.substring(with: m.range(at: 2))) {
                points.append(TrackPoint(lat: lat, lon: lon, time: Date(), speed: -1, altitude: 0))
            }
        }
        guard points.count >= 2 else { return nil }
        var dist = 0.0
        for i in 1..<points.count { dist += points[i].location.distance(from: points[i - 1].location) }
        let name = url.deletingPathExtension().lastPathComponent
        return SavedRoute(name: name, note: "مستورد من GPX", createdAt: Date(),
                          points: points, distanceMeters: dist, durationSeconds: 0)
    }
}


// MARK: - استيراد GPX وKML وKMZ
enum TrackImport {
    struct Result { var routes: [SavedRoute] = []; var places: [SavedPlace] = [] }

    static func importFile(from url: URL) -> Result {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension.lowercased()
        var text: String? = nil
        if ext == "kmz", let data = try? Data(contentsOf: url) {
            text = unzipFirstKML(data)
        } else {
            text = try? String(contentsOf: url, encoding: .utf8)
                ?? (try? Data(contentsOf: url)).flatMap { String(data: $0, encoding: .isoLatin1) }
        }
        guard let text else { return Result() }
        let base = url.deletingPathExtension().lastPathComponent
        if text.contains("<kml") || ext == "kml" || ext == "kmz" {
            return parseKML(text, baseName: base)
        }
        return parseGPX(text, baseName: base)
    }

    private static func makeRoute(name: String, pts: [(Double, Double)], note: String) -> SavedRoute? {
        guard pts.count >= 2 else { return nil }
        let points = pts.map { TrackPoint(lat: $0.0, lon: $0.1, time: Date(), speed: -1, altitude: 0) }
        var dist = 0.0
        for i in 1..<points.count { dist += points[i].location.distance(from: points[i - 1].location) }
        return SavedRoute(name: name.isEmpty ? "مسار مستورد" : name, note: note, createdAt: Date(),
                          points: points, distanceMeters: dist, durationSeconds: 0)
    }
    private static func matches(_ pattern: String, _ text: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
        else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { i in
                m.range(at: i).location == NSNotFound ? "" : ns.substring(with: m.range(at: i))
            }
        }
    }
    private static func cleanName(_ raw: String) -> String {
        raw.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parseGPX(_ text: String, baseName: String) -> Result {
        var result = Result()
        // مسارات وخطوط
        for block in matches("<(trk|rte)>(.*?)</\\1>", text) {
            let body = block[2]
            let name = matches("<name>(.*?)</name>", body).first.map { cleanName($0[1]) } ?? baseName
            var pts: [(Double, Double)] = []
            for m in matches("lat=\"([\\-0-9.]+)\"\\s+lon=\"([\\-0-9.]+)\"", body) {
                if let lat = Double(m[1]), let lon = Double(m[2]) { pts.append((lat, lon)) }
            }
            if pts.isEmpty {
                for m in matches("lon=\"([\\-0-9.]+)\"\\s+lat=\"([\\-0-9.]+)\"", body) {
                    if let lon = Double(m[1]), let lat = Double(m[2]) { pts.append((lat, lon)) }
                }
            }
            if let r = makeRoute(name: name, pts: pts, note: "مستورد من GPX") { result.routes.append(r) }
        }
        // نقاط اهتمام
        for block in matches("<wpt\\s+lat=\"([\\-0-9.]+)\"\\s+lon=\"([\\-0-9.]+)\"[^>]*>(.*?)</wpt>", text) {
            guard let lat = Double(block[1]), let lon = Double(block[2]) else { continue }
            let name = matches("<name>(.*?)</name>", block[3]).first.map { cleanName($0[1]) } ?? "نقطة مستوردة"
            result.places.append(SavedPlace(name: name, note: "مستوردة من GPX", lat: lat, lon: lon,
                                            icon: "mappin", colorName: "orange", createdAt: Date()))
        }
        if result.routes.isEmpty && result.places.isEmpty {
            var pts: [(Double, Double)] = []
            for m in matches("lat=\"([\\-0-9.]+)\"\\s+lon=\"([\\-0-9.]+)\"", text) {
                if let lat = Double(m[1]), let lon = Double(m[2]) { pts.append((lat, lon)) }
            }
            if let r = makeRoute(name: baseName, pts: pts, note: "مستورد من GPX") { result.routes.append(r) }
        }
        return result
    }

    static func parseKML(_ text: String, baseName: String) -> Result {
        var result = Result()
        func coords(_ raw: String) -> [(Double, Double)] {
            raw.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "\r" })
                .compactMap { token in
                    let parts = token.split(separator: ",")
                    guard parts.count >= 2, let lon = Double(parts[0]), let lat = Double(parts[1])
                    else { return nil }
                    return (lat, lon)
                }
        }
        let placemarks = matches("<Placemark[^>]*>(.*?)</Placemark>", text)
        let bodies = placemarks.isEmpty ? [[ "", text ]] : placemarks.map { ["", $0[1]] }
        for body in bodies {
            let b = body[1]
            let name = matches("<name>(.*?)</name>", b).first.map { cleanName($0[1]) } ?? baseName
            for line in matches("<LineString[^>]*>.*?<coordinates>(.*?)</coordinates>", b) {
                if let r = makeRoute(name: name, pts: coords(line[1]), note: "مستورد من KML") {
                    result.routes.append(r)
                }
            }
            for gx in matches("<gx:Track[^>]*>(.*?)</gx:Track>", b) {
                var pts: [(Double, Double)] = []
                for m in matches("<gx:coord>([\\-0-9.]+)\\s+([\\-0-9.]+)", gx[1]) {
                    if let lon = Double(m[1]), let lat = Double(m[2]) { pts.append((lat, lon)) }
                }
                if let r = makeRoute(name: name, pts: pts, note: "مستورد من KML") { result.routes.append(r) }
            }
            for point in matches("<Point[^>]*>.*?<coordinates>(.*?)</coordinates>", b) {
                if let first = coords(point[1]).first {
                    result.places.append(SavedPlace(name: name, note: "مستوردة من KML",
                                                    lat: first.0, lon: first.1, icon: "mappin",
                                                    colorName: "orange", createdAt: Date()))
                }
            }
        }
        return result
    }

    // فك أول ملف KML داخل KMZ (zip) بدون مكتبات خارجية
    static func unzipFirstKML(_ data: Data) -> String? {
        let bytes = [UInt8](data)
        func u16(_ i: Int) -> Int { Int(bytes[i]) | Int(bytes[i + 1]) << 8 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        var i = 0
        while i + 30 <= bytes.count {
            guard bytes[i] == 0x50, bytes[i + 1] == 0x4B, bytes[i + 2] == 0x03, bytes[i + 3] == 0x04
            else { break }
            let method = u16(i + 8)
            let compSize = u32(i + 18)
            let nameLen = u16(i + 26)
            let extraLen = u16(i + 28)
            let nameStart = i + 30
            guard nameStart + nameLen <= bytes.count else { return nil }
            let name = String(bytes: bytes[nameStart..<(nameStart + nameLen)], encoding: .utf8) ?? ""
            let dataStart = nameStart + nameLen + extraLen
            guard dataStart + compSize <= bytes.count else { return nil }
            if name.lowercased().hasSuffix(".kml") {
                let payload = Data(bytes[dataStart..<(dataStart + compSize)])
                if method == 0 { return String(data: payload, encoding: .utf8) }
                if method == 8 {
                    let capacity = max(compSize * 20, 1_000_000)
                    let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
                    defer { dst.deallocate() }
                    let written = payload.withUnsafeBytes { raw -> Int in
                        guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                        return compression_decode_buffer(dst, capacity, base, payload.count,
                                                         nil, COMPRESSION_ZLIB)
                    }
                    if written > 0 {
                        return String(data: Data(bytes: dst, count: written), encoding: .utf8)
                    }
                }
                return nil
            }
            i = dataStart + compSize
        }
        return nil
    }
}

// MARK: - مساراتي

struct RoutesScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tracker: Tracker
    @State private var selected: SavedRoute? = nil
    @State private var showImporter = false
    @State private var importError = false
    @State private var importMessage: String? = nil

    var body: some View {
        NavigationStack {
            Group {
                if store.routes.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                            .font(.system(size: 54)).foregroundColor(.orange)
                        Text("لا مسارات محفوظة بعد").font(.title3.bold())
                        Text("من تبويب الخريطة اضغط «بدء تسجيل مسار» وامشِ، ثم احفظه باسم لترجع معه متى شئت.")
                            .multilineTextAlignment(.center)
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 30)
                    }
                } else {
                    List {
                        ForEach(store.routes) { route in
                            Button { selected = route } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "road.lanes")
                                        .font(.title2)
                                        .frame(width: 46, height: 46)
                                        .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                                        .foregroundColor(.orange)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(route.name).font(.headline).foregroundColor(.primary)
                                        Text("\(Fmt.distance(route.distanceMeters)) • \(Fmt.duration(route.durationSeconds)) • \(route.points.count) نقطة")
                                            .font(.caption).foregroundColor(.secondary)
                                        Text(Fmt.date(route.createdAt))
                                            .font(.caption2).foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.left").foregroundColor(.secondary)
                                }
                            }
                        }
                        .onDelete { idx in
                            for i in idx { store.deleteRoute(store.routes[i]) }
                        }
                    }
                }
            }
            .navigationTitle("مساراتي")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showImporter = true } label: {
                        Label("استيراد مسار", systemImage: "square.and.arrow.down")
                    }
                }
            }
            .sheet(item: $selected) { route in
                RouteDetailSheet(route: route) { selected = nil }
            }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [UTType(filenameExtension: "gpx") ?? .xml,
                                                UTType(filenameExtension: "kml") ?? .xml,
                                                UTType(filenameExtension: "kmz") ?? .data,
                                                .xml, .data],
                          allowsMultipleSelection: true) { result in
                var added = 0
                if case .success(let urls) = result {
                    for url in urls {
                        let imported = TrackImport.importFile(from: url)
                        imported.routes.forEach { store.addRoute($0) }
                        imported.places.forEach { store.addPlace($0) }
                        added += imported.routes.count + imported.places.count
                    }
                }
                if added == 0 { importError = true } else { importMessage = "تم استيراد \(added) عنصراً إلى مساراتك وأماكنك." }
            }
            .alert("اكتمل الاستيراد", isPresented: Binding(
                get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
                Button("حسناً", role: .cancel) {}
            } message: { Text(importMessage ?? "") }
            .alert("تعذر استيراد الملف", isPresented: $importError) {
                Button("حسناً", role: .cancel) {}
            } message: {
                Text("تأكد أن الملف بصيغة GPX أو KML أو KMZ ويحتوي مساراً أو نقاطاً.")
            }
        }
    }
}

struct RouteDetailSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tracker: Tracker
    var route: SavedRoute
    var onDone: () -> Void
    @State private var name = ""
    @State private var note = ""
    @State private var showDelete = false
    @State private var exportURL: URL? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        StatBox(title: "المسافة", value: Fmt.distance(route.distanceMeters), symbol: "road.lanes")
                        StatBox(title: "المدة", value: Fmt.duration(route.durationSeconds), symbol: "timer")
                        StatBox(title: "النقاط", value: "\(route.points.count)", symbol: "mappin")
                    }
                    Text(Fmt.date(route.createdAt)).font(.caption).foregroundColor(.secondary)
                }
                Section("الاسم والملاحظة") {
                    TextField("اسم المسار", text: $name)
                    TextField("ملاحظة", text: $note)
                    Button("حفظ الاسم") {
                        store.renameRoute(route, name: name, note: note)
                    }
                }
                Section {
                    Button {
                        tracker.startNavigation(route: route, reversed: true)
                        store.previewRoute = nil
                        store.selectedTab = 0
                        onDone()
                    } label: {
                        Label("ابدأ الرجوع مع هذا المسار", systemImage: "arrow.uturn.backward")
                            .font(.headline)
                    }
                    Button {
                        tracker.startNavigation(route: route, reversed: false)
                        store.previewRoute = nil
                        store.selectedTab = 0
                        onDone()
                    } label: {
                        Label("اتبع المسار باتجاهه الأصلي", systemImage: "arrow.forward")
                    }
                    Button {
                        store.previewRoute = route
                        if let first = route.points.first {
                            store.showOnMap(coordinate: first.coordinate)
                        } else { store.selectedTab = 0 }
                        onDone()
                    } label: {
                        Label("عرض على الخريطة", systemImage: "map")
                    }
                    Button {
                        exportURL = GPX.export(route: route)
                    } label: {
                        Label("تصدير ومشاركة GPX", systemImage: "square.and.arrow.up")
                    }
                    if let url = exportURL {
                        ShareLink(item: url) {
                            Label("مشاركة ملف GPX", systemImage: "shareplay")
                        }
                    }
                }
                Section {
                    Button(role: .destructive) { showDelete = true } label: {
                        Label("حذف المسار", systemImage: "trash")
                    }
                }
            }
            .navigationTitle(route.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { onDone() } }
            }
            .onAppear { name = route.name; note = route.note }
            .confirmationDialog("حذف «\(route.name)» نهائياً؟", isPresented: $showDelete, titleVisibility: .visible) {
                Button("حذف", role: .destructive) {
                    if tracker.navRoute?.id == route.id { tracker.stopNavigation() }
                    store.deleteRoute(route)
                    onDone()
                }
                Button("إلغاء", role: .cancel) {}
            }
        }
        .presentationDetents([.large])
    }
}

// MARK: - أماكني

struct PlacesScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var tracker: Tracker
    @State private var editing: SavedPlace? = nil
    @State private var adding = false

    var body: some View {
        NavigationStack {
            Group {
                if store.places.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 54)).foregroundColor(.teal)
                        Text("لا أماكن محفوظة بعد").font(.title3.bold())
                        Text("سجّل المخيم أو البئر أو مدخل البر بزر «سجّل مكاني» في الخريطة، وستراه هنا مع بعده واتجاهه عنك.")
                            .multilineTextAlignment(.center)
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 30)
                    }
                } else {
                    List {
                        ForEach(store.places) { place in
                            Button { store.showOnMap(coordinate: place.coordinate) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: place.icon)
                                        .font(.title2)
                                        .frame(width: 46, height: 46)
                                        .background(placeColor(place.colorName).opacity(0.18),
                                                    in: RoundedRectangle(cornerRadius: 12))
                                        .foregroundColor(placeColor(place.colorName))
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(place.name).font(.headline).foregroundColor(.primary)
                                        if !place.note.isEmpty {
                                            Text(place.note).font(.caption).foregroundColor(.secondary)
                                        }
                                        if let loc = tracker.location {
                                            let d = loc.distance(from: CLLocation(latitude: place.lat, longitude: place.lon))
                                            let b = Fmt.bearing(from: loc.coordinate, to: place.coordinate)
                                            Text("يبعد \(Fmt.distance(d)) باتجاه \(Fmt.compass(b))")
                                                .font(.caption).foregroundColor(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Button { editing = place } label: {
                                        Image(systemName: "pencil").foregroundColor(.orange)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .onDelete { idx in
                            for i in idx { store.deletePlace(store.places[i]) }
                        }
                    }
                }
            }
            .navigationTitle("أماكني")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { adding = true } label: {
                        Label("سجّل مكاني", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $adding) {
                SavePlaceSheet(place: nil) { adding = false }
            }
            .sheet(item: $editing) { place in
                SavePlaceSheet(place: place) { editing = nil }
            }
        }
    }
}

// MARK: - خرائط محفوظة (بدون نت)

struct SaveRegionSheet: View {
    @EnvironmentObject var store: Store
    @ObservedObject var offline = OfflineManager.shared
    var onDone: () -> Void
    @State private var name = ""
    @State private var maxZoom = 14.0

    var defaultName: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar")
        f.dateFormat = "منطقة d MMMM yyyy"
        return f.string(from: Date())
    }
    var tiles: Int {
        guard let sw = offline.visibleSW, let ne = offline.visibleNE else { return 0 }
        return TileMath.estimate(sw: sw, ne: ne,
                                 minZoom: max(0, Int(maxZoom) - 5), maxZoom: Int(maxZoom))
    }
    var estBytes: Double { TileMath.estimatedBytes(tiles: tiles) * 2 }  // نمطا النهار والليل
    var overLimit: Bool { tiles > 3000 || estBytes > 50_000_000 }
    var hasBounds: Bool { offline.visibleSW != nil && offline.visibleNE != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("سيُحفظ ما تراه الآن على خريطة «بدون نت» بنمطي النهار والليل، لتعمل الخريطة لاحقاً في البر بدون أي اتصال. قرّب أو بعّد الخريطة أولاً لتحديد المنطقة، ثم احفظ.")
                        .font(.subheadline).foregroundColor(.secondary)
                    if !offline.isOnline {
                        Label("لا يوجد إنترنت الآن. التنزيل يحتاج اتصالاً؛ حمّل المنطقة قبل دخول البر.",
                              systemImage: "wifi.slash")
                            .foregroundColor(.red).font(.subheadline)
                    }
                }
                Section("اسم المنطقة") {
                    TextField(defaultName, text: $name)
                }
                Section("مستوى التفاصيل") {
                    Picker("أقصى تكبير", selection: $maxZoom) {
                        Text("12 — نظرة عامة").tag(12.0)
                        Text("13 — طرق رئيسية").tag(13.0)
                        Text("14 — تفاصيل جيدة (موصى به)").tag(14.0)
                        Text("15 — تفاصيل عالية").tag(15.0)
                    }
                    .pickerStyle(.inline)
                    LabeledContent("البلاطات التقديرية لكل نمط", value: "\(tiles)")
                    LabeledContent("الحجم التقديري الكلي", value: TileMath.sizeText(estBytes))
                    if overLimit {
                        Label("المنطقة أكبر من الحد المسموح (3000 بلاطة و50 ميغابايت لكل تنزيل). صغّر المنطقة بتقريب الخريطة أو قلّل مستوى التفاصيل.",
                              systemImage: "exclamationmark.triangle.fill")
                            .foregroundColor(.red).font(.subheadline)
                    } else {
                        Text("كل مستوى تفاصيل إضافي يضاعف الحجم تقريباً أربع مرات. للبر غالباً يكفي 14.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                Section {
                    Button {
                        guard let sw = offline.visibleSW, let ne = offline.visibleNE else { return }
                        let finalName = name.trimmingCharacters(in: .whitespaces).isEmpty ? defaultName : name
                        offline.download(name: finalName, sw: sw, ne: ne, maxZoom: maxZoom)
                        onDone()
                        store.selectedTab = 3
                    } label: {
                        Label("ابدأ حفظ المنطقة", systemImage: "arrow.down.circle.fill")
                            .font(.headline)
                    }
                    .disabled(!hasBounds || overLimit || !offline.isOnline)
                }
            }
            .navigationTitle("حفظ منطقة الخريطة")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { onDone() } }
            }
        }
        .presentationDetents([.large])
    }
}

struct OfflineMapsScreen: View {
    @EnvironmentObject var store: Store
    @ObservedObject var offline = OfflineManager.shared
    @ObservedObject var desertLayer = DesertLayerManager.shared
    @ObservedObject var graph = DesertGraphManager.shared
    @State private var showSave = false
    @State private var deleteTarget: OfflineRegionGroup? = nil

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("حمّل منطقة رحلتك وأنت عندك نت قبل دخول البر، ثم جرّب وضع الطيران للتأكد أنها تظهر. الخريطة المحفوظة تعمل من تبويب الخريطة باختيار «بدون نت».",
                          systemImage: "wifi.slash")
                        .font(.subheadline)
                    Button {
                        UserDefaults.standard.set(MapEngine.offline.rawValue, forKey: "mapEngine")
                        store.selectedTab = 0
                    } label: {
                        Label("افتح خريطة بدون نت وحدّد المنطقة", systemImage: "map")
                    }
                    Button { showSave = true } label: {
                        Label("حفظ منطقة الخريطة الحالية", systemImage: "arrow.down.circle.fill")
                            .font(.headline)
                    }
                    .disabled(offline.visibleSW == nil)
                    if offline.visibleSW == nil {
                        Text("افتح خريطة «بدون نت» أولاً وحرّكها للمنطقة المطلوبة، ثم ارجع هنا.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    if let err = offline.lastError {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .foregroundColor(.red).font(.subheadline)
                    }
                }

                Section("دروب السعودية الصحراوية (كل المملكة)") {
                    if desertLayer.installed {
                        Label("مثبتة على الجهاز (\(desertLayer.sizeText)) وتعمل بدون نت فوق خريطة «بدون نت» مع النمط الصحراوي: كل الدروب البرية والطرق غير المعبدة والأودية من زوم بعيد.",
                              systemImage: "checkmark.circle.fill")
                            .foregroundColor(.green).font(.subheadline)
                        Button(role: .destructive) { desertLayer.delete() } label: {
                            Label("حذف طبقة الدروب", systemImage: "trash")
                        }
                    } else if let p = desertLayer.progress {
                        ProgressView(value: p).tint(.orange)
                        Text("جارٍ تنزيل طبقة الدروب… \(Int(p * 100))٪")
                            .font(.caption).foregroundColor(.secondary)
                        Button("إلغاء التنزيل") { desertLayer.cancel() }
                    } else {
                        Text("طبقة واحدة لكل السعودية (نحو 59 ميغابايت) فيها كل الدروب البرية والمسارات والطرق غير المعبدة والأودية من بيانات الخريطة المفتوحة، تظهر من زوم بعيد وتعمل بدون نت بعد تنزيلها مرة واحدة.")
                            .font(.subheadline).foregroundColor(.secondary)
                        Button { desertLayer.download() } label: {
                            Label("تنزيل طبقة دروب السعودية", systemImage: "arrow.down.circle.fill")
                                .font(.headline)
                        }
                        .disabled(!offline.isOnline)
                        if !offline.isOnline {
                            Text("يحتاج التنزيل اتصالاً بالإنترنت مرة واحدة.").font(.caption).foregroundColor(.red)
                        }
                    }
                    if let err = desertLayer.errorText {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .foregroundColor(.red).font(.subheadline)
                    }
                }

                Section("شبكة التنقل الصحراوي (كل المملكة)") {
                    if graph.installed {
                        Label("مثبتة على الجهاز. من تبويب الخريطة اضغط «تنقل صحراوي لوجهة» واختر وجهتك، فيُحسب الطريق عبر الدروب بدون نت.",
                              systemImage: "checkmark.circle.fill")
                            .foregroundColor(.green).font(.subheadline)
                        Button(role: .destructive) { graph.delete() } label: {
                            Label("حذف شبكة التنقل", systemImage: "trash")
                        }
                    } else if let p = graph.progress {
                        ProgressView(value: p).tint(.orange)
                        Text("جارٍ تنزيل شبكة التنقل… \(Int(p * 100))٪")
                            .font(.caption).foregroundColor(.secondary)
                        Button("إلغاء التنزيل") { graph.cancel() }
                    } else {
                        Text("شبكة طرق ودروب السعودية (نحو 68 ميغابايت) لحساب طريق لوجهتك عبر الدروب والطرق غير المعبدة بدون نت.")
                            .font(.subheadline).foregroundColor(.secondary)
                        Button { graph.download() } label: {
                            Label("تنزيل شبكة التنقل الصحراوي", systemImage: "arrow.down.circle.fill")
                                .font(.headline)
                        }
                        .disabled(!offline.isOnline)
                    }
                    if let err = graph.errorText {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .foregroundColor(.red).font(.subheadline)
                    }
                }
                Section("المناطق المحفوظة") {
                    if offline.groups.isEmpty {
                        Text("لا مناطق محفوظة بعد.").foregroundColor(.secondary)
                    }
                    ForEach(offline.groups) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(group.name).font(.headline)
                                    Text("\(group.stateTitle) • تفاصيل حتى \(Int(group.maxZoom)) • \(TileMath.sizeText(Double(group.bytes)))")
                                        .font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                if group.isComplete {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                                }
                            }
                            if !group.isComplete {
                                ProgressView(value: group.fraction)
                                    .tint(.orange)
                                Text("اكتمل \(group.completed) من \(group.expected) مورداً (\(Int(group.fraction * 100))٪)")
                                    .font(.caption2).foregroundColor(.secondary)
                            }
                            HStack(spacing: 14) {
                                Button("عرض على الخريطة") {
                                    store.showBoundsOnOfflineMap(sw: group.sw, ne: group.ne)
                                }
                                .font(.subheadline.bold())
                                if group.isActive {
                                    Button("إيقاف مؤقت") { offline.suspend(group) }
                                        .font(.subheadline)
                                } else if !group.isComplete {
                                    Button("استئناف") { offline.resume(group) }
                                        .font(.subheadline)
                                }
                                Spacer()
                                Button(role: .destructive) { deleteTarget = group } label: {
                                    Image(systemName: "trash")
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                Section("حدود وملاحظات") {
                    Text("حد كل تنزيل 3000 بلاطة و50 ميغابايت تقريباً، لذلك احفظ مناطق صغيرة بتفاصيل 14 بدل منطقة ضخمة. القمر الصناعي يبقى من خرائط أبل ويحتاج نت، ولا يُحفظ دون اتصال.")
                        .font(.caption).foregroundColor(.secondary)
                    Text("بيانات خريطة بدون نت: © OpenFreeMap وOpenMapTiles ومساهمو OpenStreetMap.")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .navigationTitle("خرائط محفوظة")
            .sheet(isPresented: $showSave) { SaveRegionSheet { showSave = false } }
            .confirmationDialog("حذف المنطقة المحفوظة؟",
                                isPresented: Binding(get: { deleteTarget != nil },
                                                     set: { if !$0 { deleteTarget = nil } }),
                                titleVisibility: .visible) {
                Button("حذف", role: .destructive) {
                    if let g = deleteTarget { offline.delete(g) }
                    deleteTarget = nil
                }
                Button("إلغاء", role: .cancel) { deleteTarget = nil }
            } message: {
                Text("ستُحذف بلاطات «\(deleteTarget?.name ?? "")» من الجهاز ولن تظهر دون اتصال.")
            }
            .onAppear { offline.reload() }
        }
    }
}

// MARK: - الإعدادات

struct SettingsScreen: View {
    @EnvironmentObject var tracker: Tracker
    @AppStorage("appearanceMode") private var appearanceMode = "light"
    @AppStorage("markerStyle") private var markerStyleRaw = MarkerStyle.arrow.rawValue
    @AppStorage("mapKind") private var mapKindRaw = MapKind.hybrid.rawValue
    @AppStorage("mapEngine") private var mapEngineRaw = MapEngine.apple.rawValue
    @AppStorage("desertStyle") private var desertStyle = true
    @AppStorage("satOpacity") private var satOpacity = 0.85
    @AppStorage("alarmEnabled") private var alarmEnabled = true
    @AppStorage("alarmDistance") private var alarmDistance = 50.0

    var body: some View {
        NavigationStack {
            Form {
                Section("إنذار الخروج عن المسار") {
                    Toggle("تفعيل الإنذار الصوتي والاهتزاز", isOn: $alarmEnabled)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("مسافة الإنذار")
                            Spacer()
                            Text(Fmt.distance(alarmDistance)).bold().foregroundColor(.orange)
                        }
                        Slider(value: $alarmDistance, in: 10...500, step: 10)
                            .disabled(!alarmEnabled)
                        Text("إذا بعدت عن خط المسار أكثر من هذه المسافة أثناء الرجوع أو الاتباع، ينطلق الإنذار ويتكرر كل ٥ ثوانٍ حتى تعود للخط أو تكتمه.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                Section("علامة موقعي على الخريطة") {
                    ForEach(MarkerStyle.allCases) { style in
                        Button { markerStyleRaw = style.rawValue } label: {
                            HStack(spacing: 12) {
                                Image(systemName: style.symbol)
                                    .frame(width: 36, height: 36)
                                    .background(Color.orange.opacity(0.15), in: Circle())
                                    .foregroundColor(.orange)
                                Text(style.title).foregroundColor(.primary)
                                Spacer()
                                if markerStyleRaw == style.rawValue {
                                    Image(systemName: "checkmark").foregroundColor(.orange).bold()
                                }
                            }
                        }
                    }
                }
                Section("الخريطة والمظهر") {
                    Picker("مصدر الخريطة", selection: $mapEngineRaw) {
                        ForEach(MapEngine.allCases) { engine in
                            Text(engine.title).tag(engine.rawValue)
                        }
                    }
                    Picker("نوع خريطة أبل", selection: $mapKindRaw) {
                        ForEach(MapKind.allCases) { kind in
                            Text(kind.title).tag(kind.rawValue)
                        }
                    }
                    Toggle("النمط الصحراوي لخريطة بدون نت", isOn: $desertStyle)
                    Text("يبرز الدروب البرية والأودية والرمال والسباخ وأسماء الجبال والهجر ومصادر المياه في خريطة «بدون نت»، ويعمل داخل المناطق المحفوظة. زر الجبل أعلى الخريطة يبدّله بسرعة.")
                        .font(.caption).foregroundColor(.secondary)
                    Toggle("الوضع الليلي", isOn: Binding(
                        get: { appearanceMode == "dark" },
                        set: { appearanceMode = $0 ? "dark" : "light" }))
                    Toggle("تتبع موقعي تلقائياً على الخريطة", isOn: $tracker.followMe)
                    Text("الوضع الليلي يؤثر على واجهة التطبيق وخريطة بدون نت؛ صور القمر الصناعي من أبل لا تتغير وتحتاج إنترنت.")
                        .font(.caption).foregroundColor(.secondary)
                }
                Section("معلومات مهمة") {
                    Label("خرائط أبل تحتاج إنترنت، أما «بدون نت» فتعمل من مناطق تحفظها مسبقاً من تبويب «خرائط محفوظة» (حد كل تنزيل 3000 بلاطة و50 ميغابايت تقريباً). حمّل منطقة رحلتك قبل دخول البر وجرّب وضع الطيران. تسجيل GPS والمسار والإنذار تعمل بدون شبكة دائماً.",
                          systemImage: "wifi.slash")
                        .font(.subheadline)
                    Label("بيانات خريطة بدون نت: © OpenFreeMap وOpenMapTiles ومساهمو OpenStreetMap.",
                          systemImage: "map")
                        .font(.subheadline)
                    Label("لا تستخدم الجوال أثناء القيادة؛ الإنذار صوتي لهذا الغرض، وقف في مكان آمن قبل لمس الشاشة.",
                          systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                    Label("التسجيل في الخلفية يستهلك البطارية؛ اشحن الجوال في السيارة في الرحلات الطويلة.",
                          systemImage: "battery.50")
                        .font(.subheadline)
                }
                Section {
                    HStack {
                        Spacer()
                        Text("الحقوق محفوظة أبوتركي")
                            .font(.subheadline).foregroundColor(.secondary)
                        Spacer()
                    }
                }
            }
            .navigationTitle("الإعدادات")
        }
    }
}
