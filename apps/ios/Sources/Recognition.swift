import AVFoundation
import ReplayKit
import SwiftUI
import WebKit
import UniformTypeIdentifiers

private struct BroadcastPicker: UIViewRepresentable {
  func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
    let picker = RPSystemBroadcastPickerView(frame: .zero)
    picker.preferredExtension = "com.youtiaomusic.app.capture"
    picker.showsMicrophoneButton = false
    return picker
  }
  func updateUIView(_ view: RPSystemBroadcastPickerView, context: Context) {}
}

@MainActor
func audioScript(_ data: Data, rate: Int, command: String) async throws -> String {
  let web = WKWebView()
  guard let page = Bundle.main.url(forResource: "fingerprint", withExtension: "html") else { throw URLError(.fileDoesNotExist) }
  web.loadFileURL(page, allowingReadAccessTo: page)
  defer { web.stopLoading() }
  for _ in 0..<120 {
    try await Task.sleep(for: .milliseconds(50))
    if (try? await web.evaluateJavaScript("typeof appendAudio") as? String) == "function" { break }
  }
  for offset in stride(from: 0, to: data.count, by: 192000) {
    try Task.checkCancellation()
    let chunk = data.subdata(in: offset..<min(offset + 192000, data.count)).base64EncodedString()
    _ = try await web.evaluateJavaScript("appendAudio('\(chunk)')")
  }
  _ = try await web.evaluateJavaScript("\(command)(\(rate))")
  for _ in 0..<200 {
    try await Task.sleep(for: .milliseconds(80))
    if let result = try await web.evaluateJavaScript("answer") as? String, !result.isEmpty { return result }
  }
  throw URLError(.timedOut)
}

struct RecognitionButton: View {
  @ObservedObject var model: Player
  @State private var open = false
  @State private var file = false
  @State private var system = false
  @State private var status = ""
  @State private var task: Task<Void, Never>?

  var body: some View {
    Button("识曲") { open = true }
      .font(.subheadline.bold()).foregroundStyle(model.palette.accent)
      .sheet(isPresented: $open, onDismiss: { task?.cancel(); status = "" }) {
        VStack(spacing: 20) {
          Text("听歌识曲").font(.title2.bold())
          Text(status.isEmpty ? "在设备上提取指纹，仅将指纹发送至网易云音乐。" : status)
            .font(.footnote).foregroundStyle(.secondary)
          if system {
            BroadcastPicker().frame(width: 52, height: 52)
          } else if task == nil {
            Button("系统声音") { begin(source: 2) }
            Button("麦克风") { begin(source: 1) }
            Button("本地文件") { file = true }
          }
          Button("取消", role: .cancel) { task?.cancel(); open = false }
        }
        .padding().presentationDetents([.medium])
        .fileImporter(isPresented: $file, allowedContentTypes: [.audio]) { result in
          if case let .success(url) = result { begin(source: 0, url: url) }
        }
      }
  }

  func begin(source: Int, url: URL? = nil) {
    task = Task { @MainActor in
      defer { task = nil; system = false }
      do {
        let bytes: Data
        if let url {
          let access = url.startAccessingSecurityScopedResource()
          defer { if access { url.stopAccessingSecurityScopedResource() } }
          let handle = try FileHandle(forReadingFrom: url)
          defer { try? handle.close() }
          bytes = try handle.read(upToCount: 12 * 1024 * 1024) ?? Data()
        } else if source == 1 {
          guard await AVAudioApplication.requestRecordPermission() else { status = "未授权录音"; return }
          try Task.checkCancellation()
          let session = AVAudioSession.sharedInstance()
          let category = session.category
          let options = session.categoryOptions
          let mode = session.mode
          try session.setCategory(.playAndRecord, options: [.defaultToSpeaker])
          defer { try? session.setCategory(category, mode: mode, options: options) }
          try session.setActive(true)
          let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
          let recorder = try AVAudioRecorder(url: target, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16
          ])
          defer { recorder.stop(); try? FileManager.default.removeItem(at: target) }
          guard recorder.record(forDuration: 12) else { status = "无法开始录音"; return }
          status = "正在听 · 12 秒"
          try await Task.sleep(for: .seconds(12))
          recorder.stop()
          bytes = try Data(contentsOf: target)
        } else {
          let fm = FileManager.default
          guard let folder = fm.containerURL(forSecurityApplicationGroupIdentifier: "group.com.youtiaomusic.app")
            else { status = "系统识曲需要 App Group 签名"; return }
          let ticket = folder.appendingPathComponent("request")
          let target = folder.appendingPathComponent(UUID().uuidString)
          try target.lastPathComponent.write(to: ticket, atomically: true, encoding: .utf8)
          defer { try? fm.removeItem(at: ticket); try? fm.removeItem(at: target) }
          system = true
          status = "点下方按钮授权系统广播，采集 12 秒后返回本页。仅处理应用声音。"
          for _ in 0..<240 {
            try await Task.sleep(for: .milliseconds(250))
            if fm.fileExists(atPath: target.path) { break }
          }
          system = false
          bytes = try Data(contentsOf: target)
        }
        status = "正在匹配…"
        let key = try await audioScript(bytes, rate: source == 2 ? 8000 : 0, command: "analyze")
        guard key.contains(":") else { status = key == "silent" ? "没有采集到足够的声音" : "无法解码音频"; return }
        let matches = try await Catalog.matchAudio(key)
        try Task.checkCancellation()
        guard !matches.isEmpty else { status = "没有找到匹配，请换一段试试"; return }
        model.clearSearch()
        model.searchKind = .tracks
        model.query = "听歌识曲"
        model.songResults = matches
        open = false
      } catch { if !Task.isCancelled { status = "识别未完成，请检查授权、音源或网络" } }
    }
  }
}
