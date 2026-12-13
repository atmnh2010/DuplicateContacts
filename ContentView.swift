import SwiftUI
import CoreMotion
import Charts
import UserNotifications
import UIKit

// MARK: - أدوات تنسيق

enum Fmt {
    static let intFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "ar_SA@numbers=latn")
        f.maximumFractionDigits = 0
        return f
    }()

    static func int(_ value: Int) -> String {
        intFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func one(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    static func signedOne(_ value: Double) -> String {
        let sign = value > 0 ? "+" : (value < 0 ? "−" : "")
        return sign + String(format: "%.1f", abs(value))
    }

    static func dayLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar_SA@numbers=latn")
        f.dateFormat = "EEEE"
        return f.string(from: date)
    }

    static func shortDay(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar_SA@numbers=latn")
        f.dateFormat = "d MMM"
        return f.string(from: date)
    }

    static func fullDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar_SA@numbers=latn")
        f.dateFormat = "EEEE d MMMM yyyy"
        return f.string(from: date)
    }

    static func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar_SA@numbers=latn")
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }
}

// MARK: - ألوان التطبيق

enum Palette {
    static let stepsGradient = LinearGradient(
        colors: [Color(red: 0.10, green: 0.80, blue: 0.45),
                 Color(red: 0.05, green: 0.65, blue: 0.85)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    static let weightGradient = LinearGradient(
        colors: [Color(red: 0.55, green: 0.30, blue: 0.95),
                 Color(red: 0.95, green: 0.35, blue: 0.65)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    static let caloriesGradient = LinearGradient(
        colors: [Color(red: 1.00, green: 0.55, blue: 0.15),
                 Color(red: 0.95, green: 0.25, blue: 0.30)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    static let distanceGradient = LinearGradient(
        colors: [Color(red: 0.10, green: 0.60, blue: 0.95),
                 Color(red: 0.35, green: 0.35, blue: 0.95)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    static let floorsGradient = LinearGradient(
        colors: [Color(red: 0.95, green: 0.75, blue: 0.15),
                 Color(red: 0.95, green: 0.50, blue: 0.10)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    static let stepsColor = Color(red: 0.10, green: 0.75, blue: 0.50)
    static let weightColor = Color(red: 0.65, green: 0.35, blue: 0.95)
}

// MARK: - النماذج

struct WeightEntry: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var valueKg: Double
    var date: Date
    var note: String = ""
}

struct DaySteps: Identifiable, Equatable {
    var id: Date { date }
    var date: Date
    var steps: Int
    var distanceMeters: Double
    var floors: Int
    var available: Bool
}

// MARK: - مخزن البيانات والإعدادات

final class AppStore: ObservableObject {
    @Published var entries: [WeightEntry] = [] {
        didSet { saveEntries() }
    }
    @Published var stepGoal: Int {
        didSet { defaults.set(stepGoal, forKey: "stepGoal") }
    }
    @Published var heightCm: Double {
        didSet { defaults.set(heightCm, forKey: "heightCm") }
    }
    @Published var targetWeightKg: Double {
        didSet { defaults.set(targetWeightKg, forKey: "targetWeightKg") }
    }
    @Published var gender: String {
        didSet { defaults.set(gender, forKey: "gender") }
    }
    @Published var age: Int {
        didSet { defaults.set(age, forKey: "age") }
    }
    @Published var reminderEnabled: Bool {
        didSet { defaults.set(reminderEnabled, forKey: "reminderEnabled") }
    }
    @Published var reminderHour: Int {
        didSet { defaults.set(reminderHour, forKey: "reminderHour") }
    }
    @Published var reminderMinute: Int {
        didSet { defaults.set(reminderMinute, forKey: "reminderMinute") }
    }

    private let defaults = UserDefaults.standard
    private var loading = true

    init() {
        stepGoal = defaults.object(forKey: "stepGoal") as? Int ?? 8000
        heightCm = defaults.object(forKey: "heightCm") as? Double ?? 170
        targetWeightKg = defaults.object(forKey: "targetWeightKg") as? Double ?? 0
        gender = defaults.string(forKey: "gender") ?? "ذكر"
        age = defaults.object(forKey: "age") as? Int ?? 30
        reminderEnabled = defaults.bool(forKey: "reminderEnabled")
        reminderHour = defaults.object(forKey: "reminderHour") as? Int ?? 8
        reminderMinute = defaults.object(forKey: "reminderMinute") as? Int ?? 0
        if let data = defaults.data(forKey: "weightEntries"),
           let decoded = try? JSONDecoder().decode([WeightEntry].self, from: data) {
            entries = decoded.sorted { $0.date > $1.date }
        }
        loading = false
    }

    private func saveEntries() {
        guard !loading else { return }
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: "weightEntries")
        }
    }

    // MARK: عمليات الوزن

    var sortedAscending: [WeightEntry] { entries.sorted { $0.date < $1.date } }
    var currentWeight: Double? { entries.first?.valueKg }
    var firstWeight: Double? { sortedAscending.first?.valueKg }

    func add(_ entry: WeightEntry) {
        entries.append(entry)
        entries.sort { $0.date > $1.date }
    }

    func update(_ entry: WeightEntry) {
        if let idx = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[idx] = entry
            entries.sort { $0.date > $1.date }
        }
    }

    func delete(at offsets: IndexSet) {
        entries.remove(atOffsets: offsets)
    }

    func deleteAll() { entries = [] }

    /// الوزن الأقرب لتاريخ معين (قبل أو عند ذلك التاريخ إن وجد)
    func weight(near date: Date) -> Double? {
        let asc = sortedAscending
        if let before = asc.last(where: { $0.date <= date }) {
            return before.valueKg
        }
        return asc.first?.valueKg
    }

    var changeSinceFirst: Double? {
        guard let cur = currentWeight, let first = firstWeight, entries.count > 1 else { return nil }
        return cur - first
    }

    var changeSinceWeek: Double? {
        guard let cur = currentWeight,
              let past = weight(near: Date().addingTimeInterval(-7 * 86400)),
              entries.count > 1 else { return nil }
        return cur - past
    }

    var changeSinceMonth: Double? {
        guard let cur = currentWeight,
              let past = weight(near: Date().addingTimeInterval(-30 * 86400)),
              entries.count > 1 else { return nil }
        return cur - past
    }

    var weeklyAverage: Double? {
        let cutoff = Date().addingTimeInterval(-7 * 86400)
        let recent = entries.filter { $0.date >= cutoff }
        guard !recent.isEmpty else { return nil }
        return recent.map(\.valueKg).reduce(0, +) / Double(recent.count)
    }

    var bmi: Double? {
        guard let w = currentWeight, heightCm > 0 else { return nil }
        let m = heightCm / 100
        return w / (m * m)
    }

    /// نسبة التقدم نحو الوزن المستهدف من أول قياس
    var targetProgress: Double? {
        guard targetWeightKg > 0, let cur = currentWeight, let first = firstWeight else { return nil }
        let total = first - targetWeightKg
        if abs(total) < 0.05 { return cur == targetWeightKg ? 1 : 0 }
        let done = first - cur
        return min(max(done / total, 0), 1)
    }

    var remainingToTarget: Double? {
        guard targetWeightKg > 0, let cur = currentWeight else { return nil }
        return cur - targetWeightKg
    }

    // MARK: التذكير اليومي

    func applyReminder() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["weight-reminder"])
        guard reminderEnabled else { return }
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "وقت قياس الوزن"
            content.body = "سجّل وزن اليوم في تطبيق خطواتي وتابع تقدمك."
            content.sound = .default
            var comps = DateComponents()
            comps.hour = self.reminderHour
            comps.minute = self.reminderMinute
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
            let request = UNNotificationRequest(identifier: "weight-reminder",
                                                content: content, trigger: trigger)
            center.add(request, withCompletionHandler: nil)
        }
    }
}

// MARK: - مدير عدّاد الخطوات

final class PedometerManager: ObservableObject {
    @Published var authorization: CMAuthorizationStatus = CMPedometer.authorizationStatus()
    @Published var isAvailable: Bool = CMPedometer.isStepCountingAvailable()
    @Published var todaySteps: Int = 0
    @Published var todayDistanceMeters: Double = 0
    @Published var todayFloors: Int = 0
    @Published var currentPaceSecPerMeter: Double? = nil
    @Published var lastDays: [DaySteps] = []
    @Published var previousDays: [DaySteps] = []
    @Published var historyLoaded: Bool = false
    @Published var errorMessage: String? = nil

    private let pedometer = CMPedometer()
    private var liveStarted = false

    deinit { pedometer.stopUpdates() }

    func refresh() {
        authorization = CMPedometer.authorizationStatus()
        isAvailable = CMPedometer.isStepCountingAvailable()
        guard isAvailable else { return }
        startLiveUpdates()
        loadHistory()
    }

    func startLiveUpdates() {
        guard isAvailable, !liveStarted else { return }
        liveStarted = true
        let startOfDay = Calendar.current.startOfDay(for: Date())
        pedometer.startUpdates(from: startOfDay) { [weak self] data, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.authorization = CMPedometer.authorizationStatus()
                if let error = error {
                    let nsError = error as NSError
                    if nsError.code == Int(CMErrorMotionActivityNotAuthorized.rawValue) {
                        self.errorMessage = "إذن الحركة غير مفعّل. فعّله من الإعدادات ليعمل عدّ الخطوات."
                    } else if self.todaySteps == 0 {
                        self.errorMessage = "تعذر قراءة بيانات الخطوات حالياً."
                    }
                    return
                }
                guard let data = data else { return }
                self.errorMessage = nil
                self.todaySteps = data.numberOfSteps.intValue
                self.todayDistanceMeters = data.distance?.doubleValue ?? 0
                self.todayFloors = (data.floorsAscended?.intValue ?? 0)
                    + (data.floorsDescended?.intValue ?? 0)
                self.currentPaceSecPerMeter = data.currentPace?.doubleValue
                self.syncTodayIntoHistory()
            }
        }
    }

    func stopLiveUpdates() {
        pedometer.stopUpdates()
        liveStarted = false
    }

    private func syncTodayIntoHistory() {
        let today = Calendar.current.startOfDay(for: Date())
        if let idx = lastDays.firstIndex(where: { Calendar.current.isDate($0.date, inSameDayAs: today) }) {
            lastDays[idx].steps = todaySteps
            lastDays[idx].distanceMeters = todayDistanceMeters
            lastDays[idx].floors = todayFloors
            lastDays[idx].available = true
        }
    }

    func loadHistory() {
        guard isAvailable else { return }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        // آخر 7 أيام + 7 أيام قبلها للمقارنة (بيانات النظام عادة لسبعة أيام فقط)
        var dates: [Date] = []
        for offset in stride(from: 13, through: 0, by: -1) {
            if let d = cal.date(byAdding: .day, value: -offset, to: today) {
                dates.append(d)
            }
        }
        let group = DispatchGroup()
        var results: [Date: DaySteps] = [:]
        let lock = NSLock()
        for day in dates {
            guard let next = cal.date(byAdding: .day, value: 1, to: day) else { continue }
            let end = min(next, Date())
            group.enter()
            pedometer.queryPedometerData(from: day, to: end) { data, _ in
                let item: DaySteps
                if let data = data {
                    item = DaySteps(
                        date: day,
                        steps: data.numberOfSteps.intValue,
                        distanceMeters: data.distance?.doubleValue ?? 0,
                        floors: (data.floorsAscended?.intValue ?? 0)
                            + (data.floorsDescended?.intValue ?? 0),
                        available: true)
                } else {
                    item = DaySteps(date: day, steps: 0, distanceMeters: 0,
                                    floors: 0, available: false)
                }
                lock.lock()
                results[day] = item
                lock.unlock()
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            let ordered = dates.compactMap { results[$0] }
            self.previousDays = Array(ordered.prefix(7))
            self.lastDays = Array(ordered.suffix(7))
            self.historyLoaded = true
            if let todayItem = self.lastDays.last, todayItem.available,
               self.todaySteps == 0 {
                self.todaySteps = todayItem.steps
                self.todayDistanceMeters = todayItem.distanceMeters
                self.todayFloors = todayItem.floors
            }
            self.authorization = CMPedometer.authorizationStatus()
        }
    }

    // MARK: إحصائيات مشتقة

    var weekTotal: Int { lastDays.map(\.steps).reduce(0, +) }
    var weekAverage: Int {
        let avail = lastDays.filter(\.available)
        guard !avail.isEmpty else { return 0 }
        return avail.map(\.steps).reduce(0, +) / avail.count
    }
    var bestDay: DaySteps? { lastDays.max(by: { $0.steps < $1.steps }) }
    var previousWeekTotal: Int { previousDays.map(\.steps).reduce(0, +) }
    var previousWeekAvailable: Bool { previousDays.contains(where: { $0.available && $0.steps > 0 }) }

    func streak(goal: Int) -> Int {
        var count = 0
        let reversed = Array(lastDays.reversed())
        for (index, day) in reversed.enumerated() {
            if day.steps >= goal {
                count += 1
            } else if index == 0 {
                continue // اليوم لم ينته بعد، لا نكسر السلسلة
            } else {
                break
            }
        }
        return count
    }
}

// MARK: - حسابات مساعدة

enum HealthCalc {
    /// سعرات المشي التقديرية: نحو 0.9 سعرة لكل كغ لكل كم
    static func walkingCalories(distanceMeters: Double, steps: Int, weightKg: Double?) -> Int {
        let weight = weightKg ?? 70
        var km = distanceMeters / 1000
        if km <= 0 { km = Double(steps) * 0.00075 }
        return Int((km * weight * 0.9).rounded())
    }

    static func bmiCategory(_ bmi: Double) -> (label: String, color: Color) {
        switch bmi {
        case ..<18.5: return ("نحافة", .blue)
        case ..<25: return ("طبيعي", .green)
        case ..<30: return ("زيادة وزن", .orange)
        default: return ("سمنة", .red)
        }
    }
}

// MARK: - مكونات واجهة مشتركة

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(.secondarySystemBackground))
            )
            .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 3)
    }
}

struct SectionTitle: View {
    let title: String
    let icon: String
    var color: Color = Palette.stepsColor

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(title)
                .font(.headline)
            Spacer()
        }
    }
}

struct StatTile: View {
    let icon: String
    let title: String
    let value: String
    let unit: String
    let gradient: LinearGradient

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(gradient)
                    .frame(width: 40, height: 40)
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                Text(unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemBackground))
        )
        .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 3)
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let message: String
    var gradient: LinearGradient = Palette.stepsGradient

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().fill(gradient.opacity(0.18)).frame(width: 84, height: 84)
                Image(systemName: icon)
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(gradient)
            }
            Text(title).font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

struct RightsFooter: View {
    var body: some View {
        Text("الحقوق محفوظة أبوتركي")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
    }
}

struct AppHeader: View {
    let title: String
    let subtitle: String
    @Binding var appearanceMode: String

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    appearanceMode = appearanceMode == "dark" ? "light" : "dark"
                }
            } label: {
                Image(systemName: appearanceMode == "dark" ? "sun.max.fill" : "moon.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(appearanceMode == "dark" ? .orange : Palette.weightColor)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color(.secondarySystemBackground)))
                    .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
            }
            .accessibilityLabel(appearanceMode == "dark" ? "الوضع النهاري" : "الوضع الليلي")
        }
    }
}

// MARK: - الجذر والتبويبات

struct ContentView: View {
    @StateObject private var store = AppStore()
    @StateObject private var pedometer = PedometerManager()
    @AppStorage("appearanceMode") private var appearanceMode: String = "light"
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            TodayView(appearanceMode: $appearanceMode)
                .tabItem { Label("اليوم", systemImage: "figure.walk") }
            WeightView(appearanceMode: $appearanceMode)
                .tabItem { Label("الوزن", systemImage: "scalemass.fill") }
            StatsView(appearanceMode: $appearanceMode)
                .tabItem { Label("الإحصائيات", systemImage: "chart.bar.fill") }
            SettingsView(appearanceMode: $appearanceMode)
                .tabItem { Label("الإعدادات", systemImage: "gearshape.fill") }
        }
        .environmentObject(store)
        .environmentObject(pedometer)
        .tint(Palette.stepsColor)
        .preferredColorScheme(appearanceMode == "dark" ? .dark : .light)
        .onAppear { pedometer.refresh() }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                pedometer.refresh()
            }
        }
    }
}

// MARK: - شاشة اليوم

struct TodayView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var pedometer: PedometerManager
    @Binding var appearanceMode: String
    @State private var showingAddWeight = false

    private var progress: Double {
        guard store.stepGoal > 0 else { return 0 }
        return min(Double(pedometer.todaySteps) / Double(store.stepGoal), 1)
    }

    private var motivation: String {
        let pct = store.stepGoal > 0
            ? Double(pedometer.todaySteps) / Double(store.stepGoal) : 0
        switch pct {
        case 0: return "ابدأ يومك بخطوات بسيطة، كل خطوة تحسب."
        case ..<0.3: return "بداية طيبة، واصل المشي."
        case ..<0.6: return "أنت في منتصف الطريق، استمر."
        case ..<0.9: return "قربت من هدفك، دفعة أخيرة."
        case ..<1: return "خطوات قليلة وتكمل هدف اليوم."
        default: return "أحسنت، حققت هدف اليوم كاملاً."
        }
    }

    private var calories: Int {
        HealthCalc.walkingCalories(distanceMeters: pedometer.todayDistanceMeters,
                                   steps: pedometer.todaySteps,
                                   weightKg: store.currentWeight)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                AppHeader(title: "خطواتي",
                          subtitle: Fmt.fullDate(Date()),
                          appearanceMode: $appearanceMode)

                if !pedometer.isAvailable {
                    Card {
                        EmptyState(icon: "figure.walk.motion",
                                   title: "عدّ الخطوات غير متاح",
                                   message: "هذا الجهاز لا يدعم عدّ الخطوات بحساس الحركة.")
                    }
                } else if pedometer.authorization == .denied
                            || pedometer.authorization == .restricted {
                    Card {
                        VStack(spacing: 12) {
                            EmptyState(icon: "lock.shield",
                                       title: "إذن الحركة مطلوب",
                                       message: "فعّل إذن «الحركة واللياقة» للتطبيق من الإعدادات ليحسب خطواتك.")
                            Button {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                Text("فتح الإعدادات")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(RoundedRectangle(cornerRadius: 14).fill(Palette.stepsGradient))
                            }
                        }
                    }
                }

                // حلقة الهدف
                Card {
                    VStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .stroke(Color(.systemGray5), lineWidth: 20)
                            Circle()
                                .trim(from: 0, to: progress)
                                .stroke(Palette.stepsGradient,
                                        style: StrokeStyle(lineWidth: 20, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .animation(.easeOut(duration: 0.6), value: progress)
                            VStack(spacing: 2) {
                                Image(systemName: "figure.walk")
                                    .font(.system(size: 26, weight: .semibold))
                                    .foregroundStyle(Palette.stepsColor)
                                Text(Fmt.int(pedometer.todaySteps))
                                    .font(.system(size: 44, weight: .bold, design: .rounded))
                                Text("من \(Fmt.int(store.stepGoal)) خطوة")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Text("\(Int((progress * 100).rounded()))٪")
                                    .font(.headline)
                                    .foregroundStyle(Palette.stepsColor)
                            }
                        }
                        .frame(width: 230, height: 230)
                        .padding(.top, 6)

                        Text(motivation)
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.center)

                        if let pace = pedometer.currentPaceSecPerMeter, pace > 0 {
                            let kmh = 3.6 / pace
                            Label("سرعتك الحالية \(Fmt.one(kmh)) كم/ساعة",
                                  systemImage: "speedometer")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }

                // بطاقات الملخص
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    StatTile(icon: "point.topleft.down.curvedto.point.bottomright.up",
                             title: "المسافة",
                             value: Fmt.one(pedometer.todayDistanceMeters / 1000),
                             unit: "كم",
                             gradient: Palette.distanceGradient)
                    StatTile(icon: "flame.fill",
                             title: "سعرات تقديرية",
                             value: Fmt.int(calories),
                             unit: "سعرة",
                             gradient: Palette.caloriesGradient)
                    StatTile(icon: "stairs",
                             title: "الطوابق",
                             value: Fmt.int(pedometer.todayFloors),
                             unit: "طابق",
                             gradient: Palette.floorsGradient)
                    StatTile(icon: "target",
                             title: "المتبقي للهدف",
                             value: Fmt.int(max(store.stepGoal - pedometer.todaySteps, 0)),
                             unit: "خطوة",
                             gradient: Palette.stepsGradient)
                }

                // بطاقة الوزن
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "وزني", icon: "scalemass.fill",
                                     color: Palette.weightColor)
                        if let current = store.currentWeight {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(Fmt.one(current))
                                    .font(.system(size: 36, weight: .bold, design: .rounded))
                                    .foregroundStyle(Palette.weightGradient)
                                Text("كغ").foregroundStyle(.secondary)
                                Spacer()
                                if let change = store.changeSinceWeek {
                                    changeBadge(change, label: "عن قبل أسبوع")
                                }
                            }
                            if let bmi = store.bmi {
                                let cat = HealthCalc.bmiCategory(bmi)
                                HStack(spacing: 6) {
                                    Text("مؤشر كتلة الجسم \(Fmt.one(bmi))")
                                        .font(.subheadline)
                                    Text(cat.label)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Capsule().fill(cat.color))
                                }
                            }
                            if let remaining = store.remainingToTarget,
                               let prog = store.targetProgress {
                                VStack(alignment: .leading, spacing: 6) {
                                    ProgressView(value: prog)
                                        .tint(Palette.weightColor)
                                    Text(remaining > 0
                                         ? "بقي \(Fmt.one(remaining)) كغ عن هدفك \(Fmt.one(store.targetWeightKg)) كغ"
                                         : "وصلت إلى وزنك المستهدف، أحسنت")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } else {
                            Text("لم تسجل وزنك بعد. أضف أول قياس لتبدأ المتابعة.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Button {
                            showingAddWeight = true
                        } label: {
                            Label("إضافة قياس وزن", systemImage: "plus.circle.fill")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 14).fill(Palette.weightGradient))
                        }
                    }
                }

                // رسم الأسبوع المصغر
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "خطوات الأسبوع", icon: "chart.bar.fill")
                        if pedometer.lastDays.isEmpty {
                            Text("جارٍ تحميل بيانات الأسبوع…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            WeekStepsChart(days: pedometer.lastDays, goal: store.stepGoal)
                                .frame(height: 170)
                            HStack {
                                Label("المجموع \(Fmt.int(pedometer.weekTotal))",
                                      systemImage: "sum")
                                Spacer()
                                Label("المتوسط \(Fmt.int(pedometer.weekAverage))",
                                      systemImage: "chart.line.uptrend.xyaxis")
                            }
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        }
                    }
                }

                RightsFooter()
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .sheet(isPresented: $showingAddWeight) {
            WeightEntryEditor(entry: nil)
                .environmentObject(store)
        }
    }

    @ViewBuilder
    func changeBadge(_ change: Double, label: String) -> some View {
        let down = change < 0
        VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: 3) {
                Image(systemName: down ? "arrow.down.right" : "arrow.up.right")
                Text("\(Fmt.signedOne(change)) كغ")
            }
            .font(.subheadline.weight(.bold))
            .foregroundStyle(down ? .green : .orange)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - رسم خطوات الأسبوع

struct WeekStepsChart: View {
    let days: [DaySteps]
    let goal: Int

    var body: some View {
        Chart {
            ForEach(days) { day in
                BarMark(
                    x: .value("اليوم", Fmt.dayLabel(day.date)),
                    y: .value("الخطوات", day.steps)
                )
                .foregroundStyle(day.steps >= goal
                                 ? AnyShapeStyle(Palette.stepsGradient)
                                 : AnyShapeStyle(Palette.distanceGradient.opacity(0.75)))
                .cornerRadius(6)
            }
            if goal > 0 {
                RuleMark(y: .value("الهدف", goal))
                    .foregroundStyle(Color.orange.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("الهدف")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let v = value.as(Int.self) {
                        Text(Fmt.int(v)).font(.caption2)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks { _ in
                AxisValueLabel().font(.caption2)
            }
        }
    }
}

// MARK: - شاشة الوزن

enum WeightRange: String, CaseIterable, Identifiable {
    case month = "30 يوماً"
    case quarter = "90 يوماً"
    case all = "الكل"
    var id: String { rawValue }
    var days: Double? {
        switch self {
        case .month: return 30
        case .quarter: return 90
        case .all: return nil
        }
    }
}

struct WeightView: View {
    @EnvironmentObject var store: AppStore
    @Binding var appearanceMode: String
    @State private var showingAdd = false
    @State private var editingEntry: WeightEntry? = nil
    @State private var range: WeightRange = .month

    private var rangedEntries: [WeightEntry] {
        let asc = store.sortedAscending
        guard let days = range.days else { return asc }
        let cutoff = Date().addingTimeInterval(-days * 86400)
        let filtered = asc.filter { $0.date >= cutoff }
        return filtered.isEmpty ? asc : filtered
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    AppHeader(title: "متابعة الوزن",
                              subtitle: "قياساتك وتقدمك نحو هدفك",
                              appearanceMode: $appearanceMode)

                    if store.entries.isEmpty {
                        Card {
                            VStack(spacing: 14) {
                                EmptyState(icon: "scalemass",
                                           title: "لا توجد قياسات بعد",
                                           message: "أضف أول قياس لوزنك لتبدأ رسم منحنى تقدمك وحساب مؤشر كتلة الجسم.",
                                           gradient: Palette.weightGradient)
                                addButton
                            }
                        }
                    } else {
                        summaryCard
                        chartCard
                        historyCard
                    }

                    RightsFooter()
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationBarHidden(true)
            .sheet(isPresented: $showingAdd) {
                WeightEntryEditor(entry: nil).environmentObject(store)
            }
            .sheet(item: $editingEntry) { entry in
                WeightEntryEditor(entry: entry).environmentObject(store)
            }
        }
    }

    private var addButton: some View {
        Button {
            showingAdd = true
        } label: {
            Label("إضافة قياس وزن", systemImage: "plus.circle.fill")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Palette.weightGradient))
        }
    }

    private var summaryCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Fmt.one(store.currentWeight ?? 0))
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.weightGradient)
                    Text("كغ").foregroundStyle(.secondary)
                    Spacer()
                    if let bmi = store.bmi {
                        let cat = HealthCalc.bmiCategory(bmi)
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("BMI \(Fmt.one(bmi))")
                                .font(.headline)
                            Text(cat.label)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(cat.color))
                        }
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()),
                                    GridItem(.flexible())], spacing: 10) {
                    miniStat(title: "عن البداية", change: store.changeSinceFirst)
                    miniStat(title: "عن أسبوع", change: store.changeSinceWeek)
                    miniStat(title: "عن شهر", change: store.changeSinceMonth)
                }

                if let avg = store.weeklyAverage {
                    Label("متوسط آخر 7 أيام: \(Fmt.one(avg)) كغ",
                          systemImage: "chart.line.uptrend.xyaxis")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if let remaining = store.remainingToTarget,
                   let prog = store.targetProgress {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("الهدف \(Fmt.one(store.targetWeightKg)) كغ")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(Int((prog * 100).rounded()))٪")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Palette.weightColor)
                        }
                        ProgressView(value: prog).tint(Palette.weightColor)
                        Text(remaining > 0
                             ? "المتبقي \(Fmt.one(remaining)) كغ"
                             : "وصلت إلى الهدف، أحسنت")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                addButton
            }
        }
    }

    @ViewBuilder
    func miniStat(title: String, change: Double?) -> some View {
        VStack(spacing: 3) {
            if let change = change {
                Text(Fmt.signedOne(change))
                    .font(.headline)
                    .foregroundStyle(change < 0 ? .green : (change > 0 ? .orange : .secondary))
            } else {
                Text("—").font(.headline).foregroundStyle(.secondary)
            }
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.tertiarySystemBackground)))
    }

    private var chartCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "تطور الوزن", icon: "chart.xyaxis.line",
                             color: Palette.weightColor)
                Picker("النطاق", selection: $range) {
                    ForEach(WeightRange.allCases) { r in
                        Text(r.rawValue).tag(r)
                    }
                }
                .pickerStyle(.segmented)

                if rangedEntries.count < 2 {
                    Text("أضف قياساً آخر ليظهر منحنى تطور وزنك.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                } else {
                    WeightChart(entries: rangedEntries,
                                target: store.targetWeightKg)
                        .frame(height: 220)
                }
            }
        }
    }

    private var historyCard: some View {
        Card(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle(title: "سجل القياسات", icon: "list.bullet",
                             color: Palette.weightColor)
                    .padding(16)
                List {
                    ForEach(store.entries) { entry in
                        Button {
                            editingEntry = entry
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle().fill(Palette.weightGradient.opacity(0.18))
                                        .frame(width: 42, height: 42)
                                    Image(systemName: "scalemass.fill")
                                        .foregroundStyle(Palette.weightColor)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(Fmt.one(entry.valueKg)) كغ")
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text("\(Fmt.shortDay(entry.date)) • \(Fmt.time(entry.date))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if !entry.note.isEmpty {
                                        Text(entry.note)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                if let delta = deltaFromPrevious(entry) {
                                    Text(Fmt.signedOne(delta))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(delta < 0 ? .green : .orange)
                                }
                                Image(systemName: "chevron.left")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .listRowBackground(Color.clear)
                    }
                    .onDelete { offsets in
                        store.delete(at: offsets)
                    }
                }
                .listStyle(.plain)
                .scrollDisabled(true)
                .frame(height: CGFloat(store.entries.count) * 68 + 8)
                Text("اسحب أي قياس لحذفه، واضغطه لتعديله.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
            }
        }
    }

    private func deltaFromPrevious(_ entry: WeightEntry) -> Double? {
        let asc = store.sortedAscending
        guard let idx = asc.firstIndex(where: { $0.id == entry.id }), idx > 0 else {
            return nil
        }
        return entry.valueKg - asc[idx - 1].valueKg
    }
}

// MARK: - رسم الوزن

struct WeightChart: View {
    let entries: [WeightEntry]
    let target: Double

    private var yDomain: ClosedRange<Double> {
        var values = entries.map(\.valueKg)
        if target > 0 { values.append(target) }
        let lo = (values.min() ?? 0) - 1
        let hi = (values.max() ?? 100) + 1
        return lo...max(hi, lo + 2)
    }

    var body: some View {
        Chart {
            ForEach(entries) { entry in
                AreaMark(
                    x: .value("التاريخ", entry.date),
                    yStart: .value("الحد الأدنى", yDomain.lowerBound),
                    yEnd: .value("الوزن", entry.valueKg)
                )
                .foregroundStyle(Palette.weightGradient.opacity(0.18))
                .interpolationMethod(.catmullRom)

                LineMark(
                    x: .value("التاريخ", entry.date),
                    y: .value("الوزن", entry.valueKg)
                )
                .foregroundStyle(Palette.weightGradient)
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                .interpolationMethod(.catmullRom)
                .symbol {
                    Circle()
                        .fill(Palette.weightColor)
                        .frame(width: 7, height: 7)
                }
            }
            if target > 0 {
                RuleMark(y: .value("الهدف", target))
                    .foregroundStyle(Color.green.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("الهدف \(Fmt.one(target))")
                            .font(.caption2)
                            .foregroundStyle(.green)
                    }
            }
        }
        .chartYScale(domain: yDomain)
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(Fmt.one(v)).font(.caption2)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisValueLabel(format: .dateTime.day().month())
                    .font(.caption2)
            }
        }
    }
}

// MARK: - محرر قياس الوزن

struct WeightEntryEditor: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    let entry: WeightEntry?

    @State private var valueText: String = ""
    @State private var date: Date = Date()
    @State private var note: String = ""
    @State private var errorText: String? = nil

    private var parsedValue: Double? {
        let normalized = valueText
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "٫", with: ".")
            .trimmingCharacters(in: .whitespaces)
        return Double(normalized)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("الوزن") {
                    HStack {
                        TextField("مثال: 78.5", text: $valueText)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        Text("كغ").foregroundStyle(.secondary)
                    }
                    if let errorText = errorText {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                Section("التاريخ والوقت") {
                    DatePicker("وقت القياس", selection: $date,
                               in: ...Date(),
                               displayedComponents: [.date, .hourAndMinute])
                }
                Section("ملاحظة اختيارية") {
                    TextField("مثال: بعد الاستيقاظ", text: $note)
                }
            }
            .navigationTitle(entry == nil ? "إضافة قياس" : "تعديل القياس")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إلغاء") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") { save() }
                        .font(.headline)
                }
            }
            .onAppear {
                if let entry = entry {
                    valueText = Fmt.one(entry.valueKg)
                    date = entry.date
                    note = entry.note
                } else if let current = store.currentWeight {
                    valueText = Fmt.one(current)
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func save() {
        guard let value = parsedValue, value >= 20, value <= 400 else {
            errorText = "أدخل وزناً صحيحاً بين 20 و400 كغ."
            return
        }
        if var existing = entry {
            existing.valueKg = value
            existing.date = date
            existing.note = note.trimmingCharacters(in: .whitespaces)
            store.update(existing)
        } else {
            store.add(WeightEntry(valueKg: value, date: date,
                                  note: note.trimmingCharacters(in: .whitespaces)))
        }
        dismiss()
    }
}

// MARK: - شاشة الإحصائيات

struct StatsView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var pedometer: PedometerManager
    @Binding var appearanceMode: String

    private var goalDays: Int {
        pedometer.lastDays.filter { $0.steps >= store.stepGoal }.count
    }

    private var weekDistanceKm: Double {
        pedometer.lastDays.map(\.distanceMeters).reduce(0, +) / 1000
    }

    private var weekCalories: Int {
        HealthCalc.walkingCalories(
            distanceMeters: pedometer.lastDays.map(\.distanceMeters).reduce(0, +),
            steps: pedometer.weekTotal,
            weightKg: store.currentWeight)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                AppHeader(title: "الإحصائيات",
                          subtitle: "أرقامك خلال آخر 7 أيام",
                          appearanceMode: $appearanceMode)

                if !pedometer.isAvailable {
                    Card {
                        EmptyState(icon: "chart.bar",
                                   title: "لا توجد بيانات خطوات",
                                   message: "هذا الجهاز لا يدعم عدّ الخطوات بحساس الحركة.")
                    }
                } else if pedometer.authorization == .denied
                            || pedometer.authorization == .restricted {
                    Card {
                        VStack(spacing: 12) {
                            EmptyState(icon: "lock.shield",
                                       title: "إذن الحركة مطلوب",
                                       message: "فعّل إذن «الحركة واللياقة» من الإعدادات لتظهر إحصائيات خطواتك.")
                            Button {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                Text("فتح الإعدادات")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(RoundedRectangle(cornerRadius: 14).fill(Palette.stepsGradient))
                            }
                        }
                    }
                } else {
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(title: "خطوات آخر 7 أيام", icon: "chart.bar.fill")
                            if pedometer.lastDays.isEmpty {
                                Text("جارٍ تحميل البيانات…")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            } else {
                                WeekStepsChart(days: pedometer.lastDays, goal: store.stepGoal)
                                    .frame(height: 210)
                            }
                        }
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        StatTile(icon: "sum",
                                 title: "مجموع الأسبوع",
                                 value: Fmt.int(pedometer.weekTotal),
                                 unit: "خطوة",
                                 gradient: Palette.stepsGradient)
                        StatTile(icon: "chart.line.uptrend.xyaxis",
                                 title: "المتوسط اليومي",
                                 value: Fmt.int(pedometer.weekAverage),
                                 unit: "خطوة",
                                 gradient: Palette.distanceGradient)
                        StatTile(icon: "trophy.fill",
                                 title: "أفضل يوم",
                                 value: Fmt.int(pedometer.bestDay?.steps ?? 0),
                                 unit: pedometer.bestDay.map { Fmt.dayLabel($0.date) } ?? "خطوة",
                                 gradient: Palette.floorsGradient)
                        StatTile(icon: "flame.fill",
                                 title: "سعرات الأسبوع",
                                 value: Fmt.int(weekCalories),
                                 unit: "سعرة",
                                 gradient: Palette.caloriesGradient)
                        StatTile(icon: "point.topleft.down.curvedto.point.bottomright.up",
                                 title: "مسافة الأسبوع",
                                 value: Fmt.one(weekDistanceKm),
                                 unit: "كم",
                                 gradient: Palette.distanceGradient)
                        StatTile(icon: "target",
                                 title: "أيام تحقيق الهدف",
                                 value: Fmt.int(goalDays),
                                 unit: "من 7 أيام",
                                 gradient: Palette.weightGradient)
                    }

                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle(title: "سلسلة الهدف", icon: "flame.circle.fill",
                                         color: .orange)
                            let streak = pedometer.streak(goal: store.stepGoal)
                            Text(streak > 0
                                 ? "حققت هدفك \(Fmt.int(streak)) \(streak == 1 ? "يوم" : "أيام") متتالية. واصل."
                                 : "حقق هدف اليوم لتبدأ سلسلة جديدة.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if pedometer.previousWeekAvailable {
                                Divider()
                                let diff = pedometer.weekTotal - pedometer.previousWeekTotal
                                HStack(spacing: 6) {
                                    Image(systemName: diff >= 0 ? "arrow.up.right" : "arrow.down.right")
                                        .foregroundStyle(diff >= 0 ? .green : .orange)
                                    Text("مقارنة بالأسبوع الماضي: \(diff >= 0 ? "+" : "−")\(Fmt.int(abs(diff))) خطوة")
                                        .font(.subheadline)
                                }
                            } else {
                                Text("بيانات الأسبوع الماضي غير متاحة من النظام بعد؛ تظهر المقارنة مع مرور الأيام.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                // ملخص الوزن
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "ملخص الوزن", icon: "scalemass.fill",
                                     color: Palette.weightColor)
                        if store.entries.isEmpty {
                            Text("لا توجد قياسات وزن بعد. أضف قياساً من تبويب الوزن.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            if store.sortedAscending.count >= 2 {
                                WeightChart(entries: store.sortedAscending,
                                            target: store.targetWeightKg)
                                    .frame(height: 190)
                            }
                            HStack {
                                statPair(title: "الحالي",
                                         value: store.currentWeight.map { "\(Fmt.one($0)) كغ" } ?? "—")
                                Spacer()
                                statPair(title: "منذ البداية",
                                         value: store.changeSinceFirst.map { "\(Fmt.signedOne($0)) كغ" } ?? "—")
                                Spacer()
                                statPair(title: "عدد القياسات",
                                         value: Fmt.int(store.entries.count))
                            }
                        }
                    }
                }

                RightsFooter()
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }

    @ViewBuilder
    func statPair(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - شاشة الإعدادات

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @Binding var appearanceMode: String
    @State private var showingDeleteConfirm = false
    @State private var reminderTime: Date = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section("هدف الخطوات اليومي") {
                    HStack {
                        Image(systemName: "figure.walk")
                            .foregroundStyle(Palette.stepsColor)
                        Text("\(Fmt.int(store.stepGoal)) خطوة")
                            .font(.headline)
                        Spacer()
                    }
                    Slider(value: Binding(
                        get: { Double(store.stepGoal) },
                        set: { store.stepGoal = Int(($0 / 500).rounded()) * 500 }
                    ), in: 2000...20000, step: 500)
                    .tint(Palette.stepsColor)
                    Stepper("تعديل دقيق", value: $store.stepGoal,
                            in: 1000...30000, step: 100)
                }

                Section("بيانات الجسم") {
                    HStack {
                        Text("الطول")
                        Spacer()
                        Text("\(Fmt.int(Int(store.heightCm))) سم")
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $store.heightCm, in: 120...220, step: 1)
                        .tint(Palette.weightColor)
                    HStack {
                        Text("الوزن المستهدف")
                        Spacer()
                        Text(store.targetWeightKg > 0
                             ? "\(Fmt.one(store.targetWeightKg)) كغ" : "غير محدد")
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $store.targetWeightKg, in: 0...150, step: 0.5)
                        .tint(Palette.weightColor)
                    Picker("الجنس", selection: $store.gender) {
                        Text("ذكر").tag("ذكر")
                        Text("أنثى").tag("أنثى")
                    }
                    Stepper("العمر: \(Fmt.int(store.age)) سنة",
                            value: $store.age, in: 10...100)
                    Text("الطول يستخدم لحساب مؤشر كتلة الجسم، والوزن الحالي لحساب السعرات التقديرية.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("تذكير قياس الوزن") {
                    Toggle("تذكير يومي", isOn: $store.reminderEnabled)
                        .onChange(of: store.reminderEnabled) { _ in
                            store.applyReminder()
                        }
                    if store.reminderEnabled {
                        DatePicker("وقت التذكير", selection: $reminderTime,
                                   displayedComponents: .hourAndMinute)
                            .onChange(of: reminderTime) { newValue in
                                let comps = Calendar.current.dateComponents(
                                    [.hour, .minute], from: newValue)
                                store.reminderHour = comps.hour ?? 8
                                store.reminderMinute = comps.minute ?? 0
                                store.applyReminder()
                            }
                    }
                }

                Section("المظهر") {
                    Picker("الوضع", selection: $appearanceMode) {
                        Label("نهاري", systemImage: "sun.max.fill").tag("light")
                        Label("ليلي", systemImage: "moon.fill").tag("dark")
                    }
                    .pickerStyle(.segmented)
                }

                Section("البيانات") {
                    Button(role: .destructive) {
                        showingDeleteConfirm = true
                    } label: {
                        Label("مسح كل قياسات الوزن", systemImage: "trash")
                    }
                    .disabled(store.entries.isEmpty)
                }

                Section {
                    RightsFooter()
                        .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("الإعدادات")
            .onAppear {
                var comps = DateComponents()
                comps.hour = store.reminderHour
                comps.minute = store.reminderMinute
                reminderTime = Calendar.current.date(from: comps) ?? Date()
            }
            .confirmationDialog("مسح كل قياسات الوزن؟",
                                isPresented: $showingDeleteConfirm,
                                titleVisibility: .visible) {
                Button("مسح الكل", role: .destructive) {
                    store.deleteAll()
                }
                Button("إلغاء", role: .cancel) {}
            } message: {
                Text("سيتم حذف سجل الوزن بالكامل ولا يمكن التراجع.")
            }
        }
    }
}
