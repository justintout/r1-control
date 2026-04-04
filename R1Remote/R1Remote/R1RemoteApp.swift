import SwiftUI
import ServiceManagement

@main
struct R1RemoteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // No window — menubar only (setup window is shown imperatively)
        Settings { EmptyView() }
    }
}

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var hidManager: R1HIDManager?
    private var gestureRecognizer: GestureRecognizer?
    private var actionDispatcher: ActionDispatcher?
    private var config: R1Config?
    private var setupWindow: NSWindow?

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

        if needsPermissions() {
            showSetupWindow()
        } else {
            startApp()
        }
    }

    private func needsPermissions() -> Bool {
        let accessibility = AXIsProcessTrusted()
        // No direct API to check Input Monitoring, but if accessibility is missing we need setup
        return !accessibility
    }

    func startApp() {
        guard hidManager == nil else { return }  // already started

        config = R1Config.load()
        actionDispatcher = ActionDispatcher()
        gestureRecognizer = GestureRecognizer { [weak self] gesture in
            guard let self, let action = self.config?.actions[gesture] else { return }
            self.actionDispatcher?.execute(action)
            DispatchQueue.main.async { self.updateMenu() }
        }

        hidManager = R1HIDManager { [weak self] report in
            self?.gestureRecognizer?.feed(report)
        }
        hidManager?.onConnectionChange = { [weak self] _ in
            DispatchQueue.main.async { self?.updateMenu() }
        }

        setupMenuBar()
        hidManager?.start()
    }

    private func showSetupWindow() {
        // Show in dock temporarily so the window is visible
        NSApp.setActivationPolicy(.regular)

        let setupView = SetupView(appDelegate: self)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 340),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "R1 Remote Setup"
        window.contentView = NSHostingView(rootView: setupView)
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        setupWindow = window
    }

    func dismissSetup() {
        setupWindow?.close()
        setupWindow = nil
        NSApp.setActivationPolicy(.accessory)
        startApp()
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "circle.dotted.circle", accessibilityDescription: "R1 Remote")
            button.image?.size = NSSize(width: 18, height: 18)
        }
        updateMenu()
    }

    func updateMenu() {
        guard hidManager != nil else { return }
        let menu = NSMenu()

        // Connection status
        let connected = hidManager?.isConnected ?? false
        let statusTitle = connected ? "R1 Ring: Connected" : "R1 Ring: Disconnected"
        let statusItem = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        statusItem.image = NSImage(systemSymbolName: connected ? "checkmark.circle.fill" : "xmark.circle",
                                   accessibilityDescription: nil)
        menu.addItem(statusItem)
        menu.addItem(.separator())

        // Last gesture
        if let last = gestureRecognizer?.lastGesture {
            menu.addItem(NSMenuItem(title: "Last: \(last.displayName)", action: nil, keyEquivalent: ""))
        }
        menu.addItem(.separator())

        // Current mappings summary
        let mappingsTitle = NSMenuItem(title: "Mappings", action: nil, keyEquivalent: "")
        mappingsTitle.isEnabled = false
        menu.addItem(mappingsTitle)

        for gesture in R1Gesture.allCases {
            let action = config?.actions[gesture]
            let desc = action?.shortDescription ?? "unmapped"
            let item = NSMenuItem(title: "  \(gesture.displayName) → \(desc)", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }

        menu.addItem(.separator())

        // Edit config
        let editItem = NSMenuItem(title: "Edit Config...", action: #selector(openConfig), keyEquivalent: ",")
        editItem.target = self
        menu.addItem(editItem)

        // Reload config
        let reloadItem = NSMenuItem(title: "Reload Config", action: #selector(reloadConfig), keyEquivalent: "r")
        reloadItem.target = self
        menu.addItem(reloadItem)

        menu.addItem(.separator())

        // Launch at Login
        let launchItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        launchItem.target = self
        launchItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(launchItem)

        menu.addItem(.separator())

        // Quit
        let quitItem = NSMenuItem(title: "Quit R1 Remote", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        self.statusItem?.menu = menu

        // Update icon based on connection
        if let button = self.statusItem?.button {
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
            config?.save()
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    @objc private func reloadConfig() {
        config = R1Config.load()
        updateMenu()
    }

    @objc private func toggleLaunchAtLogin() {
        if SMAppService.mainApp.status == .enabled {
            try? SMAppService.mainApp.unregister()
        } else {
            try? SMAppService.mainApp.register()
        }
        updateMenu()
    }

    @objc private func quit() {
        hidManager?.stop()
        NSApp.terminate(nil)
    }
}

// MARK: - Setup Window

struct SetupView: View {
    let appDelegate: AppDelegate
    @State private var accessibilityGranted = AXIsProcessTrusted()
    @State private var inputMonitoringOpened = false
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            // Header
            VStack(spacing: 8) {
                Image(systemName: "circle.dotted.circle")
                    .font(.system(size: 48))
                    .foregroundColor(.accentColor)
                Text("R1 Remote")
                    .font(.title)
                    .fontWeight(.semibold)
                Text("Grant the permissions below so R1 Remote can read your ring and send keystrokes.")
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }
            .padding(.top, 24)
            .padding(.bottom, 20)

            // Permission rows
            VStack(spacing: 12) {
                PermissionRow(
                    title: "Accessibility",
                    description: "Required to send keystrokes and intercept media keys",
                    granted: accessibilityGranted,
                    action: {
                        AXIsProcessTrustedWithOptions(
                            [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
                        )
                    }
                )

                PermissionRow(
                    title: "Input Monitoring",
                    description: "Required to read HID reports from the ring",
                    granted: inputMonitoringOpened,
                    buttonLabel: "Open Settings",
                    action: {
                        // No direct API to check or prompt — open the pane
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                            NSWorkspace.shared.open(url)
                        }
                        inputMonitoringOpened = true
                    }
                )
            }
            .padding(.horizontal, 32)

            Spacer()

            // Continue button
            HStack {
                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Continue") {
                    appDelegate.dismissSetup()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!accessibilityGranted)
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 20)
        }
        .frame(width: 480, height: 340)
        .onReceive(timer) { _ in
            accessibilityGranted = AXIsProcessTrusted()
        }
    }
}

struct PermissionRow: View {
    let title: String
    let description: String
    let granted: Bool
    var buttonLabel: String = "Grant Access"
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundColor(granted ? .green : .secondary)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(description)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()

            if !granted {
                Button(buttonLabel) {
                    action()
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
    }
}
