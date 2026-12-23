import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let settings = AppSettings.shared
    private var overlay: OverlayController!
    private var statusItem: NSStatusItem!
    private var pauseItem: NSMenuItem!
    private var fireplaceItem: NSMenuItem!
    private var treeItem: NSMenuItem!
    private var lightsItem: NSMenuItem!
    private var catItem: NSMenuItem!
    private var toryItem: NSMenuItem!
    private var corgiItem: NSMenuItem!
    private var bearItem: NSMenuItem!
    private var settingsWindow: NSWindow?
    private var settingsFrame: NSRect?      // where it was when last closed

    func applicationDidFinishLaunching(_ notification: Notification) {
        overlay = OverlayController(settings: settings)
        overlay.start()
        setupStatusItem()

        let firstLaunchKey = "SnowyCat.didLaunchBefore"
        if !UserDefaults.standard.bool(forKey: firstLaunchKey) || CommandLine.arguments.contains("--settings") {
            UserDefaults.standard.set(true, forKey: firstLaunchKey)
            showSettings()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    // MARK: Menu bar

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "SnowyCat")
            image?.isTemplate = true
            button.image = image
        }

        let menu = NSMenu()
        menu.delegate = self
        pauseItem = NSMenuItem(title: "Pause Snow", action: #selector(togglePause), keyEquivalent: "p")
        pauseItem.target = self
        menu.addItem(pauseItem)

        let bury = NSMenuItem(title: "Bury My Desktop", action: #selector(buryDesktop), keyEquivalent: "")
        bury.target = self
        menu.addItem(bury)
        let clear = NSMenuItem(title: "Shake It All Off", action: #selector(clearAll), keyEquivalent: "")
        clear.target = self
        menu.addItem(clear)

        fireplaceItem = NSMenuItem(title: "Fireplace", action: #selector(toggleFireplace), keyEquivalent: "")
        fireplaceItem.target = self
        menu.addItem(fireplaceItem)
        treeItem = NSMenuItem(title: "Christmas Tree", action: #selector(toggleTree), keyEquivalent: "")
        lightsItem = NSMenuItem(title: "Lights on Windows", action: #selector(toggleLights), keyEquivalent: "")
        treeItem.target = self
        lightsItem.target = self
        menu.addItem(treeItem)
        menu.addItem(lightsItem)
        catItem = NSMenuItem(title: "Lana", action: #selector(toggleCat), keyEquivalent: "")
        catItem.target = self
        menu.addItem(catItem)
        toryItem = NSMenuItem(title: "Tory", action: #selector(toggleTory), keyEquivalent: "")
        toryItem.target = self
        menu.addItem(toryItem)
        corgiItem = NSMenuItem(title: "Biscuit", action: #selector(toggleCorgi), keyEquivalent: "")
        corgiItem.target = self
        menu.addItem(corgiItem)
        bearItem = NSMenuItem(title: "Mishytka", action: #selector(toggleBear), keyEquivalent: "")
        bearItem.target = self
        menu.addItem(bearItem)
        let call = NSMenuItem(title: "Call the Pets", action: #selector(callCat), keyEquivalent: "")
        call.target = self
        menu.addItem(call)

        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit SnowyCat", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        pauseItem.title = settings.config.paused ? "Resume Snow" : "Pause Snow"
        fireplaceItem.state = settings.config.fireplace ? .on : .off
        treeItem.state = settings.config.christmasTree ? .on : .off
        lightsItem.state = settings.config.windowLights ? .on : .off
        catItem.state = settings.config.blackCat ? .on : .off
        toryItem.state = settings.config.brownCat ? .on : .off
        corgiItem.state = settings.config.corgi ? .on : .off
        bearItem.state = settings.config.bear ? .on : .off
    }

    @objc private func togglePause() { settings.config.paused.toggle() }
    @objc private func buryDesktop() { overlay.buryDesktop() }
    @objc private func clearAll() { overlay.clearAllSnow() }
    @objc private func toggleFireplace() { settings.config.fireplace.toggle() }
    @objc private func toggleTree() { settings.config.christmasTree.toggle() }
    @objc private func toggleLights() { settings.config.windowLights.toggle() }
    @objc private func toggleCat() { settings.config.blackCat.toggle() }
    @objc private func toggleTory() { settings.config.brownCat.toggle() }
    @objc private func toggleCorgi() { settings.config.corgi.toggle() }
    @objc private func toggleBear() { settings.config.bear.toggle() }
    @objc private func callCat() {
        if !settings.config.blackCat && !settings.config.brownCat && !settings.config.corgi && !settings.config.bear {
            settings.config.blackCat = true
            settings.config.brownCat = true
            settings.config.corgi = true
            settings.config.bear = true
        }
        overlay.callPets()
    }
    @objc private func openSettings() { showSettings() }

    // MARK: Settings window

    private func showSettings() {
        if settingsWindow == nil {
            let view = SettingsView(
                store: settings,
                actions: PlayActions(
                    buryDesktop: { [weak self] in self?.overlay.buryDesktop() },
                    clearAllSnow: { [weak self] in self?.overlay.clearAllSnow() },
                    resetFireplace: { [weak self] in self?.overlay.fireplace.resetPosition() },
                    resetTree: { [weak self] in self?.overlay.tree.resetPosition() },
                    callPets: { [weak self] in self?.overlay.callPets() },
                    bringPetsTogether: { [weak self] in self?.overlay.petDirector.bringTogether() }
                )
            )
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 820, height: 560),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            window.title = "SnowyCat"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = NSHostingView(rootView: view)
            window.isReleasedWhenClosed = false
            window.delegate = self
            if let f = settingsFrame { window.setFrame(f, display: false) } else { window.center() }
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// Lets go of the whole window: kept around, its animated previews would go on running out of sight.
    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow, w === settingsWindow else { return }
        settingsFrame = w.frame
        settingsWindow = nil
        DispatchQueue.main.async { w.contentView = nil }
    }
}
