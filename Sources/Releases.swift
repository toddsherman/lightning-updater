import Foundation

/// Discovery is independent of image selection. No bytes from the listing can
/// become a firmware payload. Only the public Drive folder IDs are requested.
enum ReleaseCheck: Equatable, Sendable {
    case checking, current, unavailable
    case newer(String, URL)

    static let rootID = "1Y5qVu60JqbQBGBqzoPEOXsUU0fLGA-5B"
    static let bundledID = "1OGDAufX54SkLFtFzFiaw-QQscCVrKVDR"
    static let base = URL(string: "https://drive.google.com/drive/folders/")!

    struct Entry: Equatable, Sendable {
        let id: String
        let code: Int
        let date: String
        var version: String { "\(code / 100).\(code / 10 % 10).\(code % 10)" }
        var url: URL { ReleaseCheck.base.appendingPathComponent(id) }
    }

    // Both the mobile and desktop public Drive listings include item records.
    // Match only direct children of the requested folder, never execute page JS.
    static func entries(_ page: String, parent: String) -> [Entry] {
        let isRoot = parent == rootID
        let text = page.replacingOccurrences(of: #"\x22"#, with: "\"")
            .replacingOccurrences(of: #"\x5b"#, with: "[")
            .replacingOccurrences(of: #"\x5d"#, with: "]")
            .replacingOccurrences(of: #"\/"#, with: "/")
        let namePattern = isRoot
            ? #"fdpb_v([1-9][0-9]{2,3})\.bin\.enc-([0-9]{4}-[0-9]{2}-[0-9]{2})","application/vnd\.google-apps\.folder""#
            : #"fdpb_v([1-9][0-9]{2,3})(?:_[0-9]+)?\.bin\.enc","application/octet-stream""#
        let escaped = NSRegularExpression.escapedPattern(for: parent)
        let prefix = #"\["([A-Za-z0-9_-]{10,80})",\[""# + escaped + #""\],""#
        guard let regex = try? NSRegularExpression(pattern: prefix + namePattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let id = Range(match.range(at: 1), in: text),
                  let digits = Range(match.range(at: 2), in: text), let code = Int(text[digits]) else { return nil }
            let date = isRoot ? Range(match.range(at: 3), in: text).map { String(text[$0]) } : nil
            return Entry(id: String(text[id]), code: code, date: date ?? "")
        }
    }

    static func latest(in page: String) -> Entry? {
        entries(page, parent: rootID).max { ($0.code, $0.date) < ($1.code, $1.date) }
    }

    static func evaluate(_ folder: Entry, page: String) -> ReleaseCheck {
        let images = entries(page, parent: folder.id).filter { $0.code == folder.code }
        guard !images.isEmpty else { return .unavailable }
        if folder.code > 908 { return .newer(folder.version, folder.url) }
        guard folder.code == 908, images.contains(where: { $0.id == bundledID }) else { return .unavailable }
        return .current
    }

    static func fetch() async -> ReleaseCheck {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 10
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        func page(_ url: URL) async throws -> String {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url?.scheme == "https", http.url?.host == "drive.google.com",
                  data.count <= 4_000_000, let body = String(data: data, encoding: .utf8) else {
                throw URLError(.badServerResponse)
            }
            return body
        }
        do {
            let root = try await page(base.appendingPathComponent(rootID))
            guard let folder = latest(in: root) else { return .unavailable }
            return evaluate(folder, page: try await page(folder.url))
        } catch { return .unavailable }
    }
}
