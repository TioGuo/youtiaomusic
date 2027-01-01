import Foundation

enum AudioTagger {
  struct TagMeta {
    let title: String
    let artist: String
    let album: String
    let coverUrl: String?
    let explicit: Bool
    let trackNumber: Int
    let discNumber: Int
    let year: Int
    let genres: [String]
  }

  private struct ExtraTags {
    let trackNumber: Int
    let discNumber: Int
    let year: Int
    let genres: [String]
  }

  private static func parsePositiveInt(_ raw: Any?) -> Int {
    if let num = raw as? NSNumber {
      let v = num.intValue
      return (1...65_535).contains(v) ? v : 0
    }
    if let str = raw as? String {
      let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
      let head = trimmed.split(separator: "/").first.map(String.init) ?? trimmed
      if let v = Int(head), (1...65_535).contains(v) { return v }
    }
    return 0
  }

  private static func yearFromPublishTime(_ ms: Int64) -> Int {
    guard ms > 0 else { return 0 }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600) ?? .gmt
    let y = cal.component(.year, from: Date(timeIntervalSince1970: Double(ms) / 1000.0))
    return (1900...2100).contains(y) ? y : 0
  }

  private static func fetchJSON(_ urlString: String, postBody: String? = nil) async -> [String: Any]? {
    guard let url = URL(string: urlString) else { return nil }
    var req = URLRequest(url: url, timeoutInterval: 4.5)
    req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
    req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
    if let postBody {
      req.httpMethod = "POST"
      req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
      req.httpBody = Data(postBody.utf8)
    }
    guard let (data, response) = try? await URLSession.shared.data(for: req),
          (response as? HTTPURLResponse)?.statusCode == 200,
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    return obj
  }

  private static func fetchExtraTags(songId: Int64) async -> ExtraTags {
    guard songId > 0 else { return ExtraTags(trackNumber: 0, discNumber: 0, year: 0, genres: []) }
    let encodedC = "[{\"id\":\(songId)}]".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
    async let detailTask = fetchJSON("https://music.163.com/api/v3/song/detail", postBody: "c=\(encodedC)")
    async let wikiTask = fetchJSON("https://music.163.com/api/song/play/about/block/page?songId=\(songId)")

    var trackNo = 0
    var discNo = 0
    var publishTime: Int64 = 0
    var albumId: Int64 = 0
    var genres: [String] = []

    if let detail = await detailTask,
       let songs = detail["songs"] as? [[String: Any]],
       let first = songs.first {
      trackNo = parsePositiveInt(first["no"])
      discNo = parsePositiveInt(first["cd"])
      if let pt = (first["publishTime"] as? NSNumber)?.int64Value { publishTime = pt }
      if let al = first["al"] as? [String: Any], let aid = (al["id"] as? NSNumber)?.int64Value {
        albumId = aid
      }
    }

    if let wiki = await wikiTask,
       let dataObj = wiki["data"] as? [String: Any],
       let blocks = dataObj["blocks"] as? [[String: Any]] {
      for blk in blocks {
        let code = blk["code"] as? String ?? ""
        if !code.isEmpty && code != "SONG_PLAY_ABOUT_SONG_BASIC" { continue }
        guard let creatives = blk["creatives"] as? [[String: Any]] else { continue }
        for cr in creatives where (cr["creativeType"] as? String) == "songTag" {
          if let resources = cr["resources"] as? [[String: Any]] {
            for res in resources {
              if let ui = res["uiElement"] as? [String: Any],
                 let mt = ui["mainTitle"] as? [String: Any],
                 let title = (mt["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                 !title.isEmpty, !genres.contains(title) {
                genres.append(title)
              }
            }
          }
          if let ui = cr["uiElement"] as? [String: Any],
             let links = ui["textLinks"] as? [[String: Any]] {
            for link in links {
              if let text = (link["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                 !text.isEmpty, !genres.contains(text) {
                genres.append(text)
              }
            }
          }
        }
      }
    }

    if (publishTime <= 0 || genres.isEmpty) && albumId > 0,
       let albumResp = await fetchJSON("https://music.163.com/api/v1/album/\(albumId)"),
       let al = albumResp["album"] as? [String: Any] {
      if publishTime <= 0, let pt = (al["publishTime"] as? NSNumber)?.int64Value {
        publishTime = pt
      }
      if genres.isEmpty, let tags = al["tags"] as? String, !tags.isEmpty {
        let separators = CharacterSet(charactersIn: ",，/、;；")
        for part in tags.components(separatedBy: separators) {
          let clean = part.trimmingCharacters(in: .whitespacesAndNewlines)
          if !clean.isEmpty, !genres.contains(clean) { genres.append(clean) }
        }
      }
    }
    return ExtraTags(trackNumber: trackNo, discNumber: discNo, year: yearFromPublishTime(publishTime), genres: genres)
  }

  static func fetchCoverBytes(rawCoverUrl: String?) async -> Data? {
    guard let url = Catalog.media(rawCoverUrl, size: 600) else { return nil }
    var req = URLRequest(url: url, timeoutInterval: 7)
    req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
    guard let (data, response) = try? await URLSession.shared.data(for: req),
          (response as? HTTPURLResponse)?.statusCode == 200,
          data.count > 128, data.count < 8_000_000
    else { return nil }
    guard detectMime(data) == "image/png" || data.starts(with: [255,216,255]) else { return nil }
    return data
  }

  // Stream metadata prefix + remainder so large Hi-Res FLAC files stay bounded in memory.
  static func copyTagged(from source: URL, to destination: URL, ext: String, song: Song) async throws -> Int64 {
    let lower = ext.lowercased()
    let src = try FileHandle(forReadingFrom: source)
    defer { try? src.close() }
    FileManager.default.createFile(atPath: destination.path, contents: nil)
    let dst = try FileHandle(forWritingTo: destination)
    defer { try? dst.close() }

    var totalBytes: Int64 = 0
    if lower == "mp3" || lower == "flac" {
      let prefix = try src.read(upToCount: 2 * 1024 * 1024) ?? Data()
      let taggedPrefix = await embed(raw: prefix, ext: lower, song: song)
      try dst.write(contentsOf: taggedPrefix)
      totalBytes += Int64(taggedPrefix.count)
    }
    while let chunk = try src.read(upToCount: 256 * 1024), !chunk.isEmpty {
      try dst.write(contentsOf: chunk)
      totalBytes += Int64(chunk.count)
    }
    return totalBytes
  }

  static func embed(raw: Data, ext: String, song: Song) async -> Data {
    let lower = ext.lowercased()
    guard lower == "mp3" || lower == "flac" else { return raw }
    async let coverTask = fetchCoverBytes(rawCoverUrl: song.coverString)
    async let extraTask = fetchExtraTags(songId: song.id)
    let cover = await coverTask
    let extra = await extraTask
    let meta = TagMeta(
      title: song.name,
      artist: song.artists,
      album: song.album,
      coverUrl: song.coverString,
      explicit: song.explicit,
      trackNumber: extra.trackNumber,
      discNumber: extra.discNumber,
      year: extra.year,
      genres: extra.genres
    )
    return lower == "flac" ? embedFlac(raw: raw, meta: meta, cover: cover) : embedMp3(raw: raw, meta: meta, cover: cover)
  }

  private static func detectMime(_ img: Data) -> String {
    if img.count >= 4 && img[0] == 0x89 && img[1] == 0x50 && img[2] == 0x4E && img[3] == 0x47 {
      return "image/png"
    }
    return "image/jpeg"
  }

  private static func uint32BE(_ value: Int) -> Data {
    let v = UInt32(max(0, value))
    return Data([UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)])
  }

  private static func uint32LE(_ value: Int) -> Data {
    let v = UInt32(max(0, value))
    return Data([UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)])
  }

  private static func syncSafe32(_ value: Int) -> Data {
    let v = UInt32(max(0, value))
    return Data([UInt8((v >> 21) & 0x7F), UInt8((v >> 14) & 0x7F), UInt8((v >> 7) & 0x7F), UInt8(v & 0x7F)])
  }

  private static func id3TextFrame(id: String, text: String) -> Data {
    let utf16 = text.data(using: .utf16LittleEndian) ?? Data()
    var payload = Data([0x01, 0xFF, 0xFE])
    payload.append(utf16)
    var frame = Data(id.utf8)
    frame.append(uint32BE(payload.count))
    frame.append(contentsOf: [0x00, 0x00])
    frame.append(payload)
    return frame
  }

  private static func id3ApicFrame(img: Data) -> Data {
    let mime = Data(detectMime(img).utf8)
    var payload = Data([0x00])
    payload.append(mime)
    payload.append(contentsOf: [0x00, 0x03, 0x00])
    payload.append(img)
    var frame = Data("APIC".utf8)
    frame.append(uint32BE(payload.count))
    frame.append(contentsOf: [0x00, 0x00])
    frame.append(payload)
    return frame
  }

  private static func id3UserTextFrame(description: String, value: String) -> Data {
    let desc = description.data(using: .utf16LittleEndian) ?? Data()
    let text = value.data(using: .utf16LittleEndian) ?? Data()
    var payload = Data([0x01, 0xFF, 0xFE])
    payload.append(desc)
    payload.append(contentsOf: [0x00, 0x00])
    payload.append(text)
    var frame = Data("TXXX".utf8)
    frame.append(uint32BE(payload.count))
    frame.append(contentsOf: [0x00, 0x00])
    frame.append(payload)
    return frame
  }

  private static func embedMp3(raw: Data, meta: TagMeta, cover: Data?) -> Data {
    var audioStart = 0
    if raw.count >= 10 && raw[0] == 0x49 && raw[1] == 0x44 && raw[2] == 0x33 {
      let existingSize =
        (Int(raw[6] & 0x7F) << 21) |
        (Int(raw[7] & 0x7F) << 14) |
        (Int(raw[8] & 0x7F) << 7) |
        Int(raw[9] & 0x7F)
      let hasFooter = (raw[5] & 0x10) != 0
      let end = 10 + existingSize + (hasFooter ? 10 : 0)
      guard end < raw.count else { return raw }
      if cover == nil && raw.range(of: Data("APIC".utf8), in: 10..<end) != nil { return raw }
      audioStart = end
    }

    guard audioStart + 2 <= raw.count, raw[audioStart] == 255, raw[audioStart + 1] & 224 == 224 else { return raw }
    var frames = Data()
    if !meta.title.isEmpty { frames.append(id3TextFrame(id: "TIT2", text: meta.title)) }
    if !meta.artist.isEmpty {
      frames.append(id3TextFrame(id: "TPE1", text: meta.artist))
      frames.append(id3TextFrame(id: "TPE2", text: meta.artist))
    }
    if !meta.album.isEmpty { frames.append(id3TextFrame(id: "TALB", text: meta.album)) }
    if meta.trackNumber > 0 { frames.append(id3TextFrame(id: "TRCK", text: String(meta.trackNumber))) }
    if meta.discNumber > 0 { frames.append(id3TextFrame(id: "TPOS", text: String(meta.discNumber))) }
    if meta.year > 0 { frames.append(id3TextFrame(id: "TYER", text: String(meta.year))) }
    var uniqueGenres: [String] = []
    for g in meta.genres {
      let clean = g.trimmingCharacters(in: .whitespacesAndNewlines)
      if !clean.isEmpty, !uniqueGenres.contains(clean) { uniqueGenres.append(clean) }
    }
    if !uniqueGenres.isEmpty { frames.append(id3TextFrame(id: "TCON", text: uniqueGenres.joined(separator: " / "))) }
    if meta.explicit { frames.append(id3UserTextFrame(description: "ITUNESADVISORY", value: "1")) }
    if let cover, !cover.isEmpty { frames.append(id3ApicFrame(img: cover)) }
    if frames.isEmpty { return raw }

    var out = Data("ID3".utf8)
    out.append(contentsOf: [0x03, 0x00, 0x00])
    out.append(syncSafe32(frames.count))
    out.append(frames)
    out.append(raw.subdata(in: audioStart..<raw.count))
    return out
  }

  private static func flacVorbisComment(meta: TagMeta) -> Data {
    let vendor = Data("YoutiaoMusic".utf8)
    var comments: [Data] = []
    if !meta.title.isEmpty { comments.append(Data("TITLE=\(meta.title)".utf8)) }
    if !meta.artist.isEmpty {
      comments.append(Data("ARTIST=\(meta.artist)".utf8))
      comments.append(Data("ALBUMARTIST=\(meta.artist)".utf8))
    }
    if !meta.album.isEmpty { comments.append(Data("ALBUM=\(meta.album)".utf8)) }
    if meta.trackNumber > 0 { comments.append(Data("TRACKNUMBER=\(meta.trackNumber)".utf8)) }
    if meta.discNumber > 0 { comments.append(Data("DISCNUMBER=\(meta.discNumber)".utf8)) }
    if meta.year > 0 { comments.append(Data("DATE=\(meta.year)".utf8)) }
    var uniqueGenres: [String] = []
    for g in meta.genres {
      let clean = g.trimmingCharacters(in: .whitespacesAndNewlines)
      if !clean.isEmpty, !uniqueGenres.contains(clean) {
        uniqueGenres.append(clean)
        comments.append(Data("GENRE=\(clean)".utf8))
      }
    }
    if meta.explicit { comments.append(Data("ITUNESADVISORY=1".utf8)) }
    var out = Data()
    out.append(uint32LE(vendor.count))
    out.append(vendor)
    out.append(uint32LE(comments.count))
    for c in comments {
      out.append(uint32LE(c.count))
      out.append(c)
    }
    return out
  }

  private static func flacPicture(img: Data) -> Data {
    let mime = Data(detectMime(img).utf8)
    var out = Data()
    out.append(uint32BE(3))
    out.append(uint32BE(mime.count))
    out.append(mime)
    out.append(uint32BE(0))
    out.append(uint32BE(0))
    out.append(uint32BE(0))
    out.append(uint32BE(0))
    out.append(uint32BE(0))
    out.append(uint32BE(img.count))
    out.append(img)
    return out
  }

  private static func embedFlac(raw: Data, meta: TagMeta, cover: Data?) -> Data {
    guard raw.count >= 8, raw[0] == 0x66, raw[1] == 0x4C, raw[2] == 0x61, raw[3] == 0x43 else {
      return raw
    }
    var kept: [(Int, Data)] = []
    var pos = 4
    var isLast = false
    while !isLast && pos + 4 <= raw.count {
      let b0 = raw[pos]
      isLast = (b0 & 0x80) != 0
      let blockType = Int(b0 & 0x7F)
      let len = (Int(raw[pos + 1]) << 16) | (Int(raw[pos + 2]) << 8) | Int(raw[pos + 3])
      let dataStart = pos + 4
      let dataEnd = dataStart + len
      if dataEnd > raw.count { return raw }
      if blockType != 4 && (blockType != 6 || cover == nil) {
        kept.append((blockType, raw.subdata(in: dataStart..<dataEnd)))
      }
      pos = dataEnd
    }

    guard isLast, kept.first?.0 == 0, kept.first?.1.count == 34 else { return raw }
    kept.append((4, flacVorbisComment(meta: meta)))
    if let cover, !cover.isEmpty, cover.count < 15_000_000 {
      kept.append((6, flacPicture(img: cover)))
    }

    var out = Data("fLaC".utf8)
    for (idx, item) in kept.enumerated() {
      let lastFlag: UInt8 = idx == kept.count - 1 ? 0x80 : 0x00
      let len = item.1.count
      out.append(contentsOf: [
        lastFlag | UInt8(item.0 & 0x7F),
        UInt8((len >> 16) & 0xFF),
        UInt8((len >> 8) & 0xFF),
        UInt8(len & 0xFF)
      ])
      out.append(item.1)
    }
    out.append(raw.subdata(in: pos..<raw.count))
    return out
  }
}

import CoreTransferable
import UniformTypeIdentifiers

struct SongExport: Transferable {
  let song: Song
  let url: URL

  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(exportedContentType: .audio) { item in
      let dest = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "_" + item.url.lastPathComponent)
      _ = try await AudioTagger.copyTagged(from: item.url, to: dest, ext: item.url.pathExtension, song: item.song)
      return SentTransferredFile(dest)
    }
  }
}
