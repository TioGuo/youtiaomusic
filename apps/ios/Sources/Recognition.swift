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
  for offset in stride(from: 0, to: data.count, by: 65536) {
    try Task.checkCancellation()
    let chunk = data.subdata(in: offset..<min(offset + 65536, data.count)).base64EncodedString()
    _ = try await web.evaluateJavaScript("appendAudio('\(chunk)')")
  }
  _ = try await web.evaluateJavaScript("\(command)(\(rate))")
  for _ in 0..<200 {
    try await Task.sleep(for: .milliseconds(80))
    if let result = try await web.evaluateJavaScript("answer") as? String, !result.isEmpty { return result }
  }
  throw URLError(.timedOut)
}

@MainActor
func planMixScript(
  outData: Data,
  outWindowStartSec: Double,
  outDurationSec: Double,
  inData: Data,
  inDurationSec: Double,
  fadeSec: Int
) async throws -> String {
  let web = WKWebView()
  guard let page = Bundle.main.url(forResource: "fingerprint", withExtension: "html") else { throw URLError(.fileDoesNotExist) }
  web.loadFileURL(page, allowingReadAccessTo: page)
  defer { web.stopLoading() }
  for _ in 0..<120 {
    try await Task.sleep(for: .milliseconds(50))
    if (try? await web.evaluateJavaScript("typeof planMix") as? String) == "function" { break }
  }
  func push(_ data: Data) async throws {
    _ = try await web.evaluateJavaScript("chunks = []; answer = ''")
    for offset in stride(from: 0, to: data.count, by: 65536) {
      try Task.checkCancellation()
      let chunk = data.subdata(in: offset..<min(offset + 65536, data.count)).base64EncodedString()
      _ = try await web.evaluateJavaScript("appendAudio('\(chunk)')")
    }
  }
  func awaitAnswer() async throws -> String {
    for _ in 0..<200 {
      try await Task.sleep(for: .milliseconds(80))
      if let result = try await web.evaluateJavaScript("answer") as? String, !result.isEmpty { return result }
    }
    throw URLError(.timedOut)
  }
  try await push(outData)
  _ = try await web.evaluateJavaScript("storeOutgoing(\(outWindowStartSec), \(outDurationSec))")
  guard try await awaitAnswer() == "ok" else { return "none" }
  try await push(inData)
  _ = try await web.evaluateJavaScript("planMix(\(inDurationSec), \(fadeSec))")
  return try await awaitAnswer()
}

@MainActor
func planAndRenderFourStemMixScript(
  outData: Data,
  outWindowStartSec: Double,
  outDurationSec: Double,
  inData: Data,
  inDurationSec: Double,
  fadeSec: Int
) async throws -> (String, Data?) {
  let web = WKWebView()
  guard let page = Bundle.main.url(forResource: "fingerprint", withExtension: "html") else { throw URLError(.fileDoesNotExist) }
  web.loadFileURL(page, allowingReadAccessTo: page)
  defer { web.stopLoading() }
  for _ in 0..<120 {
    try await Task.sleep(for: .milliseconds(50))
    if (try? await web.evaluateJavaScript("typeof planMix") as? String) == "function" { break }
  }
  func push(_ data: Data) async throws {
    _ = try await web.evaluateJavaScript("chunks = []; answer = ''")
    for offset in stride(from: 0, to: data.count, by: 65536) {
      try Task.checkCancellation()
      let chunk = data.subdata(in: offset..<min(offset + 65536, data.count)).base64EncodedString()
      _ = try await web.evaluateJavaScript("appendAudio('\(chunk)')")
    }
  }
  func awaitAnswer(maxPolls: Int = 200) async throws -> String {
    for _ in 0..<maxPolls {
      try await Task.sleep(for: .milliseconds(80))
      if let result = try await web.evaluateJavaScript("answer") as? String, !result.isEmpty { return result }
    }
    throw URLError(.timedOut)
  }
  try await push(outData)
  _ = try await web.evaluateJavaScript("storeOutgoing(\(outWindowStartSec), \(outDurationSec))")
  guard try await awaitAnswer() == "ok" else { return ("none", nil) }
  try await push(inData)
  _ = try await web.evaluateJavaScript("planMix(\(inDurationSec), \(fadeSec))")
  let rawPlan = try await awaitAnswer()
  guard rawPlan != "none" else { return ("none", nil) }

  let parts = rawPlan.split(separator: ",").map(String.init)
  guard parts.count >= 8,
        let outStart = Double(parts[1]),
        let inStart = Double(parts[2]),
        let dur = Double(parts[3]), dur >= 1.5 else {
    return (rawPlan, nil)
  }
  let rate = Double(parts[4]) ?? 1.0
  let loudness = Double(parts[5]) ?? 1.0
  let bassSwap = parts.count > 10 ? (Double(parts[10]) ?? 0.5) : 0.5
  let vocalClash = parts.count > 11 ? (Double(parts[11]) ?? 0.0) : 0.0
  let vocalDuck = parts.count > 12 && parts[12].trimmingCharacters(in: .whitespacesAndNewlines) == "1"
  let exactWinStart = parts.count > 13 ? (Double(parts[13]) ?? outWindowStartSec) : outWindowStartSec
  let outLocalStart = max(0, outStart - exactWinStart)
  let safeKind = (parts[0] == "beatmatch" || parts[0] == "bridge") ? parts[0] : "crossfade"

  var bridgeWav: Data? = nil
  do {
    _ = try await web.evaluateJavaScript(
      "renderFourStemBridgeWav(\(outLocalStart), \(inStart), \(dur), 0.5, '\(safeKind)', \(rate), \(bassSwap), \(loudness), \(vocalClash), \(vocalDuck ? 1 : 0))"
    )
    let b64 = try await awaitAnswer(maxPolls: 110)
    if b64 != "none", b64.count >= 128 {
      bridgeWav = Data(base64Encoded: b64)
    }
  } catch {
    bridgeWav = nil
  }
  return (rawPlan, bridgeWav)
}

struct RecognitionButton: View {
  @ObservedObject var model: Player
  @State private var open = false
  @State private var file = false
  @State private var system = false
  @State private var status = ""
  @State private var task: Task<Void, Never>?
  @State private var pulse = false

  var body: some View {
    Button { open = true } label: {
      Image(systemName: "waveform")
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(model.palette.accent)
        .frame(width: 30, height: 30)
    }
    .accessibilityLabel("听歌识曲")
    .sheet(isPresented: $open, onDismiss: { task?.cancel(); status = ""; pulse = false }) {
      let busy = task != nil
      VStack(spacing: 18) {
        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text("听歌识曲").font(.headline.bold()).foregroundStyle(AppTheme.textPrimary)
            Text("设备端提取声纹，仅上传指纹匹配").font(.caption).foregroundStyle(AppTheme.textMuted)
          }
          Spacer()
          Button { task?.cancel(); open = false } label: {
            Image(systemName: "xmark")
              .font(.footnote.bold())
              .foregroundStyle(AppTheme.textMuted)
              .frame(width: 30, height: 30)
              .background(Color.adaptiveInk.opacity(0.08), in: Circle())
          }
        }

        ZStack {
          Circle()
            .fill(model.palette.accent.opacity(busy ? 0.22 : 0.10))
            .frame(width: 108, height: 108)
            .scaleEffect(busy && pulse ? 1.18 : 0.96)
            .animation(busy ? .easeInOut(duration: 0.85).repeatForever(autoreverses: true) : .default, value: pulse)

          Button {
            if !busy { begin(source: 1) }
          } label: {
            Group {
              if busy {
                ProgressView().tint(AppTheme.onAccent).scaleEffect(1.2)
              } else {
                Image(systemName: "waveform")
                  .font(.system(size: 30, weight: .semibold))
                  .foregroundStyle(AppTheme.onAccent)
              }
            }
            .frame(width: 76, height: 76)
            .background(model.palette.accent, in: Circle())
            .shadow(color: model.palette.accent.opacity(busy ? 0.55 : 0.35), radius: busy ? 22 : 12, y: 4)
          }
          .disabled(busy)
        }
        .padding(.top, 4)

        Text(status.isEmpty ? "选择下方音源开始识别，或点音波听歌" : status)
          .font(.footnote)
          .foregroundStyle(busy ? AppTheme.textPrimary : AppTheme.textSecondary)
          .multilineTextAlignment(.center)
          .padding(.horizontal, 12)

        if system {
          VStack(spacing: 8) {
            BroadcastPicker().frame(width: 56, height: 56)
            Text("轻点开始系统广播采集").font(.caption2).foregroundStyle(AppTheme.textMuted)
          }
        } else if busy {
          Button { task?.cancel(); open = false } label: {
            Text("停止识别")
              .font(.subheadline.bold())
              .foregroundStyle(.red)
              .frame(maxWidth: .infinity)
              .frame(height: 44)
              .background(Color.red.opacity(0.14), in: Capsule())
          }
        } else {
          HStack(spacing: 10) {
            sourceCard(icon: "speaker.wave.2.fill", title: "系统声音", sub: "内录识别") { begin(source: 2) }
            sourceCard(icon: "mic.fill", title: "麦克风", sub: "环境听歌") { begin(source: 1) }
            sourceCard(icon: "music.note", title: "本地文件", sub: "音频文件") { file = true }
          }
        }
      }
      .padding(20)
      .presentationDetents([.height(370)])
      .presentationDragIndicator(.visible)
      .onChange(of: task != nil) { _, active in pulse = active }
      .fileImporter(isPresented: $file, allowedContentTypes: [.audio]) { result in
        if case let .success(url) = result { begin(source: 0, url: url) }
      }
    }
  }

  @ViewBuilder
  private func sourceCard(icon: String, title: String, sub: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: 8) {
        Image(systemName: icon)
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(model.palette.accent)
          .frame(width: 40, height: 40)
          .background(Color.adaptiveInk.opacity(0.12), in: Circle())
        VStack(spacing: 2) {
          Text(title).font(.caption.bold()).foregroundStyle(AppTheme.textPrimary)
          Text(sub).font(.caption2).foregroundStyle(AppTheme.textMuted)
        }
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, 14)
      .background(Color.adaptiveInk.opacity(0.07), in: RoundedRectangle(cornerRadius: 18))
      .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.adaptiveInk.opacity(0.10), lineWidth: 0.7))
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
