import SwiftUI
import WebKit

private let LIGHT_HEX_MAP: [UInt32: UInt32] = [
  0x0B0A0E: 0xF6F6F7,
  0x0A090E: 0xF3F2F6,
  0x14111B: 0xF4F3F7,
  0x16121C: 0xF6F5F9,
  0x141018: 0xFFFFFF,
  0xF2EFF7: 0x1A1820,
  0xECE8F3: 0x1C1A24,
  0xEAE6F2: 0x1C1A24,
  0xE8E4F0: 0x201E28,
  0xE6E2EE: 0x22202A,
  0xD8D2E2: 0x34303F,
  0xD4CEE0: 0x3A3646,
  0xCFC9DA: 0x4A4656,
  0xCBC5D6: 0x504C5C,
  0xC8C2D8: 0x524E60,
  0xC6C0D2: 0x565262,
  0xC4BED0: 0x585464,
  0xB8B2C4: 0x5C5868,
  0xB5AFC1: 0x605C6C,
  0xB0AAB9: 0x625E6E,
  0x9E98AA: 0x6E6A7A,
  0x9B95A6: 0x706C7C,
  0x8E889C: 0x7C7889,
  0x8A8497: 0x807C8D,
  0x7E788C: 0x868292,
  0x7A7488: 0x8A8696,
  0xFF9E9E: 0xC62828,
  0xFF8F8F: 0xC62828,
  0x6E2D4C: 0xE06D8D
]

extension Color {
  static let adaptiveInk = Color(UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor.white
      : UIColor(red: 0x16 / 255.0, green: 0x16 / 255.0, blue: 0x1A / 255.0, alpha: 1)
  })

  init(hex: UInt32) {
    let lightHex = LIGHT_HEX_MAP[hex] ?? hex
    self.init(UIColor { traits in
      let h = traits.userInterfaceStyle == .dark ? hex : lightHex
      return UIColor(
        red: CGFloat((h >> 16) & 0xFF) / 255.0,
        green: CGFloat((h >> 8) & 0xFF) / 255.0,
        blue: CGFloat(h & 0xFF) / 255.0,
        alpha: 1.0
      )
    })
  }
}

@main
struct YoutiaoMusic: App {
  @StateObject private var model = Player()

  var body: some Scene {
    WindowGroup {
      RootShell(model: model)
        .preferredColorScheme(model.preferredColorScheme)
        .tint(model.palette.accent)
    }
  }
}

private func formatBytes(_ bytes: Int64) -> String {
  if bytes >= 1024 * 1024 { return String(format: "%.1f MB", Double(bytes) / (1024.0 * 1024.0)) }
  if bytes >= 1024 { return "\(bytes / 1024) KB" }
  return bytes > 0 ? "\(bytes) B" : "0 MB"
}

private func greeting() -> String {
  let hour = Calendar.current.component(.hour, from: Date())
  if hour < 6 { return "夜深了" }
  if hour < 12 { return "上午好" }
  if hour < 18 { return "下午好" }
  return "晚上好"
}

struct RootShell: View {
  @ObservedObject var model: Player
  @Environment(\.horizontalSizeClass) private var hSize

  var body: some View {
    let wide = hSize == .regular
    ZStack(alignment: .top) {
      Color(hex: 0x0B0A0E).ignoresSafeArea()

      if wide {
        HStack(spacing: 0) {
          MainBrowser(model: model, wide: true)
          Divider().overlay(Color.adaptiveInk.opacity(0.14))
          NowPlayingStage(model: model, isSplitPane: true)
            .frame(width: 420)
        }
      } else {
        MainBrowser(model: model, wide: false)
          .fullScreenCover(isPresented: $model.expanded) {
            NowPlayingStage(model: model, isSplitPane: false)
          }
      }

      if !model.banner.isEmpty {
        Text(model.banner)
          .font(.subheadline.weight(.medium))
          .foregroundStyle(Color.adaptiveInk)
          .padding(.horizontal, 16)
          .padding(.vertical, 9)
          .background(.ultraThinMaterial, in: Capsule())
          .overlay(Capsule().stroke(Color.adaptiveInk.opacity(0.24), lineWidth: 0.8))
          .padding(.top, 10)
          .transition(.move(edge: .top).combined(with: .opacity))
      }
    }
    .sheet(isPresented: $model.settingsOpen) {
      SettingsSheet(model: model)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
    .sheet(isPresented: $model.qrOpen, onDismiss: { model.closeQrLogin() }) {
      QrLoginSheet(model: model)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
    .sheet(isPresented: $model.createPlaylistOpen) {
      CreatePlaylistSheet(model: model)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
    .sheet(isPresented: Binding(
      get: { model.playlistPickerSong != nil || !model.playlistPickerBatch.isEmpty },
      set: { if !$0 { model.playlistPickerSong = nil; model.playlistPickerBatch = [] } }
    )) {
      PlaylistPickerSheet(model: model, song: model.playlistPickerSong, batch: model.playlistPickerBatch)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
    .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.banner)
  }
}

struct MainBrowser: View {
  @ObservedObject var model: Player
  let wide: Bool
  @Namespace private var dockNamespace

  var body: some View {
    ZStack(alignment: .bottom) {
      LinearGradient(
        colors: [model.palette.glowTop, model.palette.glowMid, Color(hex: 0x0B0A0E)],
        startPoint: .top,
        endPoint: .center
      )
      .ignoresSafeArea()

      Group {
        if let artist = model.activeArtist {
          ArtistDetailView(model: model, detail: artist, bottomPad: bottomPadding)
        } else if let playlist = model.activePlaylist {
          PlaylistDetailView(model: model, detail: playlist, bottomPad: bottomPadding)
        } else if model.activeTab == 0 {
          HomeTab(model: model, bottomPad: bottomPadding)
        } else {
          LibraryTab(model: model, bottomPad: bottomPadding)
        }
      }

      LinearGradient(
        colors: [Color.clear, Color(hex: 0x0B0A0E).opacity(0.82), Color(hex: 0x0B0A0E).opacity(0.96)],
        startPoint: .top,
        endPoint: .bottom
      )
      .frame(height: (!wide && model.selected != nil) ? 196 : 124)
      .allowsHitTesting(false)
      .ignoresSafeArea(edges: .bottom)

      VStack(spacing: 10) {
        if !wide && model.selected != nil {
          FloatingMiniPlayer(model: model)
        }
        FloatingGlassDock(model: model, namespace: dockNamespace)
      }
      .padding(.horizontal, 14)
      .padding(.bottom, 8)
    }
  }

  private var bottomPadding: CGFloat {
    (!wide && model.selected != nil) ? 164 : 96
  }
}

struct HomeTab: View {
  @ObservedObject var model: Player
  let bottomPad: CGFloat

  var body: some View {
    ScrollView(showsIndicators: false) {
      VStack(alignment: .leading, spacing: 24) {
        HStack(spacing: 12) {
          Text(greeting())
            .font(.title.bold())
            .foregroundStyle(Color.adaptiveInk)
          Spacer()
          if model.account != nil {
            Button { model.settingsOpen = true } label: {
              if let avatar = model.account?.avatar {
                AsyncImage(url: avatar) { img in img.resizable().scaledToFill() } placeholder: { Color.adaptiveInk.opacity(0.12) }
                  .frame(width: 34, height: 34)
                  .clipShape(Circle())
              } else {
                Image(systemName: "gearshape")
                  .foregroundStyle(Color.adaptiveInk)
                  .frame(width: 34, height: 34)
                  .background(Color.adaptiveInk.opacity(0.12), in: Circle())
              }
            }
          } else {
            Button("登录") { model.openQrLogin() }
              .font(.footnote.bold())
              .foregroundStyle(Color(hex: 0x141018))
              .padding(.horizontal, 14)
              .padding(.vertical, 7)
              .background(model.palette.accent, in: Capsule())
          }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)

        // Clean Inline Search Bar at Top of Home
        HStack(spacing: 10) {
          Image(systemName: "magnifyingglass").foregroundStyle(Color(hex: 0x9E98AA))
          TextField("搜索歌曲、歌手或歌单", text: $model.query)
            .font(.subheadline)
            .foregroundStyle(Color.adaptiveInk)
            .submitLabel(.search)
            .onSubmit { model.runSearch() }
            .onChange(of: model.query) { _, val in
              if val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                model.songResults = []
                model.artistResults = []
                model.playlistResults = []
                model.searchMessage = ""
              }
            }
          RecognitionButton(model: model)
          if !model.query.isEmpty {
            Button { model.clearSearch() } label: {
              Image(systemName: "xmark.circle.fill").foregroundStyle(Color(hex: 0x8E889C))
            }
          }
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
        .background(Color.adaptiveInk.opacity(0.09), in: Capsule())
        .padding(.horizontal, 20)

        if !model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
              ForEach(SearchKind.allCases, id: \.self) { kind in
                Button {
                  model.searchKind = kind
                  model.runSearch()
                } label: {
                  Text(kind.rawValue)
                    .font(.footnote.bold())
                    .foregroundStyle(model.searchKind == kind ? Color(hex: 0x141018) : Color(hex: 0xE6E2EE))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(model.searchKind == kind ? model.palette.accent : Color.adaptiveInk.opacity(0.1), in: Capsule())
                }
              }
            }
            .padding(.horizontal, 20)

            if model.searching {
              ProgressView().tint(model.palette.accent).frame(maxWidth: .infinity).padding(.vertical, 36)
            } else if !model.searchMessage.isEmpty {
              Text(model.searchMessage).font(.footnote).foregroundStyle(Color(hex: 0x9E98AA)).frame(maxWidth: .infinity).padding(.vertical, 32)
            } else if model.searchKind == .tracks && !model.songResults.isEmpty {
              LazyVStack(spacing: 2) {
                ForEach(Array(model.songResults.enumerated()), id: \.element.id) { idx, song in
                  TrackRow(song: song, index: idx, list: model.songResults, showIndex: false, model: model)
                }
              }
              .padding(.horizontal, 10)
            } else if model.searchKind == .artists && !model.artistResults.isEmpty {
              LazyVStack(spacing: 6) {
                ForEach(model.artistResults) { artist in
                  Button { model.openArtist(id: artist.id, fallbackName: artist.name, fallbackCover: artist.cover) } label: {
                    HStack(spacing: 12) {
                      CoverImage(url: artist.cover, size: 48, radius: 24)
                      Text(artist.name).font(.subheadline.weight(.medium)).foregroundStyle(Color.adaptiveInk).lineLimit(1)
                      Spacer()
                      Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 6)
                  }
                }
              }
            } else if model.searchKind == .playlists && !model.playlistResults.isEmpty {
              LazyVStack(spacing: 6) {
                ForEach(model.playlistResults) { pl in
                  Button { model.openPlaylist(pl) } label: {
                    HStack(spacing: 12) {
                      CoverImage(url: pl.cover, size: 50, radius: 10)
                      VStack(alignment: .leading, spacing: 2) {
                        Text(pl.name).font(.subheadline.weight(.medium)).foregroundStyle(Color.adaptiveInk).lineLimit(1)
                        Text(pl.subtitle).font(.caption).foregroundStyle(Color(hex: 0x9B95A6)).lineLimit(1)
                      }
                      Spacer()
                      Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 6)
                  }
                }
              }
            } else {
              Text("按键盘搜索键开始查找").font(.footnote).foregroundStyle(Color(hex: 0x8A8497)).frame(maxWidth: .infinity).padding(.vertical, 32)
            }
          }
        } else {
        HStack(spacing: 12) {
          Button {
            if model.account != nil { model.openDailyPlaylist() } else { model.openQrLogin() }
          } label: {
            HStack(spacing: 10) {
              if let first = model.dailySongs.first {
                CoverImage(url: first.cover, size: 44, radius: 10)
              } else {
                Image(systemName: "music.note.list")
                  .font(.title3)
                  .foregroundStyle(model.palette.accent)
                  .frame(width: 44, height: 44)
                  .background(Color.adaptiveInk.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
              }
              VStack(alignment: .leading, spacing: 2) {
                Text(model.account != nil ? "每日推荐" : "登录网易云")
                  .font(.subheadline.bold())
                  .foregroundStyle(Color.adaptiveInk)
                Text(model.account != nil ? "\(model.dailySongs.count) 首专属日推" : "同步歌单与红心")
                  .font(.caption2)
                  .foregroundStyle(Color(hex: 0x9E98AA))
              }
              Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 62)
            .background(Color.adaptiveInk.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
          }

          Button { model.startHeartbeat() } label: {
            HStack(spacing: 6) {
              Image(systemName: "heart.fill")
                .font(.subheadline)
                .foregroundStyle(model.heartbeatActive ? Color(hex: 0x141018) : model.palette.accent)
              Text("心动")
                .font(.subheadline.bold())
                .foregroundStyle(model.heartbeatActive ? Color(hex: 0x141018) : Color.adaptiveInk)
            }
            .padding(.horizontal, 16)
            .frame(height: 62)
            .background(model.heartbeatActive ? model.palette.accent : Color.adaptiveInk.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
          }
        }
        .padding(.horizontal, 20)

        if model.homeLoading {
          ProgressView().tint(model.palette.accent).frame(maxWidth: .infinity).padding(.vertical, 48)
        } else if !model.homeError.isEmpty {
          VStack(spacing: 12) {
            Text(model.homeError).foregroundStyle(.secondary)
            Button("重试") { Task { await model.loadHome() } }
              .buttonStyle(.borderedProminent)
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 36)
        } else {
          if !model.recommendedPlaylists.isEmpty {
            PlaylistShelf(title: "推荐歌单", items: model.recommendedPlaylists) { model.openPlaylist($0) }
          }
          if !model.topCharts.isEmpty {
            PlaylistShelf(title: "热门榜单", items: model.topCharts) { model.openPlaylist($0) }
          }
          if !model.newSongs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
              HStack {
                Text("新歌推荐").font(.title3.bold()).foregroundStyle(Color.adaptiveInk)
                Spacer()
                Button("播放全部") { model.playFromList(model.newSongs, startIndex: 0) }
                  .font(.footnote.weight(.medium))
                  .foregroundStyle(model.palette.accent)
              }
              .padding(.horizontal, 20)

              VStack(spacing: 2) {
                ForEach(Array(model.newSongs.prefix(8).enumerated()), id: \.element.id) { idx, song in
                  TrackRow(song: song, index: idx, list: model.newSongs, showIndex: false, model: model)
                }
              }
              .padding(.horizontal, 10)
            }
          }
        }
        }
      }
      .padding(.bottom, bottomPad)
    }
  }
}

struct PlaylistShelf: View {
  let title: String
  let items: [PlaylistSummary]
  let onTap: (PlaylistSummary) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(title).font(.title3.bold()).foregroundStyle(Color.adaptiveInk).padding(.horizontal, 20)
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 14) {
          ForEach(items) { pl in
            Button { onTap(pl) } label: {
              VStack(alignment: .leading, spacing: 8) {
                CoverImage(url: pl.cover, size: 142, radius: 14)
                Text(pl.name)
                  .font(.footnote.weight(.medium))
                  .foregroundStyle(Color(hex: 0xE8E4F0))
                  .lineLimit(2)
                  .multilineTextAlignment(.leading)
                  .frame(width: 142, alignment: .leading)
              }
            }
          }
        }
        .padding(.horizontal, 20)
      }
    }
  }
}

struct PlaylistDetailView: View {
  @ObservedObject var model: Player
  let detail: PlaylistDetail
  let bottomPad: CGFloat

  var body: some View {
    ScrollView(showsIndicators: false) {
      VStack(spacing: 16) {
        HStack(spacing: 12) {
          Button { model.activePlaylist = nil } label: {
            Image(systemName: "chevron.left")
              .foregroundStyle(Color.adaptiveInk)
              .frame(width: 38, height: 38)
              .background(.ultraThinMaterial, in: Circle())
          }
          Text(detail.name).font(.headline).foregroundStyle(Color.adaptiveInk).lineLimit(1)
          Spacer()
          if !detail.tracks.isEmpty {
            Button(model.playlistSelectMode ? "完成" : "多选") {
              if model.playlistSelectMode { model.exitPlaylistSelectMode() }
              else { model.playlistSelectMode = true; model.selectedTrackIds = [] }
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(model.playlistSelectMode ? Color(hex: 0x141018) : Color(hex: 0xECE8F3))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(model.playlistSelectMode ? model.palette.accent : Color.adaptiveInk.opacity(0.12), in: Capsule())
          }
          if model.isActiveCreatedPlaylist() && !model.playlistSelectMode {
            Button { model.deleteActivePlaylist() } label: {
              Image(systemName: "trash")
                .foregroundStyle(Color(hex: 0xFF8F8F))
                .frame(width: 38, height: 38)
                .background(.ultraThinMaterial, in: Circle())
            }
          }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)

        CoverImage(url: detail.cover, size: 190, radius: 18)
          .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
        Text(detail.name).font(.title2.bold()).foregroundStyle(Color.adaptiveInk).multilineTextAlignment(.center).padding(.horizontal, 20)
        if !detail.description.isEmpty {
          Text(detail.description).font(.footnote).foregroundStyle(Color(hex: 0xB0AAB9)).lineLimit(2).multilineTextAlignment(.center).padding(.horizontal, 24)
        }
        HStack(spacing: 12) {
          Button { model.playFromList(detail.tracks, startIndex: 0) } label: {
            Label("播放全部", systemImage: "play.fill")
              .font(.subheadline.bold())
              .foregroundStyle(Color(hex: 0x141018))
              .padding(.horizontal, 20)
              .padding(.vertical, 10)
              .background(model.palette.accent, in: Capsule())
          }
          Button { model.playFromList(detail.tracks, startIndex: 0, shuffleStart: true) } label: {
            Label("随机播放", systemImage: "shuffle")
              .font(.subheadline.weight(.medium))
              .foregroundStyle(Color.adaptiveInk)
              .padding(.horizontal, 18)
              .padding(.vertical, 10)
              .background(.ultraThinMaterial, in: Capsule())
          }
        }

        if model.playlistLoading {
          ProgressView().tint(model.palette.accent).padding(.vertical, 32)
        } else {
          let visibleTracks = model.filteredActivePlaylistTracks()
          if detail.tracks.count >= 6 {
            HStack(spacing: 8) {
              Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(Color(hex: 0x9E98AA))
              TextField("在 \(detail.tracks.count) 首歌曲中筛选…", text: $model.playlistFilter)
                .font(.footnote)
                .foregroundStyle(Color.adaptiveInk)
              if !model.playlistFilter.isEmpty {
                Button { model.playlistFilter = "" } label: {
                  Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(Color(hex: 0x8E889C))
                }
              }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(Color.adaptiveInk.opacity(0.09), in: Capsule())
            .padding(.horizontal, 16)
          }
          if model.playlistSelectMode {
            HStack(spacing: 6) {
              Text(model.selectedTrackIds.isEmpty ? "点击多选" : "已选 \(model.selectedTrackIds.count) 首")
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.adaptiveInk)
              Spacer()
              Button("全选") { model.toggleSelectAllFiltered() }
                .font(.caption2.bold()).foregroundStyle(model.palette.accent)
                .padding(.horizontal, 9).padding(.vertical, 5).background(Color.adaptiveInk.opacity(0.12), in: Capsule())
              Button("下一首") { model.batchEnqueueSelected() }
                .font(.caption2.bold()).foregroundStyle(Color.adaptiveInk)
                .padding(.horizontal, 9).padding(.vertical, 5).background(Color.adaptiveInk.opacity(0.14), in: Capsule())
              Button("加歌单") { model.openBatchPlaylistPicker() }
                .font(.caption2.bold()).foregroundStyle(Color.adaptiveInk)
                .padding(.horizontal, 9).padding(.vertical, 5).background(Color.adaptiveInk.opacity(0.14), in: Capsule())
              Button("下载") { model.batchDownloadSelected() }
                .font(.caption2.bold()).foregroundStyle(Color.adaptiveInk)
                .padding(.horizontal, 9).padding(.vertical, 5).background(Color.adaptiveInk.opacity(0.14), in: Capsule())
              if model.isActiveCreatedPlaylist() || detail.id == -103 {
                Button("移出") { model.batchRemoveSelected() }
                  .font(.caption2.bold()).foregroundStyle(Color(hex: 0xFF9E9E))
                  .padding(.horizontal, 9).padding(.vertical, 5).background(Color.red.opacity(0.2), in: Capsule())
              }
            }
            .padding(.horizontal, 16)
          }
          LazyVStack(spacing: 2) {
            ForEach(Array(visibleTracks.enumerated()), id: \.offset) { idx, song in
              if model.playlistSelectMode {
                let picked = model.selectedTrackIds.contains(song.id)
                Button { model.toggleTrackSelection(song.id) } label: {
                  HStack(spacing: 10) {
                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                      .foregroundStyle(picked ? model.palette.accent : Color(hex: 0x7E788C))
                    CoverImage(url: song.cover, size: 44, radius: 9)
                    VStack(alignment: .leading, spacing: 2) {
                      Text(song.name).font(.subheadline.weight(.medium)).foregroundStyle(Color.adaptiveInk).lineLimit(1)
                      Text(song.artists).font(.caption).foregroundStyle(Color(hex: 0x9B95A6)).lineLimit(1)
                    }
                    Spacer()
                  }
                  .padding(.horizontal, 10)
                  .padding(.vertical, 7)
                  .background(picked ? Color.adaptiveInk.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                }
              } else {
                HStack(spacing: 2) {
                  TrackRow(song: song, index: idx, list: visibleTracks, showIndex: true, model: model)
                  if detail.id == -103, let exportUrl = model.downloadFileURL(for: song.id) {
                    ShareLink(item: SongExport(song: song, url: exportUrl), preview: SharePreview(song.name)) {
                      Image(systemName: "square.and.arrow.up")
                        .foregroundStyle(model.palette.accent)
                        .frame(width: 30, height: 36)
                    }
                  }
                  if model.isActiveCreatedPlaylist() || detail.id == -103 {
                    Button { model.removeSongFromActivePlaylist(song) } label: {
                      Image(systemName: "minus.circle")
                        .foregroundStyle(Color(hex: 0xFF8F8F))
                        .frame(width: 32, height: 36)
                    }
                  }
                }
              }
            }
          }
          .padding(.horizontal, 8)
        }
      }
      .padding(.bottom, bottomPad)
    }
  }
}

struct ArtistDetailView: View {
  @ObservedObject var model: Player
  let detail: ArtistDetail
  let bottomPad: CGFloat

  var body: some View {
    ScrollView(showsIndicators: false) {
      VStack(spacing: 14) {
        HStack(spacing: 12) {
          Button { model.activeArtist = nil } label: {
            Image(systemName: "chevron.left")
              .foregroundStyle(Color.adaptiveInk)
              .frame(width: 38, height: 38)
              .background(.ultraThinMaterial, in: Circle())
          }
          Text(detail.name).font(.headline).foregroundStyle(Color.adaptiveInk).lineLimit(1)
          Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)

        CoverImage(url: detail.cover, size: 140, radius: 70)
          .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
        Text(detail.name).font(.title2.bold()).foregroundStyle(Color.adaptiveInk)
        if !detail.description.isEmpty {
          Text(detail.description).font(.caption).foregroundStyle(Color(hex: 0xB0AAB9)).lineLimit(3).multilineTextAlignment(.center).padding(.horizontal, 24)
        }
        HStack(spacing: 12) {
          Button { model.playFromList(detail.songs, startIndex: 0) } label: {
            Label("播放热门单曲", systemImage: "play.fill")
              .font(.subheadline.bold())
              .foregroundStyle(Color(hex: 0x141018))
              .padding(.horizontal, 20)
              .padding(.vertical, 10)
              .background(model.palette.accent, in: Capsule())
          }
          Button { model.playFromList(detail.songs, startIndex: 0, shuffleStart: true) } label: {
            Label("随机", systemImage: "shuffle")
              .font(.subheadline.weight(.medium))
              .foregroundStyle(Color.adaptiveInk)
              .padding(.horizontal, 18)
              .padding(.vertical, 10)
              .background(.ultraThinMaterial, in: Capsule())
          }
        }
        if model.artistLoading {
          ProgressView().tint(model.palette.accent).padding(.vertical, 32)
        } else {
          LazyVStack(spacing: 2) {
            ForEach(Array(detail.songs.enumerated()), id: \.offset) { idx, song in
              TrackRow(song: song, index: idx, list: detail.songs, showIndex: true, model: model)
            }
          }
          .padding(.horizontal, 8)
        }
      }
      .padding(.bottom, bottomPad)
    }
  }
}

struct SearchTab: View {
  @ObservedObject var model: Player
  let bottomPad: CGFloat

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("搜索").font(.largeTitle.bold()).foregroundStyle(Color.adaptiveInk).padding(.horizontal, 16).padding(.top, 10)

      HStack(spacing: 10) {
        Image(systemName: "magnifyingglass").foregroundStyle(Color(hex: 0xC4BED0))
        TextField("搜索歌曲、艺人或歌单", text: $model.query)
          .foregroundStyle(Color.adaptiveInk)
          .submitLabel(.search)
          .onSubmit { model.runSearch() }
        if !model.query.isEmpty {
          Button {
            model.query = ""
            model.songResults = []
            model.artistResults = []
            model.playlistResults = []
            model.searchMessage = ""
          } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
          }
        }
        Button("搜索") { model.runSearch() }
          .font(.footnote.bold())
          .foregroundStyle(Color(hex: 0x141018))
          .padding(.horizontal, 14)
          .padding(.vertical, 7)
          .background(model.palette.accent, in: Capsule())
      }
      .padding(.leading, 14)
      .padding(.trailing, 8)
      .frame(height: 50)
      .background(.ultraThinMaterial, in: Capsule())
      .overlay(Capsule().stroke(Color.adaptiveInk.opacity(0.18), lineWidth: 0.8))
      .padding(.horizontal, 16)

      HStack(spacing: 8) {
        ForEach(SearchKind.allCases, id: \.self) { kind in
          Button {
            model.searchKind = kind
            if !model.query.trimmingCharacters(in: .whitespaces).isEmpty { model.runSearch() }
          } label: {
            Text(kind.rawValue)
              .font(.footnote.bold())
              .foregroundStyle(model.searchKind == kind ? Color(hex: 0x141018) : Color(hex: 0xE6E2EE))
              .padding(.horizontal, 15)
              .padding(.vertical, 6)
              .background(model.searchKind == kind ? model.palette.accent : Color.adaptiveInk.opacity(0.14), in: Capsule())
          }
        }
      }
      .padding(.horizontal, 16)

      if model.searching {
        ProgressView().tint(model.palette.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if model.searchKind == .tracks && !model.songResults.isEmpty {
        ScrollView(showsIndicators: false) {
          LazyVStack(spacing: 2) {
            ForEach(Array(model.songResults.enumerated()), id: \.element.id) { idx, song in
              TrackRow(song: song, index: idx, list: model.songResults, showIndex: false, model: model)
            }
          }
          .padding(.horizontal, 8)
          .padding(.bottom, bottomPad)
        }
      } else if model.searchKind == .artists && !model.artistResults.isEmpty {
        ScrollView(showsIndicators: false) {
          LazyVStack(spacing: 8) {
            ForEach(model.artistResults) { artist in
              Button { model.openArtist(id: artist.id, fallbackName: artist.name, fallbackCover: artist.cover) } label: {
                HStack(spacing: 12) {
                  CoverImage(url: artist.cover, size: 52, radius: 26)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(artist.name).font(.headline).foregroundStyle(Color.adaptiveInk)
                    Text("查看艺人热门作品").font(.caption).foregroundStyle(Color(hex: 0x9B95A6))
                  }
                  Spacer()
                  Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
                .padding(10)
                .background(Color.adaptiveInk.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
              }
            }
          }
          .padding(.horizontal, 12)
          .padding(.bottom, bottomPad)
        }
      } else if model.searchKind == .playlists && !model.playlistResults.isEmpty {
        ScrollView(showsIndicators: false) {
          LazyVStack(spacing: 8) {
            ForEach(model.playlistResults) { pl in
              Button { model.openPlaylist(pl) } label: {
                HStack(spacing: 12) {
                  CoverImage(url: pl.cover, size: 54, radius: 12)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(pl.name).font(.subheadline.bold()).foregroundStyle(Color.adaptiveInk).lineLimit(1)
                    Text(pl.subtitle).font(.caption).foregroundStyle(Color(hex: 0x9B95A6)).lineLimit(1)
                  }
                  Spacer()
                  Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
                .padding(10)
                .background(Color.adaptiveInk.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
              }
            }
          }
          .padding(.horizontal, 12)
          .padding(.bottom, bottomPad)
        }
      } else {
        ScrollView(showsIndicators: false) {
          VStack(alignment: .leading, spacing: 18) {
            if !model.searchMessage.isEmpty {
              Text(model.searchMessage).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
            VStack(alignment: .leading, spacing: 10) {
              Text("大家在搜 / 最近搜索").font(.headline).foregroundStyle(Color.adaptiveInk)
              ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                  ForEach(model.recentQueries, id: \.self) { term in
                    Button { model.runSearch(term) } label: {
                      Text(term)
                        .font(.footnote)
                        .foregroundStyle(Color(hex: 0xECE8F3))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color.adaptiveInk.opacity(0.12), in: Capsule())
                    }
                  }
                }
              }
            }

            VStack(alignment: .leading, spacing: 12) {
              Text("浏览全部风格").font(.title3.bold()).foregroundStyle(Color.adaptiveInk)
              LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(BROWSE_CATEGORIES) { cat in
                  Button {
                    model.searchKind = .tracks
                    model.runSearch(cat.query)
                  } label: {
                    VStack(alignment: .leading, spacing: 4) {
                      Text(cat.title).font(.headline.bold()).foregroundStyle(Color.adaptiveInk)
                      Text(cat.subtitle).font(.caption2).foregroundStyle(Color.adaptiveInk.opacity(0.82)).lineLimit(1)
                      Spacer()
                    }
                    .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
                    .padding(14)
                    .background(LinearGradient(colors: [Color(hex: cat.startHex), Color(hex: cat.endHex)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 16))
                  }
                }
              }
            }
          }
          .padding(.horizontal, 16)
          .padding(.bottom, bottomPad)
        }
      }
    }
  }
}

struct LibraryTab: View {
  @ObservedObject var model: Player
  let bottomPad: CGFloat

  var body: some View {
    let cloudLiked = model.userPlaylists.first { $0.group == "liked" }
    let created = model.userPlaylists.filter { $0.group == "created" }
    let saved = model.userPlaylists.filter { $0.group == "saved" }

    ScrollView(showsIndicators: false) {
      VStack(alignment: .leading, spacing: 18) {
        HStack(spacing: 12) {
          Text("音乐库").font(.title.bold()).foregroundStyle(Color.adaptiveInk)
          Spacer()
          if model.account == nil {
            Button("登录") { model.openQrLogin() }
              .font(.footnote.bold())
              .foregroundStyle(Color(hex: 0x141018))
              .padding(.horizontal, 14)
              .padding(.vertical, 7)
              .background(model.palette.accent, in: Capsule())
          } else {
            Button { model.createPlaylistOpen = true } label: {
              Label("新建", systemImage: "plus")
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color(hex: 0xECE8F3))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.adaptiveInk.opacity(0.1), in: Capsule())
            }
            if let avatar = model.account?.avatar {
              Button { model.settingsOpen = true } label: {
                CoverImage(url: avatar, size: 34, radius: 17)
              }
            }
          }
        }
        .padding(.top, 12)

        // 1. 我喜欢的音乐 + 心动按钮
        HStack(spacing: 12) {
          Button {
            if let cloudLiked { model.openPlaylist(cloudLiked) }
            else { model.openVirtualPlaylist(id: -101, name: "我喜欢的音乐", description: "本机收藏的红心歌曲", tracks: model.likedSongs) }
          } label: {
            HStack(spacing: 12) {
              ZStack {
                if let cover = cloudLiked?.cover {
                  CoverImage(url: cover, size: 54, radius: 12)
                  RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.32)).frame(width: 54, height: 54)
                } else {
                  RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: [model.palette.accent, Color(hex: 0x6E2D4C)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 54, height: 54)
                }
                Image(systemName: "heart.fill").font(.title3).foregroundStyle(.white)
              }
              VStack(alignment: .leading, spacing: 3) {
                Text("我喜欢的音乐").font(.headline.bold()).foregroundStyle(Color.adaptiveInk)
                Text(cloudLiked?.subtitle ?? "\(model.likedSongs.count) 首本机红心").font(.caption).foregroundStyle(Color(hex: 0x9E98AA))
              }
              Spacer()
            }
          }
          Button { model.startHeartbeat() } label: {
            Text("心动")
              .font(.caption.bold())
              .foregroundStyle(model.heartbeatActive ? Color(hex: 0x141018) : Color.adaptiveInk)
              .padding(.horizontal, 11)
              .padding(.vertical, 6)
              .background(model.heartbeatActive ? model.palette.accent : Color.adaptiveInk.opacity(0.12), in: Capsule())
          }
        }
        .padding(12)
        .background(Color.adaptiveInk.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))

        // 2. 单行轻量快捷条：最近 / 下载
        HStack(spacing: 8) {
          Button {
            model.openVirtualPlaylist(id: -102, name: "最近播放", description: "按最近播放时间排序（最多 100 首）", tracks: model.recentTracks)
          } label: {
            Label("最近 \(model.recentTracks.count)", systemImage: "clock.fill")
              .font(.caption.weight(.medium))
              .foregroundStyle(Color(hex: 0xE8E4F0))
              .frame(maxWidth: .infinity)
              .frame(height: 38)
              .background(Color.adaptiveInk.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
          }
          Button {
            model.openVirtualPlaylist(id: -103, name: "离线下载", description: "已下载到本机的离线曲目", tracks: model.downloads.map(\.song))
          } label: {
            Label("下载 \(model.downloads.count)", systemImage: "arrow.down.circle.fill")
              .font(.caption.weight(.medium))
              .foregroundStyle(Color(hex: 0xE8E4F0))
              .frame(maxWidth: .infinity)
              .frame(height: 38)
              .background(Color.adaptiveInk.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
          }
        }

        if !created.isEmpty {
          Text("创建的歌单 (\(created.count))").font(.subheadline.bold()).foregroundStyle(Color(hex: 0xB0AAB9)).padding(.top, 4)
          ForEach(created) { pl in
            LibraryPlaylistRow(pl: pl) { model.openPlaylist(pl) }
          }
        }
        if !saved.isEmpty {
          Text("收藏的歌单 (\(saved.count))").font(.subheadline.bold()).foregroundStyle(Color(hex: 0xB0AAB9)).padding(.top, 4)
          ForEach(saved) { pl in
            LibraryPlaylistRow(pl: pl) { model.openPlaylist(pl) }
          }
        }
      }
      .padding(.horizontal, 20)
      .padding(.bottom, bottomPad)
    }
  }
}

struct LibraryPlaylistRow: View {
  let pl: PlaylistSummary
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 12) {
        CoverImage(url: pl.cover, size: 54, radius: 10)
        VStack(alignment: .leading, spacing: 2) {
          Text(pl.name).font(.subheadline.bold()).foregroundStyle(Color.adaptiveInk).lineLimit(1)
          Text(pl.subtitle).font(.caption).foregroundStyle(Color(hex: 0x9B95A6)).lineLimit(1)
        }
        Spacer()
        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
      }
      .padding(.vertical, 4)
    }
  }
}

struct SongListOrEmpty: View {
  let songs: [Song]
  let showIndex: Bool
  let empty: String
  @ObservedObject var model: Player

  var body: some View {
    if songs.isEmpty {
      EmptyNotice(text: empty)
    } else {
      LazyVStack(spacing: 2) {
        ForEach(Array(songs.enumerated()), id: \.offset) { idx, song in
          TrackRow(song: song, index: idx, list: songs, showIndex: showIndex, model: model)
        }
      }
      .padding(.horizontal, 8)
    }
  }
}

struct EmptyNotice: View {
  let text: String
  var body: some View {
    Text(text).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 96)
  }
}

struct TrackRow: View {
  let song: Song
  let index: Int
  let list: [Song]
  let showIndex: Bool
  @ObservedObject var model: Player

  var body: some View {
    let active = model.selected?.id == song.id
    HStack(spacing: 10) {
      Button { model.playFromList(list, startIndex: index) } label: {
        HStack(spacing: 10) {
          if showIndex {
            if active {
              Image(systemName: "waveform").foregroundStyle(model.palette.accent).frame(width: 34)
            } else {
              Text("\(index + 1)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8).frame(width: 34)
            }
          }
          CoverImage(url: song.cover, size: 48, radius: 10)
          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
              Text(song.name)
                .font(.subheadline.weight(active ? .bold : .medium))
                .foregroundStyle(active ? model.palette.accent : Color.adaptiveInk)
                .lineLimit(1)
              if model.findDownload(song.id) != nil {
                Image(systemName: "checkmark.circle.fill").font(.caption2).foregroundStyle(.green)
              }
            }
            Text(song.album.isEmpty ? song.artists : "\(song.artists) · \(song.album)")
              .font(.caption)
              .foregroundStyle(Color(hex: 0x9B95A6))
              .lineLimit(1)
          }
          Spacer()
        }
      }
      Button { model.enqueueNext(song) } label: {
        Image(systemName: "plus.circle").foregroundStyle(.secondary)
      }
      Button { model.toggleLike(song) } label: {
        Image(systemName: model.isLiked(song.id) ? "heart.fill" : "heart")
          .foregroundStyle(model.isLiked(song.id) ? model.palette.accent : .secondary)
      }
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 7)
    .background(active ? Color.adaptiveInk.opacity(0.1) : Color.clear, in: RoundedRectangle(cornerRadius: 14))
  }
}

struct CoverImage: View {
  let url: URL?
  let size: CGFloat
  let radius: CGFloat

  var body: some View {
    AsyncImage(url: url) { image in
      image.resizable().scaledToFill()
    } placeholder: {
      Color.adaptiveInk.opacity(0.1)
    }
    .frame(width: size, height: size)
    .clipShape(RoundedRectangle(cornerRadius: radius))
  }
}

struct FloatingMiniPlayer: View {
  @ObservedObject var model: Player

  var body: some View {
    if let song = model.selected {
      let progress = min(1, max(0, model.elapsed / max(1, model.duration)))
      VStack(spacing: 0) {
        HStack(spacing: 10) {
          Button { model.expanded = true } label: {
            HStack(spacing: 10) {
              CoverImage(url: song.cover, size: 44, radius: 10)
              VStack(alignment: .leading, spacing: 2) {
                Text(song.name).font(.subheadline.bold()).foregroundStyle(Color.adaptiveInk).lineLimit(1)
                Text(song.artists).font(.caption).foregroundStyle(Color(hex: 0xCBC5D6)).lineLimit(1)
              }
              Spacer()
            }
          }
          Button { model.toggleLike(song) } label: {
            Image(systemName: model.isLiked(song.id) ? "heart.fill" : "heart")
              .foregroundStyle(model.isLiked(song.id) ? model.palette.accent : Color.adaptiveInk)
              .frame(width: 32, height: 32)
          }
          Button { model.togglePlay() } label: {
            Image(systemName: model.playing ? "pause.fill" : "play.fill")
              .foregroundStyle(Color.adaptiveInk)
              .frame(width: 36, height: 36)
              .background(Color.adaptiveInk.opacity(0.16), in: Circle())
          }
          Button { model.stepTrack(1) } label: {
            Image(systemName: "forward.end.fill").foregroundStyle(Color.adaptiveInk).frame(width: 32, height: 32)
          }
        }
        .padding(.horizontal, 10)
        .frame(height: 59)

        GeometryReader { geo in
          ZStack(alignment: .leading) {
            Capsule().fill(Color.adaptiveInk.opacity(0.15))
            Capsule().fill(model.palette.accent).frame(width: geo.size.width * progress)
          }
        }
        .frame(height: 2.5)
        .padding(.horizontal, 14)
      }
      .frame(height: 62)
      .background(Color(hex: 0x16121C).opacity(0.76), in: RoundedRectangle(cornerRadius: 20))
      .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
      .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.adaptiveInk.opacity(0.24), lineWidth: 0.9))
    }
  }
}

struct FloatingGlassDock: View {
  @ObservedObject var model: Player
  let namespace: Namespace.ID

  private let items: [(Int, String, String)] = [
    (0, "首页", "house.fill"),
    (1, "音乐库", "music.note.list")
  ]

  var body: some View {
    HStack(spacing: 4) {
      ForEach(items, id: \.0) { idx, title, icon in
        let active = model.activeTab == idx
        Button {
          withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
            model.activeTab = idx
            model.activePlaylist = nil
            model.activeArtist = nil
          }
        } label: {
          ZStack {
            if active {
              Capsule()
                .fill(Color.adaptiveInk.opacity(0.18))
                .matchedGeometryEffect(id: "dockPill", in: namespace)
            }
            VStack(spacing: 3) {
              Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(active ? model.palette.accent : Color(hex: 0xCFC9DA))
              Text(title)
                .font(.system(size: 10, weight: active ? .bold : .medium))
                .foregroundStyle(active ? Color.adaptiveInk : Color(hex: 0xB5AFC1))
            }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
    }
    .padding(6)
    .frame(height: 62)
    .background(Color(hex: 0x14111B).opacity(0.82), in: Capsule())
    .background(.ultraThinMaterial, in: Capsule())
    .overlay(Capsule().stroke(Color.adaptiveInk.opacity(0.26), lineWidth: 0.9))
  }
}

struct NowPlayingStage: View {
  @ObservedObject var model: Player
  let isSplitPane: Bool
  @State private var dragging = false
  @State private var dragValue = 0.0
  @Namespace private var playerPillNamespace

  var body: some View {
    let elapsedMs = Int64((dragging ? dragValue : model.elapsed) * 1000)
    let activeIdx = Catalog.activeLyricIndex(model.lyricLines, elapsedMs: elapsedMs)

    GeometryReader { geo in
      let isLandscapePhone = !isSplitPane && geo.size.width > geo.size.height && geo.size.height < 520

      ZStack {
        LinearGradient(
          colors: [model.palette.glowTop, model.palette.glowMid, Color(hex: 0x0A090E)],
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
                VStack(alignment: right ? .trailing : .leading, spacing: 4) {
                  if isCurrent && !line.words.isEmpty {
                    wordHighlightedText(line.words, elapsedMs: elapsedMs)
                      .font((compact ? Font.title3 : Font.title2).bold())
                      .multilineTextAlignment(right ? .trailing : .leading)
                  } else {
                    Text(line.text)
                      .font(isCurrent ? (compact ? .title3.bold() : .title2.bold()) : (compact ? .subheadline.weight(.medium) : .body.weight(.medium)))
                      .foregroundStyle(Color.adaptiveInk)
                      .multilineTextAlignment(right ? .trailing : .leading)
                  }
                  if model.showRomanization && !line.romanization.isEmpty {
                    Text(line.romanization)
                      .font(.caption)
                      .foregroundStyle(isCurrent ? Color(hex: 0xC8C2D8) : Color.adaptiveInk.opacity(0.45))
                  }
                  if model.showTranslation && !line.translation.isEmpty {
                    Text(line.translation)
                      .font(isCurrent ? .subheadline : .caption)
                      .foregroundStyle(isCurrent ? model.palette.accent : Color.adaptiveInk.opacity(0.5))
                  }
                }
                .frame(maxWidth: .infinity, alignment: right ? .trailing : .leading)
                .scaleEffect(isCurrent ? 1.0 : 0.94, anchor: right ? .trailing : .leading)
                .opacity(isCurrent ? 1.0 : (activeIdx >= 0 && abs(idx - activeIdx) == 1 ? 0.62 : 0.36))
                .animation(.spring(response: 0.34, dampingFraction: 0.8), value: activeIdx)
                .id(idx)
                .onTapGesture { model.seek(Double(line.timeMs) / 1000.0) }
              }
            }
            .padding(.vertical, max(100, lyGeo.size.height * 0.44))
          }
          .onAppear {
            proxy.scrollTo(max(0, activeIdx), anchor: .center)
          }
          .onChange(of: activeIdx) { _, newValue in
            if newValue >= 0 {
              withAnimation(.easeInOut(duration: 0.32)) { proxy.scrollTo(newValue, anchor: .center) }
            }
          }
        }
      }
    } else {
      ScrollView {
        Text(model.plainLyric.isEmpty ? "暂无歌词" : model.plainLyric)
          .font(.body)
          .foregroundStyle(Color(hex: 0xD4CEE0))
          .lineSpacing(10)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, 24)
      }
    }
  }

  @ViewBuilder
  private func landscapeContent(song: Song, elapsedMs: Int64, activeIdx: Int) -> some View {
    HStack(spacing: 16) {
      // Left Column (54%): Minimalist Centered Live Lyrics
      VStack(spacing: 4) {
        HStack(spacing: 10) {
          Button { model.expanded = false } label: {
            Image(systemName: "chevron.down")
              .foregroundStyle(Color(hex: 0xD8D2E2))
              .frame(width: 34, height: 34)
          }
          Spacer()
          Button(model.lyricSourcePref == .auto ? (model.activeLyricSource == "amll" ? "AMLL" : "自动") : "网易云") {
            model.setLyricSource(model.lyricSourcePref == .auto ? .netease : .auto)
          }
          .font(.caption2.weight(.medium))
          .foregroundStyle(model.activeLyricSource == "amll" ? model.palette.accent : Color(hex: 0x9E98AA))

          Button("译") { model.toggleTranslation() }
            .font(.caption.weight(model.showTranslation ? .bold : .regular))
            .foregroundStyle(model.showTranslation ? model.palette.accent : Color(hex: 0x7A7488))

          Button("音") { model.toggleRomanization() }
            .font(.caption.weight(model.showRomanization ? .bold : .regular))
            .foregroundStyle(model.showRomanization ? model.palette.accent : Color(hex: 0x7A7488))
        }
        centeredLyricsView(elapsedMs: elapsedMs, activeIdx: activeIdx, compact: true)
          .padding(.horizontal, 6)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)

      // Right Column (46%): Vertically Centered Minimalist Cover + Controls
      VStack(spacing: 14) {
        HStack(spacing: 14) {
          CoverImage(url: song.largeCover, size: 112, radius: 16)
            .scaleEffect(model.playing ? 1.0 : 0.94)
            .animation(.spring(response: 0.45, dampingFraction: 0.72), value: model.playing)
            .shadow(color: .black.opacity(0.42), radius: 22, y: 10)

          VStack(alignment: .leading, spacing: 5) {
            Text(song.name).font(.headline.bold()).foregroundStyle(Color.adaptiveInk).lineLimit(2)
            Button {
              if song.primaryArtistId > 0 {
                model.expanded = false
                model.openArtist(id: song.primaryArtistId, fallbackName: song.artists)
              }
            } label: {
              Text(song.artists).font(.caption).foregroundStyle(Color(hex: 0xB8B2C4)).lineLimit(1)
            }

            HStack(spacing: 12) {
              Button { model.toggleLike(song) } label: {
                Image(systemName: model.isLiked(song.id) ? "heart.fill" : "heart")
                  .foregroundStyle(model.isLiked(song.id) ? model.palette.accent : Color(hex: 0xB8B2C4))
              }
              Button { model.openPlaylistPicker(song) } label: {
                Image(systemName: "text.badge.plus").foregroundStyle(Color(hex: 0xB8B2C4))
              }
              Button { model.downloadSong(song) } label: {
                if model.downloadingIds.contains(song.id) {
                  ProgressView().tint(model.palette.accent).scaleEffect(0.75)
                } else {
                  Image(systemName: model.findDownload(song.id) != nil ? "checkmark.circle.fill" : "arrow.down.circle")
                    .foregroundStyle(model.findDownload(song.id) != nil ? .green : Color(hex: 0xB8B2C4))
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
            Text(Catalog.formatTime(dragging ? dragValue : model.elapsed)).font(.caption2).foregroundStyle(Color(hex: 0x9E98AA))
            Spacer()
            Text(Catalog.formatTime(model.duration)).font(.caption2).foregroundStyle(Color(hex: 0x9E98AA))
          }
        }

        HStack {
          Button { model.cyclePlayMode() } label: {
            Image(systemName: playModeIcon)
              .font(.subheadline)
              .foregroundStyle(model.playMode == .loop && !model.heartbeatActive ? Color(hex: 0x9E98AA) : model.palette.accent)
          }
          Spacer()
          Button { model.stepTrack(-1) } label: {
            Image(systemName: "backward.end.fill").font(.title3).foregroundStyle(Color(hex: 0xF2EFF7))
          }
          Spacer()
          Button { model.togglePlay() } label: {
            Image(systemName: model.playing ? "pause.fill" : "play.fill")
              .font(.title3)
              .foregroundStyle(Color(hex: 0x141018))
              .frame(width: 50, height: 50)
              .background(Color.adaptiveInk, in: Circle())
          }
          Spacer()
          Button { model.stepTrack(1) } label: {
            Image(systemName: "forward.end.fill").font(.title3).foregroundStyle(Color(hex: 0xF2EFF7))
          }
          Spacer()
          Button { model.queueSheetOpen = true } label: {
            Image(systemName: "list.bullet")
              .font(.subheadline)
              .foregroundStyle(model.queueSheetOpen ? model.palette.accent : Color(hex: 0x9E98AA))
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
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
                  .foregroundStyle(model.lyricsMode == isLyric ? Color(hex: 0x141018) : Color.adaptiveInk)
                  .padding(.horizontal, 16)
                  .padding(.vertical, 6)
              }
            }
          }
        }
        .padding(4)
        .background(.ultraThinMaterial, in: Capsule())
        Spacer()
        Spacer().frame(width: 38)
      }

      if let song = model.selected {
        TabView(selection: $model.lyricsMode) {
          VStack(spacing: 14) {
            Spacer()
            CoverImage(url: song.largeCover, size: isSplitPane ? 240 : 290, radius: 24)
              .scaleEffect(model.playing ? 1.0 : 0.91)
              .animation(.spring(response: 0.45, dampingFraction: 0.72), value: model.playing)
              .shadow(color: .black.opacity(0.5), radius: 28, y: 14)
              .onTapGesture { withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) { model.lyricsMode = true } }
            Spacer()

            HStack(spacing: 8) {
              VStack(alignment: .leading, spacing: 3) {
                Text(song.name).font(.title3.bold()).foregroundStyle(Color.adaptiveInk).lineLimit(1)
                Button {
                  if song.primaryArtistId > 0 {
                    if !isSplitPane { model.expanded = false }
                    model.openArtist(id: song.primaryArtistId, fallbackName: song.artists)
                  }
                } label: {
                  Text(song.artists).font(.subheadline).foregroundStyle(Color(hex: 0xD4CEE0)).lineLimit(1)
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
              if model.isTrialStream {
                Text("试听片段")
                  .font(.caption2.bold())
                  .foregroundStyle(.orange)
                  .padding(.horizontal, 9)
                  .padding(.vertical, 4)
                  .background(Color.orange.opacity(0.18), in: Capsule())
              }
              Button { withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) { model.lyricsMode = true } } label: {
                Text(model.activeLyricSource == "amll" ? "AMLL 逐字" : "网易云歌词")
                  .font(.caption2)
                  .foregroundStyle(Color(hex: 0xC6C0D2))
                  .padding(.horizontal, 9)
                  .padding(.vertical, 4)
                  .background(Color.adaptiveInk.opacity(0.1), in: Capsule())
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
                Text(song.artists).font(.caption).foregroundStyle(Color(hex: 0xCBC5D6)).lineLimit(1)
              }
              .onTapGesture { withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) { model.lyricsMode = false } }
              Spacer()
              Button(model.lyricSourcePref == .auto ? (model.activeLyricSource == "amll" ? "AMLL" : "自动") : "网易云") {
                model.setLyricSource(model.lyricSourcePref == .auto ? .netease : .auto)
              }
              .font(.caption2.bold())
              .foregroundStyle(model.activeLyricSource == "amll" ? Color(hex: 0x141018) : Color.adaptiveInk)
              .padding(.horizontal, 9)
              .padding(.vertical, 5)
              .background(model.activeLyricSource == "amll" ? model.palette.accent : Color.adaptiveInk.opacity(0.16), in: Capsule())

              Button("译") { model.toggleTranslation() }
                .font(.caption2.bold())
                .foregroundStyle(model.showTranslation ? Color(hex: 0x141018) : Color.adaptiveInk)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(model.showTranslation ? model.palette.accent : Color.adaptiveInk.opacity(0.16), in: Capsule())

              Button("音") { model.toggleRomanization() }
                .font(.caption2.bold())
                .foregroundStyle(model.showRomanization ? Color(hex: 0x141018) : Color.adaptiveInk)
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
            Image(systemName: playModeIcon)
              .font(.title3)
              .foregroundStyle(model.playMode == .loop && !model.heartbeatActive ? Color(hex: 0xC4BED0) : model.palette.accent)
          }
          Spacer()
          Button { model.stepTrack(-1) } label: {
            Image(systemName: "backward.end.fill").font(.title).foregroundStyle(Color.adaptiveInk)
          }
          Spacer()
          Button { model.togglePlay() } label: {
            Image(systemName: model.playing ? "pause.fill" : "play.fill")
              .font(.title)
              .foregroundStyle(Color(hex: 0x141018))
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
              .foregroundStyle(model.queueSheetOpen ? model.palette.accent : Color(hex: 0xC4BED0))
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

  private var playModeIcon: String {
    switch model.playMode {
    case .sequential: return "text.line.first.and.arrowtriangle.forward"
    case .loop: return "repeat"
    case .repeatOne: return "repeat.1"
    case .shuffle: return "shuffle"
    }
  }

  private func wordHighlightedText(_ words: [LyricWord], elapsedMs: Int64) -> Text {
    words.reduce(Text("")) { acc, word in
      let dur = max(140.0, Double(word.endMs - word.startMs))
      let p = min(1.0, max(0.0, Double(elapsedMs - word.startMs) / dur))
      return acc + Text(word.text).foregroundColor(Color.adaptiveInk.opacity(0.36 + 0.64 * p))
    }
  }
}

struct QualityPickerSheet: View {
  @ObservedObject var model: Player

  var body: some View {
    NavigationStack {
      List {
        ForEach(AudioQuality.allCases, id: \.self) { q in
          Button {
            model.qualitySheetOpen = false
            if model.playQuality != q { model.setPlayQuality(q) }
          } label: {
            HStack {
              VStack(alignment: .leading, spacing: 2) {
                Text(q.label)
                  .font(.body.weight(model.playQuality == q ? .bold : .medium))
                  .foregroundStyle(model.playQuality == q ? model.palette.accent : .primary)
                Text(q.subtitle)
                  .font(.caption)
                  .foregroundStyle(.secondary)
              }
              Spacer()
              if model.playQuality == q {
                Image(systemName: "checkmark").foregroundStyle(model.palette.accent)
              }
            }
          }
        }
      }
      .navigationTitle("选择播放音质")
      .navigationBarTitleDisplayMode(.inline)
    }
  }
}

struct NeteaseLoginWebView: UIViewRepresentable {
  let onCookies: (String) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(onCookies: onCookies) }

  func makeUIView(context: Context) -> WKWebView {
    let config = WKWebViewConfiguration()
    let webView = WKWebView(frame: .zero, configuration: config)
    webView.navigationDelegate = context.coordinator
    if let url = URL(string: "https://y.music.163.com/m/login") {
      webView.load(URLRequest(url: url))
    }
    return webView
  }

  func updateUIView(_ uiView: WKWebView, context: Context) {}

  final class Coordinator: NSObject, WKNavigationDelegate {
    let onCookies: (String) -> Void
    init(onCookies: @escaping (String) -> Void) { self.onCookies = onCookies }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
      webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
        let joined = cookies
          .filter { $0.domain.contains("music.163.com") }
          .map { "\($0.name)=\($0.value)" }
          .joined(separator: "; ")
        let normalized = Catalog.normalizeAuthCookie(joined)
        if !normalized.isEmpty {
          DispatchQueue.main.async { self.onCookies(normalized) }
        }
      }
    }
  }
}

struct QrLoginSheet: View {
  @ObservedObject var model: Player
  private let tabs = ["验证码", "网页", "扫码", "Cookie"]

  var body: some View {
    VStack(spacing: 14) {
      Text("登录网易云音乐").font(.title3.bold()).foregroundStyle(Color.adaptiveInk)

      HStack(spacing: 6) {
        ForEach(Array(tabs.enumerated()), id: \.offset) { idx, label in
          Button { model.switchLoginTab(idx) } label: {
            Text(label)
              .font(.caption.bold())
              .foregroundStyle(model.loginTab == idx ? Color(hex: 0x141018) : Color(hex: 0xE6E2EE))
              .frame(maxWidth: .infinity)
              .padding(.vertical, 8)
              .background(model.loginTab == idx ? model.palette.accent : Color.adaptiveInk.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
          }
        }
      }

      if model.loginTab == 0 {
        VStack(spacing: 12) {
          TextField("输入 11 位中国大陆手机号", text: $model.phoneInput)
            .keyboardType(.phonePad)
            .padding(12)
            .background(Color.adaptiveInk.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
          HStack(spacing: 8) {
            TextField("短信验证码", text: $model.captchaInput)
              .keyboardType(.numberPad)
              .padding(12)
              .background(Color.adaptiveInk.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            Button(model.smsCooldown > 0 ? "\(model.smsCooldown)s" : "获取验证码") {
              model.requestSmsCode()
            }
            .disabled(model.smsCooldown > 0 || model.loginBusy)
            .font(.caption.bold())
            .foregroundStyle(Color(hex: 0x141018))
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(model.smsCooldown > 0 ? Color.adaptiveInk.opacity(0.2) : model.palette.accent, in: RoundedRectangle(cornerRadius: 12))
          }
          Button(model.loginBusy ? "正在登录…" : "验证码登录") { model.submitSmsLogin() }
            .disabled(model.loginBusy)
            .font(.subheadline.bold())
            .foregroundStyle(Color(hex: 0x141018))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(model.palette.accent, in: RoundedRectangle(cornerRadius: 14))
          Text("若遇滑块验证，可切到「网页」直接完成官方登录")
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
      } else if model.loginTab == 1 {
        VStack(spacing: 10) {
          NeteaseLoginWebView { cookie in
            Task { await model.completeLoginWithCookie(cookie) }
          }
          .frame(height: 360)
          .clipShape(RoundedRectangle(cornerRadius: 16))

          Button("我已完成登录 · 同步账号") {
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
              let joined = cookies
                .filter { $0.domain.contains("music.163.com") }
                .map { "\($0.name)=\($0.value)" }
                .joined(separator: "; ")
              let normalized = Catalog.normalizeAuthCookie(joined)
              Task { @MainActor in
                if normalized.isEmpty {
                  model.loginError = "暂未检测到登录状态，请先在网页中完成登录"
                } else {
                  await model.completeLoginWithCookie(normalized)
                }
              }
            }
          }
          .font(.subheadline.bold())
          .foregroundStyle(Color(hex: 0x141018))
          .frame(maxWidth: .infinity)
          .padding(.vertical, 11)
          .background(model.palette.accent, in: RoundedRectangle(cornerRadius: 14))
        }
      } else if model.loginTab == 2 {
        VStack(spacing: 14) {
          ZStack {
            RoundedRectangle(cornerRadius: 20).fill(Color.white).frame(width: 210, height: 210)
            if !model.qrUrl.isEmpty, let img = QrCodeRenderer.render(model.qrUrl) {
              Image(uiImage: img)
                .interpolation(.none)
                .resizable()
                .frame(width: 186, height: 186)
            } else {
              ProgressView().tint(model.palette.accent)
            }
          }
          Text(model.qrStatus).font(.footnote).foregroundStyle(Color(hex: 0xEAE6F2)).multilineTextAlignment(.center)
          Button(model.qrExpired ? "刷新二维码" : "重新生成") { model.startQrFlow() }
            .buttonStyle(.borderedProminent)
        }
      } else {
        VStack(spacing: 12) {
          TextEditor(text: $model.cookieInput)
            .frame(height: 110)
            .padding(8)
            .scrollContentBackground(.hidden)
            .background(Color.adaptiveInk.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
          Text("粘贴 MUSIC_U 值或完整网易云 Cookie").font(.caption2).foregroundStyle(.secondary)
          Button(model.loginBusy ? "正在验证…" : "导入并登录") { model.submitCookieLogin() }
            .disabled(model.loginBusy)
            .font(.subheadline.bold())
            .foregroundStyle(Color(hex: 0x141018))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(model.palette.accent, in: RoundedRectangle(cornerRadius: 14))
        }
      }

      if !model.loginError.isEmpty {
        Text(model.loginError).font(.caption).foregroundStyle(.red).multilineTextAlignment(.center)
      }
      Spacer()
    }
    .padding(20)
  }
}

struct SettingsSheet: View {
  @ObservedObject var model: Player

  var body: some View {
    NavigationStack {
      Form {
        Section("账号") {
          HStack {
            VStack(alignment: .leading) {
              Text(model.account?.nickname ?? "未登录（游客模式）").font(.headline)
              Text(model.account != nil ? "已登录网易云账号" : "扫码同步每日推荐、歌单与红心")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if model.account != nil {
              Button("退出", role: .destructive) { model.logout() }
            } else {
              Button("扫码登录") { model.openQrLogin() }
            }
          }
        }
        Section("外观") {
          Picker("外观主题", selection: Binding(get: { model.themeMode }, set: { model.setThemeMode($0) })) {
            Text("跟随系统").tag("system")
            Text("浅色").tag("light")
            Text("深色").tag("dark")
          }
          .pickerStyle(.segmented)
        }
        Section("音质设置") {
          Picker("默认播放音质", selection: Binding(get: { model.playQuality }, set: { model.setPlayQuality($0) })) {
            ForEach(AudioQuality.allCases, id: \.self) { q in Text(q.label).tag(q) }
          }
          Picker("默认下载音质", selection: Binding(get: { model.downloadQuality }, set: { model.setDownloadQuality($0) })) {
            ForEach(AudioQuality.allCases, id: \.self) { q in Text(q.label).tag(q) }
          }
        }
        Section("歌词设置") {
          Picker("歌词来源", selection: Binding(get: { model.lyricSourcePref }, set: { model.setLyricSource($0) })) {
            ForEach(LyricSourcePref.allCases, id: \.self) { s in Text(s.label).tag(s) }
          }
          Toggle("显示译文", isOn: Binding(get: { model.showTranslation }, set: { _ in model.toggleTranslation() }))
          Toggle("显示罗马音", isOn: Binding(get: { model.showRomanization }, set: { _ in model.toggleRomanization() }))
        }
        Section("播放体验") {
          Toggle("AutoMix 智能衔接", isOn: $model.autoMix)
          Picker("平滑淡入淡出", selection: Binding(get: { model.fadeWindow }, set: { model.setFadeSeconds($0) })) {
            if !model.autoMix { Text("关闭").tag(0) }
            Text("2 秒").tag(2)
            Text("4 秒").tag(4)
            Text("6 秒").tag(6)
          }
          Picker("播放倍速", selection: Binding(get: { model.playbackSpeed }, set: { model.setPlaybackSpeed($0) })) {
            Text("0.75x").tag(Float(0.75))
            Text("1.0x").tag(Float(1.0))
            Text("1.25x").tag(Float(1.25))
            Text("1.5x").tag(Float(1.5))
          }
        }
        Section("定时关闭") {
          Picker(model.sleepTimerBadge().isEmpty ? "定时停止播放" : "剩余 \(model.sleepTimerBadge())", selection: Binding(get: { model.sleepMode }, set: { model.setSleepTimer($0) })) {
            Text("关闭").tag("off")
            Text("15 分钟").tag("15")
            Text("30 分钟").tag("30")
            Text("60 分钟").tag("60")
            Text("播完本首后").tag("track")
          }
        }
        Section("本地缓存") {
          HStack {
            VStack(alignment: .leading, spacing: 2) {
              Text("歌词与离线音频")
              Text("歌词 \(formatBytes(model.lyricCacheBytes)) · 离线 \(formatBytes(model.totalDownloadBytes()))")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Button("清理歌词") { model.clearLyricCache() }
          }
        }
      }
      .navigationTitle("设置与账号")
      .navigationBarTitleDisplayMode(.inline)
    }
  }
}

struct CreatePlaylistSheet: View {
  @ObservedObject var model: Player
  @State private var name = ""
  @State private var isPrivate = false

  var body: some View {
    NavigationStack {
      Form {
        TextField("输入歌单名称（最多 40 字）", text: $name)
        Toggle("设为隐私歌单", isOn: $isPrivate)
      }
      .navigationTitle("新建歌单")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("取消") { model.createPlaylistOpen = false }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(model.playlistActionBusy ? "创建中…" : "创建") {
            model.submitCreatePlaylist(name: name, isPrivate: isPrivate)
          }
          .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.playlistActionBusy)
        }
      }
    }
  }
}

struct PlaylistPickerSheet: View {
  @ObservedObject var model: Player
  let song: Song?
  let batch: [Song]

  var body: some View {
    let created = model.userPlaylists.filter { $0.group == "created" }
    NavigationStack {
      List {
        if created.isEmpty {
          Text("还没有自建歌单，点右上角「新建」创建一个").foregroundStyle(.secondary)
        } else {
          ForEach(created) { pl in
            Button {
              if !batch.isEmpty { model.addBatchToPlaylist(pl, songs: batch) }
              else if let song { model.addSongToPlaylist(pl, song: song) }
            } label: {
              HStack(spacing: 12) {
                CoverImage(url: pl.cover, size: 44, radius: 8)
                VStack(alignment: .leading, spacing: 2) {
                  Text(pl.name).foregroundStyle(.primary)
                  Text(pl.subtitle).font(.caption).foregroundStyle(.secondary)
                }
              }
            }
          }
        }
      }
      .navigationTitle(batch.isEmpty ? "添加到歌单" : "添加 \(batch.count) 首到歌单")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("关闭") {
            model.playlistPickerSong = nil
            model.playlistPickerBatch = []
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("新建") {
            model.playlistPickerSong = nil
            model.playlistPickerBatch = []
            model.createPlaylistOpen = true
          }
        }
      }
    }
  }
}
