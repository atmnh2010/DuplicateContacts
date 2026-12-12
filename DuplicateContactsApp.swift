import SwiftUI

@main
struct DuplicateContactsApp: App {
    init() {
        // تسجيل الخطوط العربية المضمّنة قبل عرض أي واجهة.
        ArabicFonts.registerAll()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                // الواجهة عربية بالكامل، لذا نفرض اتجاه اليمين إلى اليسار.
                .environment(\.layoutDirection, .rightToLeft)
        }
    }
}
