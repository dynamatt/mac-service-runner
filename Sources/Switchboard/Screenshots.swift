#if canImport(AppKit)
import AppKit
import SwiftUI
import SwitchboardCore

/// `Switchboard --screenshots <dir>` renders the real views with sample data to PNGs for the README.
/// CI runs it on macOS; nothing is started and the user's config is not used.
enum Screenshots {
    static var requestedDirectory: URL? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--screenshots"), i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1], isDirectory: true)
    }

    static func render(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = sampleStore()
        for dark in [false, true] {
            let theme = dark ? "dark" : "light"
            write(DesktopShot(store: store, dark: dark), dark: dark, to: directory.appendingPathComponent("menu-\(theme).png"))
            write(MenuBarStrip(store: store, dark: dark, compact: true), dark: dark,
                  to: directory.appendingPathComponent("menubar-\(theme).png"))
        }
        // The app icon exactly as Finder draws it from the bundled AppIcon.icns.
        let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        icon.size = NSSize(width: 256, height: 256)
        if let tiff = icon.tiffRepresentation(using: .none, factor: 2),
           let rep = NSBitmapImageRep(data: tiff) {
            try? rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("icon.png"))
        }
        print("Screenshots written to \(directory.path)")
    }

    private static func sampleStore() -> ServiceStore {
        let services = [
            ServiceConfig(name: "Docs site", command: "python3 -m http.server 8000",
                          url: URL(string: "http://localhost:8000")),
            ServiceConfig(name: "Jupyter Lab", command: "jupyter lab --no-browser --port 8888",
                          url: URL(string: "http://localhost:8888/lab")),
            ServiceConfig(name: "Frontend (Vite)", command: "npm run dev",
                          url: URL(string: "http://localhost:5173")),
            ServiceConfig(name: "Redis", command: "redis-server --port 6379"),
        ]
        let states: [String: RunState] = [
            "Docs site": .running(since: Date()),
            "Jupyter Lab": .running(since: Date()),
            "Frontend (Vite)": .failed("Exited with code 1"),
        ]
        return ServiceStore(preview: services, states: states)
    }

    /// Draws a view in an off-screen window at 2x and saves it as PNG.
    private static func write<V: View>(_ view: V, dark: Bool, to url: URL) {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view
            .environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.controlActiveState, .key))
        host.appearance = appearance
        let size = host.fittingSize
        let window = KeyWindow(contentRect: NSRect(x: -20000, y: -20000, width: size.width, height: size.height),
                               styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = appearance
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        // Draw controls in their active style, as they are when the real menu is open.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))  // let SwiftUI lay out and draw

        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                                         pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        window.orderOut(nil)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// Borderless windows can't become key by default; the menu's window can.
private final class KeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    // CI runners have no focused user session, so report "active" ourselves.
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

/// The open menu hanging below a menu bar, on a plain desktop background.
private struct DesktopShot: View {
    @ObservedObject var store: ServiceStore
    let dark: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            MenuBarStrip(store: store, dark: dark, compact: false)
            MenuContent(store: store)
                .background(dark ? Color(white: 0.16) : Color(white: 0.97))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.15)))
                .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
                .padding(.trailing, 120)
                .padding(.bottom, 40)
        }
        .frame(width: 620)
        .background(LinearGradient(
            colors: dark
                ? [Color(red: 0.13, green: 0.17, blue: 0.29), Color(red: 0.05, green: 0.06, blue: 0.10)]
                : [Color(red: 0.62, green: 0.75, blue: 0.94), Color(red: 0.86, green: 0.89, blue: 0.97)],
            startPoint: .top, endPoint: .bottom))
    }
}

private struct MenuBarStrip: View {
    @ObservedObject var store: ServiceStore
    let dark: Bool
    let compact: Bool

    var body: some View {
        HStack(spacing: 16) {
            if !compact {
                Text("Finder").fontWeight(.bold)
                Text("File")
                Text("Edit")
                Text("View")
            }
            Spacer(minLength: 0)
            MenuBarLabel(store: store)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
            Image(systemName: "wifi")
            Text("Wed 2 Dec  9:41")
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 14)
        .frame(width: compact ? 240 : nil, height: 26)
        .background(dark ? Color(white: 0.11) : Color(white: 0.94))
    }
}
#endif
