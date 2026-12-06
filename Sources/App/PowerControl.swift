import Foundation

/// Reads and switches `disablesleep`. The only external commands are
/// `/usr/bin/pmset -g` (read) and `/usr/bin/sudo -n /usr/bin/pmset -a disablesleep 1|0` (write).
/// Absolute paths and argument arrays only; no shell is used.
enum PowerControl {
    private static let pmsetPath = "/usr/bin/pmset"
    private static let sudoPath = "/usr/bin/sudo"
    private static let timeout: TimeInterval = 5

    static let permissionError = "no permission. Run the installer."

    /// Current state from `pmset -g`. Any error, timeout or unparseable output yields `.unknown`.
    static func read() -> SleepState {
        let result = run(pmsetPath, ["-g"])
        guard !result.timedOut, result.status == 0 else { return .unknown }
        return parseSleepDisabled(result.stdout)
    }

    /// Turns the mode on or off. Succeeds only if the command exited with code 0
    /// and a re-read shows the wanted value. `state` is always the result of the re-read.
    static func set(_ on: Bool) -> (ok: Bool, state: SleepState, error: String?) {
        let target = on ? "1" : "0"
        let result = run(sudoPath, ["-n", pmsetPath, "-a", "disablesleep", target])

        if result.timedOut {
            NSLog("OffScreenSwitcher: switch command did not respond within %d s", Int(timeout))
            return (false, read(), "command did not respond within \(Int(timeout)) s")
        }
        if result.status != 0 {
            NSLog("OffScreenSwitcher: switch rejected, exit code %d, stderr: %@",
                  result.status, result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
            return (false, read(), permissionError)
        }

        let wanted: SleepState = on ? .on : .off
        var state = read()
        var attempts = 1
        while state != wanted && attempts < 3 {
            Thread.sleep(forTimeInterval: 0.2)
            state = read()
            attempts += 1
        }
        if state == wanted {
            return (true, state, nil)
        }
        return (false, state, "system did not apply the change")
    }

    /// Puts the display to sleep (`/usr/bin/pmset displaysleepnow`). Allowed for any user, no sudo.
    /// Returns `true` if the command succeeded.
    @discardableResult
    static func sleepDisplay() -> Bool {
        let result = run(pmsetPath, ["displaysleepnow"])
        if result.timedOut || result.status != 0 {
            NSLog("OffScreenSwitcher: displaysleepnow failed, code %d", result.status)
            return false
        }
        return true
    }

    // MARK: - Process execution

    private struct RunResult {
        let status: Int32
        let stdout: String
        let stderr: String
        let timedOut: Bool
    }

    private final class DataBox {
        private let lock = NSLock()
        private var data = Data()
        func set(_ newValue: Data) { lock.lock(); data = newValue; lock.unlock() }
        func get() -> Data { lock.lock(); defer { lock.unlock() }; return data }
    }

    private static func run(_ path: String, _ arguments: [String]) -> RunResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"]

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = outPipe
        process.standardError = errPipe

        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }

        do {
            try process.run()
        } catch {
            return RunResult(status: -1, stdout: "", stderr: "\(error)", timedOut: false)
        }

        let outBox = DataBox()
        let errBox = DataBox()
        let readers = DispatchGroup()
        for (pipe, box) in [(outPipe, outBox), (errPipe, errBox)] {
            readers.enter()
            DispatchQueue.global().async {
                box.set(pipe.fileHandleForReading.readDataToEndOfFile())
                readers.leave()
            }
        }

        var timedOut = false
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            if exited.wait(timeout: .now() + 1) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = exited.wait(timeout: .now() + 1)
            }
        }
        _ = readers.wait(timeout: .now() + 1)

        let status: Int32 = process.isRunning ? -1 : process.terminationStatus
        return RunResult(
            status: status,
            stdout: String(decoding: outBox.get(), as: UTF8.self),
            stderr: String(decoding: errBox.get(), as: UTF8.self),
            timedOut: timedOut
        )
    }
}
