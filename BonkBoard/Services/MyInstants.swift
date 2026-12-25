import Foundation

/// One sound button on myinstants.com.
struct Instant: Identifiable, Hashable {
    var id: String { audioURL.absoluteString }
    let title: String
    let audioURL: URL
    let colorHex: String?
    let pageURL: URL?
}

enum MyInstantsParser {
    static let site = URL(string: "https://www.myinstants.com")!

    /// Buttons on a search, category or home page.
    static func parseList(html: String) -> [Instant] {
        var seen = Set<String>()
        var out: [Instant] = []
        for chunk in html.components(separatedBy: "<div class=\"instant\">").dropFirst() {
            guard let path = first(#"play\('([^']+)'"#, in: chunk), let audio = URL(string: path, relativeTo: site)?.absoluteURL else { continue }
            let title = first(#"class="instant-link[^"]*"[^>]*>([^<]+)</a>"#, in: chunk).map(decodeEntities)
                ?? audio.deletingPathExtension().lastPathComponent
            let page = first(#"href="(/[a-z]{2}/instant/[^"]+)""#, in: chunk).flatMap { URL(string: $0, relativeTo: site)?.absoluteURL }
            let color = first(#"background-color:\s*(#[0-9A-Fa-f]{3,8})"#, in: chunk)
            guard seen.insert(audio.absoluteString).inserted else { continue }
            out.append(Instant(title: title.trimmingCharacters(in: .whitespacesAndNewlines), audioURL: audio, colorHex: color, pageURL: page))
        }
        return out
    }

    /// The one button a sound's own page is about.
    static func parseDetail(html: String, pageURL: URL?) -> Instant? {
        let path = first(#"<meta property="og:audio" content="([^"]+)""#, in: html)
            ?? first(#"id="instant-page-button-element"[^>]*data-url="([^"]+)""#, in: html)
            ?? first(#"preloadAudioUrl='([^']+)'"#, in: html)
        guard let path, let audio = URL(string: path, relativeTo: site)?.absoluteURL else { return nil }
        let title = first(#"<h1[^>]*>([^<]+)</h1>"#, in: html).map(decodeEntities) ?? audio.deletingPathExtension().lastPathComponent
        let color = first(#"background-color:\s*(#[0-9A-Fa-f]{3,8})"#, in: html)
        return Instant(title: title.trimmingCharacters(in: .whitespacesAndNewlines), audioURL: audio, colorHex: color, pageURL: pageURL)
    }

    /// A myinstants.com address someone pasted, or nil if the text is a search term.
    static func pageURL(from text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.lowercased().contains("myinstants.com/"), !t.contains(" ") else { return nil }
        let url = URL(string: t.hasPrefix("http") ? t : "https://" + t)
        guard let host = url?.host?.lowercased(), host == "myinstants.com" || host.hasSuffix(".myinstants.com") else { return nil }
        return url
    }

    static func first(_ pattern: String, in text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    static func decodeEntities(_ s: String) -> String {
        var out = s
        for (k, v) in ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#x27;": "'", "&#39;": "'", "&apos;": "'", "&nbsp;": " "] {
            out = out.replacingOccurrences(of: k, with: v)
        }
        guard let re = try? NSRegularExpression(pattern: "&#(x?)([0-9A-Fa-f]+);") else { return out }
        for m in re.matches(in: out, range: NSRange(out.startIndex..., in: out)).reversed() {
            guard let whole = Range(m.range, in: out), let hexFlag = Range(m.range(at: 1), in: out), let digits = Range(m.range(at: 2), in: out),
                  let code = UInt32(out[digits], radix: out[hexFlag].isEmpty ? 10 : 16), let scalar = Unicode.Scalar(code) else { continue }
            out.replaceSubrange(whole, with: String(Character(scalar)))
        }
        return out
    }
}

struct MyInstantsClient {
    var session: URLSession = .shared
    private static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    /// Popular sounds, shown before anything is typed.
    func trending() async throws -> [Instant] {
        MyInstantsParser.parseList(html: try await html(MyInstantsParser.site.appendingPathComponent("en/index/us/")))
    }

    /// Search results, or the single sound when `text` is a myinstants.com link.
    func find(_ text: String) async throws -> [Instant] {
        if let page = MyInstantsParser.pageURL(from: text) {
            let body = try await html(page)
            if page.path.contains("/instant/"), let one = MyInstantsParser.parseDetail(html: body, pageURL: page) { return [one] }
            return MyInstantsParser.parseList(html: body)
        }
        var parts = URLComponents(url: MyInstantsParser.site.appendingPathComponent("en/search/"), resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: "name", value: text)]
        return MyInstantsParser.parseList(html: try await html(parts.url!))
    }

    /// Downloads the audio to a temporary file that keeps the right extension.
    func download(_ instant: Instant) async throws -> URL {
        let (tmp, response) = try await session.download(for: request(instant.audioURL))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let ext = instant.audioURL.pathExtension.isEmpty ? "mp3" : instant.audioURL.pathExtension.lowercased()
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(ext)")
        try FileManager.default.moveItem(at: tmp, to: dest)
        return dest
    }

    private func html(_ url: URL) async throws -> String {
        let (data, response) = try await session.data(for: request(url))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return String(decoding: data, as: UTF8.self)
    }

    private func request(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        return r
    }
}
