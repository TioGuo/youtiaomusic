import CoreImage
import CoreImage.CIFilterBuiltins
import Security
import SwiftUI
import UIKit

struct CoverPalette: Equatable {
  let accent: Color
  let glowTop: Color
  let glowMid: Color

  static func adaptive(dark: UIColor, light: UIColor) -> Color {
    Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
  }

  static let defaultPalette = CoverPalette(
    accent: adaptive(
      dark: UIColor(red: 1.0, green: 0.62, blue: 0.68, alpha: 1),
      light: UIColor(red: 0xD6 / 255.0, green: 0x3E / 255.0, blue: 0x62 / 255.0, alpha: 1)
    ),
    glowTop: adaptive(
      dark: UIColor(red: 0.29, green: 0.14, blue: 0.22, alpha: 1),
      light: UIColor(red: 0xF7 / 255.0, green: 0xE0 / 255.0, blue: 0xE7 / 255.0, alpha: 1)
    ),
    glowMid: adaptive(
      dark: UIColor(red: 0.13, green: 0.07, blue: 0.11, alpha: 1),
      light: UIColor(red: 0xF6 / 255.0, green: 0xF0 / 255.0, blue: 0xF3 / 255.0, alpha: 1)
    )
  )
}

private actor CoverPaletteCache {
  private var storage: [URL: CoverPalette] = [:]

  func get(_ url: URL) -> CoverPalette? {
    storage[url]
  }

  func set(_ url: URL, palette: CoverPalette) {
    if storage.count > 64 { storage.removeAll() }
    storage[url] = palette
  }
}

enum CoverThemeExtractor {
  private static let cache = CoverPaletteCache()

  static func extract(from rawCover: String?) async -> CoverPalette {
    guard let url = Catalog.media(rawCover, size: 120) else { return .defaultPalette }
    if let cached = await cache.get(url) { return cached }
    var req = URLRequest(url: url, timeoutInterval: 6)
    req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
    guard let (data, _) = try? await URLSession.shared.data(for: req),
          let uiImage = UIImage(data: data),
          let cgImage = uiImage.cgImage
    else { return .defaultPalette }

    let width = 32
    let height = 32
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
      data: &pixels,
      width: width,
      height: height,
      bitsPerComponent: 8,
      bytesPerRow: width * 4,
      space: colorSpace,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return .defaultPalette }
    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

    var rSum = 0.0
    var gSum = 0.0
    var bSum = 0.0
    var wSum = 0.0
    for i in stride(from: 0, to: pixels.count, by: 4) {
      let r = Double(pixels[i])
      let g = Double(pixels[i + 1])
      let b = Double(pixels[i + 2])
      let hi = max(r, max(g, b))
      let spread = hi - min(r, min(g, b))
      if hi >= 42 && spread >= 20 {
        let w = min(1.0, spread / 100.0) * min(1.0, hi / 130.0)
        rSum += r * w
        gSum += g * w
        bSum += b * w
        wSum += w
      }
    }
    guard wSum >= 1.5 else { return .defaultPalette }
    let red = rSum / wSum
    let green = gSum / wSum
    let blue = bSum / wSum
    let avg = (red + green + blue) / 3.0
    var ar = avg + (red - avg) * 1.25
    var ag = avg + (green - avg) * 1.25
    var ab = avg + (blue - avg) * 1.25
    let peak = max(ar, max(ag, ab), 1.0)
    if peak < 220 {
      let scale = 228.0 / peak
      ar *= scale
      ag *= scale
      ab *= scale
    }
    ar = min(255, max(0, ar * 0.82 + 255 * 0.18))
    ag = min(255, max(0, ag * 0.82 + 255 * 0.18))
    ab = min(255, max(0, ab * 0.82 + 255 * 0.18))

    var lar = min(255, max(0, avg + (red - avg) * 1.32))
    var lag = min(255, max(0, avg + (green - avg) * 1.32))
    var lab = min(255, max(0, avg + (blue - avg) * 1.32))
    let luma = 0.299 * lar + 0.587 * lag + 0.114 * lab
    if luma > 136 {
      let s = 126.0 / max(luma, 1.0)
      lar *= s; lag *= s; lab *= s
    } else if luma < 64 {
      let b = 76.0 / max(luma, 1.0)
      lar = min(220, lar * b + 12)
      lag = min(220, lag * b + 12)
      lab = min(220, lab * b + 12)
    }

    let palette = CoverPalette(
      accent: CoverPalette.adaptive(
        dark: UIColor(red: ar / 255.0, green: ag / 255.0, blue: ab / 255.0, alpha: 1),
        light: UIColor(red: lar / 255.0, green: lag / 255.0, blue: lab / 255.0, alpha: 1)
      ),
      glowTop: CoverPalette.adaptive(
        dark: UIColor(red: min(1, (red * 0.42 + 16) / 255.0), green: min(1, (green * 0.42 + 14) / 255.0), blue: min(1, (blue * 0.42 + 20) / 255.0), alpha: 1),
        light: UIColor(red: min(1, (red * 0.16 + 255 * 0.84) / 255.0), green: min(1, (green * 0.16 + 255 * 0.84) / 255.0), blue: min(1, (blue * 0.16 + 255 * 0.84) / 255.0), alpha: 1)
      ),
      glowMid: CoverPalette.adaptive(
        dark: UIColor(red: min(1, (red * 0.2 + 11) / 255.0), green: min(1, (green * 0.2 + 10) / 255.0), blue: min(1, (blue * 0.2 + 14) / 255.0), alpha: 1),
        light: UIColor(red: min(1, (red * 0.06 + 246 * 0.94) / 255.0), green: min(1, (green * 0.06 + 246 * 0.94) / 255.0), blue: min(1, (blue * 0.06 + 248 * 0.94) / 255.0), alpha: 1)
      )
    )
    await cache.set(url, palette: palette)
    return palette
  }
}

enum QrCodeRenderer {
  private static let context = CIContext()

  static func render(_ string: String) -> UIImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(string.utf8)
    filter.correctionLevel = "M"
    guard let output = filter.outputImage else { return nil }
    let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
    guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
    return UIImage(cgImage: cg)
  }
}

struct UserPrefs {
  var cookie: String = ""
  var playQuality: AudioQuality = .exhigh
  var downloadQuality: AudioQuality = .lossless
  var lyricSource: LyricSourcePref = .auto
  var showTranslation: Bool = true
  var showRomanization: Bool = false
  var recentTracks: [Song] = []
  var localLikedSongs: [Song] = []
  var downloads: [DownloadedItem] = []
  var lastQueue: [Song] = []
  var lastQueueIndex: Int = -1
  var fadeSeconds: Int = 2
  var themeMode: String = "system"
}

final class LocalStore {
  private let defaults = UserDefaults.standard
  private let encoder = JSONEncoder()
  private let decoder = JSONDecoder()
  private let keychainService = "com.youtiaomusic.app.auth"
  private let keychainAccount = "netease_cookie"

  private func readKeychainCookie() -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccount as String: keychainAccount,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess, let data = item as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  private func writeKeychainCookie(_ value: String) {
    let baseQuery: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccount as String: keychainAccount
    ]
    SecItemDelete(baseQuery as CFDictionary)
    guard !value.isEmpty, let data = value.data(using: .utf8) else { return }
    var addQuery = baseQuery
    addQuery[kSecValueData as String] = data
    addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    SecItemAdd(addQuery as CFDictionary, nil)
  }

  var downloadsDir: URL {
    let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let dir = base.appendingPathComponent("downloads", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  func fileURL(for item: DownloadedItem) -> URL {
    downloadsDir.appendingPathComponent(item.fileName)
  }

  func load() -> UserPrefs {
    var prefs = UserPrefs()
    if let secured = readKeychainCookie(), !secured.isEmpty {
      prefs.cookie = secured
      if defaults.object(forKey: "yt_cookie") != nil {
        defaults.removeObject(forKey: "yt_cookie")
      }
    } else if let legacy = defaults.string(forKey: "yt_cookie"), !legacy.isEmpty {
      prefs.cookie = legacy
      writeKeychainCookie(legacy)
      defaults.removeObject(forKey: "yt_cookie")
    }
    if let pq = defaults.string(forKey: "yt_playQuality"), let parsed = AudioQuality(rawValue: pq) { prefs.playQuality = parsed }
    if let dq = defaults.string(forKey: "yt_downloadQuality"), let parsed = AudioQuality(rawValue: dq) { prefs.downloadQuality = parsed }
    if let ls = defaults.string(forKey: "yt_lyricSource"), let parsed = LyricSourcePref(rawValue: ls) { prefs.lyricSource = parsed }
    if defaults.object(forKey: "yt_showTranslation") != nil { prefs.showTranslation = defaults.bool(forKey: "yt_showTranslation") }
    prefs.showRomanization = defaults.bool(forKey: "yt_showRomanization")
    if let data = defaults.data(forKey: "yt_recent"), let list = try? decoder.decode([Song].self, from: data) { prefs.recentTracks = list }
    if let data = defaults.data(forKey: "yt_liked"), let list = try? decoder.decode([Song].self, from: data) { prefs.localLikedSongs = list }
    if let data = defaults.data(forKey: "yt_downloads"), let list = try? decoder.decode([DownloadedItem].self, from: data) {
      prefs.downloads = list.filter { FileManager.default.fileExists(atPath: fileURL(for: $0).path) }
    }
    if let data = defaults.data(forKey: "yt_lastQueue"), let list = try? decoder.decode([Song].self, from: data) {
      prefs.lastQueue = list
      let idx = defaults.integer(forKey: "yt_lastQueueIdx")
      prefs.lastQueueIndex = list.indices.contains(idx) ? idx : -1
    }
    if defaults.object(forKey: "yt_fadeSeconds") != nil {
      prefs.fadeSeconds = max(0, min(6, defaults.integer(forKey: "yt_fadeSeconds")))
    }
    if let tm = defaults.string(forKey: "yt_themeMode"), ["system", "light", "dark"].contains(tm) {
      prefs.themeMode = tm
    }
    return prefs
  }

  func saveCookie(_ value: String) {
    defaults.removeObject(forKey: "yt_cookie")
    writeKeychainCookie(value)
  }
  func savePlayQuality(_ q: AudioQuality) { defaults.set(q.rawValue, forKey: "yt_playQuality") }
  func saveDownloadQuality(_ q: AudioQuality) { defaults.set(q.rawValue, forKey: "yt_downloadQuality") }
  func saveLyricSource(_ s: LyricSourcePref) { defaults.set(s.rawValue, forKey: "yt_lyricSource") }
  func saveShowTranslation(_ v: Bool) { defaults.set(v, forKey: "yt_showTranslation") }
  func saveShowRomanization(_ v: Bool) { defaults.set(v, forKey: "yt_showRomanization") }
  func saveRecent(_ songs: [Song]) { if let data = try? encoder.encode(songs) { defaults.set(data, forKey: "yt_recent") } }
  func saveLocalLiked(_ songs: [Song]) { if let data = try? encoder.encode(songs) { defaults.set(data, forKey: "yt_liked") } }
  func saveDownloads(_ items: [DownloadedItem]) { if let data = try? encoder.encode(items) { defaults.set(data, forKey: "yt_downloads") } }
  func saveLastQueue(_ songs: [Song], index: Int) {
    if let data = try? encoder.encode(songs) {
      defaults.set(data, forKey: "yt_lastQueue")
      defaults.set(index, forKey: "yt_lastQueueIdx")
    }
  }
  func saveFadeSeconds(_ sec: Int) { defaults.set(sec, forKey: "yt_fadeSeconds") }
  func saveThemeMode(_ mode: String) { defaults.set(mode, forKey: "yt_themeMode") }

  func loadMixFeatures() -> [String: TrackMixFeature] {
    guard let data = defaults.data(forKey: "yt_mixFeatures"),
          let decoded = try? decoder.decode([String: TrackMixFeature].self, from: data) else { return [:] }
    return decoded.filter { $0.value.bpm > 0 }
  }

  func saveMixFeatures(_ features: [String: TrackMixFeature]) {
    var trimmed = features
    if trimmed.count > 500 {
      let keepKeys = Array(trimmed.keys.prefix(500))
      trimmed = Dictionary(uniqueKeysWithValues: keepKeys.compactMap { k in trimmed[k].map { (k, $0) } })
    }
    if let data = try? encoder.encode(trimmed) {
      defaults.set(data, forKey: "yt_mixFeatures")
    }
  }

  func downloadTrack(song: Song, url: URL, quality: AudioQuality) async throws -> DownloadedItem {
    var req = URLRequest(url: url, timeoutInterval: 60)
    req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
    let (tempURL, response) = try await URLSession.shared.download(for: req)
    let fm = FileManager.default
    defer { try? fm.removeItem(at: tempURL) }
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    let lower = url.absoluteString.lowercased()
    let ext = lower.contains(".flac") ? "flac" : (lower.contains(".m4a") ? "m4a" : "mp3")
    let fileName = "\(song.id).\(ext)"
    let dest = downloadsDir.appendingPathComponent(fileName)
    let part = downloadsDir.appendingPathComponent("\(song.id).\(ext).part")
    defer { try? fm.removeItem(at: part) }
    let writtenBytes = try await AudioTagger.copyTagged(from: tempURL, to: part, ext: ext, song: song)
    guard writtenBytes > 0 else { throw URLError(.cannotDecodeRawData) }
    if fm.fileExists(atPath: dest.path) {
      _ = try fm.replaceItemAt(dest, withItemAt: part)
    } else {
      try fm.moveItem(at: part, to: dest)
    }
    return DownloadedItem(song: song, fileName: fileName, quality: quality, sizeBytes: writtenBytes)
  }

  func deleteDownload(_ item: DownloadedItem) {
    try? FileManager.default.removeItem(at: fileURL(for: item))
  }

  private var lyricCacheDir: URL {
    let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    let dir = base.appendingPathComponent("lyrics_cache", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  func readCachedLyrics(songId: Int64, pref: LyricSourcePref) -> ParsedLyrics? {
    let url = lyricCacheDir.appendingPathComponent("\(songId)_\(pref.rawValue).json")
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? decoder.decode(ParsedLyrics.self, from: data)
  }

  func writeCachedLyrics(songId: Int64, pref: LyricSourcePref, parsed: ParsedLyrics) {
    let url = lyricCacheDir.appendingPathComponent("\(songId)_\(pref.rawValue).json")
    if let data = try? encoder.encode(parsed) {
      try? data.write(to: url, options: .atomic)
    }
  }

  func lyricCacheBytes() -> Int64 {
    let urls = (try? FileManager.default.contentsOfDirectory(at: lyricCacheDir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
    return urls.reduce(Int64(0)) { sum, url in
      let sz = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
      return sum + Int64(sz)
    }
  }

  func clearLyricCache() {
    let urls = (try? FileManager.default.contentsOfDirectory(at: lyricCacheDir, includingPropertiesForKeys: nil)) ?? []
    for url in urls { try? FileManager.default.removeItem(at: url) }
  }
}
