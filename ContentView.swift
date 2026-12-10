import SwiftUI
import Foundation
import Contacts
import UIKit

// التطبيق الجديد: النماذج ومدير جهات الاتصال والواجهة في ملف واحد لتسهيل الرفع.

/// نسخة مبسّطة وآمنة للعرض من جهة اتصال واحدة.
struct ContactItem: Identifiable, Hashable {
    let id: String               // CNContact.identifier
    let givenName: String
    let familyName: String
    let organizationName: String
    let jobTitle: String
    let phones: [String]
    let emails: [String]
    /// درجة اكتمال البيانات: كلما زادت كانت الجهة أنسب للاحتفاظ بها.
    let completenessScore: Int

    var fullName: String {
        let name = [givenName, familyName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if !name.isEmpty { return name }
        if !organizationName.isEmpty { return organizationName }
        return "بدون اسم"
    }

    var initials: String {
        let parts = fullName.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first }.map(String.init).joined()
        return letters.isEmpty ? "؟" : letters
    }

    var subtitle: String {
        var bits: [String] = []
        if !organizationName.isEmpty { bits.append(organizationName) }
        if !jobTitle.isEmpty { bits.append(jobTitle) }
        return bits.joined(separator: " • ")
    }
}

/// سبب اعتبار مجموعة ما مكررة.
enum DuplicateReason: String, CaseIterable {
    case phone = "نفس رقم الهاتف"
    case email = "نفس البريد الإلكتروني"
    case name  = "نفس الاسم"
}

/// مجموعة جهات اتصال يُعتقد أنها لنفس الشخص.
struct DuplicateGroup: Identifiable {
    let id: String
    let reasons: [DuplicateReason]
    let contacts: [ContactItem]   // مرتبة من الأكمل بيانات إلى الأقل

    var reasonText: String {
        reasons.map(\.rawValue).joined(separator: " + ")
    }

    /// الاختيار التلقائي الذكي: الجهة الأكمل بيانات.
    var suggestedKeepID: String? { contacts.first?.id }
}

/// مسؤول عن إذن جهات الاتصال وجلبها واكتشاف المكرر وحذفه.
/// كل الحذف يمر بتأكيد صريح من المستخدم في الواجهة قبل استدعاء `deleteSelectedDuplicates()`.
@MainActor
final class ContactsManager: ObservableObject {

    @Published private(set) var authorizationStatus: CNAuthorizationStatus =
        CNContactStore.authorizationStatus(for: .contacts)
    @Published private(set) var contacts: [ContactItem] = []
    @Published private(set) var duplicateGroups: [DuplicateGroup] = []
    /// لكل مجموعة: معرّف الجهة التي اختار المستخدم الاحتفاظ بها.
    @Published var keepSelection: [String: String] = [:]
    @Published private(set) var isLoading = false
    @Published private(set) var isDeleting = false
    @Published var errorMessage: String?

    private let store = CNContactStore()

    var totalCount: Int { contacts.count }
    var duplicateGroupCount: Int { duplicateGroups.count }

    /// عدد الجهات التي ستُحذف فعلياً حسب الاختيارات الحالية.
    var deletableCount: Int {
        duplicateGroups.reduce(0) { sum, group in
            sum + max(group.contacts.count - 1, 0)
        }
    }

    var isAuthorized: Bool {
        authorizationStatus == .authorized
    }

    // MARK: - دورة الحياة والإذن

    func start() async {
        authorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
        switch authorizationStatus {
        case .authorized:
            await loadContacts()
        case .notDetermined:
            await requestAccess()
        case .denied, .restricted:
            break // الواجهة تعرض حالة الرفض مع زر لفتح الإعدادات
        @unknown default:
            break
        }
    }

    func requestAccess() async {
        let granted: Bool = await withCheckedContinuation { continuation in
            store.requestAccess(for: .contacts) { granted, _ in
                continuation.resume(returning: granted)
            }
        }
        authorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
        if granted {
            await loadContacts()
        }
    }

    // MARK: - الجلب

    func loadContacts() async {
        guard isAuthorized else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            let fetched = try await Task.detached(priority: .userInitiated) {
                try Self.fetchAll()
            }.value
            contacts = fetched.sorted {
                $0.fullName.localizedCompare($1.fullName) == .orderedAscending
            }
            duplicateGroups = Self.detectDuplicates(in: contacts)
            // اختيار تلقائي ذكي: الاحتفاظ بالأكمل بيانات في كل مجموعة،
            // مع الحفاظ على أي اختيار يدوي سابق ما زال صالحاً.
            var selection: [String: String] = [:]
            for group in duplicateGroups {
                if let previous = keepSelection[group.id],
                   group.contacts.contains(where: { $0.id == previous }) {
                    selection[group.id] = previous
                } else if let suggested = group.suggestedKeepID {
                    selection[group.id] = suggested
                }
            }
            keepSelection = selection
        } catch {
            errorMessage = "تعذّر قراءة جهات الاتصال: \(error.localizedDescription)"
        }
    }

    private nonisolated static func fetchAll() throws -> [ContactItem] {
        let store = CNContactStore()
        let fetchKeys: [CNKeyDescriptor] = [
            CNContactIdentifierKey as CNKeyDescriptor,
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactOrganizationNameKey as CNKeyDescriptor,
            CNContactJobTitleKey as CNKeyDescriptor,
            CNContactDepartmentNameKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor,
            CNContactBirthdayKey as CNKeyDescriptor,
            CNContactPostalAddressesKey as CNKeyDescriptor,
            CNContactUrlAddressesKey as CNKeyDescriptor,
            CNContactImageDataAvailableKey as CNKeyDescriptor
        ]
        let request = CNContactFetchRequest(keysToFetch: fetchKeys)
        request.unifyResults = true
        request.sortOrder = .givenName
        var result: [ContactItem] = []
        try store.enumerateContacts(with: request) { contact, _ in
            result.append(makeItem(from: contact))
        }
        return result
    }

    private nonisolated static func makeItem(from contact: CNContact) -> ContactItem {
        let phones = contact.phoneNumbers.map { $0.value.stringValue }
        let emails = contact.emailAddresses.map { $0.value as String }

        // درجة الاكتمال: الاسم والهاتف والبريد أهم، ثم بقية التفاصيل.
        var score = 0
        if !contact.givenName.isEmpty { score += 3 }
        if !contact.familyName.isEmpty { score += 3 }
        score += phones.count * 4
        score += emails.count * 3
        if !contact.organizationName.isEmpty { score += 2 }
        if !contact.jobTitle.isEmpty { score += 1 }
        if !contact.departmentName.isEmpty { score += 1 }
        if contact.birthday != nil { score += 1 }
        score += contact.postalAddresses.count * 2
        score += contact.urlAddresses.count
        if contact.imageDataAvailable { score += 2 }

        return ContactItem(
            id: contact.identifier,
            givenName: contact.givenName,
            familyName: contact.familyName,
            organizationName: contact.organizationName,
            jobTitle: contact.jobTitle,
            phones: phones,
            emails: emails,
            completenessScore: score
        )
    }

    // MARK: - اكتشاف المكرر

    /// تطبيع رقم الهاتف للمقارنة:
    /// إزالة كل ما عدا الأرقام، ثم إسقاط بادئات الاتصال الدولي الشائعة
    /// (00 / +966 / 966) والصفر المحلي، فيتساوى "+966 5x…" مع "05x…".
    nonisolated static func normalizePhone(_ raw: String) -> String {
        var digits = raw.filter { $0.isNumber }
        // تحويل الأرقام العربية المشرقية (٠١٢٣…) إلى أرقام لاتينية.
        digits = String(digits.map { ch -> Character in
            if let value = ch.wholeNumberValue, ch.isNumber {
                return Character(String(value))
            }
            return ch
        })
        if digits.hasPrefix("00") { digits = String(digits.dropFirst(2)) }
        if digits.hasPrefix("966"), digits.count > 9 {
            digits = String(digits.dropFirst(3))
        }
        if digits.hasPrefix("0") { digits = String(digits.dropFirst()) }
        return digits
    }

    nonisolated static func normalizeEmail(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    nonisolated static func normalizeName(_ raw: String) -> String {
        let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                 locale: Locale(identifier: "ar"))
        return folded
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// تجميع المكرر بثلاث طرق (هاتف/بريد/اسم) مع دمج المجموعات المتداخلة
    /// عبر Union-Find، فلا تظهر الجهة الواحدة في أكثر من مجموعة.
    nonisolated static func detectDuplicates(in contacts: [ContactItem]) -> [DuplicateGroup] {
        guard contacts.count > 1 else { return [] }

        var parent = Array(0..<contacts.count)
        func find(_ x: Int) -> Int {
            var root = x
            while parent[root] != root { root = parent[root] }
            var node = x
            while parent[node] != root {
                let next = parent[node]
                parent[node] = root
                node = next
            }
            return root
        }
        func union(_ a: Int, _ b: Int) {
            let ra = find(a), rb = find(b)
            if ra != rb { parent[rb] = ra }
        }

        // فهارس المفاتيح -> أرقام الجهات، وسبب كل مفتاح.
        var keyOwners: [String: [Int]] = [:]
        var keyReason: [String: DuplicateReason] = [:]

        for (index, contact) in contacts.enumerated() {
            for phone in contact.phones {
                let key = normalizePhone(phone)
                guard key.count >= 7 else { continue }
                keyOwners["p:\(key)", default: []].append(index)
                keyReason["p:\(key)"] = .phone
            }
            for email in contact.emails {
                let key = normalizeEmail(email)
                guard key.contains("@") else { continue }
                keyOwners["e:\(key)", default: []].append(index)
                keyReason["e:\(key)"] = .email
            }
            let name = normalizeName(contact.fullName)
            // نتجاهل الأسماء الفارغة/العامة حتى لا نجمع كل "بدون اسم" معاً.
            if name.count >= 3, name != normalizeName("بدون اسم") {
                keyOwners["n:\(name)", default: []].append(index)
                keyReason["n:\(name)"] = .name
            }
        }

        for (_, owners) in keyOwners where owners.count > 1 {
            // نفس الجهة قد تكرر الرقم نفسه داخل بطاقتها؛ نأخذ الفهارس الفريدة.
            let unique = Array(Set(owners))
            guard unique.count > 1 else { continue }
            for other in unique.dropFirst() { union(unique[0], other) }
        }

        var membersByRoot: [Int: [Int]] = [:]
        for index in contacts.indices {
            membersByRoot[find(index), default: []].append(index)
        }

        // أسباب كل مجموعة تُحسب بعد اكتمال الدمج، حتى لا تضيع عند تغيّر الجذر.
        var reasonsByRoot: [Int: Set<DuplicateReason>] = [:]
        for (key, owners) in keyOwners where owners.count > 1 {
            let unique = Array(Set(owners))
            guard unique.count > 1, let reason = keyReason[key] else { continue }
            reasonsByRoot[find(unique[0]), default: []].insert(reason)
        }

        var groups: [DuplicateGroup] = []
        for (root, members) in membersByRoot where members.count > 1 {
            let items = members.map { contacts[$0] }.sorted {
                if $0.completenessScore != $1.completenessScore {
                    return $0.completenessScore > $1.completenessScore
                }
                return $0.fullName < $1.fullName
            }
            // الأسباب قد تكون سُجلت على جذر سابق قبل الدمج؛ نجمع أسباب كل الأعضاء.
            var reasons = reasonsByRoot[root] ?? []
            for member in members {
                if let extra = reasonsByRoot[find(member)] {
                    reasons.formUnion(extra)
                }
            }
            let orderedReasons = DuplicateReason.allCases.filter { reasons.contains($0) }
            groups.append(DuplicateGroup(
                id: items.map(\.id).sorted().joined(separator: "|"),
                reasons: orderedReasons.isEmpty ? [.name] : orderedReasons,
                contacts: items
            ))
        }

        return groups.sorted {
            $0.contacts.first?.fullName ?? "" < $1.contacts.first?.fullName ?? ""
        }
    }

    // MARK: - الحذف

    /// يحذف من كل مجموعة كل الجهات عدا المختارة للاحتفاظ بها.
    /// لا تُستدعى إلا بعد تأكيد صريح من المستخدم في الواجهة.
    /// يعيد (عدد المحذوف، عدد الفاشل).
    func deleteSelectedDuplicates() async -> (deleted: Int, failed: Int) {
        guard isAuthorized, !isDeleting else { return (0, 0) }

        var idsToDelete: [String] = []
        for group in duplicateGroups {
            let keepID = keepSelection[group.id] ?? group.suggestedKeepID
            for contact in group.contacts where contact.id != keepID {
                idsToDelete.append(contact.id)
            }
        }
        guard !idsToDelete.isEmpty else { return (0, 0) }

        isDeleting = true
        defer { isDeleting = false }

        let result: (Int, Int) = await Task.detached(priority: .userInitiated) {
            let store = CNContactStore()
            var deleted = 0
            var failed = 0
            for identifier in idsToDelete {
                do {
                    let predicate = CNContact.predicateForContacts(withIdentifiers: [identifier])
                    let matches = try store.unifiedContacts(
                        matching: predicate,
                        keysToFetch: [CNContactIdentifierKey as CNKeyDescriptor]
                    )
                    guard let contact = matches.first,
                          let mutable = contact.mutableCopy() as? CNMutableContact else {
                        failed += 1
                        continue
                    }
                    let request = CNSaveRequest()
                    request.delete(mutable)
                    try store.execute(request)
                    deleted += 1
                } catch {
                    failed += 1
                }
            }
            return (deleted, failed)
        }.value

        await loadContacts()
        return result
    }
}

struct ContentView: View {
    @StateObject private var manager = ContactsManager()

    var body: some View {
        Group {
            switch manager.authorizationStatus {
            case .authorized:
                mainTabs
            case .notDetermined:
                PermissionView(
                    title: "إذن جهات الاتصال",
                    message: "يحتاج التطبيق إلى إذن الوصول لجهات اتصالك لعرضها واكتشاف المكرر منها. لا تُرسل أي بيانات خارج جهازك.",
                    buttonTitle: "السماح بالوصول"
                ) {
                    Task { await manager.requestAccess() }
                }
            case .denied, .restricted:
                PermissionView(
                    title: "الإذن مرفوض",
                    message: "تم رفض إذن جهات الاتصال. فعّله من: الإعدادات ← الخصوصية والأمان ← جهات الاتصال ← منظّف جهات الاتصال، ثم ارجع إلى التطبيق.",
                    buttonTitle: "فتح الإعدادات"
                ) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            @unknown default:
                PermissionView(
                    title: "حالة غير معروفة",
                    message: "تعذّر تحديد حالة إذن جهات الاتصال.",
                    buttonTitle: "إعادة المحاولة"
                ) {
                    Task { await manager.start() }
                }
            }
        }
        .task { await manager.start() }
        .alert("حدث خطأ", isPresented: Binding(
            get: { manager.errorMessage != nil },
            set: { if !$0 { manager.errorMessage = nil } }
        )) {
            Button("حسناً", role: .cancel) { manager.errorMessage = nil }
        } message: {
            Text(manager.errorMessage ?? "")
        }
    }

    private var mainTabs: some View {
        TabView {
            DuplicatesView(manager: manager)
                .tabItem { Label("المكررة", systemImage: "person.2.fill") }
            AllContactsView(manager: manager)
                .tabItem { Label("كل الجهات", systemImage: "person.crop.rectangle.stack") }
        }
    }
}

// MARK: - شاشة الإذن / الحالات الفارغة

struct PermissionView: View {
    let title: String
    let message: String
    let buttonTitle: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
            Text(title).font(.title2.bold())
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button(buttonTitle, action: action)
                .buttonStyle(.borderedProminent)
        }
        .padding(24)
    }
}

struct EmptyStateView: View {
    let systemImage: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

// MARK: - شاشة المكررة

struct DuplicatesView: View {
    @ObservedObject var manager: ContactsManager
    @State private var showDeleteConfirmation = false
    @State private var resultMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        StatCard(title: "كل الجهات", value: manager.totalCount,
                                 systemImage: "person.crop.rectangle.stack")
                        StatCard(title: "مجموعات مكررة", value: manager.duplicateGroupCount,
                                 systemImage: "person.2.fill")
                        StatCard(title: "ستُحذف", value: manager.deletableCount,
                                 systemImage: "trash")
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                    .listRowBackground(Color.clear)
                }

                if manager.isLoading {
                    Section {
                        HStack {
                            ProgressView()
                            Text("جارٍ قراءة جهات الاتصال…")
                        }
                    }
                } else if manager.duplicateGroups.isEmpty {
                    Section {
                        EmptyStateView(
                            systemImage: "checkmark.seal.fill",
                            title: "لا يوجد مكرر",
                            message: "لم نجد جهات اتصال مكررة بنفس الرقم أو البريد أو الاسم. جهات اتصالك نظيفة."
                        )
                    }
                } else {
                    Section {
                        Text("اخترنا تلقائياً الاحتفاظ بالجهة الأكمل بيانات في كل مجموعة. اضغط أي جهة أخرى لتغيير الاختيار قبل الحذف.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(manager.duplicateGroups) { group in
                        Section {
                            ForEach(group.contacts) { contact in
                                ContactRow(
                                    contact: contact,
                                    isKept: keptID(for: group) == contact.id,
                                    isSuggested: group.suggestedKeepID == contact.id
                                )
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    manager.keepSelection[group.id] = contact.id
                                }
                            }
                        } header: {
                            Text("\(group.contacts.first?.fullName ?? "") — \(group.reasonText) (\(group.contacts.count))")
                        }
                    }
                }
            }
            .navigationTitle("منظّف جهات الاتصال")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await manager.loadContacts() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(manager.isLoading || manager.isDeleting)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if manager.deletableCount > 0 {
                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        if manager.isDeleting {
                            ProgressView()
                        } else {
                            Text("حذف \(manager.deletableCount) جهة مكررة")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(manager.isDeleting)
                    .padding()
                    .background(.ultraThinMaterial)
                }
            }
            .confirmationDialog(
                "حذف الجهات المكررة؟",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("حذف \(manager.deletableCount) جهة نهائياً", role: .destructive) {
                    Task {
                        let result = await manager.deleteSelectedDuplicates()
                        if result.failed == 0 {
                            resultMessage = "تم حذف \(result.deleted) جهة مكررة بنجاح."
                        } else {
                            resultMessage = "تم حذف \(result.deleted) جهة، وتعذّر حذف \(result.failed). قد تكون بعض الجهات من حساب لا يسمح بالحذف."
                        }
                    }
                }
                Button("إلغاء", role: .cancel) {}
            } message: {
                Text("سيُحتفظ بجهة واحدة من كل مجموعة (المحددة بالأخضر) وتُحذف البقية نهائياً من جهازك وحساباتك المتزامنة. يُنصح بأخذ نسخة احتياطية قبل المتابعة. لا يمكن التراجع عن الحذف.")
            }
            .alert("نتيجة الحذف", isPresented: Binding(
                get: { resultMessage != nil },
                set: { if !$0 { resultMessage = nil } }
            )) {
                Button("حسناً", role: .cancel) { resultMessage = nil }
            } message: {
                Text(resultMessage ?? "")
            }
            .refreshable { await manager.loadContacts() }
        }
    }

    private func keptID(for group: DuplicateGroup) -> String? {
        manager.keepSelection[group.id] ?? group.suggestedKeepID
    }
}

struct StatCard: View {
    let title: String
    let value: Int
    let systemImage: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage).foregroundStyle(.tint)
            Text("\(value)").font(.title3.bold())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct ContactRow: View {
    let contact: ContactItem
    let isKept: Bool
    let isSuggested: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(isKept ? Color.green.opacity(0.2) : Color.red.opacity(0.15))
                    .frame(width: 44, height: 44)
                Text(contact.initials)
                    .font(.headline)
                    .foregroundStyle(isKept ? .green : .red)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(contact.fullName).font(.headline)
                    if isSuggested {
                        Text("الأكمل")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.blue.opacity(0.15))
                            .clipShape(Capsule())
                    }
                }
                if !contact.subtitle.isEmpty {
                    Text(contact.subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(Array(contact.phones.enumerated()), id: \.offset) { _, phone in
                    Label(phone, systemImage: "phone")
                        .font(.subheadline)
                        .environment(\.layoutDirection, .leftToRight)
                }
                ForEach(Array(contact.emails.enumerated()), id: \.offset) { _, email in
                    Label(email, systemImage: "envelope")
                        .font(.subheadline)
                        .environment(\.layoutDirection, .leftToRight)
                }
                if contact.phones.isEmpty && contact.emails.isEmpty {
                    Text("لا رقم ولا بريد").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(spacing: 4) {
                Image(systemName: isKept ? "checkmark.circle.fill" : "trash.circle")
                    .font(.title3)
                    .foregroundStyle(isKept ? .green : .red)
                Text(isKept ? "الاحتفاظ" : "سيُحذف")
                    .font(.caption2.bold())
                    .foregroundStyle(isKept ? .green : .red)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - كل الجهات + البحث

struct AllContactsView: View {
    @ObservedObject var manager: ContactsManager
    @State private var searchText = ""

    private var filtered: [ContactItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return manager.contacts }
        let normalizedQuery = ContactsManager.normalizeName(query)
        let phoneQuery = ContactsManager.normalizePhone(query)
        return manager.contacts.filter { contact in
            ContactsManager.normalizeName(contact.fullName).contains(normalizedQuery)
                || contact.emails.contains { $0.localizedCaseInsensitiveContains(query) }
                || (!phoneQuery.isEmpty && contact.phones.contains {
                    ContactsManager.normalizePhone($0).contains(phoneQuery)
                })
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if manager.contacts.isEmpty && !manager.isLoading {
                    EmptyStateView(
                        systemImage: "person.crop.rectangle.stack",
                        title: "لا توجد جهات اتصال",
                        message: "لم نجد أي جهة اتصال على هذا الجهاز."
                    )
                } else if filtered.isEmpty {
                    EmptyStateView(
                        systemImage: "magnifyingglass",
                        title: "لا نتائج",
                        message: "لا توجد جهة مطابقة لبحثك «\(searchText)»."
                    )
                } else {
                    ForEach(filtered) { contact in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(contact.fullName).font(.headline)
                            if !contact.subtitle.isEmpty {
                                Text(contact.subtitle)
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            ForEach(Array(contact.phones.enumerated()), id: \.offset) { _, phone in
                                Text(phone).font(.subheadline).foregroundStyle(.secondary)
                            }
                            ForEach(Array(contact.emails.enumerated()), id: \.offset) { _, email in
                                Text(email).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .navigationTitle("كل الجهات (\(manager.totalCount))")
            .searchable(text: $searchText, prompt: "ابحث بالاسم أو الرقم أو البريد")
            .refreshable { await manager.loadContacts() }
        }
    }
}
