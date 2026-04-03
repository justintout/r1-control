import SwiftUI

@main
struct R1RemoteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // No window — menubar only
        Settings { EmptyView() }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var hidManager: R1HIDManager!
    private var gestureRecognizer: GestureRecognizer!
    private var actionDispatcher: ActionDispatcher!
    private var config: R1Config!

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single instance guard: if another copy is already running, quit
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        if running.count > 1 {
            print("[R1Remote] Another instance is already running, quitting.")
            NSApp.terminate(nil)
            return
        }

        // Hide dock icon
        NSApp.setActivationPolicy(.accessory)

        config = R1Config.load()
        actionDispatcher = ActionDispatcher()
        gestureRecognizer = GestureRecognizer { [weak self] gesture in
            guard let self, let action = self.config.actions[gesture] else { return }
            self.actionDispatcher.execute(action)
            DispatchQueue.main.async { self.updateMenu() }
        }

        hidManager = R1HIDManager { [weak self] report in
            self?.gestureRecognizer.feed(report)
        }
        hidManager.onConnectionChange = { [weak self] _ in
            DispatchQueue.main.async { self?.updateMenu() }
        }

        setupMenuBar()
        hidManager.start()
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "circle.dotted.circle", accessibilityDescription: "R1 Remote")
            button.image?.size = NSSize(width: 18, height: 18)
        }
        updateMenu()
    }

    func updateMenu() {
        let menu = NSMenu()

        // Connection status
        let connected = hidManager.isConnected
        let statusTitle = connected ? "R1 Ring: Connected" : "R1 Ring: Disconnected"
        let statusItem = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        statusItem.image = NSImage(systemSymbolName: connected ? "checkmark.circle.fill" : "xmark.circle",
                                   accessibilityDescription: nil)
        menu.addItem(statusItem)
        menu.addItem(.separator())

        // Last gesture
        if let last = gestureRecognizer.lastGesture {
            menu.addItem(NSMenuItem(title: "Last: \(last.displayName)", action: nil, keyEquivalent: ""))
        }
        menu.addItem(.separator())

        // Current mappings summary
        let mappingsTitle = NSMenuItem(title: "Mappings", action: nil, keyEquivalent: "")
        mappingsTitle.isEnabled = false
        menu.addItem(mappingsTitle)

        for gesture in R1Gesture.allCases {
            let action = config.actions[gesture]
            let desc = action?.shortDescription ?? "unmapped"
            let item = NSMenuItem(title: "  \(gesture.displayName) → \(desc)", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }

        menu.addItem(.separator())

        // Edit config
        let editItem = NSMenuItem(title: "Edit Config…", action: #selector(openConfig), keyEquivalent: ",")
        editItem.target = self
        menu.addItem(editItem)

        // Reload config
        let reloadItem = NSMenuItem(title: "Reload Config", action: #selector(reloadConfig), keyEquivalent: "r")
        reloadItem.target = self
        menu.addItem(reloadItem)

        menu.addItem(.separator())

        // Quit
        let quitItem = NSMenuItem(title: "Quit R1 Remote", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        self.statusItem.menu = menu

        // Update icon based on connection
        if let button = self.statusItem.button {
            button.image = NSImage(
                systemSymbolName: connected ? "circle.dotted.circle.fill" : "circle.dotted.circle",
                accessibilityDescription: "R1 Remote"
            )
            button.image?.size = NSSize(width: 18, height: 18)
        }
    }

    @objc private func openConfig() {
        let path = R1Config.configPath
        // Create default config if it doesn't exist
        if !FileManager.default.fileExists(atPath: path) {
            config.save()
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    @objc private func reloadConfig() {
        config = R1Config.load()
        updateMenu()
    }

    @objc private func quit() {
        hidManager.stop()
        NSApp.terminate(nil)
    }
}
