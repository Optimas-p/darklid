import Foundation

/// Fetches the latest release from the GitHub API. One read-only HTTPS GET; no cookies, no cache,
/// no personal data in the request. Completion runs on the main queue.
enum UpdateChecker {
    enum Outcome {
        case success(ReleaseInfo)
        case failure(String)
    }

    static func fetchLatest(appVersion: String, completion: @escaping (Outcome) -> Void) {
        guard let url = URL(string: latestReleaseAPIURLString) else {
            DispatchQueue.main.async { completion(.failure("invalid update URL")) }
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Darklid/\(appVersion)", forHTTPHeaderField: "User-Agent")

        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        let task = session.dataTask(with: request) { data, response, error in
            let outcome: Outcome
            if let error = error {
                outcome = .failure(error.localizedDescription)
            } else if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                outcome = .failure("GitHub answered with status \(http.statusCode)")
            } else if let data = data, let release = parseLatestRelease(data) {
                outcome = .success(release)
            } else {
                outcome = .failure("unexpected answer from GitHub")
            }
            DispatchQueue.main.async { completion(outcome) }
            session.finishTasksAndInvalidate()
        }
        task.resume()
    }
}
