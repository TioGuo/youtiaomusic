import AVFoundation

struct MobileMixPlan {
  let kind: String
  let outStartSec: Double
  let inStartSec: Double
  let durationSec: Double
  let outPlaybackRate: Float
  let loudnessRatio: Float
  let bpmOut: Float
  let bpmIn: Float
}

func computeMixGains(loudnessRatio: Float, progress: Double) -> (Float, Float) {
  let p = Float(max(0, min(1, progress)))
  let r = max(0.5, min(2.0, loudnessRatio))
  let outGain = 1 + (min(r, 1) - 1) * p
  let rPrime = max(r, 1)
  let inGain = (1 / rPrime) + (1 - 1 / rPrime) * p
  return (outGain, inGain)
}

func computeBridgeRate(outPlaybackRate: Float, progress: Double) -> Float {
  guard outPlaybackRate.isFinite, abs(outPlaybackRate - 1) > 0.004 else { return 1 }
  let startRate = max(0.88, min(1.12, 1 / outPlaybackRate))
  let p = Float(max(0, min(1, progress)))
  if p <= 0.35 { return startRate }
  let ramp = max(0, min(1, (p - 0.35) / 0.60))
  return startRate + (1 - startRate) * ramp
}

private func buildFlacTail(header: Data, tail: Data) -> Data? {
  guard header.count >= 42 else { return nil }
  let bytes = [UInt8](header.prefix(42))
  guard bytes[0] == 0x66, bytes[1] == 0x4C, bytes[2] == 0x61, bytes[3] == 0x43 else { return nil }
  let blockLen = (Int(bytes[5]) << 16) | (Int(bytes[6]) << 8) | Int(bytes[7])
  guard blockLen == 34 else { return nil }
  var info = bytes
  info[4] = 0x80
  info[21] &= 0xF0
  for i in 22..<42 { info[i] = 0 }
  var out = Data(info)
  out.append(tail)
  return out
}

private final class PrefixFetcher: NSObject, URLSessionDataDelegate {
  private let limit: Int
  private let lock = NSLock()
  private var buffer = Data()
  private var totalBytes: Int64 = 0
  private var continuation: CheckedContinuation<(Data, Int64)?, Never>?
  private var task: URLSessionDataTask?
  private var session: URLSession?
  private var finished = false

  init(limit: Int) {
    self.limit = limit
  }

  func fetch(_ request: URLRequest) async -> (Data, Int64)? {
    await withTaskCancellationHandler {
      await withCheckedContinuation { cont in
        lock.lock()
        if finished {
          lock.unlock()
          cont.resume(returning: nil)
          return
        }
        continuation = cont
        let s = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        let t = s.dataTask(with: request)
        session = s
        task = t
        lock.unlock()
        t.resume()
      }
    } onCancel: {
      self.cancel()
    }
  }

  func cancel() {
    complete(with: nil)
  }

  private func complete(with result: (Data, Int64)?) {
    lock.lock()
    if finished {
      lock.unlock()
      return
    }
    finished = true
    let cont = continuation
    continuation = nil
    let t = task
    task = nil
    let s = session
    session = nil
    lock.unlock()
    t?.cancel()
    s?.invalidateAndCancel()
    cont?.resume(returning: result)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                  completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
    let http = response as? HTTPURLResponse
    let status = http?.statusCode ?? 0
    guard status == 206 || status == 200 else {
      completionHandler(.cancel)
      complete(with: nil)
      return
    }
    if let cr = http?.value(forHTTPHeaderField: "Content-Range"),
       let slash = cr.lastIndex(of: "/"),
       let parsed = Int64(cr[cr.index(after: slash)...]) {
      lock.lock()
      totalBytes = parsed
      lock.unlock()
    }
    completionHandler(.allow)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    lock.lock()
    if finished {
      lock.unlock()
      return
    }
    let remaining = limit - buffer.count
    if remaining > 0 {
      buffer.append(data.prefix(remaining))
    }
    let done = buffer.count >= limit
    let snapshot: (Data, Int64)? = done ? (buffer, totalBytes > 0 ? totalBytes : Int64(buffer.count)) : nil
    lock.unlock()
    if done {
      complete(with: snapshot)
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    lock.lock()
    let snapshot: (Data, Int64)? = (error == nil && !buffer.isEmpty) ? (buffer, totalBytes > 0 ? totalBytes : Int64(buffer.count)) : nil
    lock.unlock()
    complete(with: snapshot)
  }
}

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
  var plan: MobileMixPlan?
  var inSeekApplied = false
  var lastAppliedRate: Float = 1
  var startAtOutSec = 0.0

  init(index: Int, id: Int64, url: URL, quality: AudioQuality) {
    self.index = index
    self.id = id
    self.url = url
    self.quality = quality
    player = AVPlayer(url: url)
    player.volume = 0
    player.automaticallyWaitsToMinimizeStalling = false
  }

  private static func readSegment(_ url: URL, tail: Bool, durationSec: Double) async -> (Data, Double)? {
    let limit = 2_097_152
    if url.isFileURL {
      do {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let total = Int(try handle.seekToEnd())
        guard total > 0 else { return nil }
        try handle.seek(toOffset: 0)
        if !tail || total <= limit {
          guard let data = try handle.read(upToCount: limit), !data.isEmpty else { return nil }
          return (data, 0)
        }
        let header = (try handle.read(upToCount: 64)) ?? Data()
        let start = total - limit
        try handle.seek(toOffset: UInt64(start))
        guard let tailData = try handle.read(upToCount: limit), !tailData.isEmpty else { return nil }
        let winStart = max(0, durationSec * (Double(start) / Double(total)))
        return (buildFlacTail(header: header, tail: tailData) ?? tailData, winStart)
      } catch {
        return nil
      }
    }

    func fetchRange(_ start: Int64, _ end: Int64, maxBytes: Int) async -> (Data, Int64)? {
      var request = URLRequest(url: url, timeoutInterval: 6)
      request.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
      request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
      return await PrefixFetcher(limit: maxBytes).fetch(request)
    }

    if !tail {
      guard let (clip, _) = await fetchRange(0, Int64(limit - 1), maxBytes: limit), !clip.isEmpty else { return nil }
      return (clip, 0)
    }
    guard let (probe, total) = await fetchRange(0, 4095, maxBytes: 4096), total > 0 else { return nil }
    if total <= Int64(limit) {
      guard let (full, _) = await fetchRange(0, total - 1, maxBytes: limit), !full.isEmpty else { return nil }
      return (full, 0)
    }
    let start = total - Int64(limit)
    guard let (tailData, _) = await fetchRange(start, total - 1, maxBytes: limit), !tailData.isEmpty else { return nil }
    let winStart = max(0, durationSec * (Double(start) / Double(total)))
    return (buildFlacTail(header: probe, tail: tailData) ?? tailData, winStart)
  }

  static func plan(outUrl: URL, outDurationSec: Double, inUrl: URL, inDurationSec: Double, fadeSec: Int) async -> MobileMixPlan? {
    do {
      guard let (outBytes, outWinStart) = await readSegment(outUrl, tail: true, durationSec: outDurationSec),
            !Task.isCancelled,
            let (inBytes, _) = await readSegment(inUrl, tail: false, durationSec: inDurationSec),
            !Task.isCancelled else { return nil }
      let raw = try await planMixScript(
        outData: outBytes,
        outWindowStartSec: outWinStart,
        outDurationSec: max(30, outDurationSec),
        inData: inBytes,
        inDurationSec: max(30, inDurationSec),
        fadeSec: max(2, fadeSec)
      )
      guard raw != "none" else { return nil }
      let parts = raw.split(separator: ",").map(String.init)
      guard parts.count >= 8,
            let outStart = Double(parts[1]),
            let inStart = Double(parts[2]),
            let dur = Double(parts[3]), dur >= 1.5 else { return nil }
      return MobileMixPlan(
        kind: parts[0],
        outStartSec: max(0, outStart),
        inStartSec: max(0, inStart),
        durationSec: max(1.5, dur),
        outPlaybackRate: max(0.88, min(1.12, Float(parts[4]) ?? 1)),
        loudnessRatio: max(0.5, min(2.0, Float(parts[5]) ?? 1)),
        bpmOut: Float(parts[6]) ?? 0,
        bpmIn: Float(parts[7]) ?? 0
      )
    } catch {
      return nil
    }
  }

  static func grid(_ url: URL) async -> [Double]? {
    do {
      guard let (data, _) = await readSegment(url, tail: false, durationSec: 180), !Task.isCancelled else { return nil }
      let answer = try await audioScript(data, rate: 0, command: "beats")
      let numbers = answer.split(separator: ",").compactMap { Double($0) }.map { $0 / 1000 }
      return numbers.count == 2 ? numbers : nil
    } catch { return nil }
  }
}
