import AVFoundation

@MainActor
final class MixDeck {
  let index: Int
  let id: Int64
  let url: URL
  let quality: AudioQuality
  let player: AVPlayer
  var shift = 0.0
  var window = 0.0
  var rate: Float = 1

  init(index: Int, id: Int64, url: URL, quality: AudioQuality) {
    self.index = index
    self.id = id
    self.url = url
    self.quality = quality
    player = AVPlayer(url: url)
    player.volume = 0
    player.automaticallyWaitsToMinimizeStalling = false
  }

  static func grid(_ url: URL) async -> [Double]? {
    do {
      let data: Data
      if url.isFileURL {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        data = try handle.read(upToCount: 2097152) ?? Data()
      } else {
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.setValue("bytes=0-2097151", forHTTPHeaderField: "Range")
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 206 else { return nil }
        var clip = Data()
        for try await byte in bytes.prefix(2097152) { clip.append(byte) }
        data = clip
      }
      try Task.checkCancellation()
      let answer = try await audioScript(data, rate: 0, command: "beats")
      let numbers = answer.split(separator: ",").compactMap { Double($0) }.map { $0 / 1000 }
      return numbers.count == 2 ? numbers : nil
    } catch { return nil }
  }
}
