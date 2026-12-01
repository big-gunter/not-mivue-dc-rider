import SwiftUI

@main
struct NotMiVueDCRiderApp: App {
    @State private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootShellView()
                .environment(store)
        }
    }
}
