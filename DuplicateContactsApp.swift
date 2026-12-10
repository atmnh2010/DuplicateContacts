import SwiftUI

@main
struct DuplicateContactsApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                // الواجهة عربية بالكامل، لذا نفرض اتجاه اليمين إلى اليسار.
                .environment(\.layoutDirection, .rightToLeft)
        }
    }
}
