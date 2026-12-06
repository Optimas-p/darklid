import AppKit

/// "Questions & Answers" window: short answers to common questions, readable offline.
final class HelpWindow {
    private var window: NSWindow?

    static let entries: [(question: String, answer: String)] = [
        ("What do the icon colours mean?",
         "Red screen: the Mac stays awake with the lid closed. Empty screen: normal sleep. "
         + "Three yellow dots: the state could not be read. The icon always shows the real system state, "
         + "read every 2 seconds, never a remembered value."),
        ("How do I turn the mode on or off?",
         "Click the icon. Right-click (or Control-click) it for the menu."),
        ("Why is the display off while the lid is closed?",
         "Darklid turns the built-in display off behind the closed lid, so it does not waste battery or add heat. "
         + "To keep it on, untick \"Turn Off Display When Lid Is Closed\" in the menu."),
        ("Why did the mode turn off by itself?",
         "For safety: when the Mac overheats, or when it runs on battery at 15% or lower. "
         + "The menu shows the reason in the \"Auto-off\" line. It also returns to normal sleep when you quit Darklid, "
         + "log out, shut down or restart."),
        ("Why was an administrator password needed once?",
         "Keeping a Mac awake with the lid closed needs a system setting that only an administrator can change. "
         + "The installer adds a rule that lets every user run exactly two commands without a password: "
         + "/usr/bin/pmset -a disablesleep 1 and /usr/bin/pmset -a disablesleep 0. Nothing else."),
        ("Is it safe?",
         "The app cannot do anything except switch that one setting. If an account is compromised, the worst case "
         + "is that the Mac is kept awake until the next restart. All installed files belong to the system and "
         + "cannot be changed by users. The source code is public on GitHub."),
        ("Does Darklid connect to the internet?",
         "Only to check for updates: it reads the latest version number from api.github.com, at most once a day "
         + "and when you choose \"Check for Updates…\". No personal data is sent. It never downloads or installs "
         + "anything by itself. Untick \"Check for Updates Automatically\" to stop the daily check."),
        ("How do I update?",
         "Choose \"Check for Updates…\". To install, run this in Terminal (or download the package from GitHub):\n"
         + installCommand),
        ("How do I check the state myself?",
         "Choose \"Check State Now\", or run in Terminal: pmset -g | grep SleepDisabled  (1 = awake with lid closed, "
         + "0 = normal sleep)."),
        ("How do I uninstall Darklid?",
         "From an administrator account, run in Terminal:\n"
         + "sudo \"/Applications/Darklid.app/Contents/Resources/uninstall.sh\""),
        ("Something is wrong. What do I do?",
         "Choose \"Report a Problem by Email…\" or \"Report a Problem on GitHub…\". The report includes only the app "
         + "and macOS versions, the Mac model and the current state."),
    ]

    func show() {
        if window == nil { window = makeWindow() }
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Darklid — Questions & Answers"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 420, height: 300)

        let scroll = NSScrollView(frame: window.contentView?.bounds ?? .zero)
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false

        let text = NSTextView(frame: scroll.bounds)
        text.autoresizingMask = [.width]
        text.isEditable = false
        text.isSelectable = true
        text.drawsBackground = false
        text.textContainerInset = NSSize(width: 18, height: 16)
        text.textStorage?.setAttributedString(Self.content())
        scroll.documentView = text
        window.contentView = scroll
        return window
    }

    private static func content() -> NSAttributedString {
        let result = NSMutableAttributedString()
        let paragraph = NSMutableParagraphStyle()
        paragraph.paragraphSpacing = 4
        let question: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 13), .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
        let answer: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraph]
        for (index, entry) in entries.enumerated() {
            if index > 0 { result.append(NSAttributedString(string: "\n", attributes: answer)) }
            result.append(NSAttributedString(string: entry.question + "\n", attributes: question))
            result.append(NSAttributedString(string: entry.answer + "\n", attributes: answer))
        }
        var link = answer
        if let url = URL(string: projectURLString) { link[.link] = url }
        result.append(NSAttributedString(string: "\nMore on GitHub: ", attributes: answer))
        result.append(NSAttributedString(string: projectURLString, attributes: link))
        return result
    }
}
