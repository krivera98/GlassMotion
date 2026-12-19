import SwiftUI
import WidgetKit

@main
struct GlassMotionApp: App {
    @State private var tab = 0
    /// A link from the board widget: add a note or drawing, or edit something.
    @State private var boardRequest: BoardLink.Request?
    /// The companion widget's + button: open the Companion tab ready to type.
    @State private var companionAsk = false

    init() {
        // Souvenirs: iOS relaunches the app in the background for a visit, so listening
        // starts again here each time.
        CompanionVisits.shared.startIfEnabled()
    }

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
                CompanionView(askRequest: $companionAsk)
                    .tabItem { Label("Companion", systemImage: "pawprint.fill") }
                    .tag(5)
            }
            // A Wallet boarding pass shared to GlassMotion (Files or Mail > Share > GlassMotion).
            .onOpenURL { url in
                if CompanionLink.isCompanion(url) {
                    tab = 5
                    companionAsk = CompanionLink.wantsAsk(url)
                    return
                }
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
                    WidgetCenter.shared.reloadAllTimelines()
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
