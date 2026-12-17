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
                    Text("الحقوق محفوظة أبوتركي").font(.caption).foregroundColor(.secondary).padding(.top, 6)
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
    @AppStorage("completedSurahs") private var completedRaw = ""
    var completed: Set<Int> { Set(completedRaw.split(separator: ",").compactMap { Int($0) }) }
    var filtered: [Surah] {
        query.isEmpty ? store.surahs : store.surahs.filter {
            $0.name.contains(query) || "\($0.id)" == query
        }
    }
    var body: some View {
        NavigationStack {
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
            .searchable(text: $query, prompt: "ابحث عن سورة")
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
                if surah.id != 1 && surah.id != 9 {
                    Text("بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ")
                        .font(mushafFont(fontSize)).foregroundColor(gold)
                }
                ForEach(surah.verses) { v in
                    HStack(alignment: .top, spacing: 10) {
                        Text(v.text).font(mushafFont(fontSize)).lineSpacing(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ZStack {
                            Circle().stroke(gold, lineWidth: 1.2).frame(width: 36, height: 36)
                            Text("\(v.id)").font(.caption.bold()).foregroundColor(emerald)
                        }
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .onLongPressGesture {
                        shareText = "\(v.text)\n﴿\(surah.name): \(v.id)﴾"
                    }
                    Divider()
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
                Text("اضغط مطولاً على أي آية لمشاركتها").font(.caption).foregroundColor(.secondary)
                Text("الحقوق محفوظة أبوتركي").font(.caption).foregroundColor(.secondary)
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
        .sheet(item: Binding(get: { shareText.map { ShareItem(text: $0) } },
                             set: { shareText = $0?.text })) { item in
            ShareSheet(text: item.text)
        }
        .onAppear { lastSurah = surah.id }
    }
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
                    Text("الحقوق محفوظة أبوتركي").font(.caption).foregroundColor(.secondary)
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
                Text("الحقوق محفوظة أبوتركي").font(.caption).foregroundColor(.secondary)
            }.padding()
            .navigationTitle("المسبحة")
            .toolbar { ToolbarItem(placement: .topBarLeading) { AppearanceToggle() } }
            .onChange(of: dhikr) { _ in count = 0 }
        }
    }
}
