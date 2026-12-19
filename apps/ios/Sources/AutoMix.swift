import AVFoundation

private final class PrefixFetcher: NSObject, URLSessionDataDelegate {
  private let limit: Int
  private let lock = NSLock()
  private var buffer = Data()
  private var continuation: CheckedContinuation<Data?, Never>?
  private var task: URLSessionDataTask?
  private var session: URLSession?
  private var finished = false

  init(limit: Int) {
    self.limit = limit
  }

  func fetch(_ request: URLRequest) async -> Data? {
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

  private func complete(with result: Data?) {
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
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard status == 206 || status == 200 else {
      completionHandler(.cancel)
      complete(with: nil)
      return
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
    let snapshot = done ? buffer : nil
    lock.unlock()
    if done {
      complete(with: snapshot)
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    lock.lock()
    let snapshot = (error == nil && !buffer.isEmpty) ? buffer : nil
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
        data = try handle.read(upToCount: 2_097_152) ?? Data()
      } else {
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.setValue("bytes=0-2097151", forHTTPHeaderField: "Range")
        request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        let fetcher = PrefixFetcher(limit: 2_097_152)
        guard let clip = await fetcher.fetch(request), !clip.isEmpty else { return nil }
        data = clip
      }
      try Task.checkCancellation()
      let answer = try await audioScript(data, rate: 0, command: "beats")
      let numbers = answer.split(separator: ",").compactMap { Double($0) }.map { $0 / 1000 }
      return numbers.count == 2 ? numbers : nil
    } catch { return nil }
  }
}
