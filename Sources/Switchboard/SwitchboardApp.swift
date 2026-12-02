#if canImport(AppKit)
import AppKit
import SwiftUI

@main
struct SwitchboardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent(store: appDelegate.store)
        } label: {
            MenuBarLabel(store: appDelegate.store)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = ServiceStore()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)  // menu bar only, no Dock icon
        if let directory = Screenshots.requestedDirectory {
            Screenshots.render(to: directory)
            NSApp.terminate(nil)
            return
        }
        store.startAutostartServices()
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.terminateAll()
    }
}
#else
// Switchboard is a macOS app. This stub lets the package build (and its tests run) elsewhere.
@main
enum SwitchboardApp {
    static func main() { print("Switchboard requires macOS.") }
}
#endif
