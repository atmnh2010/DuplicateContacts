import SwiftUI
import UIKit
import CoreText

struct Verse: Codable, Identifiable { var id: Int; var text: String }
struct Surah: Codable, Identifiable {
    var id: Int; var name: String; var transliteration: String
    var type: String; var total_verses: Int; var verses: [Verse]
    var typeAr: String { type == "meccan" ? "مكية" : "مدنية" }
}

final class QuranStore: ObservableObject {
    @Published var surahs: [Surah] = []
    init() {
        registerThuluth()
        if let url = Bundle.main.url(forResource: "quran", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([Surah].self, from: data) {
            surahs = decoded
        }
    }
    var dailyAyah: (Surah, Verse)? {
        guard !surahs.isEmpty else { return nil }
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
        let flat = surahs.flatMap { s in s.verses.map { (s, $0) } }
        return flat[(day * 37) % flat.count]
    }
}

func registerThuluth() {
    for (name, ext) in [("LaylaThuluth", "ttf"), ("DigitalKhatt-NewV2", "otf")] {
        if let url = Bundle.main.url(forResource: name, withExtension: ext) {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}
func thuluth(_ size: CGFloat) -> Font { .custom("LaylaThuluth", size: size) }
func mushafFont(_ size: CGFloat) -> Font { .custom("DigitalKhatt-NewV2", size: size) }


let surahVirtues: [Int: String] = [
    1: "أم الكتاب والسبع المثاني، لا تصح الصلاة إلا بها، وهي أعظم سورة في القرآن.",
    2: "أطول سور القرآن، وفيها آية الكرسي أعظم آية، وخواتيمها تكفي قارئها، وأخذها بركة وتركها حسرة.",
    3: "تأتي مع البقرة يوم القيامة تحاجان عن صاحبهما كأنهما غمامتان.",
    18: "من قرأها يوم الجمعة أضاء له من النور ما بين الجمعتين، وحفظ من فتنة الدجال بقراءة فواتحها.",
    36: "قلب القرآن كما ورد في الحديث، وفيها تقرير البعث والنشور بأبلغ بيان.",
    56: "سورة الغنى في الأثر المشهور، وفيها وصف أهوال القيامة وأصناف الناس الثلاثة.",
    67: "سورة تشفع لصاحبها حتى يغفر له، وهي المنجية من عذاب القبر.",
    78: "فاتحة جزء عم، تقرر البعث والجزاء وترد على المكذبين بيوم الفصل.",
    112: "تعدل ثلث القرآن، وهي صفة الرحمن وإخلاص التوحيد.",
    113: "من المعوذتين اللتين أمر النبي ﷺ بالتعوذ بهما، وما تعوذ متعوذ بمثلهما.",
    114: "من المعوذتين، وفيها الاستعاذة بالله من وسوسة الشيطان في صدور الناس.",
]
let surahReasons: [Int: String] = [
    2: "أول سورة نزلت بالمدينة في قول كثير من المفسرين، وفيها تشريع الصلاة والصيام والحج والربا وأحكام الأسرة.",
    3: "نزل صدرها في وفد نجران ومحاجتهم في عيسى عليه السلام، وفيها غزوة أحد وأحكام كثيرة.",
    8: "نزلت بعد غزوة بدر الكبرى في شأن الغنائم وتنظيم أحكام الجهاد.",
    9: "نزلت في غزوة تبوك وفضح المنافقين، وهي السورة الوحيدة التي لم تبدأ بالبسملة.",
    18: "نزلت جواباً عن أسئلة قريش بإيعاز من اليهود عن أصحاب الكهف وذي القرنين والروح.",
    24: "نزلت في حادثة الإفك وتبرئة عائشة رضي الله عنها، وفيها أحكام العفاف والاستئذان.",
    33: "نزلت في غزوة الأحزاب وأحكام أمهات المؤمنين وإبطال التبني.",
    48: "نزلت بعد صلح الحديبية وسماه الله فتحاً مبيناً، وبشرت المؤمنين بفتح قريب.",
    49: "نزلت في آداب التعامل مع النبي ﷺ وبين المسلمين، وتسمى سورة الأخلاق.",
    58: "نزلت في خولة بنت ثعلبة ومجادلتها في الظهار، فسمع الله قولها وأنزل حكم الظهار.",
    60: "نزلت في قصة حاطب بن أبي بلتعة وأحكام الولاء والبراء وصلح الحديبية.",
    63: "نزلت في عبد الله بن أبي بن سلول وكشفت صفات المنافقين في غزوة بني المصطلق.",
    66: "نزلت في تحريم النبي ﷺ على نفسه بعض ما أحل الله له إرضاءً لبعض أزواجه.",
    80: "نزلت عتاباً في شأن عبد الله بن أم مكتوم الأعمى حين جاء يطلب الهدى.",
    93: "نزلت تسلية للنبي ﷺ بعد فترة الوحي، وفيها البشارة بالعطاء والرضا.",
    96: "أول ما نزل من القرآن على النبي ﷺ في غار حراء: اقرأ باسم ربك.",
    97: "نزلت في فضل ليلة القدر وأنها خير من ألف شهر.",
    105: "نزلت في قصة أصحاب الفيل الذين قصدوا هدم الكعبة فأهلكهم الله.",
    106: "نزلت تذكيراً لقريش بنعمة الإيلاف ورحلتي الشتاء والصيف.",
    108: "نزلت بشارة للنبي ﷺ بالكوثر رداً على من عيّره بانقطاع نسله.",
    110: "من أواخر ما نزل، وفيها نعي النبي ﷺ بعد فتح مكة ودخول الناس في دين الله أفواجاً.",
    111: "نزلت في أبي لهب وامرأته حين آذيا النبي ﷺ وصدّا عن دعوته.",
    112: "نزلت جواباً لمن سأل النبي ﷺ أن ينسب لهم ربه، فجاءت خالصة في التوحيد.",
]


let meaningThemes: [(String, [String])] = [
    ("الصبر", ["صبر", "صابر", "اصبر"]),
    ("الرزق", ["رزق", "يرزق", "رزقنا"]),
    ("الرحمة", ["رحمة", "رحيم", "رحمن", "يرحم"]),
    ("المغفرة", ["غفر", "غفور", "استغفر", "مغفرة"]),
    ("الجنة", ["جنة", "جنات", "فردوس"]),
    ("النار", ["نار", "جهنم", "عذاب"]),
    ("الصلاة", ["صلاة", "صلوا", "يقيمون الصلاة"]),
    ("الوالدين", ["والدين", "والدي", "أمك", "برا"]),
    ("المال والصدقة", ["صدقة", "ينفق", "زكاة", "مال"]),
    ("الخوف والطمأنينة", ["خوف", "تحزن", "يطمئن", "سكينة"]),
    ("التقوى", ["تقوى", "متقين", "اتقوا"]),
    ("الشكر", ["شكر", "شاكر", "اشكروا"]),
    ("الدعاء", ["ادعوني", "دعاء", "يدعو", "استجب"]),
    ("الظلم والعدل", ["ظلم", "عدل", "قسط"]),
    ("الدنيا والآخرة", ["دنيا", "آخرة", "حياة الدنيا"]),
]
func normalizeArabic(_ t: String) -> String {
    var out = ""
    for scalar in t.unicodeScalars {
        if (0x064B...0x065F).contains(scalar.value) || (0x06D6...0x06ED).contains(scalar.value)
            || scalar.value == 0x0670 || scalar.value == 0x0640 { continue }
        var ch = Character(scalar)
        if ch == "ٱ" || ch == "إ" || ch == "أ" || ch == "آ" { ch = "ا" }
        if ch == "ى" { ch = "ي" }
        if ch == "ة" { ch = "ه" }
        out.append(ch)
    }
    return out
}


let exportColors: [(String, Color)] = [
    ("زمردي", Color(red: 0.0, green: 0.45, blue: 0.35)),
    ("ذهبي", Color(red: 0.72, green: 0.53, blue: 0.04)),
    ("كحلي", Color(red: 0.05, green: 0.15, blue: 0.40)),
    ("عنابي", Color(red: 0.45, green: 0.05, blue: 0.15)),
    ("بنفسجي", Color(red: 0.35, green: 0.10, blue: 0.55)),
    ("فيروزي", Color(red: 0.0, green: 0.55, blue: 0.60)),
    ("برتقالي", Color(red: 0.90, green: 0.45, blue: 0.05)),
    ("وردي", Color(red: 0.85, green: 0.25, blue: 0.45)),
    ("بني", Color(red: 0.40, green: 0.25, blue: 0.12)),
    ("رمادي", Color(red: 0.35, green: 0.38, blue: 0.42)),
    ("أسود", Color.black),
    ("أبيض", Color(red: 0.95, green: 0.93, blue: 0.88)),
    ("زيتي", Color(red: 0.35, green: 0.45, blue: 0.15)),
    ("سماوي", Color(red: 0.20, green: 0.55, blue: 0.90)),
    ("أحمر", Color(red: 0.75, green: 0.10, blue: 0.10)),
    ("أخضر فاتح", Color(red: 0.25, green: 0.70, blue: 0.30)),
    ("خزامي", Color(red: 0.55, green: 0.45, blue: 0.85)),
    ("نحاسي", Color(red: 0.70, green: 0.38, blue: 0.20)),
    ("فضي", Color(red: 0.65, green: 0.68, blue: 0.72)),
    ("رملـي", Color(red: 0.80, green: 0.68, blue: 0.45)),
    ("ليلي", Color(red: 0.08, green: 0.10, blue: 0.25)),
    ("مرجاني", Color(red: 0.95, green: 0.45, blue: 0.40)),
    ("نعناعي", Color(red: 0.45, green: 0.85, blue: 0.65)),
    ("خردلي", Color(red: 0.85, green: 0.70, blue: 0.10)),
]

let gold = Color(red: 0.72, green: 0.55, blue: 0.18)
let emerald = Color(red: 0.03, green: 0.42, blue: 0.30)

struct AppearanceToggle: View {
    @AppStorage("appearanceMode") private var mode = "light"
    var body: some View {
        Button { mode = mode == "dark" ? "light" : "dark" } label: {
            Image(systemName: mode == "dark" ? "sun.max.fill" : "moon.fill")
                .font(.title3).foregroundColor(gold)
        }
    }
}

struct ContentView: View {
    @StateObject private var store = QuranStore()
    var body: some View {
        TabView {
            HomeView().tabItem { Label("الرئيسية", systemImage: "house.fill") }
            SurahListView().tabItem { Label("السور", systemImage: "book.fill") }
            KhatmahView().tabItem { Label("الختمة", systemImage: "target") }
            TasbihView().tabItem { Label("المسبحة", systemImage: "circle.circle.fill") }
            StatsView().tabItem { Label("إحصائياتي", systemImage: "chart.bar.fill") }
        }
        .tint(emerald)
        .environmentObject(store)
    }
}

struct HomeView: View {
    @EnvironmentObject var store: QuranStore
    @AppStorage("lastSurah") private var lastSurah = 1
    @AppStorage("completedSurahs") private var completedRaw = ""
    var completed: Set<Int> { Set(completedRaw.split(separator: ",").compactMap { Int($0) }) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 28)
                            .fill(LinearGradient(colors: [emerald, Color(red: 0.02, green: 0.25, blue: 0.20)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                        VStack(spacing: 10) {
                            Text("مصحفي").font(thuluth(46)).foregroundColor(.white)
                            Text("القرآن الكريم كاملاً بدون نت").foregroundColor(.white.opacity(0.85))
                            if let (s, v) = store.dailyAyah {
                                Divider().background(gold)
                                Text("آية اليوم").font(.caption.bold()).foregroundColor(gold)
                                Text(v.text).font(mushafFont(28)).foregroundColor(.white)
                                    .multilineTextAlignment(.center).lineSpacing(8)
                                Text("\(s.name) • الآية \(v.id)").font(.caption).foregroundColor(.white.opacity(0.8))
                            }
                        }.padding(24)
                    }
                    if let s = store.surahs.first(where: { $0.id == lastSurah }) {
                        NavigationLink { ReaderView(surah: s) } label: {
                            HStack {
                                Image(systemName: "bookmark.fill").foregroundColor(gold)
                                VStack(alignment: .leading) {
                                    Text("أكمل القراءة").font(.headline)
                                    Text("سورة \(s.name)").foregroundColor(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.left")
                            }
                            .padding().background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
                        }.buttonStyle(.plain)
                    }
                    HStack(spacing: 14) {
                        VStack {
                            Text("\(completed.count)").font(.system(size: 34, weight: .bold)).foregroundColor(emerald)
                            Text("سورة أتممتها").font(.caption).foregroundColor(.secondary)
                        }.frame(maxWidth: .infinity).padding()
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
                        VStack {
                            Text("\(Int(Double(completed.count) / 114.0 * 100))٪")
                                .font(.system(size: 34, weight: .bold)).foregroundColor(gold)
                            Text("من الختمة").font(.caption).foregroundColor(.secondary)
                        }.frame(maxWidth: .infinity).padding()
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
                    }
                    Text("سور مختارة").font(.title3.bold()).frame(maxWidth: .infinity, alignment: .leading)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                        ForEach([18, 36, 67, 112], id: \.self) { id in
                            if let s = store.surahs.first(where: { $0.id == id }) {
                                NavigationLink { ReaderView(surah: s) } label: {
                                    VStack(spacing: 6) {
                                        Text(s.name).font(thuluth(34)).foregroundColor(emerald)
                                        Text("\(s.total_verses) آية • \(s.typeAr)").font(.caption).foregroundColor(.secondary)
                                    }.frame(maxWidth: .infinity).padding(.vertical, 20)
                                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    Text("7md").font(.caption).foregroundColor(.secondary).padding(.top, 6)
                }.padding()
            }
            .navigationTitle("مصحفي")
            .toolbar { ToolbarItem(placement: .topBarLeading) { AppearanceToggle() } }
        }
    }
}

struct SurahListView: View {
    @EnvironmentObject var store: QuranStore
    @State private var query = ""
    @State private var mode = 0
    @AppStorage("completedSurahs") private var completedRaw = ""
    var completed: Set<Int> { Set(completedRaw.split(separator: ",").compactMap { Int($0) }) }
    var meaningResults: [(Surah, Verse)] {
        let q = normalizeArabic(query.trimmingCharacters(in: .whitespaces))
        guard q.count >= 2 else { return [] }
        var terms = [q]
        for (theme, words) in meaningThemes where normalizeArabic(theme).contains(q) || q.contains(normalizeArabic(theme)) {
            terms += words.map(normalizeArabic)
        }
        var out: [(Surah, Verse)] = []
        for s in store.surahs {
            for v in s.verses where terms.contains(where: { normalizeArabic(v.text).contains($0) }) {
                out.append((s, v))
                if out.count >= 120 { return out }
            }
        }
        return out
    }
    var filtered: [Surah] {
        query.isEmpty ? store.surahs : store.surahs.filter {
            $0.name.contains(query) || "\($0.id)" == query
        }
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("طريقة البحث", selection: $mode) {
                    Text("بحث عن سورة").tag(0)
                    Text("بحث بالمعنى").tag(1)
                }.pickerStyle(.segmented).padding(.horizontal).padding(.top, 8)
                if mode == 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(meaningThemes, id: \.0) { theme in
                                Button(theme.0) { query = theme.0 }
                                    .font(.subheadline.bold()).padding(.horizontal, 14).padding(.vertical, 8)
                                    .background(query == theme.0 ? emerald : Color(.secondarySystemBackground),
                                                in: Capsule())
                                    .foregroundColor(query == theme.0 ? .white : emerald)
                            }
                        }.padding(.horizontal).padding(.vertical, 10)
                    }
                    if query.count < 2 {
                        Spacer()
                        Text("اكتب كلمة أو اختر موضوعاً: الصبر، الرزق، الرحمة…")
                            .foregroundColor(.secondary).multilineTextAlignment(.center).padding()
                        Spacer()
                    } else if meaningResults.isEmpty {
                        Spacer()
                        Text("لا نتائج لـ«\(query)»").foregroundColor(.secondary)
                        Spacer()
                    } else {
                        List(Array(meaningResults.enumerated()), id: \.offset) { _, pair in
                            NavigationLink { ReaderView(surah: pair.0) } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(pair.1.text).font(mushafFont(24)).lineSpacing(8)
                                    Text("سورة \(pair.0.name) • الآية \(pair.1.id)")
                                        .font(.caption).foregroundColor(gold)
                                }.padding(.vertical, 4)
                            }
                        }.listStyle(.plain)
                    }
                } else {
            List(filtered) { s in
                NavigationLink { ReaderView(surah: s) } label: {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle().stroke(gold, lineWidth: 1.5).frame(width: 44, height: 44)
                            Text("\(s.id)").font(.subheadline.bold()).foregroundColor(emerald)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("سورة \(s.name)").font(thuluth(30))
                            Text("\(s.typeAr) • \(s.total_verses) آية").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        if completed.contains(s.id) {
                            Image(systemName: "checkmark.circle.fill").foregroundColor(emerald)
                        }
                    }.padding(.vertical, 4)
                }
            }
                }
            }
            .searchable(text: $query, prompt: mode == 1 ? "ابحث بالمعنى أو كلمة" : "ابحث عن سورة")
            .navigationTitle("فهرس السور")
            .toolbar { ToolbarItem(placement: .topBarLeading) { AppearanceToggle() } }
        }
    }
}

struct ReaderView: View {
    let surah: Surah
    @AppStorage("fontSize") private var fontSize = 28.0
    @AppStorage("lastSurah") private var lastSurah = 1
    @AppStorage("completedSurahs") private var completedRaw = ""
    @State private var shareText: String? = nil
    @State private var selectedVerse: Verse? = nil
    @State private var shareImage: UIImage? = nil
    @State private var exportVerse: Verse? = nil
    @State private var sessionStart: Date? = nil
    @State private var memorize = false
    @State private var revealed: Set<Int> = []
    var completed: Set<Int> { Set(completedRaw.split(separator: ",").compactMap { Int($0) }) }
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 4) {
                    Text("سورة \(surah.name)").font(thuluth(48)).foregroundColor(emerald)
                    Text("\(surah.typeAr) • \(surah.total_verses) آية").font(.caption).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity).padding()
                .background(RoundedRectangle(cornerRadius: 22).stroke(gold, lineWidth: 1.5))
                if surahVirtues[surah.id] != nil || surahReasons[surah.id] != nil {
                    VStack(alignment: .leading, spacing: 8) {
                        if let v = surahVirtues[surah.id] {
                            Text("فضلها").font(.headline).foregroundColor(emerald)
                            Text(v).foregroundColor(.secondary)
                        }
                        if let r = surahReasons[surah.id] {
                            Text("سبب النزول").font(.headline).foregroundColor(emerald)
                            Text(r).foregroundColor(.secondary)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding()
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
                }
                if surah.id != 1 && surah.id != 9 {
                    Text("بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ")
                        .font(mushafFont(fontSize)).foregroundColor(gold)
                }
                ForEach(surah.verses) { v in
                    HStack(alignment: .top, spacing: 10) {
                        Text(v.text).font(mushafFont(fontSize)).lineSpacing(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .blur(radius: memorize && !revealed.contains(v.id) ? 10 : 0)
                            .onTapGesture {
                                if memorize {
                                    if revealed.contains(v.id) { revealed.remove(v.id) }
                                    else { revealed.insert(v.id) }
                                }
                            }
                        ZStack {
                            Circle().stroke(gold, lineWidth: 1.2).frame(width: 36, height: 36)
                            Text("\(v.id)").font(.caption.bold()).foregroundColor(emerald)
                        }
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .onLongPressGesture { selectedVerse = v }
                    Divider()
                }
                HStack(spacing: 12) {
                    Button {
                        memorize.toggle()
                        revealed = []
                    } label: {
                        Label(memorize ? "إيقاف وضع الحفظ" : "وضع الحفظ: إخفاء الآيات",
                              systemImage: memorize ? "eye.fill" : "eye.slash.fill")
                            .font(.headline).frame(maxWidth: .infinity).padding()
                            .background(gold.opacity(0.18), in: RoundedRectangle(cornerRadius: 18))
                            .foregroundColor(gold)
                    }
                    if memorize {
                        Button { revealed = Set(surah.verses.map { $0.id }) } label: {
                            Text("كشف الكل").font(.headline).padding()
                                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
                        }
                    }
                }
                if memorize {
                    Text("المس الآية المخفية لكشفها، والمسها مرة ثانية لإخفائها. كشفت \(revealed.count) من \(surah.total_verses)")
                        .font(.caption).foregroundColor(.secondary)
                }
                Button {
                    var set = completed
                    if set.contains(surah.id) { set.remove(surah.id) } else { set.insert(surah.id) }
                    completedRaw = set.sorted().map(String.init).joined(separator: ",")
                } label: {
                    Label(completed.contains(surah.id) ? "أتممت هذه السورة ✓" : "علّم أنك أتممت السورة",
                          systemImage: "checkmark.circle.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding()
                        .background(emerald, in: RoundedRectangle(cornerRadius: 18))
                        .foregroundColor(.white)
                }
                Text("اضغط مطولاً على أي آية لمشاركتها كنص أو بطاقة صورة أو ملصق واتساب").font(.caption).foregroundColor(.secondary)
                Text("7md").font(.caption).foregroundColor(.secondary)
            }.padding()
        }
        .navigationTitle(surah.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { AppearanceToggle() }
            ToolbarItemGroup(placement: .bottomBar) {
                Button { fontSize = max(20, fontSize - 2) } label: { Image(systemName: "textformat.size.smaller") }
                Slider(value: $fontSize, in: 20...44)
                Button { fontSize = min(44, fontSize + 2) } label: { Image(systemName: "textformat.size.larger") }
            }
        }
        .confirmationDialog("الآية \(selectedVerse?.id ?? 0) من سورة \(surah.name)",
                            isPresented: Binding(get: { selectedVerse != nil },
                                                 set: { if !$0 { selectedVerse = nil } })) {
            Button("مشاركة كنص") {
                if let v = selectedVerse { shareText = "\(v.text)\n﴿\(surah.name): \(v.id)﴾" }
                selectedVerse = nil
            }
            Button("تصدير صورة أو ملصق واتساب واختيار اللون") {
                exportVerse = selectedVerse
                selectedVerse = nil
            }
            Button("إلغاء", role: .cancel) { selectedVerse = nil }
        }
        .sheet(isPresented: Binding(get: { shareImage != nil }, set: { if !$0 { shareImage = nil } })) {
            if let img = shareImage { ImageShareSheet(image: img) }
        }
        .sheet(item: $exportVerse) { v in
            ExportAyahSheet(surahName: surah.name, verse: v)
        }
        .sheet(item: Binding(get: { shareText.map { ShareItem(text: $0) } },
                             set: { shareText = $0?.text })) { item in
            ShareSheet(text: item.text)
        }
        .onAppear {
            lastSurah = surah.id
            let key = "readDays"
            let today = ISO8601DateFormatter().string(from: Calendar.current.startOfDay(for: Date()))
            var days = Set((UserDefaults.standard.string(forKey: key) ?? "").split(separator: ",").map(String.init))
            days.insert(today)
            UserDefaults.standard.set(days.sorted().joined(separator: ","), forKey: key)
            sessionStart = Date()
        }
        .onDisappear {
            if let start = sessionStart {
                let mins = Date().timeIntervalSince(start) / 60.0
                let total = UserDefaults.standard.double(forKey: "readMinutes") + mins
                UserDefaults.standard.set(total, forKey: "readMinutes")
            }
        }
    }
}


struct AyahCardView: View {
    var surahName: String
    var ayahText: String
    var ayahNumber: Int
    var sticker: Bool
    var theme: Color = emerald
    var body: some View {
        ZStack {
            if !sticker {
                LinearGradient(colors: [theme, theme.opacity(0.55)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Color.black.opacity(0.25)
            }
            VStack(spacing: 18) {
                Text("سورة \(surahName)").font(thuluth(sticker ? 44 : 40))
                    .foregroundColor(sticker ? theme : gold)
                    .shadow(color: sticker ? .white : .clear, radius: sticker ? 6 : 0)
                Text(ayahText).font(mushafFont(sticker ? 40 : 36))
                    .foregroundColor(sticker ? theme : .white)
                    .multilineTextAlignment(.center).lineSpacing(12)
                    .shadow(color: sticker ? .white : .clear, radius: sticker ? 6 : 0)
                    .shadow(color: sticker ? .white : .clear, radius: sticker ? 6 : 0)
                Text("﴿\(surahName): \(ayahNumber)﴾")
                    .font(.headline).foregroundColor(sticker ? gold : gold)
                if !sticker {
                    Text("7md").font(.caption).foregroundColor(.white.opacity(0.75))
                }
            }.padding(sticker ? 28 : 36)
            if sticker {
                RoundedRectangle(cornerRadius: 48).stroke(gold, lineWidth: 6).padding(10)
            } else {
                RoundedRectangle(cornerRadius: 36).stroke(gold, lineWidth: 2).padding(16)
            }
        }
        .frame(width: sticker ? 512 : 540, height: sticker ? 512 : 540)
        .background(sticker ? Color.clear : Color.black)
    }
}

@MainActor
func renderAyahImage(surahName: String, text: String, number: Int, sticker: Bool,
                     theme: Color = emerald) -> UIImage? {
    let renderer = ImageRenderer(content: AyahCardView(
        surahName: surahName, ayahText: text, ayahNumber: number, sticker: sticker, theme: theme))
    renderer.scale = sticker ? 1 : 2
    renderer.isOpaque = !sticker
    return renderer.uiImage
}


import ImageIO
import UniformTypeIdentifiers

func webpData(from image: UIImage) -> Data? {
    guard let cg = image.cgImage else { return nil }
    for quality in [0.85, 0.7, 0.55, 0.4, 0.3] {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data, UTType.webP.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg,
            [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        if data.length < 100_000 { return data as Data }
    }
    return nil
}

@MainActor
func sendWhatsAppSticker(surahName: String, text: String, number: Int, theme: Color) -> Bool {
    // واتساب يشترط من 3 إلى 30 ملصقاً في الحزمة، فنرسل الآية بثلاثة ألوان
    let themes = [theme, emerald, gold]
    var stickers: [[String: Any]] = []
    for t in themes {
        guard let img = renderAyahImage(surahName: surahName, text: text, number: number,
                                        sticker: true, theme: t),
              let data = webpData(from: img) else { return false }
        stickers.append(["image_data": data.base64EncodedString(), "emojis": ["📖"]])
    }
    let trayRenderer = ImageRenderer(content: AyahCardView(
        surahName: surahName, ayahText: text, ayahNumber: number, sticker: false, theme: theme)
        .frame(width: 96, height: 96))
    trayRenderer.scale = 1
    guard let tray = trayRenderer.uiImage, let trayData = tray.pngData(),
          trayData.count < 50_000 else { return false }
    let pack: [String: Any] = [
        "identifier": "mushafi-\(number)-\(Int(Date().timeIntervalSince1970))",
        "name": "مصحفي",
        "publisher": "7md",
        "tray_image": trayData.base64EncodedString(),
        "publisher_website": "",
        "privacy_policy_website": "",
        "license_agreement_website": "",
        "stickers": stickers
    ]
    guard let json = try? JSONSerialization.data(withJSONObject: pack) else { return false }
    UIPasteboard.general.setItems(
        [["net.whatsapp.third-party.sticker-pack": json]],
        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)])
    guard let url = URL(string: "whatsapp://stickerPack"),
          UIApplication.shared.canOpenURL(url) else { return false }
    UIApplication.shared.open(url)
    return true
}


struct ExportAyahSheet: View {
    var surahName: String
    var verse: Verse
    @State private var colorIndex = 0
    @State private var shareImage: UIImage? = nil
    @State private var exportVerse: Verse? = nil
    @Environment(\.dismiss) var dismiss
    var theme: Color { exportColors[colorIndex].1 }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    AyahCardView(surahName: surahName, ayahText: verse.text,
                                 ayahNumber: verse.id, sticker: false, theme: theme)
                        .scaleEffect(0.62).frame(width: 335, height: 335)
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                    Text("اختر لون التصدير: \(exportColors[colorIndex].0)")
                        .font(.headline)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 14) {
                        ForEach(Array(exportColors.enumerated()), id: \.offset) { idx, item in
                            Button { colorIndex = idx } label: {
                                Circle().fill(item.1).frame(width: 46, height: 46)
                                    .overlay(Circle().stroke(
                                        colorIndex == idx ? gold : Color.gray.opacity(0.3),
                                        lineWidth: colorIndex == idx ? 4 : 1))
                            }
                        }
                    }.padding(.horizontal)
                    Button {
                        shareImage = renderAyahImage(surahName: surahName, text: verse.text,
                                                     number: verse.id, sticker: false, theme: theme)
                    } label: {
                        Label("تصدير كبطاقة صورة", systemImage: "photo.fill")
                            .font(.headline).frame(maxWidth: .infinity).padding()
                            .background(emerald, in: RoundedRectangle(cornerRadius: 18))
                            .foregroundColor(.white)
                    }
                    Button {
                        let ok = sendWhatsAppSticker(surahName: surahName, text: verse.text,
                                                     number: verse.id, theme: theme)
                        if ok { dismiss() }
                    } label: {
                        Label("إضافة كملصق واتساب بخلفية مفرغة", systemImage: "face.smiling.fill")
                            .font(.headline).frame(maxWidth: .infinity).padding()
                            .background(gold.opacity(0.2), in: RoundedRectangle(cornerRadius: 18))
                            .foregroundColor(gold)
                    }
                    Text("7md").font(.caption).foregroundColor(.secondary)
                }.padding()
            }
            .navigationTitle("تصدير الآية")
            .toolbar { ToolbarItem(placement: .topBarLeading) {
                Button("إغلاق") { dismiss() }
            } }
            .sheet(isPresented: Binding(get: { shareImage != nil },
                                         set: { if !$0 { shareImage = nil } })) {
                if let img = shareImage { ImageShareSheet(image: img) }
            }
        }
    }
}

struct ImageShareSheet: UIViewControllerRepresentable {
    var image: UIImage
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) { }
}

struct ShareItem: Identifiable { var id = UUID(); var text: String }
struct ShareSheet: UIViewControllerRepresentable {
    var text: String
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [text], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) { }
}

struct KhatmahView: View {
    @AppStorage("completedSurahs") private var completedRaw = ""
    @AppStorage("khatmahDays") private var days = 30.0
    @State private var confirmReset = false
    var completed: Set<Int> { Set(completedRaw.split(separator: ",").compactMap { Int($0) }) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    ZStack {
                        Circle().stroke(Color(.systemGray5), lineWidth: 18).frame(width: 210, height: 210)
                        Circle().trim(from: 0, to: Double(completed.count) / 114.0)
                            .stroke(emerald, style: StrokeStyle(lineWidth: 18, lineCap: .round))
                            .frame(width: 210, height: 210).rotationEffect(.degrees(-90))
                        VStack {
                            Text("\(Int(Double(completed.count) / 114.0 * 100))٪")
                                .font(.system(size: 44, weight: .bold)).foregroundColor(emerald)
                            Text("\(completed.count) من 114 سورة").foregroundColor(.secondary)
                        }
                    }.padding(.top, 10)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("خطة الختمة: \(Int(days)) يوم").font(.headline)
                        Slider(value: $days, in: 7...90, step: 1).tint(emerald)
                        Text("المطلوب يومياً: \(Int(ceil(604.0 / days))) صفحة تقريباً، أي \(Int(ceil(114.0 / days))) سورة في اليوم")
                            .foregroundColor(.secondary)
                        if completed.count < 114 {
                            Text("بقي \(114 - completed.count) سورة، وتخلص في \(Int(ceil(Double(114 - completed.count) / max(1, 114.0 / days)))) يوم على خطتك")
                                .foregroundColor(gold).bold()
                        } else {
                            Text("بارك الله فيك، أتممت الختمة 🎉").foregroundColor(emerald).bold()
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding()
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
                    Button(role: .destructive) { confirmReset = true } label: {
                        Label("بدء ختمة جديدة", systemImage: "arrow.counterclockwise")
                            .font(.headline).frame(maxWidth: .infinity).padding()
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
                    }
                    Text("علّم كل سورة تتمها من صفحة القراءة وسيتقدم شريط ختمتك")
                        .font(.caption).foregroundColor(.secondary)
                    Text("7md").font(.caption).foregroundColor(.secondary)
                }.padding()
            }
            .navigationTitle("ختمتي")
            .toolbar { ToolbarItem(placement: .topBarLeading) { AppearanceToggle() } }
            .confirmationDialog("بدء ختمة جديدة؟ سيُصفَّر تقدمك", isPresented: $confirmReset) {
                Button("نعم، ابدأ من جديد", role: .destructive) { completedRaw = "" }
                Button("إلغاء", role: .cancel) { }
            }
        }
    }
}

struct TasbihView: View {
    @State private var count = 0
    @State private var dhikr = "سُبْحَانَ ٱللَّهِ"
    @State private var target = 33
    let adhkar = ["سُبْحَانَ ٱللَّهِ", "ٱلْحَمْدُ لِلَّهِ", "ٱللَّهُ أَكْبَرُ",
                  "لَا إِلَٰهَ إِلَّا ٱللَّهُ", "أَسْتَغْفِرُ ٱللَّهَ",
                  "ٱللَّهُمَّ صَلِّ عَلَىٰ مُحَمَّدٍ"]
    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Picker("الذكر", selection: $dhikr) {
                    ForEach(adhkar, id: \.self) { Text($0).tag($0) }
                }.pickerStyle(.menu).tint(emerald)
                Picker("الهدف", selection: $target) {
                    Text("33").tag(33); Text("100").tag(100); Text("500").tag(500)
                }.pickerStyle(.segmented)
                Button {
                    count += 1
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    if count == target {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                } label: {
                    ZStack {
                        Circle().stroke(Color(.systemGray5), lineWidth: 16).frame(width: 260, height: 260)
                        Circle().trim(from: 0, to: min(1, Double(count) / Double(target)))
                            .stroke(gold, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                            .frame(width: 260, height: 260).rotationEffect(.degrees(-90))
                        VStack(spacing: 8) {
                            Text(dhikr).font(.title2.bold()).foregroundColor(emerald)
                                .multilineTextAlignment(.center).padding(.horizontal, 30)
                            Text("\(count)").font(.system(size: 64, weight: .bold))
                            Text("من \(target) • المس للعد").font(.caption).foregroundColor(.secondary)
                        }
                    }
                }.buttonStyle(.plain)
                Button(role: .destructive) { count = 0 } label: {
                    Label("تصفير", systemImage: "arrow.counterclockwise")
                }
                Text("7md").font(.caption).foregroundColor(.secondary)
            }.padding()
            .navigationTitle("المسبحة")
            .toolbar { ToolbarItem(placement: .topBarLeading) { AppearanceToggle() } }
            .onChange(of: dhikr) { _ in count = 0 }
        }
    }
}

struct StatsView: View {
    @EnvironmentObject var store: QuranStore
    @AppStorage("completedSurahs") private var completedRaw = ""
    var completed: Set<Int> { Set(completedRaw.split(separator: ",").compactMap { Int($0) }) }
    var readDays: Set<String> {
        Set((UserDefaults.standard.string(forKey: "readDays") ?? "").split(separator: ",").map(String.init))
    }
    var streak: Int {
        var count = 0
        var day = Calendar.current.startOfDay(for: Date())
        let fmt = ISO8601DateFormatter()
        if !readDays.contains(fmt.string(from: day)) {
            day = Calendar.current.date(byAdding: .day, value: -1, to: day) ?? day
        }
        while readDays.contains(fmt.string(from: day)) {
            count += 1
            day = Calendar.current.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return count
    }
    var versesDone: Int {
        store.surahs.filter { completed.contains($0.id) }.reduce(0) { $0 + $1.total_verses }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                        statCard("\(streak)", "يوم متتالٍ من القراءة", "flame.fill", gold)
                        statCard("\(readDays.count)", "يوم قرأت فيه", "calendar", emerald)
                        statCard("\(completed.count)", "سورة أتممتها", "book.fill", emerald)
                        statCard("\(versesDone)", "آية أتممتها", "text.book.closed.fill", gold)
                        statCard("\(Int(UserDefaults.standard.double(forKey: "readMinutes")))", "دقيقة قراءة", "clock.fill", emerald)
                        statCard("\(Int(Double(completed.count) / 114.0 * 100))٪", "من الختمة", "target", gold)
                    }
                    Text("تُحسب أيامك ودقائقك تلقائياً كل ما فتحت سورة وقرأت، وعلّم السور التي تتمها من صفحة القراءة.")
                        .font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center)
                    Text("7md").font(.caption).foregroundColor(.secondary)
                }.padding()
            }
            .navigationTitle("إحصائياتي")
            .toolbar { ToolbarItem(placement: .topBarLeading) { AppearanceToggle() } }
        }
    }
    func statCard(_ value: String, _ label: String, _ icon: String, _ color: Color) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.title2).foregroundColor(color)
            Text(value).font(.system(size: 36, weight: .bold)).foregroundColor(color)
            Text(label).font(.caption).foregroundColor(.secondary)
        }.frame(maxWidth: .infinity).padding(.vertical, 22)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 22))
    }
}
