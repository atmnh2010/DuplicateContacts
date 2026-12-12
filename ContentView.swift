import SwiftUI
import CoreBluetooth
import UIKit

// MARK: - نماذج العرض

struct DiscoveredDevice: Identifiable, Equatable {
    let id: UUID
    var name: String
    var rssi: Int

    var isLikelyEdiag: Bool {
        let n = name.lowercased()
        return n.contains("ediag") || n.contains("thinkdiag")
            || n.contains("kingbolen") || n.contains("obd")
    }

    var shortID: String {
        String(id.uuidString.prefix(8))
    }
}

struct CharacteristicInfo: Identifiable {
    let id: String
    let propertiesText: String
    let valueHex: String?
    let valueText: String?
    let descriptorUUIDs: [String]
    let isNotifying: Bool
}

struct ServiceInfo: Identifiable {
    let id: String
    let characteristics: [CharacteristicInfo]
}

// MARK: - مدير البلوتوث (فحص وقراءة فقط)
//
// حدّ الأمان في هذه المرحلة: لا توجد أي كتابة على أي خاصية،
// ولا يُرسل أي أمر إلى الجهاز أو السيارة. العمليات الوحيدة هي:
// المسح، الاتصال، اكتشاف الخدمات/الخصائص/الواصفات، قراءة القيم
// القابلة للقراءة، والاشتراك في الإشعارات لعرض ما يرسله الجهاز تلقائياً.

final class BluetoothManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {

    @Published private(set) var bluetoothStateText: String = "جارٍ التحقق من البلوتوث…"
    @Published private(set) var isBluetoothReady: Bool = false
    @Published private(set) var isScanning: Bool = false
    @Published private(set) var devices: [DiscoveredDevice] = []
    @Published private(set) var connectedDeviceName: String? = nil
    @Published private(set) var isConnecting: Bool = false
    @Published private(set) var services: [ServiceInfo] = []
    @Published private(set) var logLines: [String] = []

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var scanTimer: Timer?

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
        log("بدء التطبيق — مرحلة فحص وقراءة فقط، لن يُرسل أي أمر إلى الجهاز أو السيارة.")
    }

    deinit {
        scanTimer?.invalidate()
    }

    var logText: String {
        logLines.joined(separator: "\n")
    }

    func log(_ message: String) {
        let stamp = Self.timeFormatter.string(from: Date())
        logLines.append("[\(stamp)] \(message)")
    }

    func clearLog() {
        logLines.removeAll()
        log("تم مسح السجل.")
    }

    // MARK: المسح

    func startScan() {
        guard isBluetoothReady else {
            log("لا يمكن بدء البحث: \(bluetoothStateText)")
            return
        }
        devices.removeAll()
        peripherals.removeAll()
        isScanning = true
        // مسح بدون فلتر خدمات، لأن الجهاز قد لا يعلن خدمات قياسية.
        central.scanForPeripherals(withServices: nil, options: nil)
        log("بدأ البحث عن الأجهزة القريبة (بدون فلتر خدمات)…")
        scanTimer?.invalidate()
        scanTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in
            self?.stopScan(reason: "انتهت مهلة البحث (20 ثانية).")
        }
    }

    func stopScan(reason: String? = nil) {
        guard isScanning else { return }
        central.stopScan()
        isScanning = false
        scanTimer?.invalidate()
        scanTimer = nil
        log(reason ?? "أُوقف البحث. وُجد \(devices.count) جهازاً.")
    }

    // MARK: الاتصال

    func connect(to device: DiscoveredDevice) {
        guard let peripheral = peripherals[device.id] else {
            log("تعذّر الاتصال: الجهاز لم يعد متاحاً، أعد البحث.")
            return
        }
        stopScan(reason: "أُوقف البحث للاتصال بـ \(device.name).")
        if let current = connectedPeripheral, current.identifier != peripheral.identifier {
            central.cancelPeripheralConnection(current)
        }
        connectedPeripheral = peripheral
        peripheral.delegate = self
        isConnecting = true
        services = []
        log("جارٍ الاتصال بـ \(device.name) (\(device.shortID))…")
        central.connect(peripheral, options: nil)
    }

    func disconnect() {
        guard let peripheral = connectedPeripheral else { return }
        log("جارٍ قطع الاتصال بـ \(peripheral.name ?? "الجهاز")…")
        central.cancelPeripheralConnection(peripheral)
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            isBluetoothReady = true
            bluetoothStateText = "البلوتوث جاهز"
            log("البلوتوث جاهز.")
        case .poweredOff:
            isBluetoothReady = false
            bluetoothStateText = "البلوتوث مطفأ — شغّله من الإعدادات ثم ارجع للتطبيق"
            log("البلوتوث مطفأ.")
            stopScan()
        case .unauthorized:
            isBluetoothReady = false
            bluetoothStateText = "لا يوجد إذن بلوتوث — فعّله من الإعدادات > الخصوصية > البلوتوث"
            log("إذن البلوتوث غير ممنوح.")
        case .unsupported:
            isBluetoothReady = false
            bluetoothStateText = "هذا الجهاز لا يدعم البلوتوث منخفض الطاقة"
            log("البلوتوث منخفض الطاقة غير مدعوم على هذا الجهاز.")
        case .resetting:
            isBluetoothReady = false
            bluetoothStateText = "البلوتوث يعيد التشغيل، انتظر لحظة…"
        case .unknown:
            isBluetoothReady = false
            bluetoothStateText = "جارٍ التحقق من البلوتوث…"
        @unknown default:
            isBluetoothReady = false
            bluetoothStateText = "حالة بلوتوث غير معروفة"
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        peripherals[peripheral.identifier] = peripheral
        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = peripheral.name ?? advertisedName ?? "جهاز بدون اسم"
        let device = DiscoveredDevice(id: peripheral.identifier, name: name, rssi: RSSI.intValue)
        if let index = devices.firstIndex(where: { $0.id == device.id }) {
            devices[index] = device
        } else {
            devices.append(device)
            if device.isLikelyEdiag {
                log("وُجد جهاز محتمل: \(name) — قوة الإشارة \(RSSI.intValue) dBm")
            }
        }
        devices.sort {
            if $0.isLikelyEdiag != $1.isLikelyEdiag { return $0.isLikelyEdiag }
            return $0.rssi > $1.rssi
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        isConnecting = false
        connectedDeviceName = peripheral.name ?? "جهاز متصل"
        log("تم الاتصال بـ \(connectedDeviceName ?? "الجهاز"). جارٍ اكتشاف الخدمات…")
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager,
                        didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        isConnecting = false
        connectedPeripheral = nil
        connectedDeviceName = nil
        log("فشل الاتصال: \(error?.localizedDescription ?? "سبب غير معروف")")
    }

    func centralManager(_ central: CBCentralManager,
                        didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        isConnecting = false
        if connectedPeripheral?.identifier == peripheral.identifier {
            connectedPeripheral = nil
            connectedDeviceName = nil
            services = []
        }
        if let error {
            log("انقطع الاتصال: \(error.localizedDescription)")
        } else {
            log("انقطع الاتصال بالجهاز.")
        }
    }

    // MARK: CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            log("خطأ في اكتشاف الخدمات: \(error.localizedDescription)")
            return
        }
        let found = peripheral.services ?? []
        log("وُجدت \(found.count) خدمة. جارٍ اكتشاف الخصائص…")
        for service in found {
            log("خدمة: \(service.uuid.uuidString)")
            peripheral.discoverCharacteristics(nil, for: service)
        }
        rebuildServices()
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        if let error {
            log("خطأ في خصائص الخدمة \(service.uuid.uuidString): \(error.localizedDescription)")
            return
        }
        for characteristic in service.characteristics ?? [] {
            log("خاصية \(characteristic.uuid.uuidString) — \(Self.propertiesText(characteristic.properties))")
            peripheral.discoverDescriptors(for: characteristic)
            // قراءة فقط: نقرأ القيم القابلة للقراءة ونشترك في الإشعارات، ولا نكتب أبداً.
            if characteristic.properties.contains(.read) {
                peripheral.readValue(for: characteristic)
            }
            if characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
                peripheral.setNotifyValue(true, for: characteristic)
            }
        }
        rebuildServices()
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverDescriptorsFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let error {
            log("خطأ في واصفات \(characteristic.uuid.uuidString): \(error.localizedDescription)")
            return
        }
        let descriptors = characteristic.descriptors ?? []
        if !descriptors.isEmpty {
            log("واصفات \(characteristic.uuid.uuidString): \(descriptors.map { $0.uuid.uuidString }.joined(separator: ", "))")
        }
        rebuildServices()
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let error {
            log("خطأ في قراءة \(characteristic.uuid.uuidString): \(error.localizedDescription)")
            return
        }
        if let value = characteristic.value, !value.isEmpty {
            let hex = Self.hexString(value)
            if let text = Self.printableText(value) {
                log("قيمة \(characteristic.uuid.uuidString): \(hex)  |  نص: \(text)")
            } else {
                log("قيمة \(characteristic.uuid.uuidString): \(hex)")
            }
        } else {
            log("قيمة \(characteristic.uuid.uuidString): فارغة")
        }
        rebuildServices()
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let error {
            log("تعذّر الاشتراك في إشعارات \(characteristic.uuid.uuidString): \(error.localizedDescription)")
        } else if characteristic.isNotifying {
            log("تم الاشتراك في إشعارات \(characteristic.uuid.uuidString) — سنعرض ما يرسله الجهاز تلقائياً فقط.")
        }
        rebuildServices()
    }

    // MARK: بناء شجرة الخدمات للعرض

    private func rebuildServices() {
        guard let peripheral = connectedPeripheral else {
            services = []
            return
        }
        services = (peripheral.services ?? []).map { service in
            ServiceInfo(
                id: service.uuid.uuidString,
                characteristics: (service.characteristics ?? []).map { characteristic in
                    CharacteristicInfo(
                        id: characteristic.uuid.uuidString,
                        propertiesText: Self.propertiesText(characteristic.properties),
                        valueHex: characteristic.value.map { Self.hexString($0) },
                        valueText: characteristic.value.flatMap { Self.printableText($0) },
                        descriptorUUIDs: (characteristic.descriptors ?? []).map { $0.uuid.uuidString },
                        isNotifying: characteristic.isNotifying
                    )
                }
            )
        }
    }

    // MARK: مساعدات

    static func propertiesText(_ properties: CBCharacteristicProperties) -> String {
        var parts: [String] = []
        if properties.contains(.read) { parts.append("read") }
        if properties.contains(.write) { parts.append("write") }
        if properties.contains(.writeWithoutResponse) { parts.append("writeNoResp") }
        if properties.contains(.notify) { parts.append("notify") }
        if properties.contains(.indicate) { parts.append("indicate") }
        if properties.contains(.broadcast) { parts.append("broadcast") }
        if properties.contains(.authenticatedSignedWrites) { parts.append("signedWrite") }
        if properties.contains(.extendedProperties) { parts.append("extended") }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    static func hexString(_ data: Data) -> String {
        data.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    static func printableText(_ data: Data) -> String? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let printable = text.unicodeScalars.allSatisfy {
            !CharacterSet.controlCharacters.contains($0) || $0 == "\n" || $0 == "\r" || $0 == "\t"
        }
        return printable && !text.isEmpty ? text : nil
    }
}

// MARK: - الواجهة

struct ContentView: View {
    @StateObject private var manager = BluetoothManager()
    @AppStorage("appearanceMode") private var appearanceMode: String = "dark"
    @AppStorage("ediagEmail") private var ediagEmail: String = ""
    @State private var showAllDevices: Bool = false
    @State private var copiedLog: Bool = false

    private var visibleDevices: [DiscoveredDevice] {
        showAllDevices ? manager.devices : manager.devices.filter { $0.isLikelyEdiag }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                safetyBanner
                connectionCard
                devicesCard
                if manager.connectedDeviceName != nil {
                    servicesCard
                }
                featuresCard
                accountCard
                logCard
                Text("الحقوق محفوظة أبوتركي")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
            .padding(16)
        }
        .preferredColorScheme(appearanceMode == "dark" ? .dark : .light)
    }

    // MARK: الترويسة

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("تفعيل H9")
                    .font(.largeTitle.bold())
                Text("هافال H9 2026 · EDIAG Plus · مرحلة فحص 0.1")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                appearanceMode = appearanceMode == "dark" ? "light" : "dark"
            } label: {
                Image(systemName: appearanceMode == "dark" ? "sun.max.fill" : "moon.fill")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .background(Color.secondary.opacity(0.15))
                    .clipShape(Circle())
            }
            .accessibilityLabel(appearanceMode == "dark" ? "الوضع النهاري" : "الوضع الليلي")
        }
    }

    private var safetyBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "shield.lefthalf.filled")
                .foregroundStyle(.green)
            Text("تنبيه أمان: هذه المرحلة قراءة فقط، ولا تكتب شيئاً على الجهاز أو السيارة ولا ترسل أي أوامر. جرّبها والسيارة متوقفة.")
                .font(.subheadline)
            Spacer()
        }
        .padding(12)
        .background(Color.green.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: الاتصال والأجهزة

    private var connectionCard: some View {
        card(title: "حالة الاتصال", icon: "antenna.radiowaves.left.and.right") {
            HStack(spacing: 8) {
                Circle()
                    .fill(manager.connectedDeviceName != nil ? Color.green : (manager.isBluetoothReady ? Color.orange : Color.red))
                    .frame(width: 12, height: 12)
                Text(connectionStatusText)
                    .font(.headline)
                Spacer()
            }
            Text(manager.bluetoothStateText)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                if manager.isScanning {
                    Button(role: .destructive) {
                        manager.stopScan()
                    } label: {
                        Label("إيقاف البحث", systemImage: "stop.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button {
                        manager.startScan()
                    } label: {
                        Label("بحث عن EDIAG Plus", systemImage: "magnifyingglass")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!manager.isBluetoothReady)
                }

                if manager.connectedDeviceName != nil {
                    Button(role: .destructive) {
                        manager.disconnect()
                    } label: {
                        Label("قطع الاتصال", systemImage: "xmark.circle")
                    }
                    .buttonStyle(.bordered)
                }
            }

            if manager.isScanning {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("جارٍ البحث… تأكد أن الجهاز مركّب في منفذ OBD والسيارة على وضع التشغيل (ACC) على الأقل.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var connectionStatusText: String {
        if let name = manager.connectedDeviceName {
            return "متصل بـ \(name)"
        }
        if manager.isConnecting {
            return "جارٍ الاتصال…"
        }
        return "غير متصل"
    }

    private var devicesCard: some View {
        card(title: "الأجهزة المكتشفة", icon: "list.bullet") {
            Toggle("إظهار كل الأجهزة القريبة", isOn: $showAllDevices)
                .font(.subheadline)

            if visibleDevices.isEmpty {
                Text(manager.devices.isEmpty
                     ? "لا أجهزة بعد. اضغط «بحث عن EDIAG Plus» والجهاز مركّب في السيارة."
                     : "لا جهاز يطابق أسماء EDIAG/ThinkDiag/Kingbolen/OBD. فعّل «إظهار كل الأجهزة» لعرض البقية.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(visibleDevices) { device in
                    Button {
                        manager.connect(to: device)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: device.isLikelyEdiag ? "checkmark.seal.fill" : "dot.radiowaves.left.and.right")
                                .foregroundStyle(device.isLikelyEdiag ? Color.green : Color.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.name)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("المعرّف \(device.shortID) · الإشارة \(device.rssi) dBm\(device.isLikelyEdiag ? " · محتمل أنه EDIAG" : "")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.left")
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if device.id != visibleDevices.last?.id {
                        Divider()
                    }
                }
            }
        }
    }

    // MARK: الخدمات والخصائص

    private var servicesCard: some View {
        card(title: "خدمات الجهاز وخصائصه", icon: "square.stack.3d.up") {
            if manager.services.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("جارٍ اكتشاف الخدمات…")
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(manager.services) { service in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("خدمة \(service.id)")
                            .font(.subheadline.bold())
                            .textSelection(.enabled)
                        if service.characteristics.isEmpty {
                            Text("لا خصائص مكتشفة بعد")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(service.characteristics) { characteristic in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(characteristic.id)
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                                Text("الخصائص: \(characteristic.propertiesText)\(characteristic.isNotifying ? " · الإشعارات مفعّلة" : "")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let hex = characteristic.valueHex {
                                    Text("القيمة: \(hex)")
                                        .font(.caption.monospaced())
                                        .textSelection(.enabled)
                                }
                                if let text = characteristic.valueText {
                                    Text("نصاً: \(text)")
                                        .font(.caption)
                                        .textSelection(.enabled)
                                }
                                if !characteristic.descriptorUUIDs.isEmpty {
                                    Text("الواصفات: \(characteristic.descriptorUUIDs.joined(separator: ", "))")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.secondary.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    if service.id != manager.services.last?.id {
                        Divider()
                    }
                }
            }
        }
    }

    // MARK: المميزات (معطّلة في هذه المرحلة)

    private var featuresCard: some View {
        card(title: "المميزات", icon: "sparkles") {
            featureButton(title: "تفعيل الدخول الذكي", icon: "key.fill")
            featureButton(title: "تفعيل الوايفاي", icon: "wifi")
            featureButton(title: "التوجيه على شاشة العداد", icon: "map.fill")
            Text("هذه الأزرار معطّلة في مرحلة الفحص. ستُفعّل بعد معرفة قيم إعدادات وحدتي HUT وCEM وبروتوكول اتصال الجهاز، ولن تُنفّذ أي كتابة قبل التأكد والنسخ الاحتياطي.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func featureButton(title: String, icon: String) -> some View {
        Button {
            // معطّل عمداً في مرحلة الفحص — لا تنفيذ هنا.
        } label: {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(true)
    }

    // MARK: حساب Ediag

    private var accountCard: some View {
        card(title: "حساب Ediag", icon: "person.crop.circle") {
            TextField("البريد الإلكتروني لحساب Ediag", text: $ediagEmail)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(10)
                .background(Color.secondary.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            Text("يُحفظ البريد على هذا الجهاز فقط لتذكّره لاحقاً. تسجيل الدخول الفعلي إلى خادم Thinkcar غير متاح في هذه المرحلة، ولا تُرسل أي بيانات إلى أي جهة، ولا نطلب كلمة المرور ولا نخزّنها.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: السجل

    private var logCard: some View {
        card(title: "سجل الفحص", icon: "doc.text") {
            Text("أرسل هذا السجل بعد تجربة الاتصال بالجهاز، فهو يبيّن الخدمات والخصائص التي يعرضها.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            ScrollView {
                Text(manager.logText.isEmpty ? "السجل فارغ" : manager.logText)
                    .font(.caption.monospaced())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(height: 220)
            .padding(8)
            .background(Color.secondary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            HStack(spacing: 10) {
                ShareLink(item: manager.logText) {
                    Label("مشاركة السجل", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    UIPasteboard.general.string = manager.logText
                    copiedLog = true
                } label: {
                    Label(copiedLog ? "تم النسخ" : "نسخ", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)

                Button(role: .destructive) {
                    manager.clearLog()
                    copiedLog = false
                } label: {
                    Label("مسح", systemImage: "trash")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: بطاقة عامة

    private func card<Content: View>(title: String, icon: String,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon)
                .font(.headline)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}
