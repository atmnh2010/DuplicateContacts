import SwiftUI
import Foundation
import Contacts
import UIKit

// ccontact 2.1: النماذج ومدير جهات الاتصال والواجهة في ملف واحد لتسهيل الرفع.
// الجديد في 2.1: ملء الشاشة، تصميم محدّث، ودمج جهات الاتصال (مجموعات مكررة ودمج يدوي).

// MARK: - ألوان العلامة

extension Color {
    static let brandTeal = Color(red: 0.00, green: 0.58, blue: 0.66)
    static let brandBlue = Color(red: 0.10, green: 0.42, blue: 0.85)
    static let brandGradient = LinearGradient(
        colors: [Color.brandTeal, Color.brandBlue],
        startPoint: .topTrailing,
        endPoint: .bottomLeading
    )
}

// MARK: - النماذج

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
    /// مفاتيح بحث محسوبة مسبقاً حتى لا تتجمد الواجهة مع آلاف الجهات.
    let searchName: String
    let phoneKeys: [String]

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

    /// لون أفاتار ثابت لكل اسم.
    var avatarColors: [Color] {
        let palettes: [[Color]] = [
            [Color(red: 0.00, green: 0.58, blue: 0.66), Color(red: 0.10, green: 0.42, blue: 0.85)],
            [Color(red: 0.55, green: 0.35, blue: 0.85), Color(red: 0.85, green: 0.30, blue: 0.60)],
            [Color(red: 0.95, green: 0.55, blue: 0.15), Color(red: 0.90, green: 0.30, blue: 0.25)],
            [Color(red: 0.15, green: 0.70, blue: 0.40), Color(red: 0.00, green: 0.58, blue: 0.66)],
            [Color(red: 0.85, green: 0.65, blue: 0.10), Color(red: 0.95, green: 0.45, blue: 0.15)],
            [Color(red: 0.25, green: 0.45, blue: 0.90), Color(red: 0.45, green: 0.30, blue: 0.85)]
        ]
        let seed = fullName.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palettes[abs(seed) % palettes.count]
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

enum MergeError: LocalizedError {
    case primaryNotFound
    case noOtherContacts

    var errorDescription: String? {
        switch self {
        case .primaryNotFound:
            return "تعذّر العثور على الجهة الأساسية، ربما حُذفت أو تغيّرت. حدّث القائمة وحاول مجدداً."
        case .noOtherContacts:
            return "لا توجد جهات أخرى لدمجها."
        }
    }
}

// MARK: - مدير جهات الاتصال

/// مسؤول عن إذن جهات الاتصال وجلبها واكتشاف المكرر وحذفه ودمجه.
/// كل حذف أو دمج يمر بتأكيد صريح من المستخدم في الواجهة قبل التنفيذ.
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
    @Published private(set) var isMerging = false
    @Published var errorMessage: String?

    private let store = CNContactStore()

    var totalCount: Int { contacts.count }
    var duplicateGroupCount: Int { duplicateGroups.count }
    var isBusy: Bool { isLoading || isDeleting || isMerging }

    /// عدد الجهات التي ستُحذف أو تُدمج فعلياً حسب الاختيارات الحالية.
    var deletableCount: Int {
        duplicateGroups.reduce(0) { sum, group in
            sum + max(group.contacts.count - 1, 0)
        }
    }

    var isAuthorized: Bool {
        authorizationStatus == .authorized
    }

    func keptID(for group: DuplicateGroup) -> String? {
        keepSelection[group.id] ?? group.suggestedKeepID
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

        let displayName: String = {
            let name = [contact.givenName, contact.familyName]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            if !name.isEmpty { return name }
            return contact.organizationName
        }()

        return ContactItem(
            id: contact.identifier,
            givenName: contact.givenName,
            familyName: contact.familyName,
            organizationName: contact.organizationName,
            jobTitle: contact.jobTitle,
            phones: phones,
            emails: emails,
            completenessScore: score,
            searchName: normalizeName(displayName),
            phoneKeys: phones.map { normalizePhone($0) }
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

        var keyOwners: [String: [Int]] = [:]
        var keyReason: [String: DuplicateReason] = [:]

        for (index, contact) in contacts.enumerated() {
            for key in contact.phoneKeys {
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
            let name = contact.searchName
            // نتجاهل الأسماء الفارغة/العامة حتى لا نجمع كل "بدون اسم" معاً.
            if name.count >= 3, name != normalizeName("بدون اسم") {
                keyOwners["n:\(name)", default: []].append(index)
                keyReason["n:\(name)"] = .name
            }
        }

        for (_, owners) in keyOwners where owners.count > 1 {
            let unique = Array(Set(owners))
            guard unique.count > 1 else { continue }
            for other in unique.dropFirst() { union(unique[0], other) }
        }

        var membersByRoot: [Int: [Int]] = [:]
        for index in contacts.indices {
            membersByRoot[find(index), default: []].append(index)
        }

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
        guard isAuthorized, !isBusy else { return (0, 0) }

        var idsToDelete: [String] = []
        for group in duplicateGroups {
            let keepID = keptID(for: group)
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

    // MARK: - الدمج

    /// يدمج مجموعة مكررة واحدة في الجهة المختارة للاحتفاظ بها.
    /// يعيد (نجح؟، عدد الجهات التي أُزيلت بعد نقل بياناتها).
    func mergeGroup(_ group: DuplicateGroup) async -> (success: Bool, removed: Int) {
        guard let keepID = keptID(for: group) else { return (false, 0) }
        return await mergeContacts(ids: group.contacts.map(\.id), keepID: keepID)
    }

    /// يدمج كل المجموعات المكررة، كل مجموعة في جهتها المختارة.
    /// يعيد (عدد المجموعات المدمجة، عدد الجهات المزالة، عدد المجموعات الفاشلة).
    func mergeAllGroups() async -> (groups: Int, removed: Int, failed: Int) {
        guard isAuthorized, !isBusy, !duplicateGroups.isEmpty else { return (0, 0, 0) }
        let snapshot = duplicateGroups.map { group in
            (ids: group.contacts.map(\.id), keepID: keptID(for: group) ?? "")
        }.filter { !$0.keepID.isEmpty }

        isMerging = true
        defer { isMerging = false }

        let result: (Int, Int, Int) = await Task.detached(priority: .userInitiated) {
            var mergedGroups = 0
            var removed = 0
            var failed = 0
            for entry in snapshot {
                do {
                    removed += try Self.performMerge(ids: entry.ids, keepID: entry.keepID)
                    mergedGroups += 1
                } catch {
                    failed += 1
                }
            }
            return (mergedGroups, removed, failed)
        }.value

        await loadContacts()
        return result
    }

    /// دمج يدوي: يدمج الجهات المحددة في الجهة الأساسية keepID.
    func mergeContacts(ids: [String], keepID: String) async -> (success: Bool, removed: Int) {
        guard isAuthorized, !isBusy, ids.count > 1, ids.contains(keepID) else {
            return (false, 0)
        }
        isMerging = true
        defer { isMerging = false }

        do {
            let removed = try await Task.detached(priority: .userInitiated) {
                try Self.performMerge(ids: ids, keepID: keepID)
            }.value
            await loadContacts()
            return (true, removed)
        } catch {
            errorMessage = "تعذّر الدمج: \(error.localizedDescription)"
            await loadContacts()
            return (false, 0)
        }
    }

    /// مفاتيح الجلب الكاملة اللازمة للدمج (بدون CNContactNoteKey لأنه يحتاج entitlement خاصاً).
    private nonisolated static var mergeFetchKeys: [CNKeyDescriptor] {
        [
            CNContactIdentifierKey as CNKeyDescriptor,
            CNContactNamePrefixKey as CNKeyDescriptor,
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactMiddleNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactPreviousFamilyNameKey as CNKeyDescriptor,
            CNContactNameSuffixKey as CNKeyDescriptor,
            CNContactNicknameKey as CNKeyDescriptor,
            CNContactPhoneticGivenNameKey as CNKeyDescriptor,
            CNContactPhoneticMiddleNameKey as CNKeyDescriptor,
            CNContactPhoneticFamilyNameKey as CNKeyDescriptor,
            CNContactOrganizationNameKey as CNKeyDescriptor,
            CNContactDepartmentNameKey as CNKeyDescriptor,
            CNContactJobTitleKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor,
            CNContactPostalAddressesKey as CNKeyDescriptor,
            CNContactUrlAddressesKey as CNKeyDescriptor,
            CNContactDatesKey as CNKeyDescriptor,
            CNContactBirthdayKey as CNKeyDescriptor,
            CNContactSocialProfilesKey as CNKeyDescriptor,
            CNContactInstantMessageAddressesKey as CNKeyDescriptor,
            CNContactImageDataKey as CNKeyDescriptor,
            CNContactImageDataAvailableKey as CNKeyDescriptor
        ]
    }

    /// تنفيذ الدمج فعلياً: جلب نسخ كاملة، نقل البيانات إلى الأساسية،
    /// ثم تحديثها وحذف الباقي في CNSaveRequest واحد.
    /// يعيد عدد الجهات المحذوفة بعد الدمج.
    private nonisolated static func performMerge(ids: [String], keepID: String) throws -> Int {
        let store = CNContactStore()
        let predicate = CNContact.predicateForContacts(withIdentifiers: ids)
        let fetched = try store.unifiedContacts(matching: predicate, keysToFetch: mergeFetchKeys)

        guard let primarySource = fetched.first(where: { $0.identifier == keepID }),
              let primary = primarySource.mutableCopy() as? CNMutableContact else {
            throw MergeError.primaryNotFound
        }
        let others = fetched.filter { $0.identifier != keepID }
        guard !others.isEmpty else { throw MergeError.noOtherContacts }

        for other in others {
            // الحقول النصية: نملأ الفارغ فقط حتى لا نطمس بيانات الأساسية.
            if primary.namePrefix.isEmpty { primary.namePrefix = other.namePrefix }
            if primary.givenName.isEmpty { primary.givenName = other.givenName }
            if primary.middleName.isEmpty { primary.middleName = other.middleName }
            if primary.familyName.isEmpty { primary.familyName = other.familyName }
            if primary.previousFamilyName.isEmpty { primary.previousFamilyName = other.previousFamilyName }
            if primary.nameSuffix.isEmpty { primary.nameSuffix = other.nameSuffix }
            if primary.nickname.isEmpty { primary.nickname = other.nickname }
            if primary.phoneticGivenName.isEmpty { primary.phoneticGivenName = other.phoneticGivenName }
            if primary.phoneticMiddleName.isEmpty { primary.phoneticMiddleName = other.phoneticMiddleName }
            if primary.phoneticFamilyName.isEmpty { primary.phoneticFamilyName = other.phoneticFamilyName }
            if primary.organizationName.isEmpty { primary.organizationName = other.organizationName }
            if primary.departmentName.isEmpty { primary.departmentName = other.departmentName }
            if primary.jobTitle.isEmpty { primary.jobTitle = other.jobTitle }
            if primary.birthday == nil { primary.birthday = other.birthday }
            if primary.imageData == nil, let imageData = other.imageData {
                primary.imageData = imageData
            }

            // الأرقام: بدون تكرار بعد التطبيع.
            var phoneKeys = Set(primary.phoneNumbers.map { normalizePhone($0.value.stringValue) })
            for labeled in other.phoneNumbers {
                let key = normalizePhone(labeled.value.stringValue)
                if !phoneKeys.contains(key) {
                    primary.phoneNumbers.append(
                        CNLabeledValue(label: labeled.label, value: labeled.value)
                    )
                    phoneKeys.insert(key)
                }
            }

            // البريد: بدون تكرار.
            var emailKeys = Set(primary.emailAddresses.map { normalizeEmail($0.value as String) })
            for labeled in other.emailAddresses {
                let key = normalizeEmail(labeled.value as String)
                if !emailKeys.contains(key) {
                    primary.emailAddresses.append(
                        CNLabeledValue(label: labeled.label, value: labeled.value)
                    )
                    emailKeys.insert(key)
                }
            }

            // الروابط: بدون تكرار.
            var urlKeys = Set(primary.urlAddresses.map {
                ($0.value as String).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            })
            for labeled in other.urlAddresses {
                let key = (labeled.value as String)
                    .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !urlKeys.contains(key) {
                    primary.urlAddresses.append(
                        CNLabeledValue(label: labeled.label, value: labeled.value)
                    )
                    urlKeys.insert(key)
                }
            }

            // العناوين البريدية: مقارنة بالنص المنسّق.
            func postalSignature(_ address: CNPostalAddress) -> String {
                CNPostalAddressFormatter.string(from: address, style: .mailingAddress)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
            }
            var postalKeys = Set(primary.postalAddresses.map { postalSignature($0.value) })
            for labeled in other.postalAddresses {
                let key = postalSignature(labeled.value)
                if !postalKeys.contains(key),
                   let copied = labeled.value.copy() as? CNPostalAddress {
                    primary.postalAddresses.append(
                        CNLabeledValue(label: labeled.label, value: copied)
                    )
                    postalKeys.insert(key)
                }
            }

            // التواريخ (ذكرى سنوية وغيرها): التسمية + اليوم/الشهر/السنة.
            func dateSignature(label: String?, _ components: NSDateComponents) -> String {
                "\(label ?? "")|\(components.year)|\(components.month)|\(components.day)"
            }
            var dateKeys = Set(primary.dates.map { dateSignature(label: $0.label, $0.value) })
            for labeled in other.dates {
                let key = dateSignature(label: labeled.label, labeled.value)
                if !dateKeys.contains(key) {
                    primary.dates.append(
                        CNLabeledValue(label: labeled.label, value: labeled.value)
                    )
                    dateKeys.insert(key)
                }
            }

            // الحسابات الاجتماعية: الخدمة + اسم المستخدم.
            var socialKeys = Set(primary.socialProfiles.map {
                "\($0.value.service.lowercased())|\($0.value.username.lowercased())"
            })
            for labeled in other.socialProfiles {
                let key = "\(labeled.value.service.lowercased())|\(labeled.value.username.lowercased())"
                if !socialKeys.contains(key),
                   let copied = labeled.value.copy() as? CNSocialProfile {
                    primary.socialProfiles.append(
                        CNLabeledValue(label: labeled.label, value: copied)
                    )
                    socialKeys.insert(key)
                }
            }

            // حسابات المراسلة الفورية: الخدمة + اسم المستخدم.
            var imKeys = Set(primary.instantMessageAddresses.map {
                "\($0.value.service.lowercased())|\($0.value.username.lowercased())"
            })
            for labeled in other.instantMessageAddresses {
                let key = "\(labeled.value.service.lowercased())|\(labeled.value.username.lowercased())"
                if !imKeys.contains(key),
                   let copied = labeled.value.copy() as? CNInstantMessageAddress {
                    primary.instantMessageAddresses.append(
                        CNLabeledValue(label: labeled.label, value: copied)
                    )
                    imKeys.insert(key)
                }
            }
        }

        let request = CNSaveRequest()
        request.update(primary)
        var removed = 0
        for other in others {
            if let mutable = other.mutableCopy() as? CNMutableContact {
                request.delete(mutable)
                removed += 1
            }
        }
        try store.execute(request)
        return removed
    }
}

// MARK: - الواجهة الرئيسية

struct ContentView: View {
    @StateObject private var manager = ContactsManager()
    @AppStorage("appearanceMode") private var appearanceMode = "system"

    private var preferredScheme: ColorScheme? {
        switch appearanceMode {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }

    var body: some View {
        Group {
            switch manager.authorizationStatus {
            case .authorized:
                mainTabs
            case .notDetermined:
                PermissionView(
                    title: "إذن جهات الاتصال",
                    message: "يحتاج التطبيق إلى إذن الوصول لجهات اتصالك لعرضها واكتشاف المكرر منها ودمجه. لا تُرسل أي بيانات خارج جهازك.",
                    buttonTitle: "السماح بالوصول"
                ) {
                    Task { await manager.requestAccess() }
                }
            case .denied, .restricted:
                PermissionView(
                    title: "الإذن مرفوض",
                    message: "تم رفض إذن جهات الاتصال. فعّله من: الإعدادات ← الخصوصية والأمان ← جهات الاتصال ← ccontact، ثم ارجع إلى التطبيق.",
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .tint(.brandTeal)
        .preferredColorScheme(preferredScheme)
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

// MARK: - مكوّنات مشتركة

// MARK: - الوضع الليلي والنهاري وحقوق النشر

/// زر بسيط للتبديل بين الوضع الليلي والنهاري.
struct AppearanceToggleButton: View {
    @AppStorage("appearanceMode") private var appearanceMode = "system"
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button {
            appearanceMode = (colorScheme == .dark) ? "light" : "dark"
        } label: {
            Image(systemName: colorScheme == .dark ? "sun.max.fill" : "moon.fill")
        }
        .accessibilityLabel(colorScheme == .dark ? "الوضع النهاري" : "الوضع الليلي")
    }
}

/// سطر الحقوق في أسفل الشاشة.
struct RightsFooterView: View {
    var body: some View {
        Text("الحقوق محفوظة أبوتركي")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
    }
}


struct AvatarView: View {
    let contact: ContactItem
    var size: CGFloat = 48
    var ringColor: Color? = nil

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: contact.avatarColors,
                                     startPoint: .topTrailing,
                                     endPoint: .bottomLeading))
            Text(contact.initials)
                .font(.system(size: size * 0.38, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .overlay {
            if let ringColor {
                Circle().stroke(ringColor, lineWidth: 2.5)
            }
        }
        .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
    }
}

struct PermissionView: View {
    let title: String
    let message: String
    let buttonTitle: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                Circle().fill(Color.brandGradient)
                    .frame(width: 104, height: 104)
                    .shadow(color: Color.brandTeal.opacity(0.4), radius: 16, y: 8)
                Image(systemName: "person.2.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.white)
            }
            Text(title).font(.title.bold())
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
            Button(action: action) {
                Text(buttonTitle)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.brandTeal)
            Spacer()
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct EmptyStateView: View {
    let systemImage: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.brandTeal.opacity(0.14))
                    .frame(width: 92, height: 92)
                Image(systemName: systemImage)
                    .font(.system(size: 42))
                    .foregroundStyle(Color.brandGradient)
            }
            Text(title).font(.title3.bold())
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 20)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
    }
}

struct StatCard: View {
    let title: String
    let value: Int
    let systemImage: String
    let color: Color

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().fill(color.opacity(0.15)).frame(width: 42, height: 42)
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(color)
            }
            Text("\(value)")
                .font(.title2.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .padding(.horizontal, 6)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
    }
}

// MARK: - شاشة المكررة

struct DuplicatesView: View {
    @ObservedObject var manager: ContactsManager
    @State private var showDeleteConfirmation = false
    @State private var showMergeAllConfirmation = false
    @State private var groupToMerge: DuplicateGroup?
    @State private var resultMessage: String?
    @State private var resultTitle = "النتيجة"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    headerCard
                    statsRow

                    if manager.isLoading && manager.contacts.isEmpty {
                        VStack(spacing: 12) {
                            ProgressView()
                            Text("جارٍ قراءة جهات الاتصال…")
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                    } else if manager.duplicateGroups.isEmpty {
                        EmptyStateView(
                            systemImage: "checkmark.seal.fill",
                            title: "لا يوجد مكرر",
                            message: "لم نجد جهات اتصال مكررة بنفس الرقم أو البريد أو الاسم. جهات اتصالك نظيفة، وتقدر تدمج أي جهتين يدوياً من تبويب «كل الجهات»."
                        )
                    } else {
                        Text("اخترنا تلقائياً الجهة الأكمل بيانات في كل مجموعة لتكون الأساسية. اضغط أي جهة أخرى لتغييرها، ثم ادمج المجموعة لنقل كل البيانات إليها، أو احذف المكرر مباشرة.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        ForEach(manager.duplicateGroups) { group in
                            groupCard(group)
                        }
                    }

                    RightsFooterView()
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                // حشوة سفلية حتى لا يغطي شريط الإجراءات أو التبويب المحتوى.
                .padding(.bottom, 28)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("ccontact")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    AppearanceToggleButton()
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await manager.loadContacts() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(manager.isBusy)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if manager.deletableCount > 0 {
                    actionBar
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
                        resultTitle = "نتيجة الحذف"
                        if result.failed == 0 {
                            resultMessage = "تم حذف \(result.deleted) جهة مكررة بنجاح."
                        } else {
                            resultMessage = "تم حذف \(result.deleted) جهة، وتعذّر حذف \(result.failed). قد تكون بعض الجهات من حساب لا يسمح بالحذف."
                        }
                    }
                }
                Button("إلغاء", role: .cancel) {}
            } message: {
                Text("سيُحتفظ بجهة واحدة من كل مجموعة (المحددة بالأخضر) وتُحذف البقية نهائياً دون نقل بياناتها. إذا أردت الاحتفاظ بالأرقام والبريد فاستخدم الدمج بدلاً من الحذف. يُنصح بأخذ نسخة احتياطية قبل المتابعة.")
            }
            .confirmationDialog(
                "دمج كل المجموعات المكررة؟",
                isPresented: $showMergeAllConfirmation,
                titleVisibility: .visible
            ) {
                Button("دمج \(manager.duplicateGroupCount) مجموعة") {
                    Task {
                        let result = await manager.mergeAllGroups()
                        resultTitle = "نتيجة الدمج"
                        if result.failed == 0 {
                            resultMessage = "تم دمج \(result.groups) مجموعة بنجاح، وأُزيلت \(result.removed) جهة بعد نقل بياناتها إلى الجهات الأساسية."
                        } else {
                            resultMessage = "تم دمج \(result.groups) مجموعة وإزالة \(result.removed) جهة، وتعذّر دمج \(result.failed) مجموعة. قد تكون بعض الجهات من حساب لا يسمح بالتعديل."
                        }
                    }
                }
                Button("إلغاء", role: .cancel) {}
            } message: {
                Text("في كل مجموعة ستُنقل الأرقام والبريد والعناوين والروابط والتواريخ والحسابات إلى الجهة الأساسية المحددة بالأخضر (دون تكرار)، ثم تُحذف الجهات الأخرى. يُنصح بأخذ نسخة احتياطية قبل المتابعة، ولا يمكن التراجع بعد التنفيذ.")
            }
            .confirmationDialog(
                "دمج هذه المجموعة؟",
                isPresented: Binding(
                    get: { groupToMerge != nil },
                    set: { if !$0 { groupToMerge = nil } }
                ),
                presenting: groupToMerge
            ) { group in
                Button("دمج \(group.contacts.count) جهات في واحدة") {
                    Task {
                        let result = await manager.mergeGroup(group)
                        resultTitle = "نتيجة الدمج"
                        if result.success {
                            resultMessage = "تم الدمج بنجاح، وأُزيلت \(result.removed) جهة بعد نقل بياناتها إلى الجهة الأساسية."
                        }
                        // عند الفشل تعرض الواجهة رسالة الخطأ من المدير.
                    }
                }
                Button("إلغاء", role: .cancel) {}
            } message: { group in
                let keepName = group.contacts.first { $0.id == manager.keptID(for: group) }?.fullName ?? ""
                Text("ستُنقل أرقام وبريد وعناوين وروابط وتواريخ وحسابات الجهات الأخرى إلى «\(keepName)» دون تكرار، وتُملأ حقولها الفارغة، ثم تُحذف الجهات الأخرى نهائياً. يُنصح بأخذ نسخة احتياطية قبل المتابعة.")
            }
            .alert(resultTitle, isPresented: Binding(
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

    private var headerCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.white.opacity(0.22))
                    .frame(width: 56, height: 56)
                Image(systemName: "person.2.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("ccontact")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Text("اكتشف المكرر، ادمجه بذكاء، وحافظ على بياناتك كاملة")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.88))
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.brandGradient)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Color.brandTeal.opacity(0.35), radius: 14, y: 7)
    }

    private var statsRow: some View {
        HStack(spacing: 12) {
            StatCard(title: "كل الجهات", value: manager.totalCount,
                     systemImage: "person.crop.rectangle.stack", color: .brandBlue)
            StatCard(title: "مجموعات مكررة", value: manager.duplicateGroupCount,
                     systemImage: "person.2.fill", color: .brandTeal)
            StatCard(title: "قابلة للدمج", value: manager.deletableCount,
                     systemImage: "arrow.triangle.merge", color: .orange)
        }
    }

    private var actionBar: some View {
        VStack(spacing: 10) {
            Button {
                showMergeAllConfirmation = true
            } label: {
                HStack(spacing: 8) {
                    if manager.isMerging {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "arrow.triangle.merge")
                    }
                    Text("دمج كل المجموعات (\(manager.duplicateGroupCount))")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.brandTeal)
            .disabled(manager.isBusy)

            Button(role: .destructive) {
                showDeleteConfirmation = true
            } label: {
                HStack(spacing: 8) {
                    if manager.isDeleting {
                        ProgressView()
                    } else {
                        Image(systemName: "trash")
                    }
                    Text("حذف \(manager.deletableCount) جهة مكررة دون دمج")
                        .font(.subheadline.bold())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .buttonStyle(.bordered)
            .tint(.red)
            .disabled(manager.isBusy)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
    }

    private func groupCard(_ group: DuplicateGroup) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(group.contacts.first?.fullName ?? "")
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(group.reasonText)
                    .font(.caption2.bold())
                    .foregroundStyle(Color.brandTeal)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.brandTeal.opacity(0.13))
                    .clipShape(Capsule())
                Text("\(group.contacts.count)")
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .frame(minWidth: 24, minHeight: 24)
                    .background(Color.brandBlue)
                    .clipShape(Circle())
            }

            ForEach(group.contacts) { contact in
                ContactRow(
                    contact: contact,
                    isKept: manager.keptID(for: group) == contact.id,
                    isSuggested: group.suggestedKeepID == contact.id
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    manager.keepSelection[group.id] = contact.id
                }
            }

            Divider()

            Button {
                groupToMerge = group
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.merge")
                    Text("دمج المجموعة في الجهة الأساسية")
                        .font(.subheadline.bold())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.brandTeal)
            .disabled(manager.isBusy)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
    }
}

struct ContactRow: View {
    let contact: ContactItem
    let isKept: Bool
    let isSuggested: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(contact: contact, size: 50,
                       ringColor: isKept ? .green : nil)
                .opacity(isKept ? 1 : 0.75)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(contact.fullName)
                        .font(.headline)
                        .lineLimit(1)
                    if isSuggested {
                        Text("الأكمل")
                            .font(.caption2.bold())
                            .foregroundStyle(Color.brandBlue)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Color.brandBlue.opacity(0.13))
                            .clipShape(Capsule())
                    }
                }
                if !contact.subtitle.isEmpty {
                    Text(contact.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                ForEach(Array(contact.phones.enumerated()), id: \.offset) { _, phone in
                    Label(phone, systemImage: "phone.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .environment(\.layoutDirection, .leftToRight)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(Array(contact.emails.enumerated()), id: \.offset) { _, email in
                    Label(email, systemImage: "envelope.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .environment(\.layoutDirection, .leftToRight)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if contact.phones.isEmpty && contact.emails.isEmpty {
                    Text("لا رقم ولا بريد")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            VStack(spacing: 4) {
                Image(systemName: isKept ? "checkmark.circle.fill" : "circle.dashed")
                    .font(.title3)
                    .foregroundStyle(isKept ? .green : .secondary)
                Text(isKept ? "الأساسية" : "ستُدمج")
                    .font(.caption2.bold())
                    .foregroundStyle(isKept ? .green : .secondary)
            }
        }
        .padding(12)
        .background(isKept ? Color.green.opacity(0.08) : Color(.tertiarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(isKept ? Color.green.opacity(0.45) : Color.clear, lineWidth: 1.5)
        }
    }
}

// MARK: - كل الجهات + البحث + الدمج اليدوي

struct AllContactsView: View {
    @ObservedObject var manager: ContactsManager
    @State private var searchText = ""
    @State private var isSelecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var showMergeSheet = false
    @State private var resultMessage: String?

    private var filtered: [ContactItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return manager.contacts }
        let normalizedQuery = ContactsManager.normalizeName(query)
        let phoneQuery = ContactsManager.normalizePhone(query)
        return manager.contacts.filter { contact in
            contact.searchName.contains(normalizedQuery)
                || contact.emails.contains { $0.localizedCaseInsensitiveContains(query) }
                || (!phoneQuery.isEmpty && contact.phoneKeys.contains { $0.contains(phoneQuery) })
        }
    }

    private var selectedContacts: [ContactItem] {
        manager.contacts
            .filter { selectedIDs.contains($0.id) }
            .sorted { $0.completenessScore > $1.completenessScore }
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
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else if filtered.isEmpty {
                    EmptyStateView(
                        systemImage: "magnifyingglass",
                        title: "لا نتائج",
                        message: "لا توجد جهة مطابقة لبحثك «\(searchText)»."
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else {
                    Section {
                        ForEach(filtered) { contact in
                            contactRow(contact)
                        }
                    } header: {
                        if isSelecting {
                            Text("اختر جهتين أو أكثر لدمجها في جهة واحدة")
                        }
                    }
                }

                RightsFooterView()
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            .listStyle(.insetGrouped)
            .navigationTitle("كل الجهات (\(manager.totalCount))")
            .searchable(text: $searchText, prompt: "ابحث بالاسم أو الرقم أو البريد")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    AppearanceToggleButton()
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(isSelecting ? "إلغاء" : "تحديد للدمج") {
                        isSelecting.toggle()
                        if !isSelecting { selectedIDs.removeAll() }
                    }
                    .disabled(manager.isBusy)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if isSelecting {
                    mergeSelectionBar
                }
            }
            .sheet(isPresented: $showMergeSheet) {
                MergeSelectionView(
                    contacts: selectedContacts,
                    isMerging: manager.isMerging
                ) { keepID in
                    Task {
                        let ids = selectedContacts.map(\.id)
                        let result = await manager.mergeContacts(ids: ids, keepID: keepID)
                        showMergeSheet = false
                        if result.success {
                            selectedIDs.removeAll()
                            isSelecting = false
                            resultMessage = "تم دمج الجهات المحددة بنجاح، وأُزيلت \(result.removed) جهة بعد نقل بياناتها إلى الجهة الأساسية."
                        }
                        // عند الفشل تعرض الواجهة رسالة الخطأ من المدير.
                    }
                }
            }
            .alert("نتيجة الدمج", isPresented: Binding(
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

    private var mergeSelectionBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("المحدد: \(selectedIDs.count)")
                    .font(.headline)
                Text(selectedIDs.count < 2 ? "اختر جهتين على الأقل" : "جاهز للدمج")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                showMergeSheet = true
            } label: {
                HStack(spacing: 8) {
                    if manager.isMerging {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "arrow.triangle.merge")
                    }
                    Text("دمج المحدد").font(.headline)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.brandTeal)
            .disabled(selectedIDs.count < 2 || manager.isBusy)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
    }

    private func contactRow(_ contact: ContactItem) -> some View {
        HStack(alignment: .center, spacing: 12) {
            if isSelecting {
                Image(systemName: selectedIDs.contains(contact.id)
                      ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selectedIDs.contains(contact.id)
                                     ? Color.brandTeal : Color.secondary)
            }
            AvatarView(contact: contact, size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(contact.fullName)
                    .font(.headline)
                    .lineLimit(1)
                if !contact.subtitle.isEmpty {
                    Text(contact.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                ForEach(Array(contact.phones.enumerated()), id: \.offset) { _, phone in
                    Text(phone)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .environment(\.layoutDirection, .leftToRight)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(Array(contact.emails.enumerated()), id: \.offset) { _, email in
                    Text(email)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .environment(\.layoutDirection, .leftToRight)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            guard isSelecting else { return }
            if selectedIDs.contains(contact.id) {
                selectedIDs.remove(contact.id)
            } else {
                selectedIDs.insert(contact.id)
            }
        }
    }
}

/// ورقة تأكيد الدمج اليدوي: اختيار الجهة الأساسية ثم التنفيذ.
struct MergeSelectionView: View {
    let contacts: [ContactItem]   // مرتبة من الأكمل بيانات
    let isMerging: Bool
    let onMerge: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var keepID: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("اختر الجهة الأساسية", systemImage: "arrow.triangle.merge")
                            .font(.headline)
                            .foregroundStyle(Color.brandTeal)
                        Text("ستُنقل أرقام وبريد وعناوين وروابط وتواريخ وحسابات الجهات الأخرى إلى الجهة الأساسية دون تكرار، وتُملأ حقولها الفارغة، ثم تُحذف الجهات الأخرى نهائياً. اخترنا الأكمل بيانات تلقائياً، وتقدر تغيّرها بالضغط على أي جهة.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    ForEach(contacts) { contact in
                        ContactRow(
                            contact: contact,
                            isKept: effectiveKeepID == contact.id,
                            isSuggested: contacts.first?.id == contact.id
                        )
                        .contentShape(Rectangle())
                        .onTapGesture { keepID = contact.id }
                    }

                    Text("يُنصح بأخذ نسخة احتياطية من جهات اتصالك قبل الدمج، ولا يمكن التراجع بعد التنفيذ.")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                .padding(16)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("دمج \(contacts.count) جهات")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إلغاء") { dismiss() }
                        .disabled(isMerging)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    if let keepID = effectiveKeepID {
                        onMerge(keepID)
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isMerging {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "arrow.triangle.merge")
                        }
                        Text("دمج في الجهة الأساسية").font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.brandTeal)
                .disabled(isMerging || effectiveKeepID == nil)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .background(.ultraThinMaterial)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var effectiveKeepID: String? {
        keepID ?? contacts.first?.id
    }
}
