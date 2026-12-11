import SwiftUI

@main
struct GlassMotionApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                ContentView()
                    .tabItem { Label("Media", systemImage: "photo.stack") }
                SkyView()
                    .tabItem { Label("Sky", systemImage: "sparkles") }
                PassView()
                    .tabItem { Label("Pass", systemImage: "ticket") }
            }
        }
    }
}
