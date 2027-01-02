import SwiftUI
import AVFoundation
import UIKit

private final class DynamicCoverPlayerView: UIView {
  private let player = AVPlayer()
  private let playerLayer = AVPlayerLayer()
  private var endObserver: NSObjectProtocol?
  private var failureObserver: NSObjectProtocol?
  private var readyObserver: NSKeyValueObservation?
  private var pauseWork: DispatchWorkItem?
  private let onReady: () -> Void
  private let onFailure: () -> Void

  init(url: URL, playing: Bool, onReady: @escaping () -> Void, onFailure: @escaping () -> Void) {
    self.onReady = onReady
    self.onFailure = onFailure
    super.init(frame: .zero)
    backgroundColor = .clear
    player.isMuted = true
    player.preventsDisplaySleepDuringVideoPlayback = false
    playerLayer.player = player
    playerLayer.videoGravity = .resizeAspectFill
    layer.addSublayer(playerLayer)
    readyObserver = playerLayer.observe(\.isReadyForDisplay, options: [.new]) { [weak self] layer, _ in
      guard let self, layer.isReadyForDisplay else { return }
      DispatchQueue.main.async { self.onReady() }
    }
    endObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime,
      object: nil,
      queue: .main
    ) { [weak self] notification in
      guard let self, notification.object as? AVPlayerItem === self.player.currentItem else { return }
      self.player.seek(to: .zero)
      self.player.play()
    }
    failureObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemFailedToPlayToEndTime,
      object: nil,
      queue: .main
    ) { [weak self] notification in
      guard let self, notification.object as? AVPlayerItem === self.player.currentItem else { return }
      self.onFailure()
    }
    update(url: url, playing: playing)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layoutSubviews() {
    super.layoutSubviews()
    playerLayer.frame = bounds
  }

  func update(url: URL, playing: Bool) {
    let urlChanged = (player.currentItem?.asset as? AVURLAsset)?.url != url
    if urlChanged {
      player.replaceCurrentItem(with: AVPlayerItem(url: url))
    }
    pauseWork?.cancel()
    pauseWork = nil
    if playing {
      player.play()
      if playerLayer.isReadyForDisplay { onReady() }
    } else {
      let work = DispatchWorkItem { [weak self] in self?.player.pause() }
      pauseWork = work
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.38, execute: work)
    }
  }

  func stop() {
    pauseWork?.cancel()
    pauseWork = nil
    readyObserver?.invalidate()
    readyObserver = nil
    player.pause()
    player.replaceCurrentItem(with: nil)
    if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    if let failureObserver { NotificationCenter.default.removeObserver(failureObserver) }
  }

  deinit { stop() }
}

private struct DynamicCoverVideo: UIViewRepresentable {
  let url: URL
  let playing: Bool
  let onReady: () -> Void
  let onFailure: () -> Void

  func makeUIView(context: Context) -> DynamicCoverPlayerView {
    DynamicCoverPlayerView(url: url, playing: playing, onReady: onReady, onFailure: onFailure)
  }

  func updateUIView(_ view: DynamicCoverPlayerView, context: Context) {
    view.update(url: url, playing: playing)
  }

  static func dismantleUIView(_ view: DynamicCoverPlayerView, coordinator: ()) {
    view.stop()
  }
}

struct NowPlayingStage: View {
  @Environment(\.colorScheme) private var colorScheme
  @ObservedObject var model: Player
  let isSplitPane: Bool
  @State private var dragging = false
  @State private var dragValue = 0.0
  @State private var artistPickerOpen = false
  @State private var commentSong: Song?
  @State private var dynamicCoverFailed = false
  @State private var dynamicCoverReady = false

  private var commentButton: some View {
    Button { commentSong = model.selected } label: {
      Image(systemName: "bubble.left").frame(width: 36, height: 38).foregroundStyle(AppTheme.textPrimary)
    }
    .accessibilityLabel("歌曲评论")
    .disabled(model.selected == nil)
  }
  @Namespace private var playerPillNamespace

  var body: some View {
    let elapsedMs = Int64((dragging ? dragValue : model.elapsed) * 1000)
    let activeIdx = Catalog.activeLyricIndex(model.lyricLines, elapsedMs: elapsedMs)

    GeometryReader { geo in
      let isLandscapePhone = !isSplitPane && geo.size.width > geo.size.height && geo.size.height < 520

      ZStack {
        LinearGradient(
          colors: [model.palette.glowTop, model.palette.glowMid, AppTheme.bgSecondary],
          startPoint: .top,
          endPoint: .bottom
        )
        .ignoresSafeArea()

        if isLandscapePhone, let song = model.selected {
          landscapeContent(song: song, elapsedMs: elapsedMs, activeIdx: activeIdx)
        } else {
          portraitContent(elapsedMs: elapsedMs, activeIdx: activeIdx)
        }
      }
    }
    .sheet(item: $commentSong) { song in
      CommentsView(song: song, signedIn: model.account != nil)
    }
    .sheet(isPresented: $model.queueSheetOpen) {
      NavigationStack {
        List {
          ForEach(Array(model.queue.enumerated()), id: \.offset) { idx, song in
            HStack {
              TrackRow(song: song, index: idx, list: model.queue, showIndex: true, model: model)
              if idx != model.currentIndex {
                Button { model.removeQueueAt(idx) } label: {
                  Image(systemName: "xmark").font(.caption).foregroundStyle(.secondary)
                }
              }
            }
            .listRowBackground(Color.clear)
          }
        }
        .listStyle(.plain)
        .navigationTitle("播放队列 · \(model.queue.count) 首")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          if !model.heartbeatActive && (model.queue.count > 2 || model.autoSmartOrder) {
            ToolbarItem(placement: .topBarLeading) {
              Button(model.autoSmartOrder ? "自动顺滑 ✓" : "顺滑排歌") {
                model.setAutoSmartOrder(!model.autoSmartOrder)
              }
              .font(.footnote.weight(.semibold))
              .foregroundStyle(model.autoSmartOrder ? model.palette.accent : .primary)
            }
          }
          if model.queue.count > 1 {
            ToolbarItem(placement: .topBarTrailing) {
              Button("清空待播") { model.clearUpcomingQueue() }
                .font(.footnote)
            }
          }
        }
      }
      .presentationDetents([.medium, .large])
      .presentationDragIndicator(.visible)
    }
    .sheet(isPresented: $model.qualitySheetOpen) {
      QualityPickerSheet(model: model)
        .presentationDetents([.height(340)])
        .presentationDragIndicator(.visible)
    }
    .sheet(isPresented: Binding(
      get: { !isSplitPane && model.syncOpen },
      set: { if !$0 { model.syncOpen = false } }
    )) {
      SyncDeviceSheet(model: model)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
    .sheet(isPresented: $artistPickerOpen) {
      if let song = model.selected {
        NavigationStack {
          List(Array(song.resolvedArtists.enumerated()), id: \.offset) { _, credit in
            Button {
              artistPickerOpen = false
              if !isSplitPane { model.expanded = false }
              model.openArtist(id: credit.id, fallbackName: credit.name)
            } label: {
              HStack(spacing: 12) {
                Image(systemName: "person.fill")
                  .font(.subheadline)
                  .foregroundStyle(model.palette.accent)
                  .frame(width: 34, height: 34)
                  .background(model.palette.accent.opacity(0.14), in: Circle())
                Text(credit.name)
                  .font(.body.weight(.medium))
                  .foregroundStyle(Color.adaptiveInk)
                Spacer()
                Image(systemName: "chevron.right")
                  .font(.caption)
                  .foregroundStyle(.secondary)
              }
            }
          }
          .listStyle(.plain)
          .navigationTitle("选择歌手")
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
              Button("关闭") { artistPickerOpen = false }
            }
          }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
      }
    }
  }

  private func handleArtistTap(song: Song, alwaysCollapse: Bool) {
    let list = song.resolvedArtists
    if list.count == 1 {
      if alwaysCollapse || !isSplitPane { model.expanded = false }
      model.openArtist(id: list[0].id, fallbackName: list[0].name)
    } else if list.count > 1 {
      artistPickerOpen = true
    }
  }

  @ViewBuilder
  private func centeredLyricsView(elapsedMs: Int64, activeIdx: Int, compact: Bool) -> some View {
    if model.lyricsLoading {
      ProgressView().tint(model.palette.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
    } else if model.lyricsSynced && !model.lyricLines.isEmpty {
      GeometryReader { lyGeo in
        ScrollViewReader { proxy in
          ScrollView(showsIndicators: false) {
            LazyVStack(spacing: compact ? 14 : 18) {
              ForEach(Array(model.lyricLines.enumerated()), id: \.element.id) { idx, line in
                let isCurrent = idx == activeIdx
                let right = line.agent == "v2"
                let nextTimeMs: Int64 = idx + 1 < model.lyricLines.count ? model.lyricLines[idx + 1].timeMs : -1
                let postWindow = nextTimeMs > 0 ? Self.interludeWindow(line, nextTimeMs: nextTimeMs) : nil
                VStack(alignment: right ? .trailing : .leading, spacing: 4) {
                  if idx == 0 && line.timeMs >= 3000 {
                    let introEnd = line.timeMs - 380
                    InterludeDotsView(
                      progress: (activeIdx == -1 && introEnd - 300 >= 1200 && elapsedMs >= 300 && elapsedMs < introEnd)
                        ? min(1, max(0, Double(elapsedMs - 300) / Double(max(1, introEnd - 300)))) : -1,
                      right: right, accent: model.palette.accent
                    )
                  }
                  if isCurrent && !line.words.isEmpty {
                    wordHighlightedText(line.words, elapsedMs: elapsedMs)
                      .font(line.isBackground ? .subheadline.weight(.medium) : (compact ? Font.title3 : Font.title2).bold())
                      .multilineTextAlignment(right ? .trailing : .leading)
                  } else {
                    Text(line.text)
                      .font(line.isBackground ? .subheadline.weight(.medium) : (compact ? Font.title3 : Font.title2).bold())
                      .foregroundStyle(line.isBackground ? AppTheme.textSecondary : Color.adaptiveInk)
                      .multilineTextAlignment(right ? .trailing : .leading)
                  }
                  if model.showRomanization && !line.romanization.isEmpty {
                    Text(line.romanization)
                      .font(.caption)
                      .foregroundStyle(isCurrent ? AppTheme.textSecondary : Color.adaptiveInk.opacity(0.45))
                  }
                  if model.showTranslation && !line.translation.isEmpty {
                    Text(line.translation)
                      .font(.subheadline)
                      .foregroundStyle(isCurrent ? model.palette.accent : Color.adaptiveInk.opacity(0.5))
                  }
                  if let win = postWindow {
                    InterludeDotsView(
                      progress: (isCurrent && elapsedMs >= win.lowerBound && elapsedMs < win.upperBound)
                        ? min(1, max(0, Double(elapsedMs - win.lowerBound) / Double(max(1, win.upperBound - win.lowerBound)))) : -1,
                      right: right, accent: model.palette.accent
                    )
                  }
                }
                .frame(maxWidth: .infinity, alignment: right ? .trailing : .leading)
                .scaleEffect(isCurrent ? 1.0 : 0.85, anchor: right ? .trailing : .leading)
                .opacity(isCurrent ? 1.0 : (activeIdx >= 0 && abs(idx - activeIdx) == 1 ? 0.56 : 0.34))
                .animation(.spring(response: 0.5, dampingFraction: 0.86), value: activeIdx)
                .id(idx)
                .onTapGesture { model.seek(Double(line.timeMs) / 1000.0) }
              }
            }
            .padding(.vertical, max(100, lyGeo.size.height * 0.44))
          }
          .mask(
            LinearGradient(
              stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.14),
                .init(color: .black, location: 0.84),
                .init(color: .clear, location: 1)
              ],
              startPoint: .top,
              endPoint: .bottom
            )
          )
          .onAppear {
            proxy.scrollTo(max(0, activeIdx), anchor: .center)
          }
          .onChange(of: activeIdx) { _, newValue in
            if newValue >= 0 {
              withAnimation(.spring(response: 0.62, dampingFraction: 0.9)) { proxy.scrollTo(newValue, anchor: UnitPoint(x: 0.5, y: 0.42)) }
            }
          }
        }
      }
    } else {
      ScrollView {
        Text(model.plainLyric.isEmpty ? "暂无歌词" : model.plainLyric)
          .font(.body)
          .foregroundStyle(AppTheme.textSecondary)
          .lineSpacing(10)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, 24)
      }
    }
  }

  @ViewBuilder
  private func landscapeContent(song: Song, elapsedMs: Int64, activeIdx: Int) -> some View {
    HStack(spacing: 16) {
      // Left Column (46%): Collapse + Vertically Centered Minimalist Cover + Controls
      VStack(spacing: 0) {
        HStack {
          Button { model.expanded = false } label: {
            Image(systemName: "chevron.down")
              .foregroundStyle(AppTheme.textSecondary)
              .frame(width: 34, height: 34)
          }
          Spacer()
          let remoteActive = model.syncRole == "client" && model.syncConnected
          let syncActive = remoteActive || !model.syncPeers.isEmpty
          commentButton
          Button { model.openSyncSheet() } label: {
            HStack(spacing: 5) {
              Image(systemName: "hifispeaker.2.fill")
                .font(.footnote)
                .foregroundStyle(syncActive ? .green : AppTheme.textSecondary)
              if remoteActive {
                Text(model.syncHostName.isEmpty ? "其他设备" : model.syncHostName)
                  .font(.caption2.bold())
                  .foregroundStyle(.green)
                  .lineLimit(1)
              }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(remoteActive ? Color.adaptiveInk.opacity(0.12) : Color.clear, in: Capsule())
          }
        }

        Spacer(minLength: 0)

        VStack(spacing: 14) {
          HStack(spacing: 14) {
            CoverImage(url: song.largeCover, size: 112, radius: 16)
              .scaleEffect(model.playing ? 1.0 : 0.94)
              .animation(.spring(response: 0.45, dampingFraction: 0.72), value: model.playing)
              .shadow(color: .black.opacity(0.42), radius: 22, y: 10)

            VStack(alignment: .leading, spacing: 5) {
              HStack(spacing: 6) {
                Text(song.name).font(.headline.bold()).foregroundStyle(Color.adaptiveInk).lineLimit(2)
                if song.explicit { ExplicitBadge(compact: false) }
              }
              Button {
                handleArtistTap(song: song, alwaysCollapse: true)
              } label: {
                Text(song.artists).font(.caption).foregroundStyle(AppTheme.textSecondary).lineLimit(1)
              }

              HStack(spacing: 12) {
                Button { model.toggleLike(song) } label: {
                  Image(systemName: model.isLiked(song.id) ? "heart.fill" : "heart")
                    .foregroundStyle(model.isLiked(song.id) ? model.palette.accent : AppTheme.textSecondary)
                }
                Button { model.openPlaylistPicker(song) } label: {
                  Image(systemName: "text.badge.plus").foregroundStyle(AppTheme.textSecondary)
                }
                Button { model.downloadSong(song) } label: {
                  if model.downloadingIds.contains(song.id) {
                    ProgressView().tint(model.palette.accent).scaleEffect(0.75)
                  } else {
                    Image(systemName: model.findDownload(song.id) != nil ? "checkmark.circle.fill" : "arrow.down.circle")
                      .foregroundStyle(model.findDownload(song.id) != nil ? .green : AppTheme.textSecondary)
                  }
                }
                Button { model.qualitySheetOpen = true } label: {
                  Text((model.isLocalPlayback ? "本地 · \(model.actualQuality.label)" : model.actualQuality.label) + " ▾")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(model.palette.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.adaptiveInk.opacity(0.1), in: Capsule())
                }
              }
              .padding(.top, 4)
            }
            Spacer(minLength: 0)
          }

          VStack(spacing: 2) {
            if model.mixing {
              Text("AutoMix").font(.caption.bold()).foregroundStyle(model.palette.accent)
            }
            Slider(
              value: Binding(get: { dragging ? dragValue : model.elapsed }, set: { dragValue = $0 }),
              in: 0...max(1, model.duration),
              onEditingChanged: { editing in
                dragging = editing
                if !editing { model.seek(dragValue) }
              }
            )
            .shadow(color: model.palette.accent, radius: model.mixing ? 9 : 0)
            .tint(Color.adaptiveInk)
            HStack {
              Text(Catalog.formatTime(dragging ? dragValue : model.elapsed)).font(.caption2).foregroundStyle(AppTheme.textMuted)
              Spacer()
              Text(Catalog.formatTime(model.duration)).font(.caption2).foregroundStyle(AppTheme.textMuted)
            }
          }

          HStack {
            Button { model.cyclePlayMode() } label: {
              playModeLabel(compact: true)
            }
            Spacer()
            Button { model.stepTrack(-1) } label: {
              Image(systemName: "backward.end.fill").font(.title3).foregroundStyle(AppTheme.textPrimary)
            }
            Spacer()
            Button { model.togglePlay() } label: {
              Image(systemName: model.playing ? "pause.fill" : "play.fill")
                .font(.title3)
                .foregroundStyle(AppTheme.onAccent)
                .frame(width: 50, height: 50)
                .background(Color.adaptiveInk, in: Circle())
            }
            Spacer()
            Button { model.stepTrack(1) } label: {
              Image(systemName: "forward.end.fill").font(.title3).foregroundStyle(AppTheme.textPrimary)
            }
            Spacer()
            Button { model.queueSheetOpen = true } label: {
              Image(systemName: "list.bullet")
                .font(.subheadline)
                .foregroundStyle(model.queueSheetOpen ? model.palette.accent : AppTheme.textMuted)
            }
          }
        }

        Spacer(minLength: 0)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)

      // Right Column (54%): Minimalist Centered Live Lyrics
      VStack(spacing: 4) {
        HStack(spacing: 10) {
          Spacer()
          Button("译") { model.toggleTranslation() }
            .font(.caption.weight(model.showTranslation ? .bold : .regular))
            .foregroundStyle(model.showTranslation ? model.palette.accent : AppTheme.textFaint)

          Button("音") { model.toggleRomanization() }
            .font(.caption.weight(model.showRomanization ? .bold : .regular))
            .foregroundStyle(model.showRomanization ? model.palette.accent : AppTheme.textFaint)
        }
        centeredLyricsView(elapsedMs: elapsedMs, activeIdx: activeIdx, compact: true)
          .padding(.horizontal, 6)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .padding(.horizontal, 22)
    .padding(.vertical, 10)
  }

  @ViewBuilder
  private func portraitContent(elapsedMs: Int64, activeIdx: Int) -> some View {
    VStack(spacing: 14) {
      HStack {
        if !isSplitPane {
          Button { model.expanded = false } label: {
            Image(systemName: "chevron.down")
              .foregroundStyle(Color.adaptiveInk)
              .frame(width: 38, height: 38)
              .background(.ultraThinMaterial, in: Circle())
          }
        } else {
          Spacer().frame(width: 38)
        }
        Spacer()
        HStack(spacing: 4) {
          ForEach([(false, "封面"), (true, "歌词")], id: \.0) { isLyric, label in
            Button {
              withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) { model.lyricsMode = isLyric }
            } label: {
              ZStack {
                if model.lyricsMode == isLyric {
                  Capsule()
                    .fill(Color.adaptiveInk)
                    .matchedGeometryEffect(id: "playerModePill", in: playerPillNamespace)
                }
                Text(label)
                  .font(.footnote.bold())
                  .foregroundStyle(model.lyricsMode == isLyric ? AppTheme.onAccent : Color.adaptiveInk)
                  .padding(.horizontal, 16)
                  .padding(.vertical, 6)
              }
            }
          }
        }
        .padding(4)
        .background(.ultraThinMaterial, in: Capsule())
        Spacer()
        let syncActive = (model.syncRole == "client" && model.syncConnected) || !model.syncPeers.isEmpty
        commentButton
        Button { model.openSyncSheet() } label: {
          Image(systemName: "hifispeaker.2.fill")
            .font(.subheadline)
            .foregroundStyle(syncActive ? .green : Color.adaptiveInk)
            .frame(width: 38, height: 38)
            .background(.ultraThinMaterial, in: Circle())
        }
      }

      if let song = model.selected {
        TabView(selection: $model.lyricsMode) {
          VStack(spacing: 14) {
            Spacer()
            ZStack {
              CoverImage(url: song.largeCover, size: isSplitPane ? 240 : 290, radius: 24)
              if let url = model.dynamicCoverURLs[song.id], !dynamicCoverFailed {
                DynamicCoverVideo(
                  url: url,
                  playing: model.playing,
                  onReady: { dynamicCoverReady = true },
                  onFailure: { dynamicCoverFailed = true }
                )
                  .frame(width: isSplitPane ? 240 : 290, height: isSplitPane ? 240 : 290)
                  .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                  .opacity(model.playing && dynamicCoverReady ? 1 : 0)
                  .animation(.easeInOut(duration: 0.36), value: model.playing && dynamicCoverReady)
              }
            }
              .scaleEffect(model.playing ? 1.0 : 0.91)
              .animation(.spring(response: 0.45, dampingFraction: 0.72), value: model.playing)
              .shadow(color: .black.opacity(0.5), radius: 28, y: 14)
              .onTapGesture { withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) { model.lyricsMode = true } }
              .task(id: "\(song.id)-\(model.account?.id ?? 0)") {
                dynamicCoverFailed = false
                dynamicCoverReady = false
                model.loadDynamicCover(song)
              }
            Spacer()

            HStack(spacing: 8) {
              VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                  Text(song.name).font(.title3.bold()).foregroundStyle(Color.adaptiveInk).lineLimit(1)
                  if song.explicit { ExplicitBadge(compact: false) }
                }
                Button {
                  handleArtistTap(song: song, alwaysCollapse: false)
                } label: {
                  Text(song.artists).font(.subheadline).foregroundStyle(AppTheme.textSecondary).lineLimit(1)
                }
              }
              Spacer()
              Button { model.openPlaylistPicker(song) } label: {
                Image(systemName: "text.badge.plus")
                  .font(.subheadline)
                  .foregroundStyle(Color.adaptiveInk)
                  .frame(width: 38, height: 38)
                  .background(.ultraThinMaterial, in: Circle())
              }
              Button { model.downloadSong(song) } label: {
                if model.downloadingIds.contains(song.id) {
                  ProgressView().tint(model.palette.accent).frame(width: 38, height: 38)
                } else {
                  Image(systemName: model.findDownload(song.id) != nil ? "checkmark.circle.fill" : "arrow.down.circle")
                    .font(.subheadline)
                    .foregroundStyle(model.findDownload(song.id) != nil ? .green : Color.adaptiveInk)
                    .frame(width: 38, height: 38)
                    .background(.ultraThinMaterial, in: Circle())
                }
              }
              Button { model.toggleLike(song) } label: {
                Image(systemName: model.isLiked(song.id) ? "heart.fill" : "heart")
                  .font(.subheadline)
                  .foregroundStyle(model.isLiked(song.id) ? model.palette.accent : Color.adaptiveInk)
                  .frame(width: 38, height: 38)
                  .background(.ultraThinMaterial, in: Circle())
              }
            }

            HStack(spacing: 8) {
              Button { model.qualitySheetOpen = true } label: {
                Text((model.isLocalPlayback ? "本地 · \(model.actualQuality.label)" : model.actualQuality.label) + " ▾")
                  .font(.caption2.bold())
                  .foregroundStyle(model.palette.accent)
                  .padding(.horizontal, 10)
                  .padding(.vertical, 4)
                  .background(Color.adaptiveInk.opacity(0.14), in: Capsule())
              }
              if model.syncRole == "client" && model.syncConnected {
                Button { model.openSyncSheet() } label: {
                  HStack(spacing: 4) {
                    Image(systemName: "hifispeaker.2.fill").font(.caption2)
                    Text("正在 \(model.syncHostName.isEmpty ? "其他设备" : model.syncHostName) 播放 ▾")
                      .font(.caption2.bold())
                      .lineLimit(1)
                  }
                  .foregroundStyle(.green)
                  .padding(.horizontal, 9)
                  .padding(.vertical, 4)
                  .background(Color.green.opacity(0.16), in: Capsule())
                }
              }
              if model.isTrialStream {
                Text("试听片段")
                  .font(.caption2.bold())
                  .foregroundStyle(.orange)
                  .padding(.horizontal, 9)
                  .padding(.vertical, 4)
                  .background(Color.orange.opacity(0.18), in: Capsule())
              }
              Spacer()
            }

            Button { withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) { model.lyricsMode = true } } label: {
              VStack(alignment: .leading, spacing: 3) {
                Text(
                  model.lyricsLoading ? "正在同步歌词…" :
                  (model.lyricsSynced && !model.lyricLines.isEmpty ? model.lyricLines[max(0, activeIdx)].text : (model.plainLyric.components(separatedBy: .newlines).first ?? "点击查看歌词"))
                )
                  .font(.subheadline.weight(.medium))
                  .foregroundStyle(Color.adaptiveInk)
                  .lineLimit(1)
                if model.showTranslation && activeIdx >= 0 && activeIdx < model.lyricLines.count && !model.lyricLines[activeIdx].translation.isEmpty {
                  Text(model.lyricLines[activeIdx].translation)
                    .font(.caption)
                    .foregroundStyle(model.palette.accent)
                    .lineLimit(1)
                }
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.horizontal, 14)
              .padding(.vertical, 10)
              .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
          }
          .tag(false)

          VStack(spacing: 10) {
            HStack(spacing: 10) {
              CoverImage(url: song.cover, size: 40, radius: 10)
                .onTapGesture { withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) { model.lyricsMode = false } }
              VStack(alignment: .leading, spacing: 2) {
                Text(song.name).font(.subheadline.bold()).foregroundStyle(Color.adaptiveInk).lineLimit(1)
                Text(song.artists).font(.caption).foregroundStyle(AppTheme.textSecondary).lineLimit(1)
              }
              .onTapGesture { withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) { model.lyricsMode = false } }
              Spacer()
              Button("译") { model.toggleTranslation() }
                .font(.caption2.bold())
                .foregroundStyle(model.showTranslation ? AppTheme.onAccent : Color.adaptiveInk)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(model.showTranslation ? model.palette.accent : Color.adaptiveInk.opacity(0.16), in: Capsule())

              Button("音") { model.toggleRomanization() }
                .font(.caption2.bold())
                .foregroundStyle(model.showRomanization ? AppTheme.onAccent : Color.adaptiveInk)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(model.showRomanization ? model.palette.accent : Color.adaptiveInk.opacity(0.16), in: Capsule())
            }

            centeredLyricsView(elapsedMs: elapsedMs, activeIdx: activeIdx, compact: false)
          }
          .tag(true)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))

        VStack(spacing: 4) {
          if model.mixing {
            Text("AutoMix").font(.caption.bold()).foregroundStyle(model.palette.accent)
          }
          Slider(
            value: Binding(
              get: { dragging ? dragValue : model.elapsed },
              set: { dragValue = $0 }
            ),
            in: 0...max(1, model.duration),
            onEditingChanged: { editing in
              dragging = editing
              if !editing { model.seek(dragValue) }
            }
          )
          .shadow(color: model.palette.accent, radius: model.mixing ? 9 : 0)
          .tint(model.palette.accent)
          HStack {
            Text(Catalog.formatTime(dragging ? dragValue : model.elapsed)).font(.caption2).foregroundStyle(.secondary)
            Spacer()
            Text(Catalog.formatTime(model.duration)).font(.caption2).foregroundStyle(.secondary)
          }
        }

        HStack {
          Button { model.cyclePlayMode() } label: {
            playModeLabel(compact: false)
          }
          Spacer()
          Button { model.stepTrack(-1) } label: {
            Image(systemName: "backward.end.fill").font(.title).foregroundStyle(Color.adaptiveInk)
          }
          Spacer()
          Button { model.togglePlay() } label: {
            Image(systemName: model.playing ? "pause.fill" : "play.fill")
              .font(.title)
              .foregroundStyle(AppTheme.onAccent)
              .frame(width: 66, height: 66)
              .background(Color.adaptiveInk, in: Circle())
          }
          Spacer()
          Button { model.stepTrack(1) } label: {
            Image(systemName: "forward.end.fill").font(.title).foregroundStyle(Color.adaptiveInk)
          }
          Spacer()
          Button { model.queueSheetOpen = true } label: {
            Image(systemName: "list.bullet")
              .font(.title3)
              .foregroundStyle(model.queueSheetOpen ? model.palette.accent : AppTheme.textSecondary)
          }
        }
        .padding(.horizontal, 8)
      } else {
        Spacer()
        Text("选择一首喜欢的歌开始播放").foregroundStyle(.secondary)
        Spacer()
      }
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 12)
  }

  @ViewBuilder
  private func playModeLabel(compact: Bool) -> some View {
    if model.heartbeatActive {
      let tint = model.palette.accent.opacity(colorScheme == .dark ? 0.42 : 0.27)
      let size: CGFloat = compact ? 32 : 36
      let iconSize: CGFloat = compact ? 18 : 21
      Color.adaptiveInk
        .overlay(tint)
        .frame(width: iconSize, height: iconSize)
        .mask(Image("Heartbeat").resizable())
        .frame(width: size, height: size)
        .background(tint, in: Circle())
        .accessibilityLabel("心动模式")
    } else {
      let loopTint = compact ? AppTheme.textMuted : AppTheme.textSecondary
      Image(systemName: playModeIcon)
        .font(compact ? .subheadline : .title3)
        .foregroundStyle(model.playMode == .loop ? loopTint : model.palette.accent)
    }
  }

  private var playModeIcon: String {
    switch model.playMode {
    case .sequential: return "text.line.first.and.arrowtriangle.forward"
    case .loop: return "repeat"
    case .repeatOne: return "repeat.1"
    case .shuffle: return "shuffle"
    }
  }

  static func interludeWindow(_ line: LyricLine, nextTimeMs: Int64) -> Range<Int64>? {
    guard nextTimeMs > line.timeMs else { return nil }
    let hasRealEnd = !line.words.isEmpty || (line.endMs > line.timeMs && line.endMs < nextTimeMs - 300)
    let singEnd: Int64 = hasRealEnd
      ? max(line.endMs, line.words.last?.endMs ?? line.endMs)
      : line.timeMs + min(5200, max(2200, Int64(line.text.count) * 250))
    guard nextTimeMs - singEnd >= 3000 else { return nil }
    let start = singEnd + 200
    let end = nextTimeMs - 380
    guard end - start >= 1200 else { return nil }
    return start..<end
  }

  private func wordHighlightedText(_ words: [LyricWord], elapsedMs: Int64) -> Text {
    words.reduce(Text("")) { acc, word in
      let dur = max(140.0, Double(word.endMs - word.startMs))
      let p = min(1.0, max(0.0, Double(elapsedMs - word.startMs) / dur))
      return acc + Text(word.text).foregroundColor(Color.adaptiveInk.opacity(0.36 + 0.64 * p))
    }
  }
}


struct InterludeDotsView: View {
  let progress: Double
  let right: Bool
  let accent: Color

  var body: some View {
    let visible = progress >= 0
    let p = max(0, progress)
    HStack(spacing: 10) {
      if visible {
        ForEach(0..<3, id: \.self) { i in
          let fill = min(1, max(0, (p - Double(i) / 3) * 3))
          let sinFill = sin(fill * .pi)
          Circle()
            .fill(Color.adaptiveInk)
            .frame(width: 9, height: 9)
            .offset(y: fill > 0 ? (-3.2 * sinFill - 1.0 * fill) : 0)
            .scaleEffect(0.85 + 0.22 * fill + 0.14 * sinFill)
            .opacity(0.22 + 0.78 * fill)
            .shadow(color: accent.opacity(fill < 0.96 ? fill : 0.35), radius: 8 * sinFill + 3 * fill)
        }
      }
    }
    .padding(.horizontal, 4)
    .frame(maxWidth: .infinity, alignment: right ? .trailing : .leading)
    .frame(height: visible ? 38 : 0)
    .opacity(visible ? 1 : 0)
    .scaleEffect(visible ? 1 : 0.65, anchor: right ? .trailing : .leading)
    .clipped()
    .animation(.easeOut(duration: 0.22), value: visible)
  }
}
