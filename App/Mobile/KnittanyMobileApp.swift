import SwiftUI

@main
struct KnittanyMobileApp: App {
    @State private var model = MobileModel()

    var body: some Scene {
        WindowGroup {
            ProjectList()
                .environment(model)
                .onOpenURL { model.receive($0) }
        }
    }
}
