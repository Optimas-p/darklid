import AppKit

/// Menu bar icon and the app menu.
/// The icon shows only the state read from the system (`pmset -g`); the app never stores the mode.
/// All pmset calls go through one private serial queue; UI updates happen on the main thread.
final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let queue = DispatchQueue(label: "com.wodevelopment.offscreenswitcher.pmset")
    private var timer: Timer?

    // Main thread only.
    private var displayedState: SleepState = .unknown   // last value read from the system (for display)
    private var refreshInFlight = false
    private var lastAutoOff: String?
    private var notice: String?
    private var noticeShown = false
    private weak var statusLineItem: NSMenuItem?
    private weak var toggleItem: NSMenuItem?

    // pmset queue only.
    private var lastAutoOffFailure: Date?

    // MARK: - Startup

    func start() {
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        applyIcon(.unknown)

        NotificationCenter.default.addObserver(
            self, selector: #selector(thermalStateChanged),
            name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(willPowerOff),
            name: NSWorkspace.willPowerOffNotification, object: nil)

        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        refresh()
    }

    /// Returns to normal sleep: on quit, logout and Mac shutdown.
    /// The timer is not stopped: if the shutdown is cancelled, the icon keeps showing the actual state.
    func returnToNormal() {
        queue.sync {
            if PowerControl.read() != .off {
                _ = PowerControl.set(false)
            }
        }
    }

    // MARK: - State reading and protection

    private func currentBlock() -> BlockReason? {
        let power = PowerSourceMonitor.current()
        return protectionBlock(
            thermal: ProcessInfo.processInfo.thermalState,
            onBattery: power.onBattery,
            batteryPercent: power.percent)
    }

    private static func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    /// Reads the state and updates the icon; if the mode is on and protection triggers, turns it off.
    func refresh() {
        guard !refreshInFlight else { return }
        refreshInFlight = true
        queue.async { [weak self] in
            guard let self = self else { return }
            var state = PowerControl.read()
            var autoOff: String?
            var failure: String?

            if state == .on, let reason = self.currentBlock() {
                let now = Date()
                let throttled = self.lastAutoOffFailure.map { now.timeIntervalSince($0) < 10 } ?? false
                if !throttled {
                    let result = PowerControl.set(false)
                    state = result.state
                    if result.ok {
                        self.lastAutoOffFailure = nil
                        autoOff = "\(reason.message), \(Self.timeString(now))"
                    } else {
                        self.lastAutoOffFailure = now
                        failure = "Could not turn off (\(reason.message)): \(result.error ?? "error")"
                    }
                }
            }

            DispatchQueue.main.async {
                self.refreshInFlight = false
                self.apply(state)
                if let autoOff = autoOff { self.lastAutoOff = autoOff }
                if let failure = failure { self.setNotice(failure) }
            }
        }
    }

    @objc private func thermalStateChanged() {
        // The notification may arrive on any thread; controller state is touched on the main thread only.
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    @objc private func willPowerOff() {
        returnToNormal()
    }

    // MARK: - Icon

    private func apply(_ state: SleepState) {
        displayedState = state
        applyIcon(state)
        statusLineItem?.title = Self.statusLine(for: state)
        toggleItem?.title = Self.toggleTitle(for: state)
        toggleItem?.isEnabled = (state != .unknown)
    }

    private func applyIcon(_ state: SleepState) {
        let symbol: String
        let text: String
        let color: NSColor?
        switch state {
        case .on:
            symbol = "laptopcomputer"
            text = "Awake with lid closed"
            color = .systemRed
        case .off:
            symbol = "laptopcomputer"
            text = "Normal sleep"
            color = nil
        case .unknown:
            symbol = "exclamationmark.triangle"
            text = "State unknown"
            color = .systemYellow
        }

        guard let button = statusItem.button else { return }
        button.toolTip = text
        button.setAccessibilityLabel(text)

        var configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        if let color = color {
            configuration = configuration.applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        }
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)?
            .withSymbolConfiguration(configuration) {
            image.isTemplate = (color == nil)
            button.image = image
            button.title = ""
        } else {
            // Fallback if the symbol is not available on this system: a text icon; unknown does not look like "off".
            button.image = nil
            switch state {
            case .on: button.title = "●"
            case .off: button.title = "○"
            case .unknown: button.title = "?"
            }
        }
    }

    // MARK: - Clicks

    @objc private func statusItemClicked(_ sender: Any?) {
        let event = NSApp.currentEvent
        let isMenuClick = event?.type == .rightMouseUp || (event?.modifierFlags.contains(.control) ?? false)
        if isMenuClick {
            showMenu()
        } else {
            toggle(to: nil)
        }
    }

    /// Menu item: does exactly what its title says ("Turn On" or "Turn Off").
    @objc private func toggleFromMenu() {
        toggle(to: displayedState != .on)
    }

    /// Left click (`target == nil`: toggle relative to a fresh read) and the menu item (explicit target).
    /// The decision is based on a fresh read, not on the icon.
    private func toggle(to target: Bool?) {
        notice = nil
        queue.async { [weak self] in
            guard let self = self else { return }
            let current = PowerControl.read()
            if current == .unknown {
                DispatchQueue.main.async {
                    self.apply(.unknown)
                    self.showMenu()
                }
                return
            }

            let turnOn = target ?? (current == .off)
            if (current == .on) == turnOn {
                // Already in the wanted state (changed externally): do nothing, just show the fact.
                DispatchQueue.main.async { self.apply(current) }
                return
            }
            if turnOn, let reason = self.currentBlock() {
                DispatchQueue.main.async {
                    self.apply(current)
                    self.setNotice("Turn-on blocked: \(reason.message)")
                    self.showMenu()
                }
                return
            }

            let result = PowerControl.set(turnOn)
            DispatchQueue.main.async {
                self.apply(result.state)
                if result.ok {
                    self.notice = nil
                } else {
                    self.setNotice("Could not switch: \(result.error ?? "unknown error")")
                    self.showMenu()
                }
            }
        }
    }

    // MARK: - Menu

    private func setNotice(_ text: String) {
        notice = text
        noticeShown = false
    }

    private static func statusLine(for state: SleepState) -> String {
        switch state {
        case .on: return "Now: awake with lid closed"
        case .off: return "Now: normal sleep"
        case .unknown: return "Now: state unknown"
        }
    }

    private static func toggleTitle(for state: SleepState) -> String {
        state == .on ? "Turn Off Lid-Closed Mode" : "Turn On Lid-Closed Mode"
    }

    private func showMenu() {
        if noticeShown {
            notice = nil
            noticeShown = false
        }
        let menu = buildMenu()
        if notice != nil { noticeShown = true }
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let status = NSMenuItem(title: Self.statusLine(for: displayedState), action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        statusLineItem = status

        let toggle = NSMenuItem(title: Self.toggleTitle(for: displayedState),
                                action: #selector(toggleFromMenu), keyEquivalent: "")
        toggle.target = self
        toggle.isEnabled = (displayedState != .unknown)
        menu.addItem(toggle)
        toggleItem = toggle

        if let notice = notice {
            let item = NSMenuItem(title: notice, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        if let lastAutoOff = lastAutoOff {
            let item = NSMenuItem(title: "Auto-off: \(lastAutoOff)", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let about = NSMenuItem(title: "About Off Screen Switcher", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        let quit = NSMenuItem(title: "Quit Off Screen Switcher", action: #selector(quitApp), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)

        return menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        refresh()
    }

    func menuDidClose(_ menu: NSMenu) {
        statusItem.menu = nil
        statusLineItem = nil
        toggleItem = nil
    }

    @objc private func showAbout() {
        activateApp()
        let credits = NSAttributedString(string: "\"Wo Development\" SRL\nwo5.appsdevelop@gmail.com")
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func activateApp() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
