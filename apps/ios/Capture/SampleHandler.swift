import ReplayKit
import AVFoundation

final class SampleHandler: RPBroadcastSampleHandler {
  private var destination: URL?
  private var samples = Data()
  private var elapsed = 0.0
  private var timeout: DispatchWorkItem?

  override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
    guard let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.youtiaomusic.app"),
          let ticket = try? String(contentsOf: folder.appendingPathComponent("request"), encoding: .utf8),
          let id = UUID(uuidString: ticket) else {
      finish("请从油条音乐发起识曲")
      return
    }
    destination = folder.appendingPathComponent(id.uuidString)
    let task = DispatchWorkItem { [weak self] in self?.finish("未采集到足够的系统声音") }
    timeout = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: task)
  }

  private func finish(_ text: String) {
    timeout?.cancel()
    finishBroadcastWithError(NSError(domain: "MusicCapture", code: 1, userInfo: [NSLocalizedDescriptionKey: text]))
  }

  override func broadcastFinished() {
    timeout?.cancel()
    destination = nil
    samples.removeAll()
  }

  override func processSampleBuffer(_ buffer: CMSampleBuffer, with type: RPSampleBufferType) {
    guard let url = destination else { return }
    let ticket = url.deletingLastPathComponent().appendingPathComponent("request")
    guard (try? String(contentsOf: ticket, encoding: .utf8)) == url.lastPathComponent else {
      destination = nil
      finish("已取消识曲")
      return
    }
    guard type == .audioApp,
          let description = CMSampleBufferGetFormatDescription(buffer),
          let stream = CMAudioFormatDescriptionGetStreamBasicDescription(description),
          let format = AVAudioFormat(streamDescription: stream),
          let audio = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(CMSampleBufferGetNumSamples(buffer))) else { return }
    audio.frameLength = audio.frameCapacity
    guard CMSampleBufferCopyPCMDataIntoAudioBufferList(buffer, at: 0, frameCount: Int32(audio.frameLength),
      into: audio.mutableAudioBufferList) == noErr else { return }
    let stride = audio.stride
    for i in 0..<Int(audio.frameLength) {
      elapsed += 8000
      if elapsed < format.sampleRate { continue }
      elapsed -= format.sampleRate
      var value: Int16
      if let ch = audio.floatChannelData {
        value = Int16(max(-1, min(1, ch[0][i * stride])) * 32767)
      } else if let ch = audio.int16ChannelData {
        value = ch[0][i * stride]
      } else if let ch = audio.int32ChannelData {
        value = Int16(ch[0][i * stride] >> 16)
      } else { return }
      withUnsafeBytes(of: &value) { samples.append(contentsOf: $0) }
    }
    if samples.count >= 12 * 8000 * MemoryLayout<Int16>.size {
      destination = nil
      do {
        try samples.write(to: url, options: [.atomic, .completeFileProtection])
        finish("采集结束，请返回油条音乐查看识别结果")
      } catch { finish("无法保存识曲片段") }
    }
  }
}
