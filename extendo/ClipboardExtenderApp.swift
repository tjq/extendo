#if os(macOS)
import SwiftUI

@main
struct ClipboardExtenderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
#endif
