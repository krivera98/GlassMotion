import SwiftUI
import WidgetKit

@main
struct GlassMotionApp: App {
    @State private var tab = 0
    /// A link from the board widget: add a note or drawing, or edit something.
    @State private var boardRequest: BoardLink.Request?

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                ContentView()
                    .tabItem { Label("Media", systemImage: "photo.stack") }
                    .tag(0)
                SkyView()
                    .tabItem { Label("Sky", systemImage: "sparkles") }
                    .tag(1)
                PassView()
                    .tabItem { Label("Pass", systemImage: "ticket") }
                    .tag(2)
                BoardsView(request: $boardRequest)
                    .tabItem { Label("Board", systemImage: "pin") }
                    .tag(3)
                LightsView()
                    .tabItem { Label("Lights", systemImage: "lightswitch.on") }
                    .tag(4)
            }
            // A Wallet boarding pass shared to GlassMotion (Files or Mail > Share > GlassMotion).
            .onOpenURL { url in
                if let request = BoardLink.request(from: url) {
                    tab = 3
                    boardRequest = request
                    return
                }
                guard url.isFileURL else { return }
                Task {
                    guard let found = try? await BoardingPassImport.read(file: url) else { return }
                    var passes = PassStore.load()
                    passes.flight = found.apply(to: passes.flight)
                    PassStore.save(passes)
                    WidgetCenter.shared.reloadTimelines(ofKind: "GlassMotionWidget")
                    NotificationCenter.default.post(name: .passesChanged, object: nil)
                    tab = 2
                }
            }
        }
    }
}

extension Notification.Name {
    static let passesChanged = Notification.Name("GlassMotion.passesChanged")
}
