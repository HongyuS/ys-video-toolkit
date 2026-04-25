import SwiftUI
import YSVideoPlayerCore

@main
struct YSVideoPlayerApp: App {
    @State private var navigationPath = NavigationPath()
    
    var body: some Scene {
        WindowGroup {
            NavigationStack(path: $navigationPath) {
                ContentView { article in
                    navigationPath.append(article)
                }
            }
        }
        .defaultSize(width: 1200, height: 800)
        
        Settings {
            SettingsView()
        }
    }
}
