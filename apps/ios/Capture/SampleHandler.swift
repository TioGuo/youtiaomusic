import ReplayKit
import AVFoundation
import CoreMedia

final class SampleHandler: RPBroadcastSampleHandler {
  private let stateLock = NSLock()
  private var destination: URL?
  private var samples = Data()
  private var elapsed = 0.0
  private var timeout: DispatchWorkItem?
  private var finished = false

  override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
    guard let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.youtiaomusic.app"),
          let ticket = try? String(contentsOf: folder.appendingPathComponent("request"), encoding: .utf8),
          let id = UUID(uuidString: ticket) else {
      finish("请从油条音乐发起识曲")
      return
    }
    let task = DispatchWorkItem { [weak self] in self?.finish("未采集到足够的系统声音") }
    stateLock.lock()
    destination = folder.appendingPathComponent(id.uuidString)
    samples.removeAll(keepingCapacity: true)
    elapsed = 0.0
    finished = false
    timeout = task
    stateLock.unlock()
    DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: task)
  }

  private func finish(_ text: String) {
    stateLock.lock()
    if finished {
      stateLock.unlock()
      return
    }
    finished = true
    destination = nil
    let pendingTimeout = timeout
    timeout = nil
    stateLock.unlock()
    pendingTimeout?.cancel()
    finishBroadcastWithError(NSError(domain: "MusicCapture", code: 1, userInfo: [NSLocalizedDescriptionKey: text]))
  }

  override func broadcastFinished() {
    stateLock.lock()
    finished = true
    destination = nil
    let pendingTimeout = timeout
    timeout = nil
    samples.removeAll()
    stateLock.unlock()
    pendingTimeout?.cancel()
  }

  override func processSampleBuffer(_ buffer: CMSampleBuffer, with type: RPSampleBufferType) {
    stateLock.lock()
    let currentDestination = finished ? nil : destination
    stateLock.unlock()
    guard let url = currentDestination else { return }

    let ticket = url.deletingLastPathComponent().appendingPathComponent("request")
    guard (try? String(contentsOf: ticket, encoding: .utf8)) == url.lastPathComponent else {
      finish("已取消识曲")
      return
    }
    guard type == .audioApp,
          let description = CMSampleBufferGetFormatDescription(buffer),
          let stream = CMAudioFormatDescriptionGetStreamBasicDescription(description) else { return }
    let asbd = stream.pointee
    let numFrames = CMSampleBufferGetNumSamples(buffer)
    let sampleRate = asbd.mSampleRate
    let channels = max(1, Int(asbd.mChannelsPerFrame))
    let bits = Int(asbd.mBitsPerChannel)
    let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
    let isBigEndian = (asbd.mFormatFlags & kAudioFormatFlagIsBigEndian) != 0
    let isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
    guard numFrames > 0, sampleRate > 0, (bits == 16 || bits == 32) else { return }

    let maxBuffers = isNonInterleaved ? channels : 1
    let abl = AudioBufferList.allocate(maximumBuffers: maxBuffers)
    defer { free(abl.unsafeMutablePointer) }
    var blockBuffer: CMBlockBuffer?
    let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
      buffer,
      bufferListSizeNeededOut: nil,
      bufferListOut: abl.unsafeMutablePointer,
      bufferListSize: AudioBufferList.sizeInBytes(maximumBuffers: maxBuffers),
      blockBufferAllocator: nil,
      blockBufferMemoryAllocator: nil,
      flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
      blockBufferOut: &blockBuffer
    )
    guard status == noErr, abl.count > 0 else { return }

    var readyPayload: Data?
    stateLock.lock()
    if !finished && destination == url {
      let targetBytes = 12 * 8000 * MemoryLayout<Int16>.size
      for frame in 0..<numFrames {
        elapsed += 8000
        if elapsed < sampleRate { continue }
        elapsed -= sampleRate

        var sum = 0.0
        var count = 0
        let bufCount = isNonInterleaved ? min(channels, abl.count) : 1
        for ch in 0..<channels {
          let bufIndex = isNonInterleaved ? ch : 0
          if bufIndex >= bufCount { break }
          guard let rawPtr = abl[bufIndex].mData else { continue }
          let sampleIndex = isNonInterleaved ? frame : (frame * channels + ch)
          let byteCount = Int(abl[bufIndex].mDataByteSize)
          if isFloat && bits == 32 {
            let offset = sampleIndex * 4
            guard offset + 4 <= byteCount else { continue }
            let rawBits = rawPtr.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
            let hostBits = isBigEndian ? UInt32(bigEndian: rawBits) : UInt32(littleEndian: rawBits)
            sum += Double(Float(bitPattern: hostBits))
            count += 1
          } else if !isFloat && bits == 16 {
            let offset = sampleIndex * 2
            guard offset + 2 <= byteCount else { continue }
            let rawBits = rawPtr.loadUnaligned(fromByteOffset: offset, as: UInt16.self)
            let hostBits = isBigEndian ? UInt16(bigEndian: rawBits) : UInt16(littleEndian: rawBits)
            sum += Double(Int16(bitPattern: hostBits)) / 32768.0
            count += 1
          } else if !isFloat && bits == 32 {
            let offset = sampleIndex * 4
            guard offset + 4 <= byteCount else { continue }
            let rawBits = rawPtr.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
            let hostBits = isBigEndian ? UInt32(bigEndian: rawBits) : UInt32(littleEndian: rawBits)
            sum += Double(Int32(bitPattern: hostBits)) / 2147483648.0
            count += 1
          }
        }
        guard count > 0 else { continue }
        let normalized = max(-1.0, min(1.0, sum / Double(count)))
        var leValue = Int16(normalized * 32767.0).littleEndian
        withUnsafeBytes(of: &leValue) { samples.append(contentsOf: $0) }
        if samples.count >= targetBytes {
          readyPayload = samples
          destination = nil
          break
        }
      }
    }
    stateLock.unlock()

    if let payload = readyPayload {
      do {
        try payload.write(to: url, options: [.atomic, .completeFileProtection])
        finish("采集结束，请返回油条音乐查看识别结果")
      } catch {
        finish("无法保存识曲片段")
      }
    }
  }
}
