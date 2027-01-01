import SwiftUI

struct HomeTab: View {
  @ObservedObject var model: Player
  let bottomPad: CGFloat
  var isLandscapePhone: Bool = false

  var body: some View {
    ScrollView(showsIndicators: false) {
      VStack(alignment: .leading, spacing: isLandscapePhone ? 14 : 24) {
        if isLandscapePhone {
          HStack(spacing: 14) {
            Text(greeting())
              .font(.title2.bold())
              .foregroundStyle(Color.adaptiveInk)

            HStack(spacing: 10) {
              Image(systemName: "magnifyingglass").foregroundStyle(AppTheme.textMuted)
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
                  Image(systemName: "xmark.circle.fill").foregroundStyle(AppTheme.textFaint)
                }
              }
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: 420)
            .frame(height: 38)
            .background(Color.adaptiveInk.opacity(0.09), in: Capsule())

            Spacer(minLength: 0)

            let syncActive = (model.syncRole == "client" && model.syncConnected) || !model.syncPeers.isEmpty
            Button { model.openSyncSheet() } label: {
              Image(systemName: "hifispeaker.2.fill")
                .font(.footnote)
                .foregroundStyle(syncActive ? .green : Color.adaptiveInk)
                .frame(width: 34, height: 34)
                .background(Color.adaptiveInk.opacity(0.12), in: Circle())
            }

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
                .foregroundStyle(AppTheme.onAccent)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(model.palette.accent, in: Capsule())
            }
          }
          .padding(.horizontal, 20)
          .padding(.top, 8)
        } else {
        HStack(spacing: 12) {
          Text(greeting())
            .font(.title.bold())
            .foregroundStyle(Color.adaptiveInk)
          Spacer()
          let syncActive = (model.syncRole == "client" && model.syncConnected) || !model.syncPeers.isEmpty
          Button { model.openSyncSheet() } label: {
            Image(systemName: "hifispeaker.2.fill")
              .font(.footnote)
              .foregroundStyle(syncActive ? .green : Color.adaptiveInk)
              .frame(width: 34, height: 34)
              .background(Color.adaptiveInk.opacity(0.12), in: Circle())
          }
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
              .foregroundStyle(AppTheme.onAccent)
              .padding(.horizontal, 14)
              .padding(.vertical, 7)
              .background(model.palette.accent, in: Capsule())
          }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)

        // Clean Inline Search Bar at Top of Home
        HStack(spacing: 10) {
          Image(systemName: "magnifyingglass").foregroundStyle(AppTheme.textMuted)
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
              Image(systemName: "xmark.circle.fill").foregroundStyle(AppTheme.textFaint)
            }
          }
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
        .background(Color.adaptiveInk.opacity(0.09), in: Capsule())
        .padding(.horizontal, 20)
        }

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
                    .foregroundStyle(model.searchKind == kind ? AppTheme.onAccent : AppTheme.textBody)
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
              Text(model.searchMessage).font(.footnote).foregroundStyle(AppTheme.textMuted).frame(maxWidth: .infinity).padding(.vertical, 32)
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
                        Text(pl.subtitle).font(.caption).foregroundStyle(AppTheme.textMuted).lineLimit(1)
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
              Text("按键盘搜索键开始查找").font(.footnote).foregroundStyle(AppTheme.textFaint).frame(maxWidth: .infinity).padding(.vertical, 32)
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
                  .foregroundStyle(AppTheme.textMuted)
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
                .foregroundStyle(model.heartbeatActive ? AppTheme.onAccent : model.palette.accent)
              Text("心动")
                .font(.subheadline.bold())
                .foregroundStyle(model.heartbeatActive ? AppTheme.onAccent : Color.adaptiveInk)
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
            PlaylistShelf(title: "推荐歌单", items: model.recommendedPlaylists, compact: isLandscapePhone) { model.openPlaylist($0) }
          }
          if !model.topCharts.isEmpty {
            PlaylistShelf(title: "热门榜单", items: model.topCharts, compact: isLandscapePhone) { model.openPlaylist($0) }
          }
          if !model.newSongs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
              HStack {
                Text("新歌推荐").font(isLandscapePhone ? .headline.bold() : .title3.bold()).foregroundStyle(Color.adaptiveInk)
                Spacer()
                Button("播放全部") { model.playFromList(model.newSongs, startIndex: 0) }
                  .font(.footnote.weight(.medium))
                  .foregroundStyle(model.palette.accent)
              }
              .padding(.horizontal, 20)

              if isLandscapePhone {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 4) {
                  ForEach(Array(model.newSongs.prefix(8).enumerated()), id: \.element.id) { idx, song in
                    TrackRow(song: song, index: idx, list: model.newSongs, showIndex: false, model: model)
                  }
                }
                .padding(.horizontal, 10)
              } else {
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
      }
      .padding(.bottom, bottomPad)
    }
  }
}

struct PlaylistShelf: View {
  let title: String
  let items: [PlaylistSummary]
  var compact: Bool = false
  let onTap: (PlaylistSummary) -> Void

  var body: some View {
    let cardSize: CGFloat = compact ? 116 : 142
    VStack(alignment: .leading, spacing: compact ? 10 : 12) {
      Text(title).font(compact ? .headline.bold() : .title3.bold()).foregroundStyle(Color.adaptiveInk).padding(.horizontal, 20)
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: compact ? 12 : 14) {
          ForEach(items) { pl in
            Button { onTap(pl) } label: {
              VStack(alignment: .leading, spacing: compact ? 6 : 8) {
                CoverImage(url: pl.cover, size: cardSize, radius: compact ? 12 : 14)
                Text(pl.name)
                  .font(compact ? .caption.weight(.medium) : .footnote.weight(.medium))
                  .foregroundStyle(AppTheme.textBody)
                  .lineLimit(2)
                  .multilineTextAlignment(.leading)
                  .frame(width: cardSize, alignment: .leading)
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
            .foregroundStyle(model.playlistSelectMode ? AppTheme.onAccent : AppTheme.textBody)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(model.playlistSelectMode ? model.palette.accent : Color.adaptiveInk.opacity(0.12), in: Capsule())
          }
          if model.isActiveCreatedPlaylist() && !model.playlistSelectMode {
            Button { model.deleteActivePlaylist() } label: {
              Image(systemName: "trash")
                .foregroundStyle(AppTheme.statusDanger)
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
          Text(detail.description).font(.footnote).foregroundStyle(AppTheme.textMuted).lineLimit(2).multilineTextAlignment(.center).padding(.horizontal, 24)
        }
        HStack(spacing: 12) {
          Button { model.playFromList(detail.tracks, startIndex: 0) } label: {
            Label("播放全部", systemImage: "play.fill")
              .font(.subheadline.bold())
              .foregroundStyle(AppTheme.onAccent)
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
              Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(AppTheme.textMuted)
              TextField("在 \(detail.tracks.count) 首歌曲中筛选…", text: $model.playlistFilter)
                .font(.footnote)
                .foregroundStyle(Color.adaptiveInk)
              if !model.playlistFilter.isEmpty {
                Button { model.playlistFilter = "" } label: {
                  Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(AppTheme.textFaint)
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
                  .font(.caption2.bold()).foregroundStyle(AppTheme.statusDanger)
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
                      .foregroundStyle(picked ? model.palette.accent : AppTheme.textFaint)
                    CoverImage(url: song.cover, size: 44, radius: 9)
                    VStack(alignment: .leading, spacing: 2) {
                      Text(song.name).font(.subheadline.weight(.medium)).foregroundStyle(Color.adaptiveInk).lineLimit(1)
                      HStack(spacing: 5) {
                        if song.explicit { ExplicitBadge(compact: true) }
                        Text(song.artists).font(.caption).foregroundStyle(AppTheme.textMuted).lineLimit(1)
                      }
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
                        .foregroundStyle(AppTheme.statusDanger)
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
          Text(detail.description).font(.caption).foregroundStyle(AppTheme.textMuted).lineLimit(3).multilineTextAlignment(.center).padding(.horizontal, 24)
        }
        HStack(spacing: 12) {
          Button { model.playFromList(detail.songs, startIndex: 0) } label: {
            Label("播放热门单曲", systemImage: "play.fill")
              .font(.subheadline.bold())
              .foregroundStyle(AppTheme.onAccent)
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
        Image(systemName: "magnifyingglass").foregroundStyle(AppTheme.textSecondary)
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
          .foregroundStyle(AppTheme.onAccent)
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
              .foregroundStyle(model.searchKind == kind ? AppTheme.onAccent : AppTheme.textBody)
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
                    Text("查看艺人热门作品").font(.caption).foregroundStyle(AppTheme.textMuted)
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
                    Text(pl.subtitle).font(.caption).foregroundStyle(AppTheme.textMuted).lineLimit(1)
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
                        .foregroundStyle(AppTheme.textBody)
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
              .foregroundStyle(AppTheme.onAccent)
              .padding(.horizontal, 14)
              .padding(.vertical, 7)
              .background(model.palette.accent, in: Capsule())
          } else {
            Button { model.createPlaylistOpen = true } label: {
              Label("新建", systemImage: "plus")
                .font(.footnote.weight(.medium))
                .foregroundStyle(AppTheme.textBody)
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
                    .fill(LinearGradient(colors: [model.palette.accent, AppTheme.brandAccentFallback], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 54, height: 54)
                }
                Image(systemName: "heart.fill").font(.title3).foregroundStyle(.white)
              }
              VStack(alignment: .leading, spacing: 3) {
                Text("我喜欢的音乐").font(.headline.bold()).foregroundStyle(Color.adaptiveInk)
                Text(cloudLiked?.subtitle ?? "\(model.likedSongs.count) 首本机红心").font(.caption).foregroundStyle(AppTheme.textMuted)
              }
              Spacer()
            }
          }
          Button { model.startHeartbeat() } label: {
            Text("心动")
              .font(.caption.bold())
              .foregroundStyle(model.heartbeatActive ? AppTheme.onAccent : Color.adaptiveInk)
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
              .foregroundStyle(AppTheme.textBody)
              .frame(maxWidth: .infinity)
              .frame(height: 38)
              .background(Color.adaptiveInk.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
          }
          Button {
            model.openVirtualPlaylist(id: -103, name: "离线下载", description: "已下载到本机的离线曲目", tracks: model.downloads.map(\.song))
          } label: {
            Label("下载 \(model.downloads.count)", systemImage: "arrow.down.circle.fill")
              .font(.caption.weight(.medium))
              .foregroundStyle(AppTheme.textBody)
              .frame(maxWidth: .infinity)
              .frame(height: 38)
              .background(Color.adaptiveInk.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
          }
        }

        if !created.isEmpty {
          Text("创建的歌单 (\(created.count))").font(.subheadline.bold()).foregroundStyle(AppTheme.textMuted).padding(.top, 4)
          ForEach(created) { pl in
            LibraryPlaylistRow(pl: pl) { model.openPlaylist(pl) }
          }
        }
        if !saved.isEmpty {
          Text("收藏的歌单 (\(saved.count))").font(.subheadline.bold()).foregroundStyle(AppTheme.textMuted).padding(.top, 4)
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
          Text(pl.subtitle).font(.caption).foregroundStyle(AppTheme.textMuted).lineLimit(1)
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

struct ExplicitBadge: View {
  var compact: Bool = true

  var body: some View {
    let side: CGFloat = compact ? 14 : 16
    Text("E")
      .font(.system(size: compact ? 9 : 10, weight: .bold))
      .foregroundStyle(AppTheme.bgPrimary)
      .frame(width: side, height: side)
      .background(AppTheme.textMuted, in: RoundedRectangle(cornerRadius: compact ? 3.5 : 4, style: .continuous))
      .accessibilityLabel("Explicit")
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
            HStack(spacing: 5) {
              if song.explicit { ExplicitBadge(compact: true) }
              Text(song.album.isEmpty ? song.artists : "\(song.artists) · \(song.album)")
                .font(.caption)
                .foregroundStyle(AppTheme.textMuted)
                .lineLimit(1)
            }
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

