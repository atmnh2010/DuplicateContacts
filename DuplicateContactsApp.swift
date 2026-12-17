import SwiftUI

@main
struct DuplicateContactsApp: App {
    @AppStorage("appearanceMode") private var appearanceMode = "light"
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.layoutDirection, .rightToLeft)
                .preferredColorScheme(appearanceMode == "dark" ? .dark : .light)
        }
    }
}
