import Foundation

/// Les redirections sont contrôlées avant le départ de la requête.
final class UpdateTransport: NSObject, URLSessionTaskDelegate {
    private let hosts: Set<String>?

    private init(hosts: Set<String>?) { self.hosts = hosts }

    static func httpsURL(_ text: String?) -> URL? {
        guard let text, let url = URL(string: text), accepts(url) else { return nil }
        return url
    }

    static func accepts(_ url: URL?, host: String? = nil) -> Bool {
        guard let url, url.scheme?.lowercased() == "https", let server = url.host, !server.isEmpty,
              url.user == nil, url.password == nil else { return false }
        return host == nil || host?.lowercased() == server.lowercased()
    }

    static func accepts(_ response: URLResponse, host: String? = nil) -> Bool {
        (response as? HTTPURLResponse)?.statusCode == 200 && accepts(response.url, host: host)
    }

    static func acceptsArchive(_ url: URL) -> Bool {
        ["zip", "dmg"].contains(url.pathExtension.lowercased()) && accepts(url)
    }

    static func session(host: String? = nil) -> URLSession {
        session(hosts: host.map { [$0.lowercased()] })
    }

    static func session(hosts: Set<String>?) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        return URLSession(configuration: configuration, delegate: UpdateTransport(hosts: hosts), delegateQueue: nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        let hostAllowed = hosts == nil || request.url?.host.map { hosts?.contains($0.lowercased()) == true } == true
        completionHandler(Self.accepts(request.url) && hostAllowed ? request : nil)
    }
}
