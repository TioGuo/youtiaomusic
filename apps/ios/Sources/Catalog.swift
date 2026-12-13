import Foundation

struct Song: Decodable, Identifiable {
  struct Artist: Decodable { let name: String }
  struct Album: Decodable { let picUrl: String? }
  let id: Int64
  let name: String
  let ar: [Artist]
  let al: Album
  var artists: String { ar.map(\.name).joined(separator: "、") }
  var cover: URL? { Catalog.media(al.picUrl) }
}

enum Catalog {
  private struct Search: Decodable {
    struct Page: Decodable { let songs: [Song]? }
    let result: Page
  }
  private struct URLs: Decodable {
    struct Entry: Decodable { let url: String? }
    let data: [Entry]
  }
  private struct Lyrics: Decodable {
    struct Content: Decodable { let lyric: String? }
    let lrc: Content?
  }

  static func media(_ raw: String?) -> URL? {
    guard let raw, var parts = URLComponents(string: raw),
          let host = parts.host, parts.user == nil, parts.password == nil, parts.port == nil,
          parts.scheme == "https" || parts.scheme == "http",
          ["music.126.net", "music.163.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) })
    else { return nil }
    parts.scheme = "https"
    return parts.url
  }

  private static func fetch<T: Decodable>(_ path: String, _ params: [String: String]) async throws -> T {
    var url = URLComponents()
    url.scheme = "https"
    url.host = "music.163.com"
    url.path = "/api/" + path
    url.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
    guard let target = url.url else { throw URLError(.badURL) }
    var request = URLRequest(url: target, timeoutInterval: 12)
    request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    return try JSONDecoder().decode(T.self, from: data)
  }

  static func search(_ query: String) async throws -> [Song] {
    let page: Search = try await fetch("cloudsearch/pc", ["type": "1", "s": query, "limit": "30"])
    return page.result.songs ?? []
  }

  static func url(_ song: Song) async throws -> URL {
    let result: URLs = try await fetch("song/enhance/player/url", ["ids": "[\(song.id)]", "br": "128000"])
    guard let url = media(result.data.first?.url) else { throw URLError(.resourceUnavailable) }
    return url
  }

  static func lyrics(_ song: Song) async throws -> String {
    let result: Lyrics = try await fetch("song/lyric", ["id": String(song.id), "lv": "-1", "tv": "-1"])
    return (result.lrc?.lyric ?? "").replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression)
  }
}
