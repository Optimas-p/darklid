import Foundation

/// Update check against the project's GitHub releases. Read-only: the app never downloads or runs anything;
/// it only tells the user that a newer version exists and how to install it.

let latestReleaseAPIURLString = "https://api.github.com/repos/Optimas-p/darklid/releases/latest"
let installCommand = "curl -fsSL https://raw.githubusercontent.com/Optimas-p/darklid/main/install.sh | bash"

/// UserDefaults key of the menu option "Check for Updates Automatically" (default: on).
let autoUpdateCheckDefaultsKey = "CheckForUpdatesAutomatically"
/// UserDefaults key with the time of the last automatic check.
let lastUpdateCheckDefaultsKey = "LastUpdateCheck"
/// Automatic checks run at most once per this interval.
let autoUpdateCheckInterval: TimeInterval = 24 * 60 * 60

struct ReleaseInfo: Equatable {
    let version: String   // "1.5" (without the leading "v")
    let pageURL: URL      // release page on GitHub
}

/// Numeric components of a version string: "v1.4.2" -> [1, 4, 2]. Nil if it is not a plain dotted number.
func versionComponents(_ text: String) -> [Int]? {
    var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
    let parts = s.split(separator: ".", omittingEmptySubsequences: false)
    guard !parts.isEmpty else { return nil }
    var numbers: [Int] = []
    for part in parts {
        guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(part) else { return nil }
        numbers.append(n)
    }
    return numbers
}

/// True if `latest` is a newer version than `current` ("1.10" > "1.9", "1.4.1" > "1.4", "1.4.0" == "1.4").
/// Unparseable input is never "newer".
func isNewerVersion(_ latest: String, than current: String) -> Bool {
    guard var a = versionComponents(latest), var b = versionComponents(current) else { return false }
    let count = max(a.count, b.count)
    a += Array(repeating: 0, count: count - a.count)
    b += Array(repeating: 0, count: count - b.count)
    for (x, y) in zip(a, b) where x != y { return x > y }
    return false
}

/// Parses the GitHub "latest release" API response. Drafts and pre-releases are ignored.
/// The page URL must be an https URL on github.com.
func parseLatestRelease(_ data: Data) -> ReleaseInfo? {
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let tag = object["tag_name"] as? String,
          let page = object["html_url"] as? String,
          let url = URL(string: page), url.scheme == "https", url.host == "github.com",
          let numbers = versionComponents(tag) else { return nil }
    if (object["draft"] as? Bool) == true || (object["prerelease"] as? Bool) == true { return nil }
    return ReleaseInfo(version: numbers.map(String.init).joined(separator: "."), pageURL: url)
}

/// Whether an automatic check is due.
func isAutoUpdateCheckDue(enabled: Bool, lastCheck: Date?, now: Date) -> Bool {
    guard enabled else { return false }
    guard let last = lastCheck else { return true }
    return now.timeIntervalSince(last) >= autoUpdateCheckInterval || now < last
}
