import Foundation

enum AudioQuality: String, CaseIterable, Codable {
  case standard
  case exhigh
  case lossless
  case hires

  var label: String {
    switch self {
    case .standard: return "标准"
    case .exhigh: return "极高"
    case .lossless: return "无损"
    case .hires: return "Hi-Res"
    }
  }

  var bitrate: Int {
    switch self {
    case .standard: return 128_000
    case .exhigh: return 320_000
    case .lossless, .hires: return 999_000
    }
  }

  var subtitle: String {
    switch self {
    case .standard: return "128 kbps · 流畅省流"
    case .exhigh: return "320 kbps · 极高立体声"
    case .lossless: return "FLAC · CD 级无损"
    case .hires: return "Hi-Res · 高解析度母带"
    }
  }
}

enum LyricSourcePref: String, CaseIterable, Codable {
  case auto
  case netease

  var label: String {
    self == .auto ? "AMLL 优先" : "仅网易云"
  }
}

enum SearchKind: String, CaseIterable {
  case tracks = "歌曲"
  case artists = "艺人"
  case playlists = "歌单"
}

enum PlayMode: String, CaseIterable {
  case sequential = "列表顺序"
  case loop = "列表循环"
  case repeatOne = "单曲循环"
  case shuffle = "随机播放"
}

struct ArtistCredit: Codable, Equatable, Identifiable {
  let id: Int64
  let name: String
}

struct ArtistRef: Identifiable, Hashable {
  let id: Int64
  let name: String
  let cover: URL?
  let description: String
}

struct Song: Codable, Identifiable, Equatable {
  let id: Int64
  let name: String
  let artists: String
  let primaryArtistId: Int64
  let album: String
  let coverString: String?
  let durationMs: Int64
  let artistCredits: [ArtistCredit]
  let explicit: Bool

  init(
    id: Int64,
    name: String,
    artists: String,
    primaryArtistId: Int64,
    album: String,
    coverString: String?,
    durationMs: Int64,
    artistCredits: [ArtistCredit] = [],
    explicit: Bool = false
  ) {
    self.id = id
    self.name = name
    self.artists = artists
    self.primaryArtistId = primaryArtistId
    self.album = album
    self.coverString = coverString
    self.durationMs = durationMs
    self.artistCredits = artistCredits
    self.explicit = explicit
  }

  private enum CodingKeys: String, CodingKey {
    case id, name, artists, primaryArtistId, album, coverString, durationMs, artistCredits, explicit
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(Int64.self, forKey: .id)
    name = try c.decode(String.self, forKey: .name)
    artists = try c.decode(String.self, forKey: .artists)
    primaryArtistId = try c.decode(Int64.self, forKey: .primaryArtistId)
    album = try c.decode(String.self, forKey: .album)
    coverString = try c.decodeIfPresent(String.self, forKey: .coverString)
    durationMs = try c.decode(Int64.self, forKey: .durationMs)
    artistCredits = try c.decodeIfPresent([ArtistCredit].self, forKey: .artistCredits) ?? []
    explicit = try c.decodeIfPresent(Bool.self, forKey: .explicit) ?? false
  }

  var resolvedArtists: [ArtistCredit] {
    if !artistCredits.isEmpty {
      var seen = Set<String>()
      return artistCredits.filter { credit in
        let clean = credit.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return false }
        let key = credit.id > 0 ? String(credit.id) : clean
        return seen.insert(key).inserted
      }
    }
    let parts = artists
      .components(separatedBy: "/")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && $0 != "未知艺人" }
    return parts.enumerated().map { idx, n in
      ArtistCredit(id: idx == 0 ? primaryArtistId : 0, name: n)
    }
  }

  var cover: URL? { Catalog.media(coverString, size: 400) }
  var largeCover: URL? { Catalog.media(coverString, size: 640) }
}

struct PlaylistSummary: Identifiable, Equatable {
  let id: Int64
  let name: String
  let cover: URL?
  let subtitle: String
  let playCount: Int64
  let group: String?
}

struct PlaylistDetail: Equatable {
  let id: Int64
  let name: String
  let cover: URL?
  let description: String
  let tracks: [Song]
}

struct ArtistDetail: Equatable {
  let id: Int64
  let name: String
  let cover: URL?
  let description: String
  let songs: [Song]
}

struct AccountInfo: Equatable {
  let id: Int64
  let nickname: String
  let avatar: URL?
  let isVip: Bool
}

struct QrCheckResult {
  let status: String
  let cookie: String
  let nickname: String
}

struct SmsLoginResult {
  let ok: Bool
  let cookie: String
  let message: String
}

struct CookieLoginResult {
  let ok: Bool
  let cookie: String
  let account: AccountInfo?
  let message: String
}

struct StreamResolution {
  let url: URL
  let quality: AudioQuality
  let isTrial: Bool
}

struct DownloadedItem: Codable, Identifiable, Equatable {
  let song: Song
  let fileName: String
  let quality: AudioQuality
  let sizeBytes: Int64
  var id: Int64 { song.id }
}

struct LyricWord: Codable, Equatable, Hashable {
  let startMs: Int64
  let endMs: Int64
  let text: String
}

struct LyricLine: Codable, Identifiable, Equatable {
  let id: String
  let timeMs: Int64
  let endMs: Int64
  let text: String
  var translation: String
  var romanization: String
  let agent: String
  let words: [LyricWord]
  var isBackground: Bool = false
}

struct ParsedLyrics: Codable {
  let lines: [LyricLine]
  let plain: String
  let synced: Bool
  let source: String
}

struct BrowseCategory: Identifiable {
  let id: String
  let title: String
  let subtitle: String
  let query: String
  let startHex: UInt32
  let endHex: UInt32
}

let BROWSE_CATEGORIES: [BrowseCategory] = [
  BrowseCategory(id: "cn", title: "华语流行", subtitle: "热门金曲与新声", query: "华语流行", startHex: 0xA93A5C, endHex: 0x561E36),
  BrowseCategory(id: "us", title: "欧美热单", subtitle: "节奏与旋律精选", query: "欧美流行", startHex: 0x2B5B84, endHex: 0x172F4B),
  BrowseCategory(id: "folk", title: "深夜民谣", subtitle: "木吉他与故事感", query: "民谣", startHex: 0x6C4B3B, endHex: 0x35221B),
  BrowseCategory(id: "edm", title: "电子律动", subtitle: "Synthwave & House", query: "电子", startHex: 0x4E3A8E, endHex: 0x231A4A),
  BrowseCategory(id: "jp", title: "日韩精选", subtitle: "J-Pop / K-Pop", query: "日语", startHex: 0x9C4B38, endHex: 0x4C211A),
  BrowseCategory(id: "rap", title: "说唱节奏", subtitle: "中文与海外 Hip-Hop", query: "说唱", startHex: 0x7B5A23, endHex: 0x3B2A10),
  BrowseCategory(id: "inst", title: "轻音乐", subtitle: "专注与放松时刻", query: "纯音乐", startHex: 0x246B62, endHex: 0x123834),
  BrowseCategory(id: "ost", title: "影视原声", subtitle: "经典电影与动漫", query: "OST", startHex: 0x6F346B, endHex: 0x331736)
]

struct SongComment: Identifiable {
  let id: Int64
  let author: String
  let avatar: URL?
  let text: String
  let date: Date
  let quote: String?
  var liked: Bool
  var likes: Int
}

struct CommentPage {
  var hot: [SongComment]
  var latest: [SongComment]
  let total: Int
  var next: Int?
}

enum Catalog {
  private static var cookieLock = NSLock()
  private static var storedCookie = ""

  static func setSessionCookie(_ cookie: String) {
    cookieLock.lock()
    storedCookie = cookie.trimmingCharacters(in: .whitespacesAndNewlines)
    cookieLock.unlock()
  }

  static func getSessionCookie() -> String {
    cookieLock.lock()
    defer { cookieLock.unlock() }
    return storedCookie
  }

  static func media(_ raw: String?, size: Int = 0) -> URL? {
    guard let raw, !raw.isEmpty, var parts = URLComponents(string: raw),
          let host = parts.host?.lowercased(), parts.user == nil, parts.password == nil, parts.port == nil,
          parts.scheme == "https" || parts.scheme == "http",
          (host == "music.126.net" || host.hasSuffix(".126.net") || host == "music.163.com" || host.hasSuffix(".163.com"))
    else { return nil }
    parts.scheme = "https"
    if size > 0 && (host == "music.126.net" || host.hasSuffix(".music.126.net")) {
      parts.queryItems = [URLQueryItem(name: "param", value: "\(size)y\(size)")]
    }
    return parts.url
  }

  static func dynamicCover(id: Int64) async -> URL? {
    guard id > 0, !getSessionCookie().isEmpty else { return nil }
    guard let (json, _) = try? await fetchJSON("song/dynamic/cover", [
      "songId": "\(id)",
      "timestamp": "\(Int(Date().timeIntervalSince1970 * 1000))"
    ]) else { return nil }
    func find(_ value: Any) -> URL? {
      if let object = value as? [String: Any] {
        for key in ["url", "videoUrl", "dynamicCoverUrl", "mp4", "video"] {
          if let candidate = object[key] as? String, let url = media(candidate) { return url }
        }
        for nested in object.values {
          if let url = find(nested) { return url }
        }
      } else if let array = value as? [Any] {
        for nested in array {
          if let url = find(nested) { return url }
        }
      } else if let candidate = value as? String {
        return media(candidate)
      }
      return nil
    }
    return find(json)
  }

  static func formatTime(_ seconds: Double) -> String {
    let safe = max(0, Int(seconds.isFinite ? seconds : 0))
    return String(format: "%02d:%02d", safe / 60, safe % 60)
  }

  static func formatPlayCount(_ count: Int64) -> String {
    if count >= 100_000_000 { return String(format: "%.1f亿", Double(count) / 100_000_000.0) }
    if count >= 10_000 { return "\(count / 10_000)万" }
    return count > 0 ? "\(count)" : ""
  }

  private struct HttpBox {
    let data: Data
    let setCookie: String
  }

  private static let authCookieKeys: Set<String> = ["MUSIC_U", "__csrf", "MUSIC_R_T"]

  static func normalizeAuthCookie(_ raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return "" }
    var pairs: [String: String] = [:]
    var order: [String] = []
    for frag in trimmed.components(separatedBy: CharacterSet(charactersIn: ";\r\n")) {
      let clean = frag.trimmingCharacters(in: .whitespaces)
      guard let eq = clean.firstIndex(of: "=") else { continue }
      let k = String(clean[..<eq]).trimmingCharacters(in: .whitespaces)
      let v = String(clean[clean.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
      if authCookieKeys.contains(k), !v.isEmpty, pairs[k] == nil {
        pairs[k] = "\(k)=\(v)"
        order.append(k)
      }
    }
    if pairs["MUSIC_U"] == nil, !trimmed.contains("="), trimmed.count >= 24, trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil {
      pairs["MUSIC_U"] = "MUSIC_U=\(trimmed)"
      order.append("MUSIC_U")
    }
    guard pairs["MUSIC_U"] != nil else { return "" }
    return order.compactMap { pairs[$0] }.joined(separator: "; ")
  }

  private static func fetchURL(
    _ url: URL,
    includeCookie: Bool = true,
    timeout: TimeInterval = 12,
    method: String = "GET",
    formBody: String? = nil,
    cookieOverride: String? = nil
  ) async throws -> HttpBox {
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.httpMethod = method
    let host = (url.host ?? "").lowercased()
    let isNetease = host.contains("music.163.com") || host.contains("music.126.net")
    if isNetease {
      request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
      request.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")
      let cookie = cookieOverride ?? getSessionCookie()
      if includeCookie && !cookie.isEmpty {
        request.setValue("\(cookie); os=pc; appver=3.1.3.203419", forHTTPHeaderField: "Cookie")
      } else if !includeCookie && method == "POST" {
        request.setValue("os=pc; appver=3.1.3.203419", forHTTPHeaderField: "Cookie")
      }
    } else {
      request.setValue("youtiaomusic-ios/0.2.0", forHTTPHeaderField: "User-Agent")
    }
    if method == "POST" {
      request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
      request.httpBody = (formBody ?? "").data(using: .utf8)
    }
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
      throw URLError(.badServerResponse)
    }
    var cookieParts: [String] = []
    if let headerFields = http.allHeaderFields as? [String: String], let url = http.url {
      let cookies = HTTPCookie.cookies(withResponseHeaderFields: headerFields, for: url)
      cookieParts = cookies.map { "\($0.name)=\($0.value)" }
    }
    return HttpBox(data: data, setCookie: normalizeAuthCookie(cookieParts.joined(separator: "; ")))
  }

  private static func fetchJSON(
    _ path: String,
    _ params: [String: String] = [:],
    includeCookie: Bool = true,
    method: String = "GET",
    formBody: String? = nil,
    cookieOverride: String? = nil
  ) async throws -> ([String: Any], String) {
    var comps = URLComponents()
    comps.scheme = "https"
    comps.host = "music.163.com"
    comps.path = "/api/" + path
    if !params.isEmpty {
      comps.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
    }
    guard let target = comps.url else { throw URLError(.badURL) }
    let box = try await fetchURL(
      target,
      includeCookie: includeCookie,
      method: method,
      formBody: formBody,
      cookieOverride: cookieOverride
    )
    let json = (try JSONSerialization.jsonObject(with: box.data) as? [String: Any]) ?? [:]
    return (json, box.setCookie)
  }

  private static func int64(_ value: Any?) -> Int64 {
    if let n = value as? Int64 { return n }
    if let n = value as? Int { return Int64(n) }
    if let n = value as? Double { return Int64(n) }
    if let s = value as? String { return Int64(s) ?? 0 }
    return 0
  }

  static func matchAudio(_ key: String) async throws -> [Song] {
    let parts = key.split(separator: ":", maxSplits: 1)
    guard parts.count == 2,
          let fp = String(parts[1]).addingPercentEncoding(withAllowedCharacters: .alphanumerics),
          let url = URL(string: "https://interface.music.163.com/api/music/audio/match?sessionId=0123456789abcdef&algorithmCode=shazam_v2&duration=\(parts[0])&rawdata=\(fp)&times=1&decrypt=1")
    else { throw URLError(.badURL) }
    let (bytes, _) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15))
    guard let body = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
          let data = body["data"] as? [String: Any] else { throw URLError(.badServerResponse) }
    var seen = Set<Int64>()
    return (data["result"] as? [[String: Any]] ?? []).compactMap { row in
      parseSong(row["song"] as? [String: Any] ?? row)
    }.filter { seen.insert($0.id).inserted }
  }

  private static func parseSong(_ raw: [String: Any], fallbackCover: String? = nil) -> Song? {
    let id = int64(raw["id"])
    guard id > 0 else { return nil }
    let artistObjs = (raw["ar"] as? [[String: Any]]) ?? (raw["artists"] as? [[String: Any]]) ?? []
    var names: [String] = []
    var credits: [ArtistCredit] = []
    var primaryArtistId: Int64 = 0
    for item in artistObjs {
      let n = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let aid = int64(item["id"])
      if !n.isEmpty {
        names.append(n)
        credits.append(ArtistCredit(id: aid, name: n))
      }
      if primaryArtistId == 0 && aid > 0 { primaryArtistId = aid }
    }
    let albumObj = (raw["al"] as? [String: Any]) ?? (raw["album"] as? [String: Any])
    let rawPic = (albumObj?["picUrl"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackCover
    return Song(
      id: id,
      name: (raw["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "未知歌曲",
      artists: names.isEmpty ? "未知艺人" : names.joined(separator: " / "),
      primaryArtistId: primaryArtistId,
      album: (albumObj?["name"] as? String) ?? "",
      coverString: rawPic,
      durationMs: max(0, int64(raw["dt"] ?? raw["duration"])),
      artistCredits: credits,
      explicit: (int64(raw["mark"]) & 1_048_576) != 0
    )
  }

  // --- QR, SMS & Cookie Login ---

  static func createQrKey() async throws -> String {
    let (json, _) = try await fetchJSON(
      "login/qrcode/unikey",
      ["type": "3", "timestamp": "\(Int(Date().timeIntervalSince1970 * 1000))"],
      includeCookie: false,
      method: "POST",
      formBody: "type=3"
    )
    return (json["unikey"] as? String) ?? ""
  }

  static func qrLoginUrl(_ key: String) -> String {
    let encoded = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key
    return "https://music.163.com/login?codekey=\(encoded)"
  }

  static func checkQrLogin(_ key: String) async throws -> QrCheckResult {
    let encoded = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key
    let (json, cookie) = try await fetchJSON(
      "login/qrcode/client/login",
      ["type": "3", "key": key, "timestamp": "\(Int(Date().timeIntervalSince1970 * 1000))"],
      includeCookie: false,
      method: "POST",
      formBody: "type=3&key=\(encoded)"
    )
    let code = int64(json["code"])
    let nick = (json["nickname"] as? String) ?? ""
    if code == 803 {
      let merged = normalizeAuthCookie("\(cookie);\((json["cookie"] as? String) ?? "")")
      return QrCheckResult(status: "authorized", cookie: merged, nickname: nick)
    }
    if code == 802 { return QrCheckResult(status: "scanned", cookie: "", nickname: nick) }
    if code == 800 { return QrCheckResult(status: "expired", cookie: "", nickname: "") }
    return QrCheckResult(status: "waiting", cookie: "", nickname: "")
  }

  static func sendSmsCaptcha(phone: String) async -> String {
    let clean = phone.filter(\.isNumber)
    guard clean.count >= 7 else { return "请输入正确的手机号" }
    let body = "cellphone=\(clean)&ctcode=86"
    do {
      let (json, _) = try await fetchJSON(
        "sms/captcha/sent",
        ["cellphone": clean, "ctcode": "86", "timestamp": "\(Int(Date().timeIntervalSince1970 * 1000))"],
        includeCookie: false,
        method: "POST",
        formBody: body
      )
      if int64(json["code"]) == 200 { return "" }
      return (json["message"] as? String) ?? (json["msg"] as? String) ?? "验证码发送失败，可切到网页登录"
    } catch {
      return "发送失败，请检查网络"
    }
  }

  static func loginWithSms(phone: String, captcha: String) async -> SmsLoginResult {
    let cleanPhone = phone.filter(\.isNumber)
    let cleanCode = captcha.trimmingCharacters(in: .whitespacesAndNewlines)
    guard cleanPhone.count >= 7, cleanCode.count >= 4 else {
      return SmsLoginResult(ok: false, cookie: "", message: "请填写手机号和验证码")
    }
    let body = "phone=\(cleanPhone)&countrycode=86&captcha=\(cleanCode)&remember=true&type=1&https=true"
    do {
      let (json, cookie) = try await fetchJSON(
        "login/cellphone",
        ["timestamp": "\(Int(Date().timeIntervalSince1970 * 1000))"],
        includeCookie: false,
        method: "POST",
        formBody: body
      )
      if int64(json["code"]) == 200 {
        let merged = normalizeAuthCookie("\(cookie);\((json["cookie"] as? String) ?? "")")
        if !merged.isEmpty { return SmsLoginResult(ok: true, cookie: merged, message: "") }
        return SmsLoginResult(ok: false, cookie: "", message: "未获取到登录凭证，请改用网页登录")
      }
      let msg = (json["message"] as? String) ?? (json["msg"] as? String) ?? "验证码登录失败，可切到网页登录"
      return SmsLoginResult(ok: false, cookie: "", message: msg)
    } catch {
      return SmsLoginResult(ok: false, cookie: "", message: "登录请求失败，请检查网络")
    }
  }

  static func loginWithCookie(_ rawInput: String) async -> CookieLoginResult {
    let normalized = normalizeAuthCookie(rawInput)
    guard !normalized.isEmpty else {
      return CookieLoginResult(ok: false, cookie: "", account: nil, message: "未识别到有效的 MUSIC_U 凭证")
    }
    if let account = try? await fetchAccount(cookieOverride: normalized) {
      setSessionCookie(normalized)
      return CookieLoginResult(ok: true, cookie: normalized, account: account, message: "")
    }
    return CookieLoginResult(ok: false, cookie: "", account: nil, message: "Cookie 已失效或无法验证账号")
  }

  static func fetchAccount(cookieOverride: String? = nil) async throws -> AccountInfo? {
    let effective = cookieOverride ?? getSessionCookie()
    guard !effective.isEmpty else { return nil }
    let (json, _) = try await fetchJSON(
      "nuser/account/get",
      ["timestamp": "\(Int(Date().timeIntervalSince1970 * 1000))"],
      cookieOverride: effective
    )
    guard let profile = json["profile"] as? [String: Any] else { return nil }
    let id = int64(profile["userId"])
    guard id > 0 else { return nil }
    let acc = json["account"] as? [String: Any]
    let vip = int64(profile["vipType"] ?? acc?["vipType"]) > 0
    return AccountInfo(
      id: id,
      nickname: (profile["nickname"] as? String) ?? "网易云用户",
      avatar: media(profile["avatarUrl"] as? String, size: 180),
      isVip: vip
    )
  }

  static func fetchDailyRecommendations() async throws -> [Song] {
    guard !getSessionCookie().isEmpty else { return [] }
    let (json, _) = try await fetchJSON("v3/discovery/recommend/songs", ["timestamp": "\(Int(Date().timeIntervalSince1970 * 1000))"])
    let data = json["data"] as? [String: Any]
    let raw = (data?["dailySongs"] as? [[String: Any]]) ?? (json["recommend"] as? [[String: Any]]) ?? []
    return raw.compactMap { parseSong($0) }
  }

  static func fetchUserPlaylists(uid: Int64) async throws -> [PlaylistSummary] {
    guard !getSessionCookie().isEmpty, uid > 0 else { return [] }
    let (json, _) = try await fetchJSON("user/playlist", ["uid": "\(uid)", "limit": "60", "timestamp": "\(Int(Date().timeIntervalSince1970 * 1000))"])
    let raw = (json["playlist"] as? [[String: Any]]) ?? []
    return raw.compactMap { item in
      let pid = int64(item["id"])
      guard pid > 0, let name = item["name"] as? String, !name.isEmpty else { return nil }
      let creator = item["creator"] as? [String: Any]
      let owner = int64(creator?["userId"] ?? item["userId"])
      let group = owner == uid ? (int64(item["specialType"]) == 5 ? "liked" : "created") : "saved"
      return PlaylistSummary(
        id: pid,
        name: name,
        cover: media(item["coverImgUrl"] as? String, size: 360),
        subtitle: "\(int64(item["trackCount"])) 首歌曲",
        playCount: int64(item["playCount"]),
        group: group
      )
    }
  }

  static func fetchLikedIds(uid: Int64) async throws -> Set<Int64> {
    guard !getSessionCookie().isEmpty, uid > 0 else { return [] }
    let (json, _) = try await fetchJSON("song/like/get", ["uid": "\(uid)", "timestamp": "\(Int(Date().timeIntervalSince1970 * 1000))"])
    let raw = (json["ids"] as? [Any]) ?? []
    return Set(raw.map { int64($0) }.filter { $0 > 0 })
  }

  static func setCloudLiked(songId: Int64, liked: Bool) async {
    guard !getSessionCookie().isEmpty else { return }
    _ = try? await fetchJSON("song/like", ["trackId": "\(songId)", "like": liked ? "true" : "false", "timestamp": "\(Int(Date().timeIntervalSince1970 * 1000))"])
  }

  static func comments(id: Int64, offset: Int) async throws -> CommentPage {
    let (json, _) = try await fetchJSON("v1/resource/comments/R_SO_4_\(id)", [
      "limit": "20", "offset": String(offset), "timestamp": String(Int(Date().timeIntervalSince1970 * 1000))
    ])
    guard int64(json["code"]) == 200 else { throw URLError(.badServerResponse) }
    func rows(_ items: [[String: Any]]) -> [SongComment] {
      var seen = Set<Int64>()
      return items.compactMap { row -> SongComment? in
        let cid = int64(row["commentId"])
        guard cid > 0, let text = row["content"] as? String, !text.isEmpty,
              seen.insert(cid).inserted else { return nil }
        let user = row["user"] as? [String: Any]
        let parent = (row["beReplied"] as? [[String: Any]])?.first
        let name = (parent?["user"] as? [String: Any])?["nickname"] as? String ?? "网易云用户"
        let quote = (parent?["content"] as? String).map { "@" + name + "　" + $0 }
        return SongComment(id: cid, author: user?["nickname"] as? String ?? "网易云用户",
          avatar: media(user?["avatarUrl"] as? String, size: 96), text: text,
          date: Date(timeIntervalSince1970: Double(int64(row["time"])) / 1000), quote: quote,
          liked: row["liked"] as? Bool ?? false, likes: Int(int64(row["likedCount"])))
      }
    }
    let current = json["comments"] as? [[String: Any]] ?? []
    let more = (json["more"] as? Bool == true) && !current.isEmpty
    return CommentPage(hot: rows(json["hotComments"] as? [[String: Any]] ?? []), latest: rows(current),
      total: Int(int64(json["total"])), next: more ? offset + current.count : nil)
  }

  private static func writeComment(_ id: Int64, path: String, params: String) async throws {
    let cookie = getSessionCookie()
    guard !cookie.isEmpty, id > 0 else { throw URLError(.userAuthenticationRequired) }
    let csrf = cookie.components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }
      .first(where: { $0.hasPrefix("__csrf=") }).map { String($0.dropFirst(7)) } ?? ""
    let token = csrf.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    let (json, _) = try await fetchJSON(path, method: "POST", formBody: "threadId=R_SO_4_\(id)&csrf_token=\(token)&" + params)
    guard int64(json["code"]) == 200 else { throw URLError(.badServerResponse) }
  }

  static func postComment(id: Int64, text: String, reply: Int64?) async throws {
    let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard (1...140).contains(clean.utf16.count),
          let encoded = clean.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { throw URLError(.badURL) }
    let params = "content=" + encoded + (reply.map { "&commentId=\($0)" } ?? "")
    try await writeComment(id, path: reply == nil ? "resource/comments/add" : "resource/comments/reply", params: params)
  }

  static func likeComment(id: Int64, cid: Int64, liked: Bool) async throws {
    try await writeComment(id, path: liked ? "v1/comment/like" : "v1/comment/unlike", params: "commentId=\(cid)")
  }

  static func createUserPlaylist(name: String, isPrivate: Bool) async throws -> PlaylistSummary? {
    guard !getSessionCookie().isEmpty else { return nil }
    let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty else { return nil }
    let encodedName = clean.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? clean
    let body = "name=\(encodedName)&privacy=\(isPrivate ? "10" : "0")&type=NORMAL"
    let (json, _) = try await fetchJSON(
      "playlist/create",
      ["timestamp": "\(Int(Date().timeIntervalSince1970 * 1000))"],
      includeCookie: true,
      method: "POST",
      formBody: body
    )
    guard int64(json["code"]) == 200 else { return nil }
    let pl = json["playlist"] as? [String: Any]
    let pid = int64(pl?["id"]) > 0 ? int64(pl?["id"]) : int64(json["id"])
    guard pid > 0 else { return nil }
    return PlaylistSummary(
      id: pid,
      name: (pl?["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? clean,
      cover: media(pl?["coverImgUrl"] as? String, size: 360),
      subtitle: "0 首歌曲",
      playCount: 0,
      group: "created"
    )
  }

  static func deleteUserPlaylist(id: Int64) async -> Bool {
    guard !getSessionCookie().isEmpty, id > 0 else { return false }
    let ids = "[\(id)]".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "[\(id)]"
    guard let (json, _) = try? await fetchJSON(
      "playlist/remove",
      ["timestamp": "\(Int(Date().timeIntervalSince1970 * 1000))"],
      includeCookie: true,
      method: "POST",
      formBody: "ids=\(ids)"
    ) else { return false }
    return int64(json["code"]) == 200
  }

  static func editPlaylistTracks(playlistId: Int64, songId: Int64, op: String) async -> Bool {
    guard !getSessionCookie().isEmpty, playlistId > 0, songId > 0 else { return false }
    func runOnce(_ idsJson: String) async -> Int64 {
      let encoded = idsJson.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? idsJson
      guard let (json, _) = try? await fetchJSON(
        "playlist/manipulate/tracks",
        ["timestamp": "\(Int(Date().timeIntervalSince1970 * 1000))"],
        includeCookie: true,
        method: "POST",
        formBody: "op=\(op)&pid=\(playlistId)&trackIds=\(encoded)&imme=true"
      ) else { return 0 }
      let inner = (json["body"] as? [String: Any]).map { int64($0["code"]) } ?? 0
      return inner > 0 ? inner : int64(json["code"])
    }
    var code = await runOnce("[\(songId)]")
    if code == 512 {
      code = await runOnce("[\(songId),\(songId)]")
    }
    return code == 200 || code == 502
  }

  static func editPlaylistTracksBatch(playlistId: Int64, songIds: [Int64], op: String) async -> Bool {
    guard !getSessionCookie().isEmpty, playlistId > 0 else { return false }
    var seen = Set<Int64>()
    let unique = songIds.filter { $0 > 0 && seen.insert($0).inserted }
    guard !unique.isEmpty else { return false }
    var anyOk = false
    var start = 0
    while start < unique.count {
      let end = min(start + 100, unique.count)
      let chunk = Array(unique[start..<end])
      start = end
      if chunk.count == 1 {
        if await editPlaylistTracks(playlistId: playlistId, songId: chunk[0], op: op) { anyOk = true }
        continue
      }
      let idsJson = "[" + chunk.map { "\($0)" }.joined(separator: ",") + "]"
      let encoded = idsJson.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? idsJson
      if let (json, _) = try? await fetchJSON(
        "playlist/manipulate/tracks",
        ["timestamp": "\(Int(Date().timeIntervalSince1970 * 1000))"],
        includeCookie: true,
        method: "POST",
        formBody: "op=\(op)&pid=\(playlistId)&trackIds=\(encoded)&imme=true"
      ) {
        let inner = (json["body"] as? [String: Any]).map { int64($0["code"]) } ?? 0
        let code = inner > 0 ? inner : int64(json["code"])
        if code == 200 || code == 502 { anyOk = true }
      }
    }
    return anyOk
  }

  static func fetchHeartbeatTracks(seedSongId: Int64, likedPlaylistId: Int64) async throws -> [Song] {
    guard !getSessionCookie().isEmpty, likedPlaylistId > 0, seedSongId > 0 else { return [] }
    let body = "songId=\(seedSongId)&type=fromPlayOne&playlistId=\(likedPlaylistId)&startMusicId=\(seedSongId)&count=1"
    let (json, _) = try await fetchJSON(
      "playmode/intelligence/list",
      ["timestamp": "\(Int(Date().timeIntervalSince1970 * 1000))"],
      includeCookie: true,
      method: "POST",
      formBody: body
    )
    let items = (json["data"] as? [[String: Any]]) ?? []
    var seen = Set<Int64>()
    return items.compactMap { item in
      guard let info = item["songInfo"] as? [String: Any],
            let song = parseSong(info),
            seen.insert(song.id).inserted else { return nil }
      return song
    }
  }

  // --- Discovery, Search & Artist ---

  static func fetchRecommendedPlaylists(limit: Int = 12) async throws -> [PlaylistSummary] {
    let (json, _) = try await fetchJSON("personalized/playlist", ["limit": "\(limit)"])
    let raw = (json["result"] as? [[String: Any]]) ?? []
    return raw.compactMap { item in
      let id = int64(item["id"])
      guard id > 0, let name = item["name"] as? String, !name.isEmpty else { return nil }
      let count = int64(item["playCount"])
      let copy = (item["copywriter"] as? String) ?? ""
      return PlaylistSummary(
        id: id,
        name: name,
        cover: media(item["picUrl"] as? String, size: 360),
        subtitle: copy.isEmpty ? "\(formatPlayCount(count)) 次播放" : copy,
        playCount: count,
        group: nil
      )
    }
  }

  static func fetchTopCharts(limit: Int = 8) async throws -> [PlaylistSummary] {
    let (json, _) = try await fetchJSON("toplist")
    let raw = (json["list"] as? [[String: Any]]) ?? []
    return raw.prefix(limit).compactMap { item in
      let id = int64(item["id"])
      guard id > 0, let name = item["name"] as? String, !name.isEmpty else { return nil }
      return PlaylistSummary(
        id: id,
        name: name,
        cover: media(item["coverImgUrl"] as? String, size: 360),
        subtitle: (item["updateFrequency"] as? String) ?? "官方榜单",
        playCount: int64(item["playCount"]),
        group: nil
      )
    }
  }

  static func fetchNewSongs(limit: Int = 12) async throws -> [Song] {
    let (json, _) = try await fetchJSON("personalized/newsong", ["limit": "\(limit)"])
    let raw = (json["result"] as? [[String: Any]]) ?? []
    return raw.compactMap { item in
      guard let inner = item["song"] as? [String: Any] else { return nil }
      return parseSong(inner, fallbackCover: item["picUrl"] as? String)
    }
  }

  private static func fetchSongsByIds(_ ids: [Int64]) async -> [Song] {
    var result: [Song] = []
    var start = 0
    while start < ids.count {
      let end = min(start + 400, ids.count)
      let jsonList = "[" + ids[start..<end].map { "{\"id\":\($0)}" }.joined(separator: ",") + "]"
      let encoded = jsonList.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? jsonList
      if let (json, _) = try? await fetchJSON("v3/song/detail", [:], includeCookie: true, method: "POST", formBody: "c=\(encoded)"),
         let songs = json["songs"] as? [[String: Any]] {
        result.append(contentsOf: songs.compactMap { parseSong($0) })
      }
      start = end
    }
    return result
  }

  static func fetchPlaylistDetail(id: Int64) async throws -> PlaylistDetail {
    var body: [String: Any]?
    if let (v6, _) = try? await fetchJSON("v6/playlist/detail", ["id": "\(id)", "n": "100000", "s": "8"]) {
      body = v6["playlist"] as? [String: Any]
    }
    let hasInitial = body != nil && (
      !((body?["tracks"] as? [[String: Any]])?.isEmpty ?? true) ||
      !((body?["trackIds"] as? [[String: Any]])?.isEmpty ?? true)
    )
    if !hasInitial {
      if let (fb, _) = try? await fetchJSON("playlist/detail", ["id": "\(id)"]) {
        body = (fb["result"] as? [String: Any]) ?? (fb["playlist"] as? [String: Any]) ?? body
      }
    }
    let rawTracks = (body?["tracks"] as? [[String: Any]]) ?? []
    var byId: [Int64: Song] = [:]
    let initialTracks = rawTracks.compactMap { parseSong($0) }
    for s in initialTracks { byId[s.id] = s }

    let rawTrackIds = (body?["trackIds"] as? [[String: Any]]) ?? []
    var finalTracks = initialTracks
    if rawTrackIds.count > initialTracks.count {
      let orderedIds = rawTrackIds.compactMap { item -> Int64? in
        let tid = int64(item["id"])
        return tid > 0 ? tid : nil
      }
      let missing = orderedIds.filter { byId[$0] == nil }
      if !missing.isEmpty {
        let fetched = await fetchSongsByIds(missing)
        for s in fetched { byId[s.id] = s }
      }
      let merged = orderedIds.compactMap { byId[$0] }
      if merged.count > initialTracks.count { finalTracks = merged }
    }
    return PlaylistDetail(
      id: int64(body?["id"]) > 0 ? int64(body?["id"]) : id,
      name: (body?["name"] as? String) ?? "精选歌单",
      cover: media(body?["coverImgUrl"] as? String, size: 500),
      description: ((body?["description"] as? String) ?? "").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces),
      tracks: finalTracks
    )
  }

  static func searchSongs(_ query: String) async throws -> [Song] {
    let (json, _) = try await fetchJSON("cloudsearch/pc", ["type": "1", "limit": "30", "s": query])
    let res = json["result"] as? [String: Any]
    let raw = (res?["songs"] as? [[String: Any]]) ?? []
    return raw.compactMap { parseSong($0) }
  }

  static func searchArtists(_ query: String) async throws -> [ArtistRef] {
    let (json, _) = try await fetchJSON("cloudsearch/pc", ["type": "100", "limit": "24", "s": query])
    let res = json["result"] as? [String: Any]
    let raw = (res?["artists"] as? [[String: Any]]) ?? []
    return raw.compactMap { item in
      let id = int64(item["id"])
      guard id > 0, let name = item["name"] as? String, !name.isEmpty else { return nil }
      let pic = (item["picUrl"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (item["img1v1Url"] as? String)
      return ArtistRef(id: id, name: name, cover: media(pic, size: 240), description: (item["briefDesc"] as? String) ?? "")
    }
  }

  static func searchPlaylists(_ query: String) async throws -> [PlaylistSummary] {
    let (json, _) = try await fetchJSON("cloudsearch/pc", ["type": "1000", "limit": "24", "s": query])
    let res = json["result"] as? [String: Any]
    let raw = (res?["playlists"] as? [[String: Any]]) ?? []
    return raw.compactMap { item in
      let id = int64(item["id"])
      guard id > 0, let name = item["name"] as? String, !name.isEmpty else { return nil }
      let count = int64(item["playCount"])
      return PlaylistSummary(
        id: id,
        name: name,
        cover: media(item["coverImgUrl"] as? String, size: 360),
        subtitle: "\(int64(item["trackCount"])) 首 · \(formatPlayCount(count)) 次播放",
        playCount: count,
        group: nil
      )
    }
  }

  static func fetchArtistDetail(id: Int64) async throws -> ArtistDetail {
    let profile = try? await fetchJSON("v1/artist/\(id)").0
    let top = try? await fetchJSON("artist/top/song", ["id": "\(id)"]).0
    let topSongs = (top?["songs"] as? [[String: Any]]) ?? []
    let rawSongs = !topSongs.isEmpty ? topSongs : ((profile?["hotSongs"] as? [[String: Any]]) ?? [])
    let artist = profile?["artist"] as? [String: Any]
    let pic = (artist?["picUrl"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (artist?["img1v1Url"] as? String)
    return ArtistDetail(
      id: id,
      name: (artist?["name"] as? String) ?? "艺人主页",
      cover: media(pic, size: 400),
      description: ((artist?["briefDesc"] as? String) ?? "").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces),
      songs: rawSongs.compactMap { parseSong($0) }
    )
  }

  // --- Stream Resolution ---

  private static func parseQuality(level: String?, br: Int64, fallback: AudioQuality) -> AudioQuality {
    if let level {
      if ["hires", "jyeffect", "sky", "jymaster"].contains(level) { return .hires }
      if level == "lossless" { return .lossless }
      if level == "exhigh" { return .exhigh }
      if level == "standard" { return .standard }
    }
    if br >= 700_000 { return .lossless }
    if br >= 256_000 { return .exhigh }
    if br > 0 { return .standard }
    return fallback
  }

  static func resolveStream(id: Int64, quality: AudioQuality) async -> StreamResolution? {
    if let (v1, _) = try? await fetchJSON("song/enhance/player/url/v1", ["encodeType": "flac", "level": quality.rawValue, "ids": "[\(id)]"]),
       let arr = v1["data"] as? [[String: Any]], let entry = arr.first,
       let url = media(entry["url"] as? String) {
      let trial = entry["freeTrialInfo"] as? [String: Any]
      let isTrial = trial != nil && (int64(trial?["end"]) > int64(trial?["start"]))
      return StreamResolution(url: url, quality: parseQuality(level: entry["level"] as? String, br: int64(entry["br"]), fallback: quality), isTrial: isTrial)
    }

    let bitrates = quality == .standard ? [128_000] : Array(Set([quality.bitrate, 320_000, 128_000])).sorted(by: >)
    for br in bitrates {
      if let (res, _) = try? await fetchJSON("song/enhance/player/url", ["br": "\(br)", "ids": "[\(id)]"]),
         let arr = res["data"] as? [[String: Any]], let entry = arr.first,
         let url = media(entry["url"] as? String) {
        let trial = entry["freeTrialInfo"] as? [String: Any]
        let isTrial = trial != nil && (int64(trial?["end"]) > int64(trial?["start"]))
        return StreamResolution(url: url, quality: parseQuality(level: entry["level"] as? String, br: int64(entry["br"]), fallback: quality), isTrial: isTrial)
      }
    }
    return nil
  }

  // --- AMLL TTML + NetEase Synced Lyrics ---

  private static func decodeEntities(_ text: String) -> String {
    text
      .replacingOccurrences(of: "&amp;", with: "&")
      .replacingOccurrences(of: "&lt;", with: "<")
      .replacingOccurrences(of: "&gt;", with: ">")
      .replacingOccurrences(of: "&quot;", with: "\"")
      .replacingOccurrences(of: "&apos;", with: "'")
      .replacingOccurrences(of: "&#39;", with: "'")
  }

  private static func parseTtmlTimestamp(_ raw: String) -> Int64 {
    let clean = raw.trimmingCharacters(in: .whitespaces)
    if clean.hasSuffix("ms") { return Int64(Double(clean.dropLast(2)) ?? 0) }
    if clean.hasSuffix("s") { return Int64((Double(clean.dropLast(1)) ?? 0) * 1000) }
    let parts = clean.split(separator: ":")
    if parts.count == 3 {
      let h = Double(parts[0]) ?? 0
      let m = Double(parts[1]) ?? 0
      let s = Double(parts[2]) ?? 0
      return Int64((h * 3600 + m * 60 + s) * 1000)
    }
    if parts.count == 2 {
      let m = Double(parts[0]) ?? 0
      let s = Double(parts[1]) ?? 0
      return Int64((m * 60 + s) * 1000)
    }
    return Int64((Double(clean) ?? 0) * 1000)
  }

  private static func regexMatches(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
    guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
    return re.matches(in: text, range: NSRange(text.startIndex..., in: text))
  }

  private static func group(_ match: NSTextCheckingResult, _ idx: Int, in text: String) -> String {
    guard idx < match.numberOfRanges, let range = Range(match.range(at: idx), in: text) else { return "" }
    return String(text[range])
  }

  private static func attrValue(_ attrs: String, _ name: String) -> String {
    let m = regexMatches(#"(?:^|\s)(?:[\w-]+:)?"# + name + #"\s*=\s*["']([^"']*)["']"#, in: attrs).first
    return m.map { group($0, 1, in: attrs) } ?? ""
  }

  private static func stripTags(_ raw: String) -> String {
    decodeEntities(raw.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression))
  }

  private struct TtmlSpanNode {
    let attrs: String
    let body: String
    let trailingSpace: String
  }

  private struct TtmlSpanContent {
    let words: [LyricWord]
    let translation: String
    let romanization: String
    let bgSpans: [TtmlSpanNode]
  }

  private static func extractTopLevelSpans(_ xml: String) -> [TtmlSpanNode] {
    var result: [TtmlSpanNode] = []
    let ns = xml as NSString
    let matches = regexMatches(#"<(\/?)(?:\w+:)?span\b([^>]*)>"#, in: xml)
    var depth = 0
    var openAttrs = ""
    var bodyStart = -1
    for m in matches {
      let isClose = group(m, 1, in: xml) == "/"
      let attrs = group(m, 2, in: xml)
      let isSelfClosing = !isClose && attrs.trimmingCharacters(in: .whitespaces).hasSuffix("/")
      if !isClose {
        if depth == 0 && !isSelfClosing {
          openAttrs = attrs
          bodyStart = m.range.location + m.range.length
        }
        if !isSelfClosing { depth += 1 }
      } else if depth > 0 {
        depth -= 1
        if depth == 0 && bodyStart >= 0 {
          let body = ns.substring(with: NSRange(location: bodyStart, length: max(0, m.range.location - bodyStart)))
          let nextLoc = m.range.location + m.range.length
          var trailingSpace = ""
          if nextLoc < ns.length {
            let ch = ns.substring(with: NSRange(location: nextLoc, length: 1))
            if ch.rangeOfCharacter(from: .whitespacesAndNewlines) != nil { trailingSpace = " " }
          }
          result.append(TtmlSpanNode(attrs: openAttrs, body: body, trailingSpace: trailingSpace))
          bodyStart = -1
        }
      }
    }
    return result
  }

  private static func parseTtmlSpanContent(_ inner: String) -> TtmlSpanContent {
    var translation = ""
    var romanization = ""
    var words: [LyricWord] = []
    var bgSpans: [TtmlSpanNode] = []
    for sp in extractTopLevelSpans(inner) {
      let role = attrValue(sp.attrs, "role").lowercased()
      if role == "x-translation" {
        translation = stripTags(sp.body).trimmingCharacters(in: .whitespacesAndNewlines)
      } else if role == "x-roman" {
        romanization = stripTags(sp.body).trimmingCharacters(in: .whitespacesAndNewlines)
      } else if role == "x-bg" {
        bgSpans.append(sp)
      } else {
        let wBegin = attrValue(sp.attrs, "begin")
        let rawText = stripTags(sp.body)
        let wText = (!sp.trailingSpace.isEmpty && !rawText.hasSuffix(" ")) ? rawText + " " : rawText
        if !wBegin.isEmpty && !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          let ws = parseTtmlTimestamp(wBegin)
          let wEnd = attrValue(sp.attrs, "end")
          let we = wEnd.isEmpty ? ws + 300 : parseTtmlTimestamp(wEnd)
          words.append(LyricWord(startMs: ws, endMs: max(we, ws + 60), text: wText))
        }
      }
    }
    return TtmlSpanContent(words: words, translation: translation, romanization: romanization, bgSpans: bgSpans)
  }

  private static func parseTtmlLyrics(_ xml: String) -> [LyricLine] {
    var lines: [LyricLine] = []
    let pMatches = regexMatches(#"<(?:\w+:)?p\b([^>]*)>(.*?)</(?:\w+:)?p>"#, in: xml)
    for (idx, pm) in pMatches.enumerated() {
      let attrs = group(pm, 1, in: xml)
      let inner = group(pm, 2, in: xml)
      let beginRaw = attrValue(attrs, "begin")
      guard !beginRaw.isEmpty else { continue }
      let startMs = parseTtmlTimestamp(beginRaw)
      let endRaw = attrValue(attrs, "end")
      let endMs = endRaw.isEmpty ? startMs + 4000 : parseTtmlTimestamp(endRaw)
      let agentRaw = attrValue(attrs, "agent").lowercased()
      let agent = (agentRaw == "v2" || agentRaw.hasSuffix("2")) ? "v2" : "v1"

      let parsed = parseTtmlSpanContent(inner)
      let lineText: String
      if !parsed.words.isEmpty {
        lineText = parsed.words.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
      } else if parsed.bgSpans.isEmpty {
        let stripped = inner.replacingOccurrences(
          of: #"<(?:\w+:)?span\b[^>]*role\s*=\s*["']x-(?:translation|roman|bg)["'][^>]*>[\s\S]*?</(?:\w+:)?span>"#,
          with: "",
          options: [.regularExpression, .caseInsensitive]
        )
        lineText = stripTags(stripped).trimmingCharacters(in: .whitespacesAndNewlines)
      } else {
        lineText = ""
      }
      if !lineText.isEmpty {
        let mainEnd = (!parsed.bgSpans.isEmpty && !parsed.words.isEmpty) ? (parsed.words.last?.endMs ?? endMs) : endMs
        lines.append(LyricLine(
          id: "t-\(idx)-\(startMs)",
          timeMs: startMs,
          endMs: max(mainEnd, startMs + 500),
          text: lineText,
          translation: parsed.translation,
          romanization: parsed.romanization,
          agent: agent,
          words: parsed.words
        ))
      }

      for (bIdx, bg) in parsed.bgSpans.enumerated() {
        let bgBeginRaw = attrValue(bg.attrs, "begin")
        let bgEndRaw = attrValue(bg.attrs, "end")
        let bgInner = parseTtmlSpanContent(bg.body)
        let bgText: String
        if !bgInner.words.isEmpty {
          bgText = bgInner.words.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
          let stripped = bg.body.replacingOccurrences(
            of: #"<(?:\w+:)?span\b[^>]*role\s*=\s*["']x-(?:translation|roman)["'][^>]*>[\s\S]*?</(?:\w+:)?span>"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
          )
          bgText = stripTags(stripped).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !bgText.isEmpty {
          let bgStart = !bgBeginRaw.isEmpty ? parseTtmlTimestamp(bgBeginRaw) : (bgInner.words.first?.startMs ?? startMs)
          let bgEnd = !bgEndRaw.isEmpty ? parseTtmlTimestamp(bgEndRaw) : (bgInner.words.last?.endMs ?? endMs)
          lines.append(LyricLine(
            id: "bg-\(idx)-\(bIdx)-\(bgStart)",
            timeMs: bgStart,
            endMs: max(bgEnd, bgStart + 400),
            text: bgText,
            translation: bgInner.translation,
            romanization: bgInner.romanization,
            agent: agent,
            words: bgInner.words,
            isBackground: true
          ))
        }
      }
    }
    return lines.sorted { a, b in
      if a.timeMs != b.timeMs { return a.timeMs < b.timeMs }
      return (!a.isBackground && b.isBackground)
    }
  }

  private static func parseTimedLrc(_ raw: String) -> [(Int64, String)] {
    var out: [(Int64, String)] = []
    for row in raw.components(separatedBy: .newlines) {
      let trimmed = row.trimmingCharacters(in: .whitespaces)
      guard !trimmed.isEmpty else { continue }
      let matches = regexMatches(#"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#, in: trimmed)
      guard !matches.isEmpty else { continue }
      let text = trimmed.replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
      guard !text.isEmpty else { continue }
      for m in matches {
        let min = Int64(group(m, 1, in: trimmed)) ?? 0
        let sec = Int64(group(m, 2, in: trimmed)) ?? 0
        let frac = group(m, 3, in: trimmed)
        let ms: Int64
        if frac.count == 1 { ms = (Int64(frac) ?? 0) * 100 }
        else if frac.count == 2 { ms = (Int64(frac) ?? 0) * 10 }
        else { ms = Int64(frac.prefix(3)) ?? 0 }
        out.append((min * 60_000 + sec * 1000 + ms, text))
      }
    }
    return out.sorted { $0.0 < $1.0 }
  }

  private static func alignExtras(_ lines: [LyricLine], _ extras: [(Int64, String)], isTranslation: Bool) -> [LyricLine] {
    guard !extras.isEmpty else { return lines }
    var cursor = 0
    return lines.map { line in
      var copy = line
      while cursor < extras.count && extras[cursor].0 < line.timeMs - 180 { cursor += 1 }
      if cursor < extras.count && abs(extras[cursor].0 - line.timeMs) <= 180 {
        let val = extras[cursor].1
        cursor += 1
        if isTranslation && copy.translation.isEmpty { copy.translation = val }
        else if !isTranslation && copy.romanization.isEmpty { copy.romanization = val }
      }
      return copy
    }
  }

  static func activeLyricIndex(_ lines: [LyricLine], elapsedMs: Int64) -> Int {
    guard !lines.isEmpty else { return -1 }
    var low = 0
    var high = lines.count - 1
    var best = -1
    while low <= high {
      let mid = (low + high) / 2
      if lines[mid].timeMs <= elapsedMs + 180 {
        best = mid
        low = mid + 1
      } else {
        high = mid - 1
      }
    }
    return best
  }

  private static func normalizeKey(_ text: String) -> String {
    let noParen = text.lowercased().replacingOccurrences(of: #"[（(【\[][^）)\]】]*[）)\]】]"#, with: " ", options: .regularExpression)
    return noParen.replacingOccurrences(of: #"[\s\-_/·.,!?'":;~`]+"#, with: "", options: .regularExpression)
  }

  private static func cleanTitle(_ text: String) -> String {
    text.replacingOccurrences(of: #"[（(【\[][^）)\]】]*[）)\]】]"#, with: " ", options: .regularExpression)
      .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func fetchAmllByFilename(_ filename: String) async -> [LyricLine] {
    guard !filename.isEmpty, let enc = filename.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return [] }
    if let url = URL(string: "https://api.amll.dev/v1/lyrics/get?filename=\(enc)"),
       let box = try? await fetchURL(url, includeCookie: false, timeout: 6.0) {
      if let raw = String(data: box.data, encoding: .utf8), raw.contains("<tt") {
        let parsed = parseTtmlLyrics(raw)
        if !parsed.isEmpty { return parsed }
      }
      if let json = (try? JSONSerialization.jsonObject(with: box.data)) as? [String: Any],
         let data = json["data"] as? [String: Any],
         let xml = data["lyrics"] as? String, xml.contains("<tt") {
        let parsed = parseTtmlLyrics(xml)
        if !parsed.isEmpty { return parsed }
      }
    }
    if let url = URL(string: "https://raw.githubusercontent.com/amll-dev/amll-ttml-db/refs/heads/main/raw-lyrics/\(enc)"),
       let box = try? await fetchURL(url, includeCookie: false, timeout: 5.0),
       let xml = String(data: box.data, encoding: .utf8), xml.contains("<tt") {
      let parsed = parseTtmlLyrics(xml)
      if !parsed.isEmpty { return parsed }
    }
    return []
  }

  private static func fetchAmllTtml(id: Int64, title: String = "", artists: String = "") async -> [LyricLine] {
    if let url = URL(string: "https://api.amll.dev/v1/lyrics/get?ncmMusicId=\(id)"),
       let box = try? await fetchURL(url, includeCookie: false, timeout: 5.5) {
      if let raw = String(data: box.data, encoding: .utf8), raw.contains("<tt") {
        let parsed = parseTtmlLyrics(raw)
        if !parsed.isEmpty { return parsed }
      }
      if let json = (try? JSONSerialization.jsonObject(with: box.data)) as? [String: Any],
         let data = json["data"] as? [String: Any],
         let xml = data["lyrics"] as? String, xml.contains("<tt") {
        let parsed = parseTtmlLyrics(xml)
        if !parsed.isEmpty { return parsed }
      }
    }
    if let url = URL(string: "https://raw.githubusercontent.com/amll-dev/amll-ttml-db/refs/heads/main/ncm-lyrics/\(id).ttml"),
       let box = try? await fetchURL(url, includeCookie: false, timeout: 5.0),
       let xml = String(data: box.data, encoding: .utf8), xml.contains("<tt") {
      let parsed = parseTtmlLyrics(xml)
      if !parsed.isEmpty { return parsed }
    }
    let cleaned = cleanTitle(title)
    if !cleaned.isEmpty,
       let enc = cleaned.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
       let url = URL(string: "https://api.amll.dev/v1/lyrics/search?musicName=\(enc)&pageSize=30&page=1"),
       let box = try? await fetchURL(url, includeCookie: false, timeout: 6.0),
       let root = (try? JSONSerialization.jsonObject(with: box.data)) as? [String: Any] {
      let items = ((root["data"] as? [String: Any])?["items"] as? [[String: Any]])
        ?? (root["items"] as? [[String: Any]])
        ?? (root["data"] as? [[String: Any]])
        ?? []
      let targetTitle = normalizeKey(title)
      let targetArtists = artists.components(separatedBy: CharacterSet(charactersIn: "/、,&"))
        .map { normalizeKey($0) }.filter { !$0.isEmpty }
      var bestFile = ""
      var bestScore = -1
      for item in items {
        guard let fn = item["filename"] as? String, !fn.isEmpty else { continue }
        var score = 0
        if let ids = item["ncmMusicIds"] as? [Any], ids.contains(where: { "\(int64($0))" == "\(id)" || "\($0)" == "\(id)" }) {
          score += 100
        }
        let names = (item["musicNames"] as? [String]) ?? []
        var titleMatched = false
        for n in names {
          let nk = normalizeKey(n)
          if nk == targetTitle && !targetTitle.isEmpty {
            score += 20; titleMatched = true; break
          } else if !nk.isEmpty && !targetTitle.isEmpty && (nk.contains(targetTitle) || targetTitle.contains(nk)) {
            score += 8; titleMatched = true
          }
        }
        if !titleMatched && score < 100 { continue }
        let arts = (item["artistNames"] as? [String]) ?? []
        if !targetArtists.isEmpty {
          outer: for a in arts {
            let ak = normalizeKey(a)
            for ta in targetArtists {
              if !ak.isEmpty && (ak.contains(ta) || ta.contains(ak)) {
                score += 15; break outer
              }
            }
          }
        }
        if score > bestScore {
          bestScore = score
          bestFile = fn
        }
      }
      if !bestFile.isEmpty && bestScore >= 15 {
        let found = await fetchAmllByFilename(bestFile)
        if !found.isEmpty { return found }
      }
    }
    return []
  }

  static func fetchLyrics(id: Int64, sourcePref: LyricSourcePref = .auto, title: String = "", artists: String = "") async -> ParsedLyrics {
    let netease = (try? await fetchJSON("song/lyric", ["id": "\(id)", "lv": "-1", "tv": "-1", "rv": "-1"]))?.0 ?? [:]
    let rawMain = ((netease["lrc"] as? [String: Any])?["lyric"] as? String) ?? ""
    let trans = parseTimedLrc(((netease["tlyric"] as? [String: Any])?["lyric"] as? String) ?? "")
    let roman = parseTimedLrc(((netease["romalrc"] as? [String: Any])?["lyric"] as? String) ?? "")

    if sourcePref == .auto {
      let amll = await fetchAmllTtml(id: id, title: title, artists: artists)
      if !amll.isEmpty {
        let enriched = alignExtras(alignExtras(amll, trans, isTranslation: true), roman, isTranslation: false)
        return ParsedLyrics(lines: enriched, plain: "", synced: true, source: "amll")
      }
    }

    let timed = parseTimedLrc(rawMain)
    if !timed.isEmpty {
      let base = timed.enumerated().map { idx, entry in
        let nextTime = idx + 1 < timed.count ? timed[idx + 1].0 : entry.0 + 5000
        return LyricLine(
          id: "l-\(idx)-\(entry.0)",
          timeMs: entry.0,
          endMs: max(nextTime, entry.0 + 500),
          text: entry.1,
          translation: "",
          romanization: "",
          agent: "v1",
          words: []
        )
      }
      let enriched = alignExtras(alignExtras(base, trans, isTranslation: true), roman, isTranslation: false)
      return ParsedLyrics(lines: enriched, plain: "", synced: true, source: "netease")
    }

    let plain = rawMain.replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    return ParsedLyrics(lines: [], plain: plain.isEmpty ? "暂无歌词" : plain, synced: false, source: "netease")
  }
}
