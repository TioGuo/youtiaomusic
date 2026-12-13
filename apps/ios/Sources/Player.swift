import AVFoundation
import MediaPlayer
import SwiftUI

@MainActor
final class Player: ObservableObject {
  @Published var query = ""
  @Published var results: [Song] = []
  @Published var selected: Song?
  @Published var message = "搜索歌曲或艺人"
  @Published var lyrics = ""
  @Published var playing = false
  @Published var elapsed = 0.0
  @Published var duration = 0.0
  private let audio = AVPlayer()
  private var queue: [Song] = []
  private var index = 0
  private var loading: Task<Void, Never>?
  private var searching: Task<Void, Never>?
  private var clock: Any?
  private var ended: NSObjectProtocol?
  private var state: NSKeyValueObservation?
  private var failed: NSKeyValueObservation?

  init() {
    clock = audio.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] time in
      Task { @MainActor in
        guard let self, let length = audio.currentItem?.duration.seconds, length.isFinite, time.seconds.isFinite else { return }
        duration = length
        elapsed = time.seconds
      }
    }
    state = audio.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
      Task { @MainActor in
        guard let self else { return }
        playing = audio.timeControlStatus != .paused
        updateMetadata()
      }
    }
    let center = MPRemoteCommandCenter.shared()
    center.playCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.audio.play() }
      return .success
    }
    center.pauseCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.audio.pause() }
      return .success
    }
    center.nextTrackCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.move(1) }
      return .success
    }
    center.previousTrackCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.move(-1) }
      return .success
    }
  }

  func search() {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !term.isEmpty else { return }
    searching?.cancel()
    message = "正在搜索…"
    searching = Task {
      do {
        let songs = try await Catalog.search(term)
        try Task.checkCancellation()
        results = songs
        message = songs.isEmpty ? "没有相关歌曲" : ""
      } catch {
        if !Task.isCancelled { message = "搜索失败，请检查网络" }
      }
    }
  }

  func toggle() {
    if audio.currentItem == nil || audio.currentItem?.status == .failed { start(index) }
    else if playing { audio.pause() }
    else {
      if duration > 0 && elapsed >= duration - 0.25 { seek(0) }
      audio.play()
    }
  }

  func seek(_ seconds: Double) {
    audio.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
    elapsed = seconds
    updateMetadata()
  }

  func select(_ song: Song) {
    guard let i = results.firstIndex(where: { $0.id == song.id }) else { return }
    queue = results
    start(i)
  }

  func move(_ offset: Int) { start(index + offset) }

  private func updateMetadata() {
    guard let song = selected else { return }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = [
      MPMediaItemPropertyTitle: song.name, MPMediaItemPropertyArtist: song.artists,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
      MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0
    ]
  }

  private func start(_ i: Int) {
    guard queue.indices.contains(i) else { return }
    index = i
    let song = queue[i]
    selected = song
    loading?.cancel()
    if let ended { NotificationCenter.default.removeObserver(ended) }
    failed = nil
    audio.replaceCurrentItem(with: nil)
    elapsed = 0
    duration = 0
    message = ""
    lyrics = "正在加载…"
    loading = Task {
      do {
        let url = try await Catalog.url(song)
        try Task.checkCancellation()
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback)
        try session.setActive(true)
        let item = AVPlayerItem(url: url)
        ended = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
          object: item, queue: .main) { [weak self] _ in
          Task { @MainActor in
            if self?.audio.currentItem === item { self?.move(1) }
          }
        }
        failed = item.observe(\.status, options: [.new]) { [weak self] item, _ in
          Task { @MainActor in
            if self?.audio.currentItem === item && item.status == .failed { self?.message = "播放失败，请换一首试试" }
          }
        }
        audio.replaceCurrentItem(with: item)
        audio.play()
        let text = try? await Catalog.lyrics(song)
        try Task.checkCancellation()
        lyrics = (text ?? "").isEmpty ? "暂无歌词" : (text ?? "")
      } catch {
        if !Task.isCancelled {
          message = "当前歌曲无法播放，请换一首试试"
          lyrics = message
        }
      }
    }
  }
}
