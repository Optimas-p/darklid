import AppKit

/// Menu bar icon and the app menu.
/// The icon shows only the state read from the system (`pmset -g`); the app never stores the mode.
/// All pmset calls go through one private serial queue; UI updates happen on the main thread.
final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let queue = DispatchQueue(label: "com.wodevelopment.darklid.pmset")
    private var timer: Timer?
    private var appearanceObservation: NSKeyValueObservation?

    // Main thread only.
    private var displayedState: SleepState = .unknown   // last value read from the system (for display)
    private var refreshInFlight = false
    private var displayedOnBattery: Bool?              // nil = power source unknown
    private var displayedPercent: Int?
    private var displayedThermal = ProcessInfo.processInfo.thermalState
    private var lastChecked: Date?                      // time of the last read, successful or not
    private var lastAutoOff: String?
    private var notice: String?
    private var noticeShown = false
    private var lastNoticeRecord: String?               // last notice with its time, for the diagnostics report only
    private var alertActive = false
    private let helpWindow = HelpWindow()
    private var availableUpdate: ReleaseInfo?          // newer release found by the last update check
    private var updateCheckInFlight = false
    private var updateTimer: Timer?

    /// Menu option "Check for Updates Automatically", per user, on by default.
    private var autoUpdateCheckEnabled: Bool {
        get { UserDefaults.standard.object(forKey: autoUpdateCheckDefaultsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoUpdateCheckDefaultsKey) }
    }
    private weak var headerItem: NSMenuItem?
    private weak var toggleItem: NSMenuItem?
    private weak var powerItem: NSMenuItem?
    private weak var thermalItem: NSMenuItem?
    private weak var checkedItem: NSMenuItem?

    // pmset queue only.
    private var lastAutoOffFailure: Date?
    private var lidWasClosed: Bool?
    private var lastDisplaySleepRequest: Date?

    /// Menu option "Turn Off Display When Lid Is Closed", per user, on by default. UserDefaults is thread-safe.
    private var turnOffDisplayEnabled: Bool {
        get { UserDefaults.standard.object(forKey: turnOffDisplayDefaultsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: turnOffDisplayDefaultsKey) }
    }

    // MARK: - Startup

    func start() {
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            // Coloured states draw their outline in the menu bar's appearance: redraw when it changes.
            appearanceObservation = button.observe(\.effectiveAppearance) { [weak self] _, _ in
                DispatchQueue.main.async { self.map { $0.applyIcon($0.displayedState) } }
            }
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

        // Update check: a minute after launch, then the hourly timer runs it once a day.
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in self?.autoUpdateCheckIfDue() }
        let updateTimer = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in self?.autoUpdateCheckIfDue() }
        RunLoop.main.add(updateTimer, forMode: .common)
        self.updateTimer = updateTimer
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

    /// Unknown power source (`onBattery == nil`) never blocks.
    private static func block(onBattery: Bool?, percent: Int?, thermal: ProcessInfo.ThermalState) -> BlockReason? {
        protectionBlock(thermal: thermal, onBattery: onBattery ?? false, batteryPercent: percent)
    }

    private func currentBlock() -> BlockReason? {
        let power = PowerSourceMonitor.current()
        return Self.block(onBattery: power.onBattery, percent: power.percent,
                          thermal: ProcessInfo.processInfo.thermalState)
    }

    private static func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private static func clockString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    /// Reads the state and updates the icon; if the mode is on and protection triggers, turns it off.
    func refresh() {
        guard !refreshInFlight else { return }
        refreshInFlight = true
        queue.async { [weak self] in
            guard let self = self else { return }
            var state = PowerControl.read()
            let checkedAt = Date()
            let power = PowerSourceMonitor.current()
            let thermal = ProcessInfo.processInfo.thermalState
            var autoOff: String?
            var failure: String?

            if state == .on, let reason = Self.block(onBattery: power.onBattery, percent: power.percent,
                                                     thermal: thermal) {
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

            self.sleepDisplayIfLidClosed(modeOn: state == .on)

            DispatchQueue.main.async {
                self.refreshInFlight = false
                self.applyEnvironment(onBattery: power.onBattery, percent: power.percent, thermal: thermal)
                self.apply(state, at: checkedAt)
                if let autoOff = autoOff { self.lastAutoOff = autoOff }
                if let failure = failure { self.setNotice(failure) }
            }
        }
    }

    /// pmset queue only. With the mode on and the lid closed, turns the display off (once when the lid closes,
    /// then again every `displaySleepRepeatInterval` while it stays closed). Saves battery and reduces heat.
    private func sleepDisplayIfLidClosed(modeOn: Bool) {
        let lidClosed = LidMonitor.isClosed()
        let now = Date()
        if shouldSleepDisplay(modeOn: modeOn, optionEnabled: turnOffDisplayEnabled, lidClosed: lidClosed,
                              lidWasClosed: lidWasClosed,
                              secondsSinceLastRequest: lastDisplaySleepRequest.map { now.timeIntervalSince($0) }) {
            PowerControl.sleepDisplay()
            lastDisplaySleepRequest = now
        }
        if lidClosed != true { lastDisplaySleepRequest = nil }
        lidWasClosed = lidClosed
    }

    @objc private func thermalStateChanged() {
        // The notification may arrive on any thread; controller state is touched on the main thread only.
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    @objc private func willPowerOff() {
        returnToNormal()
    }

    // MARK: - Icon

    /// Shows a state that was just read from the system (at `date`) in the icon and in the open menu.
    private func apply(_ state: SleepState, at date: Date) {
        displayedState = state
        lastChecked = date
        applyIcon(state)
        updateMenuItems()
    }

    private func applyEnvironment(onBattery: Bool?, percent: Int?, thermal: ProcessInfo.ThermalState) {
        displayedOnBattery = onBattery
        displayedPercent = percent
        displayedThermal = thermal
        updateMenuItems()
    }

    /// Refreshes the live items of the menu, if it is open.
    private func updateMenuItems() {
        if let header = headerItem { configureHeader(header, for: displayedState) }
        toggleItem?.title = Self.toggleTitle(for: displayedState)
        toggleItem?.isEnabled = (displayedState != .unknown)
        powerItem?.title = Self.powerLine(onBattery: displayedOnBattery, percent: displayedPercent)
        thermalItem?.title = Self.thermalLine(displayedThermal)
        checkedItem?.title = Self.checkedLine(lastChecked)
    }

    private func applyIcon(_ state: SleepState) {
        let text: String
        switch state {
        case .on: text = "Awake with lid closed"
        case .off: text = "Normal sleep"
        case .unknown: text = "State unknown"
        }
        guard let button = statusItem.button else { return }
        button.toolTip = text
        button.setAccessibilityLabel(text)
        button.title = ""
        button.image = StatusIcon.image(for: state, accessibilityDescription: text)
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
            let checkedAt = Date()
            if current == .unknown {
                DispatchQueue.main.async {
                    self.apply(.unknown, at: checkedAt)
                    self.showMenu()
                }
                return
            }

            let turnOn = target ?? (current == .off)
            if (current == .on) == turnOn {
                // Already in the wanted state (changed externally): do nothing, just show the fact.
                DispatchQueue.main.async { self.apply(current, at: checkedAt) }
                return
            }
            if turnOn, let reason = self.currentBlock() {
                DispatchQueue.main.async {
                    self.apply(current, at: checkedAt)
                    self.setNotice("Turn-on blocked: \(reason.message)")
                    self.showMenu()
                }
                return
            }

            let result = PowerControl.set(turnOn)
            let setAt = Date()
            DispatchQueue.main.async {
                self.apply(result.state, at: setAt)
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
        lastNoticeRecord = "\(text) (\(Self.clockString(Date())))"
    }

    private static func headerTitle(for state: SleepState) -> String {
        switch state {
        case .on: return "Lid-Closed Mode: On"
        case .off: return "Lid-Closed Mode: Off"
        case .unknown: return "Lid-Closed Mode: Unknown"
        }
    }

    /// Small state marker for the menu header: red dot (on), empty circle (off), yellow triangle (unknown).
    private static func headerImage(for state: SleepState) -> NSImage? {
        let symbol: String
        let color: NSColor?
        switch state {
        case .on:
            symbol = "circle.fill"
            color = .systemRed
        case .off:
            symbol = "circle"
            color = nil
        case .unknown:
            symbol = "exclamationmark.triangle.fill"
            color = .systemYellow
        }
        var configuration = NSImage.SymbolConfiguration(pointSize: 11, weight: .regular)
        if let color = color {
            configuration = configuration.applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        }
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: headerTitle(for: state))?
            .withSymbolConfiguration(configuration) else { return nil }
        image.isTemplate = (color == nil)
        return image
    }

    private static func toggleTitle(for state: SleepState) -> String {
        state == .on ? "Turn Off Lid-Closed Mode" : "Turn On Lid-Closed Mode"
    }

    private static func powerLine(onBattery: Bool?, percent: Int?) -> String {
        "Power: \(powerDescription(onBattery: onBattery, percent: percent))"
    }

    private static func thermalLine(_ thermal: ProcessInfo.ThermalState) -> String {
        "Temperature: \(thermalDescription(thermal))"
    }

    private static func checkedLine(_ date: Date?) -> String {
        "Last checked: \(date.map { clockString($0) } ?? "not yet")"
    }

    private func configureHeader(_ item: NSMenuItem, for state: SleepState) {
        item.title = Self.headerTitle(for: state)
        item.image = Self.headerImage(for: state)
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

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func actionItem(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        if let update = availableUpdate {
            menu.addItem(actionItem("Update Available: Darklid \(update.version)…", #selector(showAvailableUpdate)))
            menu.addItem(.separator())
        }

        let header = disabledItem("")
        configureHeader(header, for: displayedState)
        menu.addItem(header)
        headerItem = header

        let toggle = actionItem(Self.toggleTitle(for: displayedState), #selector(toggleFromMenu))
        toggle.isEnabled = (displayedState != .unknown)
        menu.addItem(toggle)
        toggleItem = toggle

        let displayOption = actionItem("Turn Off Display When Lid Is Closed", #selector(toggleDisplayOption))
        displayOption.state = turnOffDisplayEnabled ? .on : .off
        menu.addItem(displayOption)

        menu.addItem(.separator())

        let power = disabledItem(Self.powerLine(onBattery: displayedOnBattery, percent: displayedPercent))
        menu.addItem(power)
        powerItem = power

        let thermal = disabledItem(Self.thermalLine(displayedThermal))
        menu.addItem(thermal)
        thermalItem = thermal

        let checked = disabledItem(Self.checkedLine(lastChecked))
        menu.addItem(checked)
        checkedItem = checked

        if let notice = notice {
            menu.addItem(disabledItem(notice))
        }
        if let lastAutoOff = lastAutoOff {
            menu.addItem(disabledItem("Auto-off: \(lastAutoOff)"))
        }

        menu.addItem(actionItem("Check State Now", #selector(checkStateNow)))

        menu.addItem(.separator())

        menu.addItem(actionItem("Check for Updates…", #selector(checkForUpdatesNow)))
        let autoUpdate = actionItem("Check for Updates Automatically", #selector(toggleAutoUpdateCheck))
        autoUpdate.state = autoUpdateCheckEnabled ? .on : .off
        menu.addItem(autoUpdate)

        menu.addItem(.separator())

        menu.addItem(actionItem("Questions & Answers…", #selector(showHelp)))
        menu.addItem(actionItem("About Darklid", #selector(showAbout)))
        menu.addItem(actionItem("Report a Problem by Email…", #selector(reportByEmail)))
        menu.addItem(actionItem("Report a Problem on GitHub…", #selector(reportOnGitHub)))
        menu.addItem(actionItem("Visit Website", #selector(visitWebsite)))

        menu.addItem(.separator())

        menu.addItem(actionItem("Quit Darklid", #selector(quitApp), key: "q"))

        return menu
    }

    /// Menu option: whether to turn the display off when the lid closes in lid-closed mode.
    @objc private func toggleDisplayOption() {
        turnOffDisplayEnabled.toggle()
        // Turning it on with the lid already closed takes effect at the next check.
        queue.async { [weak self] in self?.lidWasClosed = nil }
    }

    func menuWillOpen(_ menu: NSMenu) {
        refresh()
    }

    func menuDidClose(_ menu: NSMenu) {
        statusItem.menu = nil
        headerItem = nil
        toggleItem = nil
        powerItem = nil
        thermalItem = nil
        checkedItem = nil
    }

    // MARK: - Check State Now

    /// Fresh read of the state, power source and thermal state (pmset on the queue), then a result window.
    @objc private func checkStateNow() {
        queue.async { [weak self] in
            guard let self = self else { return }
            let state = PowerControl.read()
            let checkedAt = Date()
            let power = PowerSourceMonitor.current()
            let thermal = ProcessInfo.processInfo.thermalState
            DispatchQueue.main.async {
                self.applyEnvironment(onBattery: power.onBattery, percent: power.percent, thermal: thermal)
                self.apply(state, at: checkedAt)
                self.showCheckResult(state: state, onBattery: power.onBattery, percent: power.percent,
                                     thermal: thermal, checkedAt: checkedAt)
            }
        }
    }

    private func showCheckResult(state: SleepState, onBattery: Bool?, percent: Int?,
                                 thermal: ProcessInfo.ThermalState, checkedAt: Date) {
        let title: String
        let setting: String
        let style: NSAlert.Style
        switch state {
        case .on:
            title = "Lid-closed mode is ON"
            setting = "System setting: SleepDisabled = 1"
            style = .informational
        case .off:
            title = "Lid-closed mode is OFF"
            setting = "System setting: SleepDisabled = 0"
            style = .informational
        case .unknown:
            title = "State could not be read"
            setting = "System setting: not available"
            style = .warning
        }

        let protection: String
        if let reason = Self.block(onBattery: onBattery, percent: percent, thermal: thermal) {
            protection = state == .on
                ? "Protection: turning the mode off now — \(reason.message)"
                : "Protection: turning the mode on is blocked — \(reason.message)"
        } else {
            protection = "Protection: OK (turns off at \(lowBatteryThreshold)% on battery or when overheating)"
        }

        let checked = Self.clockString(checkedAt)
        let details = [
            setting,
            Self.powerLine(onBattery: onBattery, percent: percent),
            Self.thermalLine(thermal),
            protection,
            "Checked at \(checked)"
        ].joined(separator: "\n")

        let report = diagnosticsReport(makeDiagnostics(
            state: state, onBattery: onBattery, percent: percent, thermal: thermal, checkedAt: checked))
        presentAlert(style: style, title: title, details: details, copyableReport: report)
    }

    /// Modal window with "OK"; with a report also a "Copy Details" button that copies the report.
    private func presentAlert(style: NSAlert.Style, title: String, details: String, copyableReport: String? = nil) {
        guard !alertActive else { return }
        alertActive = true
        defer { alertActive = false }

        activateApp()
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = details
        alert.addButton(withTitle: "OK")
        if copyableReport != nil {
            alert.addButton(withTitle: "Copy Details")
        }
        let response = alert.runModal()
        if let report = copyableReport, response == .alertSecondButtonReturn {
            copyToPasteboard(report)
        }
    }

    private func copyToPasteboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    // MARK: - Diagnostics and links

    private static let appVersion: String =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"

    private static let macModel: String = {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "unknown" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return "unknown" }
        let bytes = buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }()

    private func makeDiagnostics(state: SleepState, onBattery: Bool?, percent: Int?,
                                 thermal: ProcessInfo.ThermalState, checkedAt: String) -> DiagnosticsInput {
        DiagnosticsInput(
            appVersion: Self.appVersion,
            macOSVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            macModel: Self.macModel,
            state: state,
            onBattery: onBattery,
            batteryPercent: percent,
            thermal: thermal,
            lastNotice: lastNoticeRecord,
            lastAutoOff: lastAutoOff,
            checkedAt: checkedAt)
    }

    /// Report built from the values shown in the menu (they are refreshed every 2 seconds).
    private func currentReportBody() -> String {
        problemReportBody(diagnosticsReport(makeDiagnostics(
            state: displayedState, onBattery: displayedOnBattery, percent: displayedPercent,
            thermal: displayedThermal, checkedAt: lastChecked.map { Self.clockString($0) } ?? "not yet")))
    }

    @objc private func reportByEmail() {
        let body = currentReportBody()
        let subject = "Darklid \(Self.appVersion) problem report"
        if let url = mailtoURL(subject: subject, body: body), NSWorkspace.shared.open(url) {
            return
        }
        copyToPasteboard(body)
        presentAlert(style: .warning, title: "No email app is set up",
                     details: "Please write to \(supportEmail). Diagnostics have been copied to the clipboard.")
    }

    @objc private func reportOnGitHub() {
        if let url = githubIssueURL(title: "Problem: ", body: currentReportBody()) {
            _ = NSWorkspace.shared.open(url)
        }
    }

    @objc private func visitWebsite() {
        if let url = URL(string: projectURLString) {
            _ = NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Updates

    /// Automatic check: only if enabled and the last one was at least a day ago. Silent: the result
    /// appears as an "Update Available" item at the top of the menu.
    private func autoUpdateCheckIfDue() {
        let defaults = UserDefaults.standard
        let last = defaults.object(forKey: lastUpdateCheckDefaultsKey) as? Date
        guard isAutoUpdateCheckDue(enabled: autoUpdateCheckEnabled, lastCheck: last, now: Date()) else { return }
        defaults.set(Date(), forKey: lastUpdateCheckDefaultsKey)
        runUpdateCheck(manual: false)
    }

    @objc private func checkForUpdatesNow() {
        runUpdateCheck(manual: true)
    }

    @objc private func toggleAutoUpdateCheck() {
        autoUpdateCheckEnabled.toggle()
        if autoUpdateCheckEnabled { autoUpdateCheckIfDue() }
    }

    /// Read-only: asks GitHub for the latest release and compares versions. Never downloads or runs anything.
    private func runUpdateCheck(manual: Bool) {
        guard !updateCheckInFlight else { return }
        updateCheckInFlight = true
        UpdateChecker.fetchLatest(appVersion: Self.appVersion) { [weak self] outcome in
            guard let self = self else { return }
            self.updateCheckInFlight = false
            switch outcome {
            case .success(let release):
                let newer = isNewerVersion(release.version, than: Self.appVersion)
                self.availableUpdate = newer ? release : nil
                if manual {
                    if newer {
                        self.showUpdateAlert(release)
                    } else {
                        self.presentAlert(style: .informational, title: "Darklid is up to date",
                                          details: "You have version \(Self.appVersion), the latest release.")
                    }
                }
            case .failure(let message):
                NSLog("Darklid: update check failed: %@", message)
                if manual {
                    self.presentAlert(style: .warning, title: "Could not check for updates",
                                      details: "\(message)\n\nTry again later, or see \(projectURLString)/releases")
                }
            }
        }
    }

    @objc private func showAvailableUpdate() {
        if let update = availableUpdate { showUpdateAlert(update) }
    }

    /// Tells the user about a newer version and how to install it. Installing stays the user's action.
    private func showUpdateAlert(_ release: ReleaseInfo) {
        guard !alertActive else { return }
        alertActive = true
        defer { alertActive = false }

        activateApp()
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Darklid \(release.version) is available"
        alert.informativeText = "You have version \(Self.appVersion).\n\n"
            + "To update, paste this command into Terminal (it verifies the download before installing):\n"
            + installCommand + "\n\nOr download the installer package from the release page."
        alert.addButton(withTitle: "Copy Install Command")
        alert.addButton(withTitle: "Open Release Page")
        alert.addButton(withTitle: "Later")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            copyToPasteboard(installCommand)
        case .alertSecondButtonReturn:
            NSWorkspace.shared.open(release.pageURL)
        default:
            break
        }
    }

    @objc private func showHelp() {
        helpWindow.show()
    }

    // MARK: - About and Quit

    private func aboutCredits() -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph
        ]

        let projectText = projectURLString.replacingOccurrences(of: "https://", with: "")
        let lines: [(text: String, link: String?)] = [
            ("\"Wo Development\" SRL", nil),
            (supportEmail, "mailto:\(supportEmail)"),
            (projectText, projectURLString),
            ("MIT License", nil)
        ]

        let credits = NSMutableAttributedString()
        for (index, line) in lines.enumerated() {
            var attributes = base
            if let link = line.link, let url = URL(string: link) {
                attributes[.link] = url
            }
            credits.append(NSAttributedString(string: line.text, attributes: attributes))
            if index < lines.count - 1 {
                credits.append(NSAttributedString(string: "\n", attributes: base))
            }
        }
        return credits
    }

    @objc private func showAbout() {
        activateApp()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: aboutCredits()])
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
