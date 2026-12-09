import SwiftUI

@main
struct DuotoneApp: App {
    var body: some Scene {
        WindowGroup {
            DuotoneRootView()
                .preferredColorScheme(.dark)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
                .defersSystemGestures(on: .bottom)
        }
    }
}
