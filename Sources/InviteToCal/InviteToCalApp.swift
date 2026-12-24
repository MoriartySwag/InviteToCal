import SwiftUI

@main
struct InviteToCalApp: App {
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        Window("InviteToCal", id: "main") {
            MainWindow(model: model)
        }
        .defaultSize(width: 1100, height: 720)
    }
}
